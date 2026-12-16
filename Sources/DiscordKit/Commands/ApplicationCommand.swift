public struct ApplicationCommand: Encodable, Sendable {
    public let name: String
    public let description: String
    public let options: [CommandOption]
    private let type = 1

    public init(name: String, description: String, options: [CommandOption] = []) {
        self.name = name
        self.description = description
        self.options = options
    }
}

public enum CommandOption: Encodable, Sendable {
    case string(name: String, description: String, required: Bool = false)
    case integer(
        name: String, description: String, required: Bool = false,
        minimum: Int? = nil, maximum: Int? = nil)

    private enum CodingKeys: String, CodingKey {
        case name, description, type, required
        case minimum = "min_value"
        case maximum = "max_value"
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .string(let name, let description, let required):
            try container.encode(3, forKey: .type)
            try container.encode(name, forKey: .name)
            try container.encode(description, forKey: .description)
            try container.encode(required, forKey: .required)
        case .integer(let name, let description, let required, let minimum, let maximum):
            try container.encode(4, forKey: .type)
            try container.encode(name, forKey: .name)
            try container.encode(description, forKey: .description)
            try container.encode(required, forKey: .required)
            try container.encodeIfPresent(minimum, forKey: .minimum)
            try container.encodeIfPresent(maximum, forKey: .maximum)
        }
    }
}
