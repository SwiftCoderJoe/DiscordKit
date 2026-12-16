public struct Intents: OptionSet, Encodable, Sendable {
    public let rawValue: Int

    public init(rawValue: Int) {
        self.rawValue = rawValue
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }

    public static let guilds = Self(rawValue: 1 << 0)
    public static let guildMembers = Self(rawValue: 1 << 1)
    public static let guildModeration = Self(rawValue: 1 << 2)
    public static let emojisAndStickers = Self(rawValue: 1 << 3)
    public static let integrations = Self(rawValue: 1 << 4)
    public static let webhooks = Self(rawValue: 1 << 5)
    public static let invites = Self(rawValue: 1 << 6)
    public static let voiceStates = Self(rawValue: 1 << 7)
    public static let presences = Self(rawValue: 1 << 8)
    public static let messages = Self(rawValue: 1 << 9)
    public static let messageReactions = Self(rawValue: 1 << 10)
    public static let messageTyping = Self(rawValue: 1 << 11)
    public static let directMessages = Self(rawValue: 1 << 12)
    public static let directMessageReactions = Self(rawValue: 1 << 13)
    public static let directMessageTyping = Self(rawValue: 1 << 14)
    public static let messageContent = Self(rawValue: 1 << 15)
    public static let scheduledEvents = Self(rawValue: 1 << 16)
    public static let automodConfig = Self(rawValue: 1 << 20)
    public static let automodExecution = Self(rawValue: 1 << 21)
    public static let guildPolls = Self(rawValue: 1 << 24)
    public static let directMessagePolls = Self(rawValue: 1 << 25)

    public static let unprivileged: Self = [
        .guilds, .guildModeration, .emojisAndStickers, .integrations, .webhooks, .invites, .voiceStates,
        .messages, .messageReactions, .messageTyping, .directMessages, .directMessageReactions,
        .directMessageTyping, .scheduledEvents, .automodConfig, .automodExecution, .guildPolls,
        .directMessagePolls,
    ]
    public static let privileged: Self = [.guildMembers, .presences, .messageContent]
    public static let all: Self = [.unprivileged, .privileged]
}
