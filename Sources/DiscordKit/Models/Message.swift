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
    let author: DiscordUser
    let content: String

    enum CodingKeys: String, CodingKey {
        case id, author, content
        case channelID = "channel_id"
    }
}

public struct Message: Identifiable, Sendable {
    public let id: MessageID
    public let author: DiscordUser
    public let content: String
    public let channel: TextChannel

    // Webhook messages, including ephemeral ones, must use their original token for edits.
    let webhook: InteractionWebhook?
    let isOriginal: Bool

    init(
        _ payload: MessagePayload, rest: RESTClient, webhook: InteractionWebhook? = nil,
        isOriginal: Bool = false
    ) {
        self.webhook = webhook
        self.isOriginal = isOriginal
        id = payload.id
        author = payload.author
        content = payload.content
        channel = TextChannel(id: payload.channelID, rest: rest)
    }
}
