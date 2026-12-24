import Foundation

public struct DiscordUser: Identifiable, Hashable, Decodable, Sendable {
    public let id: UserID
    public let username: String
    public let discriminator: String?
    private let bot: Bool?
    private let system: Bool?

    public var isBot: Bool { bot ?? false }
    public var isSystem: Bool { system ?? false }
}

struct MessagePayload: Decodable, Sendable {
    let id: MessageID
    let channelID: ChannelID
    let guildID: GuildID?
    let timestamp: DiscordTimestamp
    let editedTimestamp: DiscordTimestamp?
    let mentions: [DiscordUser]?
    let roleIDs: [RoleID]?
    let mentionsEveryone: Bool?
    let pinned: Bool?
    let flags: Int?
    let attachments: [MessageAttachment]?
    let embeds: [MessageEmbed]?
    let reactions: [Reaction]?
    let reference: Reference?

    struct Reference: Decodable, Sendable {
        let messageID: MessageID?
        enum CodingKeys: String, CodingKey { case messageID = "message_id" }
    }

    let author: DiscordUser
    let content: String

    enum CodingKeys: String, CodingKey {
        case id, author, content, attachments, embeds, timestamp, mentions, pinned, reactions, flags
        case guildID = "guild_id"
        case editedTimestamp = "edited_timestamp"
        case roleIDs = "mention_roles"
        case mentionsEveryone = "mention_everyone"
        case reference = "message_reference"
        case channelID = "channel_id"
    }
}

public struct Message: Identifiable, Sendable {
    public let id: MessageID
    public let author: DiscordUser
    public let content: String
    public let channel: TextChannel
    public let guildID: GuildID?
    public let createdAt: Date
    public let editedAt: Date?
    public let mentions: [DiscordUser]
    public let mentionedRoleIDs: [RoleID]
    public let mentionsEveryone: Bool
    public let isPinned: Bool
    public let isEphemeral: Bool
    public let attachments: [MessageAttachment]
    public let embeds: [MessageEmbed]
    public let reactions: [Reaction]
    public let referencedMessageID: MessageID?

    // Webhook messages, including ephemeral ones, must use their original token for edits.
    private let webhook: InteractionWebhook?
    private let isOriginal: Bool

    init(
        _ payload: MessagePayload, rest: RESTClient, webhook: InteractionWebhook? = nil,
        isOriginal: Bool = false
    ) {
        self.webhook = webhook
        self.isOriginal = isOriginal
        id = payload.id
        guildID = payload.guildID
        createdAt = payload.timestamp.date
        editedAt = payload.editedTimestamp?.date
        mentions = payload.mentions ?? []
        mentionedRoleIDs = payload.roleIDs ?? []
        mentionsEveryone = payload.mentionsEveryone ?? false
        isPinned = payload.pinned ?? false
        isEphemeral = (payload.flags ?? 0) & (1 << 6) != 0
        attachments = payload.attachments ?? []
        embeds = payload.embeds ?? []
        reactions = payload.reactions ?? []
        referencedMessageID = payload.reference?.messageID
        author = payload.author
        content = payload.content
        channel = TextChannel(id: payload.channelID, rest: rest)
    }

    @discardableResult
    public func reply(_ content: String, allowedMentions: AllowedMentions = .discordDefault) async throws
        -> Message
    {
        try await channel.rest.send(content, to: channel.id, mentions: allowedMentions, replyingTo: id)
    }

    /// Returns the updated message. The original snapshot is unchanged.
    @discardableResult
    public func edit(_ content: String, allowedMentions: AllowedMentions = .discordDefault) async throws
        -> Message
    {
        let body = MessageBody(content, mentions: allowedMentions)
        if let webhook {
            return try await webhook.message(
                .patch, target: isOriginal ? "@original" : id.description, body: body)
        }
        return try await channel.rest.edit(id, in: channel.id, body: body)
    }

    public func delete() async throws {
        if let webhook {
            try await webhook.delete(target: isOriginal ? "@original" : id.description)
        } else {
            try await channel.rest.delete(id, in: channel.id)
        }
    }

    public func pin() async throws {
        try await channel.rest.setPinned(true, message: id, in: channel.id)
    }

    public func unpin() async throws {
        try await channel.rest.setPinned(false, message: id, in: channel.id)
    }

    public func react(_ emoji: Emoji) async throws {
        try await channel.rest.react(emoji, to: id, in: channel.id)
    }

    /// Omitting the user removes the bot's own reaction.
    public func removeReaction(_ emoji: Emoji, by user: UserID? = nil) async throws {
        try await channel.rest.removeReaction(emoji, from: id, in: channel.id, by: user)
    }

    public func removeAllReactions(for emoji: Emoji? = nil) async throws {
        try await channel.rest.clearReactions(emoji, from: id, in: channel.id)
    }

    public func usersWhoReacted(
        with emoji: Emoji, after cursor: UserID? = nil,
        limit: Int = 25
    ) async throws -> [DiscordUser] {
        try await channel.rest.reactors(emoji, on: id, in: channel.id, after: cursor, limit: limit)
    }
}
