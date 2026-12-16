struct InteractionPayload: Decodable, Sendable {
    struct Channel: Decodable, Sendable {
        let id: ChannelID
        let type: ChannelKind?
    }

    struct Option: Decodable, Sendable {
        enum Value: Sendable {
            case string(String)
            case integer(Int)
            case unsupported
        }

        let name: String
        let value: Value
        enum CodingKeys: String, CodingKey { case type, name, value }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            name = try container.decode(String.self, forKey: .name)
            switch try container.decode(Int.self, forKey: .type) {
            case 3: value = .string(try container.decode(String.self, forKey: .value))
            case 4: value = .integer(try container.decode(Int.self, forKey: .value))
            default: value = .unsupported
            }
        }
    }

    struct Command: Decodable, Sendable {
        let options: [Option]?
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
    private let options: [InteractionPayload.Option]
    private let token: String
    private let rest: RESTClient

    init(_ payload: InteractionPayload, rest: RESTClient) {
        id = payload.id
        commandID = payload.data.id
        commandName = payload.data.name
        guildID = payload.guildID
        channel = TextChannel(id: payload.channel.id, kind: payload.channel.type, rest: rest)
        options = payload.data.options ?? []
        token = payload.token
        self.rest = rest
    }

    public func string(_ name: String) -> String? {
        guard case .string(let value) = options.first(where: { $0.name == name })?.value else { return nil }
        return value
    }

    public func integer(_ name: String) -> Int? {
        guard case .integer(let value) = options.first(where: { $0.name == name })?.value else { return nil }
        return value
    }

    public func reply(_ content: String) async throws {
        try await rest.reply(content, to: id, token: token)
    }
}
