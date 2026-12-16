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
    private let rest: RESTClient

    init(id: ChannelID, kind: ChannelKind? = nil, rest: RESTClient) {
        self.id = id
        self.kind = kind
        self.rest = rest
    }

    @discardableResult
    public func send(_ content: String) async throws -> Message {
        try await rest.send(content, to: id)
    }

    public func message(id messageID: MessageID) async throws -> Message {
        try await rest.message(messageID, in: id)
    }

    public func messages(limit: Int = 10) async throws -> [Message] {
        try await rest.messages(in: id, limit: limit)
    }
}
