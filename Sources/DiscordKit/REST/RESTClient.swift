import Foundation

struct RESTClient: Sendable {
    let transport: Transport
    private let limiter = RateLimiter()

    private func execute(_ request: RESTRequest) async throws -> Data {
        try Task.checkCancellation()
        let response = try await limiter.execute(request, via: transport)
        guard (200..<300).contains(response.status) else {
            struct Failure: Decodable { let code: Int? }
            let failure = try? JSONDecoder().decode(Failure.self, from: response.body)
            throw RESTError.http(status: response.status, code: failure?.code)
        }
        return response.body
    }

    private func decode<T: Decodable>(_ type: T.Type, from request: RESTRequest) async throws -> T {
        let body = try await execute(request)
        return try JSONDecoder().decode(type, from: body)
    }

    func message(_ id: MessageID, in channel: ChannelID) async throws -> Message {
        let request = RESTRequest(method: .get, path: "channels/\(channel)/messages/\(id)",
                              route: "channels/:id/messages/:id", majorID: channel.description)
        return Message(try await decode(MessagePayload.self, from: request), rest: self)
    }

    func messages(in channel: ChannelID, limit: Int) async throws -> [Message] {
        guard (1...100).contains(limit) else { throw RESTError.invalidMessageLimit(limit) }
        let request = RESTRequest(method: .get, path: "channels/\(channel)/messages?limit=\(limit)",
                              route: "channels/:id/messages", majorID: channel.description)
        return try await decode([MessagePayload].self, from: request).map { Message($0, rest: self) }
    }

    private struct Content: Encodable { let content: String }

    func send(_ text: String, to channel: ChannelID) async throws -> Message {
        let request = RESTRequest(method: .post, path: "channels/\(channel)/messages",
                              body: try JSONEncoder().encode(Content(content: text)),
                              route: "channels/:id/messages", majorID: channel.description)
        return Message(try await decode(MessagePayload.self, from: request), rest: self)
    }

    func reply(_ text: String, to id: InteractionID, token: String) async throws {
        struct Reply: Encodable {
            let type = 4
            let data: Content
        }
        let body = Reply(data: Content(content: text))
        let request = RESTRequest(method: .post, path: "interactions/\(id)/\(token)/callback",
                              body: try JSONEncoder().encode(body),
                              route: "interactions/:id/:token/callback", majorID: "",
                              authenticated: false)
        _ = try await execute(request)
    }

    func register(_ command: ApplicationCommand, application: ApplicationID,
                  guild: GuildID?) async throws -> CommandID {
        struct Created: Decodable { let id: CommandID }
        let scope = guild.map { "/guilds/\($0)" } ?? ""
        let route = guild == nil ? "applications/:id/commands" : "applications/:id/guilds/:id/commands"
        let request = RESTRequest(method: .post, path: "applications/\(application)\(scope)/commands",
                              body: try JSONEncoder().encode(command), route: route,
                              majorID: guild?.description ?? "")
        return try await decode(Created.self, from: request).id
    }
}
