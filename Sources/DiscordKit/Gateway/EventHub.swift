import NIOConcurrencyHelpers

/// A synchronous subscription boundary keeps setup deterministic before run().
final class EventHub: Sendable {
    typealias Stream = AsyncThrowingStream<Event, Error>
    private struct State: Sendable {
        var nextID = 0
        var listeners: [Int: Stream.Continuation] = [:]
    }

    private let state = NIOLockedValueBox(State())

    func subscribe() -> Stream {
        let (stream, continuation) = Stream.makeStream(bufferingPolicy: .bufferingOldest(256))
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

    func broadcast(_ event: Event) {
        // Yield and finish outside the lock. Either may synchronously call onTermination.
        let listeners = state.withLockedValue { Array($0.listeners.values) }
        for listener in listeners {
            if case .dropped = listener.yield(event) {
                listener.finish(throwing: GatewayError.bufferOverflow)
            }
        }
    }

    func finish(throwing error: Error? = nil) {
        let listeners = state.withLockedValue { state in
            defer { state.listeners.removeAll() }
            return Array(state.listeners.values)
        }
        for listener in listeners { listener.finish(throwing: error) }
    }

    deinit { finish() }
}
