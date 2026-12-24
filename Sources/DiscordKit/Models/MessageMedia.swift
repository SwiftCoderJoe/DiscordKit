import Foundation

/// Metadata only. Discord CDN URLs can expire, and names and types come from the sender.
public struct MessageAttachment: Identifiable, Decodable, Sendable {
    public let id: AttachmentID
    public let filename: String
    public let title: String?
    public let description: String?
    public let contentType: String?
    public let size: Int
    public let url: URL
    public let proxyURL: URL?
    public let width: Int?
    public let height: Int?
    public let durationSeconds: Double?
    public let waveform: String?
    public let flags: Int?
    public var isEphemeral: Bool { ephemeral ?? false }
    private let ephemeral: Bool?

    private enum CodingKeys: String, CodingKey {
        case id, filename, title, description, size, url, width, height, waveform, flags, ephemeral
        case contentType = "content_type"
        case proxyURL = "proxy_url"
        case durationSeconds = "duration_secs"
    }
}

/// An embed supplied by Discord or a sender. Preview links may point to arbitrary hosts.
public struct MessageEmbed: Decodable, Sendable {
    public let type: String?
    public let title: String?
    public let description: String?
    public let url: String?
    public let timestamp: String?
    public let color: Int?
    public let image: Media?
    public let thumbnail: Media?
    public let video: Media?
    public let provider: Attribution?
    public let author: Attribution?
    public let footer: Footer?
    public let fields: [Field]?

    public struct Media: Decodable, Sendable {
        public let url: String?
        public let proxyURL: String?
        public let height: Int?
        public let width: Int?

        private enum CodingKeys: String, CodingKey {
            case url, height, width
            case proxyURL = "proxy_url"
        }
    }

    public struct Attribution: Decodable, Sendable {
        public let name: String?
        public let url: String?
        public let iconURL: String?
        public let proxyIconURL: String?

        private enum CodingKeys: String, CodingKey {
            case name, url
            case iconURL = "icon_url"
            case proxyIconURL = "proxy_icon_url"
        }
    }

    public struct Footer: Decodable, Sendable {
        public let text: String
        public let iconURL: String?
        public let proxyIconURL: String?

        private enum CodingKeys: String, CodingKey {
            case text
            case iconURL = "icon_url"
            case proxyIconURL = "proxy_icon_url"
        }
    }

    public struct Field: Decodable, Sendable {
        public let name: String
        public let value: String
        public var isInline: Bool { inline ?? false }
        private let inline: Bool?
    }
}
