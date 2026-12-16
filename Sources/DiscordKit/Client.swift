import NIOConcurrencyHelpers

public final class Client: Sendable {
    public typealias Events = AsyncThrowingStream<Event, Error>

    private struct State: Sendable {
        var running = false
        var nextID = 0
        var listeners: [Int: Events.Continuation] = [:]
    }

    private let state = NIOLockedValueBox(State())
    private let gateway: Gateway
    let rest: RESTClient

    public convenience init(token: String, intents: Intents = .unprivileged) {
        self.init(token: token, intents: intents, connect: Socket.connect,
                  transport: RESTClient.discordTransport(token: token))
    }

    init(token: String, intents: Intents, connect: @escaping Socket.Connect,
         transport: @escaping Transport) {
        gateway = Gateway(token: token, intents: intents, connect: connect)
        rest = RESTClient(transport: transport)
    }

    public func channel(_ id: ChannelID) -> TextChannel {
        TextChannel(id: id, rest: rest)
    }

    /// Each access immediately subscribes to future events. Subscribe before starting run().
    public var events: Events {
        let (stream, continuation) = Events.makeStream(bufferingPolicy: .bufferingOldest(256))
        let id = state.withLockedValue { state in
            defer { state.nextID += 1 }
            state.listeners[state.nextID] = continuation
            return state.nextID
        }
        continuation.onTermination = { [weak self] _ in
            self?.state.withLockedValue { state in state.listeners[id] = nil }
        }
        return stream
    }

    private func broadcast(_ event: Event) {
        let listeners = state.withLockedValue { Array($0.listeners.values) }
        for listener in listeners {
            if case .dropped = listener.yield(event) {
                listener.finish(throwing: GatewayError.bufferOverflow)
            }
        }
    }

    private func finish(_ error: Error?) {
        let listeners = state.withLockedValue { state in
            defer { state.running = false; state.listeners.removeAll() }
            return Array(state.listeners.values)
        }
        for listener in listeners { listener.finish(throwing: error) }
    }

    /// Run one connection until this task is cancelled or the gateway fails.
    public func run() async throws {
        try state.withLockedValue { state in
            guard !state.running else { throw GatewayError.alreadyRunning }
            state.running = true
        }
        do {
            try await gateway.run { [self] dispatch in
                switch dispatch {
                case .ready(let ready): broadcast(.ready(ready.user))
                case .message(let payload): broadcast(.message(Message(payload, rest: rest)))
                case .interaction(let payload): broadcast(.interaction(Interaction(payload, rest: rest)))
                case .resumed: broadcast(.resumed)
                case .unknown: break
                }
            }
            finish(nil)
        } catch {
            finish(Task.isCancelled ? nil : error)
            throw error
        }
    }

    deinit { finish(nil) }
}
