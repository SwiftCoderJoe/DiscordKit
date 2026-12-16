import Foundation
import Testing

@testable import DiscordKit

let sampleMessage =
    #"{"id":"2","timestamp":"2026-12-15T16:00:00.000000+00:00","content":"hello","author":{"id":"3","username":"Joe"},"channel_id":"1"}"#

@Test func sendsEncodedContentAndReturnsMessage() async throws {
    let rest = RESTClient { request in
        #expect(request.path == "channels/1/messages")
        let data = try #require(request.body)
        #expect(try JSONDecoder().decode([String: String].self, from: data)["content"] == "a\n\"b")
        return RESTResponse(status: 200, body: Data(sampleMessage.utf8))
    }
    let message = try await TextChannel(id: ChannelID(1), rest: rest).send("a\n\"b")
    #expect(message.id == MessageID(2))
    #expect(message.channel.id == ChannelID(1))
    #expect(!message.author.isBot)
}

@Test func replyPropagatesFailure() async throws {
    let rest = RESTClient { request in
        #expect(!request.authenticated)
        return RESTResponse(status: 403, body: Data(#"{"code":50013}"#.utf8))
    }
    let payload = try interaction(
        #"{"id":"1","application_id":"2","user":{"id":"7","username":"Alex"},"token":"offline","data":{"id":"3","name":"ping"},"channel":{"id":"4"}}"#
    )
    await #expect(throws: RESTError.http(status: 403, code: 50013)) {
        try await Interaction(payload, rest: rest).reply("hello")
    }
}

@Test(arguments: [true, false])
func registrationScope(isGuild: Bool) async throws {
    let rest = RESTClient { request in
        let scope = isGuild ? "/guilds/5" : ""
        #expect(request.path == "applications/4\(scope)/commands")
        return RESTResponse(status: 201, body: Data(#"{"id":"3"}"#.utf8))
    }
    let command = ApplicationCommand(name: "ping", description: "Ping")
    let id = try await rest.register(
        command, application: ApplicationID(4), guild: isGuild ? GuildID(5) : nil)
    #expect(id == CommandID(3))
}

@Test func messageHandlesReadTheSameChannel() async throws {
    let rest = RESTClient { request in
        if request.path == "channels/1/messages/2" {
            return RESTResponse(status: 200, body: Data(sampleMessage.utf8))
        }
        #expect(request.path == "channels/1/messages?limit=10")
        return RESTResponse(status: 200, body: Data("[\(sampleMessage)]".utf8))
    }
    let channel = TextChannel(id: ChannelID(1), rest: rest)
    let message = try await channel.message(id: MessageID(2))
    let history = try await message.channel.messages()
    #expect(history.first?.id == message.id)
    await #expect(throws: RESTError.invalidMessageLimit(101)) {
        _ = try await channel.messages(limit: 101)
    }
}
