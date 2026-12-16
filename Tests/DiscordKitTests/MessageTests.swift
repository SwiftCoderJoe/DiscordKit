import Foundation
import Testing

@testable import DiscordKit

private func sample(_ transport: @escaping Transport) throws -> Message {
    let payload = try JSONDecoder().decode(MessagePayload.self, from: Data(sampleMessage.utf8))
    return Message(payload, rest: RESTClient(transport: transport))
}

@Test func messageMetadata() throws {
    let json = #"""
        {"id":"2","channel_id":"1","author":{"id":"3","username":"Joe"},"content":"hello",
         "timestamp":"2026-12-15T16:00:00Z","edited_timestamp":"2026-12-15T16:00:01.125000+00:00",
         "guild_id":"42","pinned":true,"mention_everyone":true,"message_reference":{"message_id":"11"},
         "mentions":[{"id":"4","username":"Alex"}],"mention_roles":["9"],
         "reactions":[{"emoji":{"name":"👍","id":null},"count":2,"me":true}]}
        """#
    let payload = try JSONDecoder().decode(MessagePayload.self, from: Data(json.utf8))
    let message = Message(payload, rest: RESTClient { _ in throw RESTError.transport })
    #expect(message.guildID == GuildID(42))
    #expect(message.editedAt?.timeIntervalSince(message.createdAt) == 1.125)
    #expect(message.isPinned)
    #expect(message.mentionsEveryone)
    #expect(message.referencedMessageID == MessageID(11))
    #expect(message.mentions.first?.id == UserID(4))
    #expect(message.mentionedRoleIDs == [RoleID(9)])
    #expect(message.reactions.first?.emoji == "👍")
    #expect(message.reactions.first?.count == 2)
    #expect(message.reactions.first?.reactedByMe == true)
}

@Test func repliesAndEditsControlMentions() async throws {
    let original = try sample { request in
        #expect(request.authenticated)
        let json = try requestJSON(request)
        let allowed = try #require(json["allowed_mentions"] as? [String: Any])
        #expect(allowed["parse"] as? [String] == [])
        if request.method == .post {
            #expect(request.path == "channels/1/messages")
            #expect(json["message_reference"] as? [String: String] == ["message_id": "2"])
            #expect(allowed["replied_user"] as? Bool == false)
        } else {
            #expect(request.method == .patch)
            #expect(request.path == "channels/1/messages/2")
            #expect(allowed["users"] as? [String] == ["5"])
            #expect(allowed["roles"] as? [String] == ["6"])
        }
        let edited = sampleMessage.replacingOccurrences(of: "hello", with: "updated")
        return RESTResponse(status: 200, body: Data(edited.utf8))
    }
    try await original.reply("@everyone", allowedMentions: .none)
    let updated = try await original.edit(
        "updated", allowedMentions: .only(users: [UserID(5)], roles: [RoleID(6)]))
    #expect(updated.content == "updated")
    #expect(original.content == "hello")
}

@Test func messageManagementUsesCurrentRoutes() async throws {
    let calls = Recorder<String>()
    let message = try sample { request in
        await calls.record(request.method.rawValue + " " + request.path)
        if request.path.hasSuffix("/bulk-delete") {
            let json = try requestJSON(request)
            #expect(json["messages"] as? [String] == ["2", "3"])
        }
        return RESTResponse(status: 204)
    }
    try await message.pin()
    try await message.unpin()
    try await message.channel.triggerTyping()
    try await message.delete()
    try await message.channel.deleteMessages([MessageID(2), MessageID(3)])
    for ids in [[MessageID(2)], [MessageID(2), MessageID(2)], (1...101).map { MessageID(UInt64($0)) }] {
        await #expect(throws: RESTError.invalidBulkDeletion) { try await message.channel.deleteMessages(ids) }
    }
    #expect(
        await calls.values == [
            "PUT channels/1/messages/pins/2", "DELETE channels/1/messages/pins/2",
            "POST channels/1/typing", "DELETE channels/1/messages/2", "POST channels/1/messages/bulk-delete",
        ])
}

@Test func reactionsUseOneEncodedPathComponent() async throws {
    let calls = Recorder<String>()
    let message = try sample { request in
        await calls.record(request.method.rawValue + " " + request.path)
        if request.method == .get {
            return RESTResponse(status: 200, body: Data(#"[{"id":"8","username":"Alex"}]"#.utf8))
        }
        return RESTResponse(status: 204)
    }
    let custom = Emoji.custom(name: "wave", id: EmojiID(7))
    try await message.react("👍")
    try await message.react(custom)
    try await message.removeReaction(custom)
    try await message.removeReaction(custom, by: UserID(3))
    let users = try await message.usersWhoReacted(with: custom, after: UserID(4))
    #expect(users.first?.id == UserID(8))
    try await message.removeAllReactions(for: custom)
    try await message.removeAllReactions()
    await #expect(throws: RESTError.invalidEmoji) {
        try await message.react(.custom(name: nil, id: EmojiID(7)))
    }
    let path = "channels/1/messages/2/reactions"
    #expect(
        await calls.values == [
            "PUT \(path)/%F0%9F%91%8D/@me", "PUT \(path)/wave%3A7/@me",
            "DELETE \(path)/wave%3A7/@me", "DELETE \(path)/wave%3A7/3",
            "GET \(path)/wave%3A7?limit=25&after=4", "DELETE \(path)/wave%3A7", "DELETE \(path)",
        ])
}

@Test func interactionMessagesKeepTheirWebhookForEditsAndDeletes() async throws {
    let paths = Recorder<String>()
    let rest = RESTClient { request in
        #expect(!request.authenticated)
        await paths.record(request.method.rawValue + " " + request.path)
        return RESTResponse(status: 200, body: Data(sampleMessage.utf8))
    }
    let webhook = InteractionWebhook(
        application: ApplicationID(8), interaction: InteractionID(7),
        token: "test", rest: rest)
    let response = InteractionResponse(webhook: webhook)
    let original = try await response.message()
    try await original.edit("new")
    try await original.delete()
    let followUp = try await response.followUp("hello", ephemeral: true)
    let updated = try await followUp.edit("changed")
    try await updated.delete()
    #expect(
        await paths.values == [
            "GET webhooks/8/test/messages/@original", "PATCH webhooks/8/test/messages/@original",
            "DELETE webhooks/8/test/messages/@original", "POST webhooks/8/test",
            "PATCH webhooks/8/test/messages/2", "DELETE webhooks/8/test/messages/2",
        ])
}
