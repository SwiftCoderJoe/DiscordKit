import Logging
import NIOConcurrencyHelpers

/// A bot with one independent gateway connection and any number of event listeners.
public final class Client: Sendable {
    private struct State: Sendable {
        var running = false
        var handlers: [@Sendable (Event) async throws -> Void] = []
    }

    private let state = NIOLockedValueBox(State())
    private let gateway: Gateway
    private let hub = EventHub()
    private let logger: Logger
    let rest: RESTClient

    public convenience init(token: String, intents: Intents = .unprivileged,
                            logLevel: Logger.Level = .info) {
        self.init(token: token, intents: intents, logLevel: logLevel,
                  connect: Socket.connect, transport: RESTClient.discordTransport(token: token))
    }

    init(token: String, intents: Intents, logLevel: Logger.Level = .info,
         connect: @escaping Socket.Connect, transport: @escaping Transport) {
        var logger = Logger(label: "DiscordKit")
        logger.logLevel = logLevel
        self.logger = logger
        gateway = Gateway(token: token, intents: intents, connect: connect)
        rest = RESTClient(transport: transport)
    }

    public func channel(_ id: ChannelID) -> TextChannel {
        TextChannel(id: id, rest: rest)
    }

    /// Subscribes immediately. Read this property once per consumer, before starting
    /// run() to include the first event. Cancelling a listener leaves the bot running.
    public var events: AsyncThrowingStream<Event, Error> { hub.subscribe() }

    /// Register handlers before run(). Handlers execute in registration order.
    public func onMessage(_ handle: @escaping @Sendable (Message) async throws -> Void) {
        state.withLockedValue { state in
            state.handlers.append { event in
                if case .message(let message) = event { try await handle(message) }
            }
        }
    }

    public func onReady(_ handle: @escaping @Sendable (DiscordUser) async throws -> Void) {
        state.withLockedValue { state in
            state.handlers.append { event in
                if case .ready(let bot) = event { try await handle(bot) }
            }
        }
    }

    private func publish(_ dispatch: DispatchEvent) -> Event? {
        let event: Event
        switch dispatch {
        case .ready(let ready): event = .ready(ready.user)
        case .message(let payload): event = .message(Message(payload, rest: rest))
        case .interaction(let payload): event = .interaction(Interaction(payload, rest: rest))
        case .resumed: event = .resumed
        case .unknown: return nil
        }
        hub.broadcast(event)
        return event
    }

    private func handle(_ event: Event) async throws {
        for handler in state.withLockedValue({ $0.handlers }) {
            try Task.checkCancellation()
            do { try await handler(event) }
            catch {
                try Task.checkCancellation()
                logger.error("DiscordKit handler failed", metadata: ["type": "\(type(of: error))"])
            }
        }
    }

    /// Runs until the calling task is cancelled or the connection fails permanently.
    /// A second concurrent call fails with GatewayError.alreadyRunning.
    public func run() async throws {
        try state.withLockedValue { state in
            guard !state.running else { throw GatewayError.alreadyRunning }
            state.running = true
        }
        defer { state.withLockedValue { $0.running = false } }

        // Keep user code off the gateway reader and bound the work waiting for callbacks.
        let (queue, pending) = AsyncStream<Event>.makeStream(bufferingPolicy: .bufferingOldest(256))
        do {
            try await withThrowingTaskGroup(of: Void.self) { group in
                group.addTask {
                    defer { pending.finish() }
                    try await self.gateway.run { [self] dispatch in
                        guard let event = publish(dispatch) else { return }
                        if case .dropped = pending.yield(event) { throw GatewayError.bufferOverflow }
                    }
                }
                group.addTask {
                    for await event in queue { try await self.handle(event) }
                }
                while try await group.next() != nil {}
            }
            try Task.checkCancellation()
            hub.finish()
        } catch {
            hub.finish(throwing: Task.isCancelled ? nil : error)
            throw error
        }
    }
}
