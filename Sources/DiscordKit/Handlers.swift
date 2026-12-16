import Logging

/// Snapshot at the start of run(). No client lock is held across user code.
struct Handlers: Sendable {
    var ready: [@Sendable (DiscordUser) async throws -> Void] = []
    var messages: [@Sendable (Message) async throws -> Void] = []
    var registrations: [Registration] = []

    enum Delivery: Sendable {
        case ready(Ready)
        case message(Message)
        case interaction(Interaction)
    }

    /// Keep callbacks ordered without making commands wait for a slow callback or another command.
    func consume(_ queue: AsyncStream<Delivery>, rest: RESTClient, logger: Logger) async throws {
        let (callbacks, pending) = AsyncStream<Delivery>.makeStream(bufferingPolicy: .bufferingOldest(256))
        async let drain: Void = consumeCallbacks(callbacks, logger: logger)
        try await withThrowingTaskGroup(of: Void.self) { commands in
            defer { pending.finish() }
            var router = CommandRouter()
            var active = 0
            for await delivery in queue {
                try Task.checkCancellation()
                if case .interaction(let interaction) = delivery {
                    guard let command = router.handlers[interaction.commandID] else { continue }
                    if active == 32 {
                        try await commands.next()
                        active -= 1
                    }
                    commands.addTask {
                        try await invoke(logger) { try await command(interaction) }
                    }
                    active += 1
                    continue
                }
                if case .ready(let data) = delivery {
                    try await router.install(registrations, for: data.application.id, rest: rest)
                }
                if case .dropped = pending.yield(delivery) { throw GatewayError.bufferOverflow }
            }
            while try await commands.next() != nil {}
        }
        try await drain
    }

    private func consumeCallbacks(_ callbacks: AsyncStream<Delivery>, logger: Logger) async throws {
        for await callback in callbacks {
            switch callback {
            case .ready(let data):
                for handler in ready { try await invoke(logger) { try await handler(data.user) } }
            case .message(let message):
                for handler in messages { try await invoke(logger) { try await handler(message) } }
            case .interaction: break
            }
        }
    }

    private func invoke(_ logger: Logger, _ handler: () async throws -> Void) async throws {
        try Task.checkCancellation()
        do { try await handler() } catch {
            try Task.checkCancellation()
            // Errors supplied by handlers may include credentials or message content.
            logger.error("DiscordKit handler failed", metadata: ["type": "\(type(of: error))"])
        }
    }
}
