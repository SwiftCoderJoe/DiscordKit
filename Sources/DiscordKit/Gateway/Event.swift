/// The public event stream only includes events DiscordKit understands.
public enum Event: Sendable {
    case ready(DiscordUser)
    case message(Message)
    case messageUpdated(MessageUpdate)
    case messageDeleted(MessageDeletion)
    case messagesDeleted(BulkMessageDeletion)
    case reaction(ReactionEvent)
    case interaction(Interaction)
    case resumed
}

struct Ready: Decodable, Sendable {
    struct Application: Decodable, Sendable { let id: ApplicationID }
    let user: DiscordUser
    let application: Application
    let sessionID: String
    let resumeURL: String

    enum CodingKeys: String, CodingKey {
        case user, application
        case sessionID = "session_id"
        case resumeURL = "resume_gateway_url"
    }
}

enum DispatchEvent: Sendable {
    case ready(Ready)
    case message(MessagePayload)
    case event(Event)
    case interaction(InteractionPayload)
    case resumed
    case unknown
}

enum GatewayFrame: Decodable, Sendable {
    case hello(Int)
    case heartbeat
    case acknowledged
    case reconnect
    case invalidSession(resumable: Bool)
    case dispatch(Int, DispatchEvent)
    case unknown

    private enum Keys: String, CodingKey { case op, d, s, t }
    private struct Hello: Decodable {
        let heartbeatInterval: Int
        enum CodingKeys: String, CodingKey { case heartbeatInterval = "heartbeat_interval" }
    }
    private struct InteractionHeader: Decodable { let type: Int }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: Keys.self)
        switch try container.decode(Int.self, forKey: .op) {
        case 0:
            let sequence = try container.decode(Int.self, forKey: .s)
            let dispatch: DispatchEvent
            let name = try container.decode(String.self, forKey: .t)
            switch name {
            case "READY": dispatch = .ready(try container.decode(Ready.self, forKey: .d))
            case "RESUMED": dispatch = .resumed
            case "MESSAGE_CREATE": dispatch = .message(try container.decode(MessagePayload.self, forKey: .d))
            case "MESSAGE_UPDATE":
                dispatch = .event(.messageUpdated(try container.decode(MessageUpdate.self, forKey: .d)))
            case "MESSAGE_DELETE":
                dispatch = .event(.messageDeleted(try container.decode(MessageDeletion.self, forKey: .d)))
            case "MESSAGE_DELETE_BULK":
                dispatch = .event(
                    .messagesDeleted(try container.decode(BulkMessageDeletion.self, forKey: .d)))
            case "INTERACTION_CREATE":
                if try container.decode(InteractionHeader.self, forKey: .d).type == 2 {
                    dispatch = .interaction(try container.decode(InteractionPayload.self, forKey: .d))
                } else {
                    dispatch = .unknown
                }
            default:
                if let kind = ReactionEvent.Kind(rawValue: name) {
                    let event = try ReactionEvent(kind, from: container.superDecoder(forKey: .d))
                    dispatch = .event(.reaction(event))
                } else {
                    dispatch = .unknown
                }
            }
            self = .dispatch(sequence, dispatch)
        case 1: self = .heartbeat
        case 7: self = .reconnect
        case 9: self = .invalidSession(resumable: try container.decode(Bool.self, forKey: .d))
        case 10: self = .hello(try container.decode(Hello.self, forKey: .d).heartbeatInterval)
        case 11: self = .acknowledged
        default: self = .unknown
        }
    }
}
