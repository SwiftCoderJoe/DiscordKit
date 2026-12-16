/// Guild-specific details included with a command invocation. Absent in direct messages.
public struct InteractionMember: Decodable, Sendable {
    public let user: DiscordUser
    public let nickname: String?
    public let roleIDs: [RoleID]

    enum CodingKeys: String, CodingKey {
        case user
        case nickname = "nick"
        case roleIDs = "roles"
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        user = try values.decode(DiscordUser.self, forKey: .user)
        nickname = try values.decodeIfPresent(String.self, forKey: .nickname)
        roleIDs = try values.decodeIfPresent([RoleID].self, forKey: .roleIDs) ?? []
    }
}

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
    let applicationID: ApplicationID
    let member: InteractionMember?
    let user: DiscordUser
    let token: String
    let guildID: GuildID?
    let channel: Channel
    let data: Command

    enum CodingKeys: String, CodingKey {
        case id, token, channel, data, member, user
        case applicationID = "application_id"
        case guildID = "guild_id"
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(InteractionID.self, forKey: .id)
        applicationID = try values.decode(ApplicationID.self, forKey: .applicationID)
        token = try values.decode(String.self, forKey: .token)
        guildID = try values.decodeIfPresent(GuildID.self, forKey: .guildID)
        channel = try values.decode(Channel.self, forKey: .channel)
        data = try values.decode(Command.self, forKey: .data)
        member = try values.decodeIfPresent(InteractionMember.self, forKey: .member)
        user = try member?.user ?? values.decode(DiscordUser.self, forKey: .user)
    }
}

public struct Interaction: Identifiable, Sendable {
    public let id: InteractionID
    public let commandID: CommandID
    public let commandName: String
    public let guildID: GuildID?
    public let channel: TextChannel
    private let options: [InteractionPayload.Option]
    public let user: DiscordUser
    public let member: InteractionMember?
    private let responder: InteractionResponder

    init(_ payload: InteractionPayload, rest: RESTClient) {
        id = payload.id
        commandID = payload.data.id
        commandName = payload.data.name
        guildID = payload.guildID
        channel = TextChannel(id: payload.channel.id, kind: payload.channel.type, rest: rest)
        options = payload.data.options ?? []
        user = payload.user
        member = payload.member
        let webhook = InteractionWebhook(
            application: payload.applicationID, interaction: id,
            token: payload.token, rest: rest)
        responder = InteractionResponder(webhook)
    }

    public func string(_ name: String) -> String? {
        guard case .string(let value) = options.first(where: { $0.name == name })?.value else { return nil }
        return value
    }

    public func integer(_ name: String) -> Int? {
        guard case .integer(let value) = options.first(where: { $0.name == name })?.value else { return nil }
        return value
    }

    /// Send the initial response. Only one consumer can acknowledge an interaction.
    @discardableResult
    public func reply(
        _ content: String, ephemeral: Bool = false,
        allowedMentions: AllowedMentions = .discordDefault
    ) async throws -> InteractionResponse {
        try await responder.acknowledge(content, ephemeral: ephemeral, mentions: allowedMentions)
    }

    /// Acknowledge immediately, then call edit(_:) on the returned response to finish it.
    /// Visibility is fixed by this acknowledgement.
    public func deferReply(ephemeral: Bool = false) async throws -> InteractionResponse {
        try await responder.acknowledge(nil, ephemeral: ephemeral, mentions: .discordDefault)
    }
}
