import Foundation

/// Discord may include fractional seconds and an explicit UTC offset.
struct DiscordTimestamp: Decodable, Sendable {
    let date: Date

    init(from decoder: Decoder) throws {
        let field = try decoder.singleValueContainer()
        let text = try field.decode(String.self)
        let format = Date.ISO8601FormatStyle(includingFractionalSeconds: text.contains("."))
        guard let date = try? format.parse(text) else {
            throw DecodingError.dataCorruptedError(in: field, debugDescription: "Invalid Discord timestamp")
        }
        self.date = date
    }
}
