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

    func consume(_ queue: AsyncStream<Delivery>, rest: RESTClient, logger: Logger) async throws {
        var router = CommandRouter()
        for await delivery in queue {
            try Task.checkCancellation()
            switch delivery {
            case .ready(let data):
                try await router.install(registrations, for: data.application.id, rest: rest)
                for handler in ready { try await invoke(logger) { try await handler(data.user) } }
            case .message(let message):
                for handler in messages { try await invoke(logger) { try await handler(message) } }
            case .interaction(let interaction):
                if let command = router.handlers[interaction.commandID] {
                    try await invoke(logger) { try await command(interaction) }
                }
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
