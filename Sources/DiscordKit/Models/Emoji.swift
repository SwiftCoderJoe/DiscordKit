import Foundation

/// Use a string literal for Unicode, or supply a custom emoji's Discord name and ID.
public enum Emoji: Hashable, Sendable, ExpressibleByStringLiteral, Decodable {
    case unicode(String)
    /// Deleted custom emoji may arrive without a name.
    case custom(name: String?, id: EmojiID)

    public init(stringLiteral value: String) { self = .unicode(value) }

    private enum CodingKeys: CodingKey { case id, name }

    public init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        if let id = try fields.decodeIfPresent(EmojiID.self, forKey: .id) {
            self = .custom(name: try fields.decodeIfPresent(String.self, forKey: .name), id: id)
        } else {
            self = .unicode(try fields.decode(String.self, forKey: .name))
        }
    }

    var pathComponent: String {
        get throws {
            let value: String
            switch self {
            case .unicode(let text): value = text
            case .custom(let name, let id):
                guard let name, !name.isEmpty else { throw RESTError.invalidEmoji }
                value = "\(name):\(id)"
            }
            let unreserved = CharacterSet(
                charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_~")
            guard !value.isEmpty, let encoded = value.addingPercentEncoding(withAllowedCharacters: unreserved)
            else {
                throw RESTError.invalidEmoji
            }
            return encoded
        }
    }
}

public struct Reaction: Decodable, Sendable {
    public let emoji: Emoji
    public let count: Int
    public let reactedByMe: Bool

    private enum CodingKeys: String, CodingKey {
        case emoji, count
        case reactedByMe = "me"
    }
}
