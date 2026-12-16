/// Controls which mentions Discord parses. Use .none for untrusted text.
public enum AllowedMentions: Sendable {
    case discordDefault
    case none
    case only(users: [UserID] = [], roles: [RoleID] = [], everyone: Bool = false, repliedUser: Bool = false)

    struct Payload: Encodable {
        var parse: [String] = []
        var users: [UserID]?
        var roles: [RoleID]?
        var repliedUser = false

        enum CodingKeys: String, CodingKey {
            case parse, users, roles
            case repliedUser = "replied_user"
        }
    }

    var payload: Payload? {
        switch self {
        case .discordDefault: nil
        case .none: Payload()
        case .only(let users, let roles, let everyone, let repliedUser):
            Payload(parse: everyone ? ["everyone"] : [], users: users, roles: roles, repliedUser: repliedUser)
        }
    }
}

/// Shared by message and webhook endpoints. Omit fields that Discord should default.
struct MessageBody: Encodable, Sendable {
    let content: String?
    let allowedMentions: AllowedMentions.Payload?
    let flags: Int?
    let reference: Reference?

    struct Reference: Encodable {
        let messageID: MessageID
        enum CodingKeys: String, CodingKey { case messageID = "message_id" }
    }

    init(
        _ content: String?, mentions: AllowedMentions = .discordDefault, ephemeral: Bool = false,
        replyingTo: MessageID? = nil
    ) {
        reference = replyingTo.map(Reference.init)
        self.content = content
        self.allowedMentions = mentions.payload
        self.flags = ephemeral ? 1 << 6 : nil
    }

    enum CodingKeys: String, CodingKey {
        case content, flags
        case allowedMentions = "allowed_mentions"
        case reference = "message_reference"
    }
}
