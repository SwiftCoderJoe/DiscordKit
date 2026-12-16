struct InteractionPayload: Decodable, Sendable {
    struct Channel: Decodable, Sendable {
        let id: ChannelID
        let type: ChannelKind?
    }

    struct Command: Decodable, Sendable {
        let id: CommandID
        let name: String
    }

    let id: InteractionID
    let token: String
    let guildID: GuildID?
    let channel: Channel
    let data: Command

    enum CodingKeys: String, CodingKey {
        case id, token, channel, data
        case guildID = "guild_id"
    }
}

public struct Interaction: Identifiable, Sendable {
    public let id: InteractionID
    public let commandID: CommandID
    public let commandName: String
    public let guildID: GuildID?
    public let channel: TextChannel
    private let token: String
    private let rest: RESTClient

    init(_ payload: InteractionPayload, rest: RESTClient) {
        id = payload.id
        commandID = payload.data.id
        commandName = payload.data.name
        guildID = payload.guildID
        channel = TextChannel(id: payload.channel.id, kind: payload.channel.type, rest: rest)
        token = payload.token
        self.rest = rest
    }

    public func reply(_ content: String) async throws {
        try await rest.reply(content, to: id, token: token)
    }
}
