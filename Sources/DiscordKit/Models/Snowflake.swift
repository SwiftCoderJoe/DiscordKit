/// A Discord identifier. The tag prevents mixing IDs for different resources.
public struct Snowflake<Tag>: Hashable, Codable, Sendable, RawRepresentable,
    LosslessStringConvertible
{
    public let rawValue: UInt64

    public init(rawValue: UInt64) { self.rawValue = rawValue }
    public init(_ value: UInt64) { self.init(rawValue: value) }

    public init?(_ description: String) {
        guard let value = UInt64(description) else { return nil }
        self.init(value)
    }

    public var description: String { String(rawValue) }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        guard let value = Self(try container.decode(String.self)) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Invalid snowflake")
        }
        self = value
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(description)
    }
}

public enum DiscordResource {
    public enum Channel {}
    public enum Message {}
    public enum Attachment {}
    public enum User {}
    public enum Guild {}
    public enum Role {}
    public enum Emoji {}
    public enum Application {}
    public enum Command {}
    public enum Interaction {}
}

public typealias ChannelID = Snowflake<DiscordResource.Channel>
public typealias AttachmentID = Snowflake<DiscordResource.Attachment>
public typealias MessageID = Snowflake<DiscordResource.Message>
public typealias UserID = Snowflake<DiscordResource.User>
public typealias GuildID = Snowflake<DiscordResource.Guild>
public typealias ApplicationID = Snowflake<DiscordResource.Application>
public typealias CommandID = Snowflake<DiscordResource.Command>
public typealias InteractionID = Snowflake<DiscordResource.Interaction>
public typealias RoleID = Snowflake<DiscordResource.Role>
public typealias EmojiID = Snowflake<DiscordResource.Emoji>
