/// A slash command and the code that handles it.
public struct SlashCommand: Sendable {
    public typealias Handler = @Sendable (Interaction) async throws -> Void
    public let definition: ApplicationCommand
    let execute: Handler

    public init(_ definition: ApplicationCommand, execute: @escaping Handler) {
        self.definition = definition
        self.execute = execute
    }

    public init(
        _ name: String, description: String, options: [CommandOption] = [],
        execute: @escaping Handler
    ) {
        self.init(
            ApplicationCommand(name: name, description: description, options: options),
            execute: execute)
    }
}

@resultBuilder
public enum CommandBuilder {
    public static func buildExpression(_ command: SlashCommand) -> [SlashCommand] { [command] }
    public static func buildBlock(_ lists: [SlashCommand]...) -> [SlashCommand] { lists.flatMap { $0 } }
    public static func buildOptional(_ list: [SlashCommand]?) -> [SlashCommand] { list ?? [] }
    public static func buildEither(first list: [SlashCommand]) -> [SlashCommand] { list }
    public static func buildEither(second list: [SlashCommand]) -> [SlashCommand] { list }
    public static func buildArray(_ lists: [[SlashCommand]]) -> [SlashCommand] { lists.flatMap { $0 } }
}

struct Registration: Sendable {
    let guild: GuildID?
    let command: SlashCommand
}

public enum CommandError: Error, Equatable, Sendable {
    case duplicate(name: String, guild: GuildID?)
}

/// Each run has its own command ID table. A Resume reuses it.
struct CommandRouter {
    private(set) var handlers: [CommandID: SlashCommand.Handler] = [:]
    private var registeredApplication: ApplicationID?

    mutating func install(
        _ registrations: [Registration], for application: ApplicationID,
        rest: RESTClient
    ) async throws {
        guard application != registeredApplication else { return }
        var seen: [GuildID?: Set<String>] = [:]
        for entry in registrations {
            let name = entry.command.definition.name
            guard seen[entry.guild, default: []].insert(name).inserted else {
                throw CommandError.duplicate(name: name, guild: entry.guild)
            }
        }

        handlers.removeAll()
        for entry in registrations {
            let id = try await rest.register(
                entry.command.definition, application: application, guild: entry.guild)
            handlers[id] = entry.command.execute
        }
        registeredApplication = application
    }
}
