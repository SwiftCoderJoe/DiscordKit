import Foundation
import Testing

@testable import DiscordKit

private let guildInvocation = #"""
    {"id":"8","application_id":"2","token":"example","guild_id":"12","type":2,
     "member":{"user":{"id":"7","username":"Alex"},"nick":"Al","roles":["15"]},
     "data":{"id":"5","name":"report"},"channel":{"id":"4","type":0}}
    """#

func requestJSON(_ request: RESTRequest) throws -> [String: Any] {
    let body = try #require(request.body)
    return try #require(JSONSerialization.jsonObject(with: body) as? [String: Any])
}

@Test func deferredResponseLifecycle() async throws {
    let calls = Recorder<String>()
    let rest = RESTClient { request in
        #expect(!request.authenticated)
        await calls.record(request.method.rawValue + " " + request.path)
        if request.path.hasSuffix("/callback") {
            let json = try requestJSON(request)
            #expect(json["type"] as? Int == 5)
            #expect(json["data"] as? [String: Int] == ["flags": 64])
            return RESTResponse(status: 204)
        }
        if request.method == .post {
            let json = try requestJSON(request)
            #expect(json["flags"] as? Int == 64)
            #expect(json["content"] as? String == "more")
        }
        if request.method == .delete { return RESTResponse(status: 204) }
        return RESTResponse(status: 200, body: Data(sampleMessage.utf8))
    }
    let command = try Interaction(interaction(guildInvocation), rest: rest)
    #expect(command.user.id == UserID(7))
    #expect(command.member?.nickname == "Al")
    #expect(command.member?.roleIDs == [RoleID(15)])
    let response = try await command.deferReply(ephemeral: true)
    await #expect(throws: InteractionError.originalResponsePending) {
        _ = try await response.followUp("too soon")
    }
    try await response.edit("done")
    let original = try await response.message()
    #expect(original.id == MessageID(2))
    try await response.followUp("more", ephemeral: true)
    try await response.delete()
    #expect(
        await calls.values == [
            "POST interactions/8/example/callback",
            "PATCH webhooks/2/example/messages/@original",
            "GET webhooks/2/example/messages/@original",
            "POST webhooks/2/example",
            "DELETE webhooks/2/example/messages/@original",
        ])
}

@Test func onlyOneSubscriberCanAcknowledge() async throws {
    let (started, signal) = AsyncStream<Void>.makeStream()
    let (gate, release) = AsyncStream<Void>.makeStream()
    let rest = RESTClient { request in
        signal.finish()
        for await _ in gate {}
        let json = try requestJSON(request)
        #expect(json["type"] as? Int == 4)
        let data = try #require(json["data"] as? [String: Any])
        #expect(data["flags"] as? Int == 64)
        #expect(data["allowed_mentions"] != nil)
        return RESTResponse(status: 204)
    }
    let command = try Interaction(interaction(guildInvocation), rest: rest)
    let copy = command
    async let first = command.reply("hello", ephemeral: true, allowedMentions: .none)
    for await _ in started {}
    await #expect(throws: InteractionError.alreadyAcknowledged) { _ = try await copy.deferReply() }
    release.finish()
    _ = try await first
    await #expect(throws: InteractionError.alreadyAcknowledged) { _ = try await command.reply("again") }
}

@Test func commandsRunIndependentlyOfCallbacksAndEachOther() async throws {
    let invocation = #"{"op":0,"s":43,"t":"INTERACTION_CREATE","d":\#(guildInvocation)}"#
    let other = invocation.replacingOccurrences(of: #""id":"8""#, with: #""id":"9""#)
    let (blocked, unblock) = AsyncStream<Void>.makeStream()
    let (first, resume) = AsyncStream<Void>.makeStream()
    let client = Client(
        token: "offline", intents: [],
        connect: { _ in
            scriptedSocket([hello, ready, messageFrame, invocation, other])
        }, transport: { _ in RESTResponse(status: 200, body: Data(#"{"id":"5"}"#.utf8)) })
    let finished = Recorder<String>()
    client.onMessage { _ in
        for await _ in blocked {}
        await finished.record("message")
    }
    client.register(
        SlashCommand("report", description: "Show a report") { interaction in
            if interaction.id == InteractionID(8) {
                for await _ in first {}
                await finished.record("first")
            } else {
                await finished.record("second")
                unblock.finish()
                resume.finish()
            }
        })
    try await withThrowingTaskGroup(of: Void.self) { group in
        group.addTask { try await client.run() }
        group.addTask {
            try await Task.sleep(for: .seconds(3))
            Issue.record("Command delivery was blocked")
        }
        try await group.next()
        group.cancelAll()
    }
    #expect(await finished.values.first == "second")
    #expect(await finished.values.count == 3)
}
