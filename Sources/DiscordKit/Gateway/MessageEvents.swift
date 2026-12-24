import Foundation

/// A partial update. A missing value does not imply that the original field was cleared.
public struct MessageUpdate: Decodable, Sendable {
    public let id: MessageID
    public let channelID: ChannelID
    public let guildID: GuildID?
    public let content: String?
    public let author: DiscordUser?
    public let isPinned: Bool?
    public let mentions: [DiscordUser]?
    public let mentionedRoleIDs: [RoleID]?
    public let mentionsEveryone: Bool?
    public let attachments: [MessageAttachment]?
    public let embeds: [MessageEmbed]?
    public let reactions: [Reaction]?
    public var editedAt: Date? { editedTimestamp?.date }
    private let editedTimestamp: DiscordTimestamp?

    private enum CodingKeys: String, CodingKey {
        case id, content, author, mentions, reactions, attachments, embeds
        case channelID = "channel_id"
        case guildID = "guild_id"
        case isPinned = "pinned"
        case editedTimestamp = "edited_timestamp"
        case mentionedRoleIDs = "mention_roles"
        case mentionsEveryone = "mention_everyone"
    }
}

public struct MessageDeletion: Decodable, Sendable {
    public let id: MessageID
    public let channelID: ChannelID
    public let guildID: GuildID?

    private enum CodingKeys: String, CodingKey {
        case id
        case channelID = "channel_id"
        case guildID = "guild_id"
    }
}

public struct BulkMessageDeletion: Decodable, Sendable {
    public let ids: [MessageID]
    public let channelID: ChannelID
    public let guildID: GuildID?

    private enum CodingKeys: String, CodingKey {
        case ids
        case channelID = "channel_id"
        case guildID = "guild_id"
    }
}

public struct ReactionEvent: Sendable {
    public enum Change: Sendable, Equatable {
        case added(Emoji, by: UserID, isBurst: Bool)
        case removed(Emoji, by: UserID, isBurst: Bool)
        case removedEmoji(Emoji)
        case removedAll
    }

    public let change: Change
    public let messageID: MessageID
    public let channelID: ChannelID
    public let guildID: GuildID?

    enum Kind: String {
        case add = "MESSAGE_REACTION_ADD"
        case remove = "MESSAGE_REACTION_REMOVE"
        case clearEmoji = "MESSAGE_REACTION_REMOVE_EMOJI"
        case clear = "MESSAGE_REACTION_REMOVE_ALL"
    }

    private enum CodingKeys: String, CodingKey {
        case emoji, burst
        case messageID = "message_id"
        case channelID = "channel_id"
        case guildID = "guild_id"
        case userID = "user_id"
    }

    init(_ kind: Kind, from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        messageID = try fields.decode(MessageID.self, forKey: .messageID)
        channelID = try fields.decode(ChannelID.self, forKey: .channelID)
        guildID = try fields.decodeIfPresent(GuildID.self, forKey: .guildID)
        switch kind {
        case .add, .remove:
            let emoji = try fields.decode(Emoji.self, forKey: .emoji)
            let user = try fields.decode(UserID.self, forKey: .userID)
            let burst = try fields.decodeIfPresent(Bool.self, forKey: .burst) ?? false
            change =
                kind == .add
                ? .added(emoji, by: user, isBurst: burst) : .removed(emoji, by: user, isBurst: burst)
        case .clearEmoji:
            change = .removedEmoji(try fields.decode(Emoji.self, forKey: .emoji))
        case .clear:
            change = .removedAll
        }
    }
}
