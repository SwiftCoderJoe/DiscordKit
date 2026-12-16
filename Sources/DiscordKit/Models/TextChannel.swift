public enum ChannelKind: Decodable, Equatable, Sendable {
    case guildText
    case directMessage
    case unknown(Int)

    public init(from decoder: Decoder) throws {
        switch try decoder.singleValueContainer().decode(Int.self) {
        case 0: self = .guildText
        case 1: self = .directMessage
        case let value: self = .unknown(value)
        }
    }
}

/// A lightweight channel handle. Message payloads can supply just the ID.
public struct TextChannel: Identifiable, Sendable {
    public let id: ChannelID
    public let kind: ChannelKind?
    let rest: RESTClient

    init(id: ChannelID, kind: ChannelKind? = nil, rest: RESTClient) {
        self.id = id
        self.kind = kind
        self.rest = rest
    }

    @discardableResult
    public func send(_ content: String, allowedMentions: AllowedMentions = .discordDefault) async throws
        -> Message
    {
        try await rest.send(content, to: id, mentions: allowedMentions)
    }

    public func message(id messageID: MessageID) async throws -> Message {
        try await rest.message(messageID, in: id)
    }

    public func messages(limit: Int = 10) async throws -> [Message] {
        try await rest.messages(in: id, limit: limit)
    }

    public func messages(before cursor: MessageID, limit: Int = 10) async throws -> [Message] {
        try await rest.messages(in: id, limit: limit, cursor: .before(cursor))
    }

    public func messages(after cursor: MessageID, limit: Int = 10) async throws -> [Message] {
        try await rest.messages(in: id, limit: limit, cursor: .after(cursor))
    }

    public func messages(around cursor: MessageID, limit: Int = 10) async throws -> [Message] {
        try await rest.messages(in: id, limit: limit, cursor: .around(cursor))
    }

    /// Loads older pages on demand, newest message first.
    public var history: MessageHistory { MessageHistory(channel: self) }

    /// Discord accepts 2–100 distinct IDs from the last two weeks in a guild channel.
    public func deleteMessages(_ ids: [MessageID]) async throws {
        try await rest.deleteMessages(ids, in: id)
    }

    public func triggerTyping() async throws {
        try await rest.triggerTyping(in: id)
    }
}
