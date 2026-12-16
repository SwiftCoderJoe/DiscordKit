import Testing

@testable import DiscordKit

func offlineClient(_ connect: @escaping Socket.Connect) -> Client {
    Client(
        token: "offline", intents: [], logLevel: .critical, connect: connect,
        transport: { _ in throw RESTError.transport })
}

@Test func subscriptionsAndCallbacksReceiveOrderedEvents() async throws {
    let client = offlineClient { _ in scriptedSocket([hello, ready, messageFrame]) }
    let calls = Recorder<String>()
    client.onReady { user in await calls.record(user.username) }
    client.onMessage { _ in throw RESTError.transport }
    client.onMessage { message in await calls.record(message.content) }
    let first = client.events
    let second = client.events
    try await client.run()
    for stream in [first, second] {
        var iterator = stream.makeAsyncIterator()
        guard case .ready(let user) = try await iterator.next(),
            case .message(let message) = try await iterator.next()
        else {
            Issue.record("Missing events")
            return
        }
        #expect(user.isBot)
        #expect(message.channel.id == ChannelID(1))
        let end = try await iterator.next()
        #expect(end == nil)
    }
    #expect(await calls.values == ["Bot", "hello"])
}

@Test func cancellingSubscriberLeavesConnectionAndOtherSubscriberAlive() async throws {
    let (frames, inbound) = AsyncThrowingStream<String, Error>.makeStream()
    let (closed, close) = AsyncStream<UInt16>.makeStream()
    let client = offlineClient { _ in
        Socket(
            frames: frames, send: { _ in },
            close: {
                close.yield($0)
                close.finish()
            })
    }
    let first = client.events
    var second = client.events.makeAsyncIterator()
    let listener = Task { for try await _ in first {} }
    let connection = Task { try await client.run() }
    defer {
        connection.cancel()
        listener.cancel()
        inbound.finish()
    }
    inbound.yield(hello)
    inbound.yield(ready)
    guard case .ready = try await second.next() else {
        Issue.record("Expected ready")
        return
    }
    await #expect(throws: GatewayError.alreadyRunning) { try await client.run() }
    listener.cancel()
    try await listener.value
    inbound.yield(messageFrame)
    guard case .message = try await second.next() else {
        Issue.record("Second subscriber should remain active")
        return
    }
    connection.cancel()
    await #expect(throws: CancellationError.self) { try await connection.value }
    let end = try await second.next()
    #expect(end == nil)
    var codes = closed.makeAsyncIterator()
    #expect(await codes.next() == 1000)
}

@Test func slowSubscriberFailsInIsolation() async throws {
    let hub = EventHub()
    let slow = hub.subscribe()
    var fast = hub.subscribe().makeAsyncIterator()
    for _ in 0..<257 {
        hub.broadcast(.resumed)
        guard case .resumed = try await fast.next() else {
            Issue.record("Fast subscriber dropped an event")
            return
        }
    }
    await #expect(throws: GatewayError.bufferOverflow) {
        for try await _ in slow {}
    }
    hub.finish()
}

@Test func connectionErrorsReachSubscribers() async {
    let client = offlineClient { _ in scriptedSocket([], failure: .closed(4014)) }
    let subscriber = client.events
    await #expect(throws: GatewayError.closed(4014)) { try await client.run() }
    await #expect(throws: GatewayError.closed(4014)) { for try await _ in subscriber {} }
}
