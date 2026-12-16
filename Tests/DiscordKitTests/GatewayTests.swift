import Foundation
import Testing

@testable import DiscordKit

let hello = #"{"op":10,"d":{"heartbeat_interval":60000}}"#
let ready =
    #"{"op":0,"s":41,"t":"READY","d":{"user":{"id":"1","username":"Bot","bot":true},"application":{"id":"2"},"session_id":"abc","resume_gateway_url":"wss://gateway-us.discord.gg"}}"#
let messageFrame = #"{"op":0,"s":42,"t":"MESSAGE_CREATE","d":\#(sampleMessage)}"#

actor Recorder<Value: Sendable> {
    private(set) var values: [Value] = []
    func record(_ value: Value) { values.append(value) }
}

func scriptedSocket(
    _ frames: [String], failure: GatewayError? = nil,
    sent: Recorder<String> = Recorder()
) -> Socket {
    let stream = AsyncThrowingStream<String, Error> { continuation in
        for frame in frames { continuation.yield(frame) }
        continuation.finish(throwing: failure)
    }
    return Socket(frames: stream, send: { await sent.record($0) }, close: { _ in })
}

@Test func reconnectResumesLastDispatch() async throws {
    let sent = Recorder<String>()
    let urls = Recorder<String>()
    let gateway = Gateway(
        token: "offline", intents: [.guilds],
        connect: { url in
            await urls.record(url)
            if url.contains("gateway-us") {
                return scriptedSocket([hello, #"{"op":0,"s":44,"t":"RESUMED","d":{}}"#], sent: sent)
            }
            return scriptedSocket(
                [
                    hello, ready, #"{"op":0,"s":43,"t":"UNKNOWN"}"#,
                    #"{"op":1,"d":null}"#, #"{"op":7}"#,
                ], sent: sent)
        }, pause: { _ in })
    try await gateway.run { _ in }
    let outgoing = await sent.values
    #expect(outgoing.contains { $0.contains(#""op":2"#) })
    #expect(outgoing.contains { $0.contains(#""op":1"#) && $0.contains(#""d":43"#) })
    #expect(outgoing.contains { $0.contains(#""op":6"#) && $0.contains(#""seq":43"#) })
    #expect(await urls.values.count == 2)
}

@Test func fatalCloseDoesNotRetry() async {
    let gateway = Gateway(
        token: "offline", intents: [],
        connect: { _ in
            scriptedSocket([], failure: .closed(4004))
        }, pause: { _ in Issue.record("Unexpected retry") })
    await #expect(throws: GatewayError.closed(4004)) { try await gateway.run { _ in } }
}

@Test func missingAcknowledgementClosesSocket() async {
    let gateway = Gateway(
        token: "offline", intents: [],
        connect: { _ in
            let (frames, input) = AsyncThrowingStream<String, Error>.makeStream()
            input.yield(#"{"op":10,"d":{"heartbeat_interval":2}}"#)
            return Socket(frames: frames, send: { _ in }, close: { _ in input.finish() })
        }, pause: { _ in })
    await #expect(throws: GatewayError.missedHeartbeat) { try await gateway.run { _ in } }
}

@Test func unsupportedInteractionsAreIgnored() throws {
    let data = Data(#"{"op":0,"s":1,"t":"INTERACTION_CREATE","d":{"type":5}}"#.utf8)
    let frame = try JSONDecoder().decode(GatewayFrame.self, from: data)
    guard case .dispatch(1, .unknown) = frame else {
        Issue.record("Expected an ignored dispatch with a sequence number")
        return
    }
}

@Test func invalidSessionStartsFreshAndClearsSequence() async throws {
    let sent = Recorder<String>()
    let urls = Recorder<String>()
    let gateway = Gateway(
        token: "offline", intents: [],
        connect: { url in
            await urls.record(url)
            if await urls.values.count == 1 {
                return scriptedSocket([hello, ready, #"{"op":9,"d":false}"#], sent: sent)
            }
            return scriptedSocket([hello, #"{"op":1}"#], sent: sent)
        }, pause: { _ in })
    try await gateway.run { _ in }
    let outgoing = await sent.values
    #expect(outgoing.filter { $0.contains(#""op":2"#) }.count == 2)
    #expect(outgoing.contains { $0.contains(#""op":1"#) && $0.contains(#""d":null"#) })
    let endpoints = await urls.values
    #expect(endpoints.first == endpoints.last)
}
