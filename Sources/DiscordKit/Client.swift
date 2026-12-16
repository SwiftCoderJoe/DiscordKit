import Logging
import NIOConcurrencyHelpers

/// A bot with one independent gateway connection and any number of event listeners.
public final class Client: Sendable {
    private struct State: Sendable {
        var running = false
        var handlers = Handlers()
    }

    private let state = NIOLockedValueBox(State())
    private let gateway: Gateway
    private let hub = EventHub()
    private let logger: Logger
    private let rest: RESTClient

    public convenience init(
        token: String, intents: Intents = .unprivileged,
        logLevel: Logger.Level = .info
    ) {
        self.init(
            token: token, intents: intents, logLevel: logLevel,
            connect: Socket.connect, transport: RESTClient.discordTransport(token: token))
    }

    init(
        token: String, intents: Intents, logLevel: Logger.Level = .info,
        connect: @escaping Socket.Connect, transport: @escaping Transport
    ) {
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
        state.withLockedValue { $0.handlers.messages.append(handle) }
    }

    public func onReady(_ handle: @escaping @Sendable (DiscordUser) async throws -> Void) {
        state.withLockedValue { $0.handlers.ready.append(handle) }
    }

    /// Declare commands before run(). Omitting the guild registers them globally.
    public func commands(in guild: GuildID? = nil, @CommandBuilder _ make: () -> [SlashCommand]) {
        let registrations = make().map { Registration(guild: guild, command: $0) }
        state.withLockedValue { $0.handlers.registrations.append(contentsOf: registrations) }
    }

    /// The single-command equivalent of commands(in:_:).
    public func register(_ command: SlashCommand, in guild: GuildID? = nil) {
        commands(in: guild) { command }
    }

    private func publish(_ dispatch: DispatchEvent, to handlers: Handlers) -> Handlers.Delivery? {
        switch dispatch {
        case .ready(let data):
            hub.broadcast(.ready(data.user))
            return handlers.ready.isEmpty && handlers.registrations.isEmpty ? nil : .ready(data)
        case .message(let payload):
            let message = Message(payload, rest: rest)
            hub.broadcast(.message(message))
            return handlers.messages.isEmpty ? nil : .message(message)
        case .interaction(let payload):
            let interaction = Interaction(payload, rest: rest)
            hub.broadcast(.interaction(interaction))
            return handlers.registrations.isEmpty ? nil : .interaction(interaction)
        case .event(let event):
            hub.broadcast(event)
            return nil
        case .resumed:
            hub.broadcast(.resumed)
            return nil
        case .unknown: return nil
        }
    }

    /// Runs until the calling task is cancelled or the connection fails permanently.
    /// A second concurrent call fails with GatewayError.alreadyRunning.
    public func run() async throws {
        let handlers = try state.withLockedValue { state in
            guard !state.running else { throw GatewayError.alreadyRunning }
            state.running = true
            return state.handlers
        }
        defer { state.withLockedValue { $0.running = false } }

        // Keep user code off the gateway reader and bound the work waiting for callbacks.
        let (queue, pending) = AsyncStream<Handlers.Delivery>.makeStream(
            bufferingPolicy: .bufferingOldest(256))
        do {
            try await withThrowingTaskGroup(of: Void.self) { group in
                group.addTask {
                    defer { pending.finish() }
                    try await self.gateway.run { [self] dispatch in
                        guard let delivery = publish(dispatch, to: handlers) else { return }
                        if case .dropped = pending.yield(delivery) {
                            throw GatewayError.bufferOverflow
                        }
                    }
                }
                group.addTask {
                    try await handlers.consume(queue, rest: self.rest, logger: self.logger)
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
