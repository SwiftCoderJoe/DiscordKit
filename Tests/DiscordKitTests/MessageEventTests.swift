import Testing

@testable import DiscordKit

private func dispatch(_ name: String, _ data: String) -> String {
    #"{"op":0,"s":43,"t":"\#(name)","d":\#(data)}"#
}

@Test func gatewayPreservesPartialChangesAndDeletionIDs() async throws {
    let frames = [
        hello, ready, messageFrame,
        dispatch("MESSAGE_UPDATE", #"{"id":"2","channel_id":"1","pinned":true}"#),
        dispatch(
            "MESSAGE_UPDATE",
            #"{"id":"2","channel_id":"1","content":"","edited_timestamp":"2026-12-15T16:01:00Z"}"#),
        dispatch("MESSAGE_DELETE", #"{"id":"2","channel_id":"1","guild_id":"3"}"#),
        dispatch("MESSAGE_DELETE_BULK", #"{"ids":["4","5"],"channel_id":"1","guild_id":"3"}"#),
    ]
    let client = Client(
        token: "offline", intents: [.messages], connect: { _ in scriptedSocket(frames) },
        transport: { _ in
            Issue.record("Unexpected fetch")
            throw RESTError.transport
        })
    var events = client.events.makeAsyncIterator()
    try await client.run()
    guard case .ready = try await events.next(),
        case .message(let message) = try await events.next(),
        case .messageUpdated(let pin) = try await events.next(),
        case .messageUpdated(let edit) = try await events.next(),
        case .messageDeleted(let deletion) = try await events.next(),
        case .messagesDeleted(let bulk) = try await events.next()
    else {
        Issue.record("Expected creation, two partial updates and both types of deletion")
        return
    }
    #expect(pin.id == message.id)
    #expect(pin.content == nil)
    #expect(pin.isPinned == true)
    #expect(edit.content == "")
    #expect(edit.editedAt != nil)
    #expect(deletion.guildID == GuildID(3))
    #expect(deletion.id == message.id)
    #expect(bulk.ids == [MessageID(4), MessageID(5)])
}

@Test func gatewayReactionChanges() async throws {
    let frames = [
        hello,
        dispatch(
            "MESSAGE_REACTION_ADD",
            #"{"message_id":"2","channel_id":"1","user_id":"7","emoji":{"id":null,"name":"👍"},"burst":true}"#),
        dispatch(
            "MESSAGE_REACTION_REMOVE",
            #"{"message_id":"2","channel_id":"1","user_id":"7","emoji":{"id":"8","name":"wave"}}"#),
        dispatch(
            "MESSAGE_REACTION_REMOVE_EMOJI",
            #"{"message_id":"2","channel_id":"1","emoji":{"id":"8","name":null}}"#),
        dispatch("MESSAGE_REACTION_REMOVE_ALL", #"{"message_id":"2","channel_id":"1"}"#),
    ]
    let client = offlineClient { _ in scriptedSocket(frames) }
    let events = client.events
    try await client.run()
    var changes: [ReactionEvent.Change] = []
    for try await event in events {
        guard case .reaction(let reaction) = event else { continue }
        #expect(reaction.messageID == MessageID(2))
        #expect(reaction.channelID == ChannelID(1))
        changes.append(reaction.change)
    }
    #expect(
        changes == [
            .added("👍", by: UserID(7), isBurst: true),
            .removed(.custom(name: "wave", id: EmojiID(8)), by: UserID(7), isBurst: false),
            .removedEmoji(.custom(name: nil, id: EmojiID(8))), .removedAll,
        ])
}
