import Foundation

struct RESTClient: Sendable {
    let transport: Transport
    private let limiter = RateLimiter()

    func execute(_ request: RESTRequest) async throws -> Data {
        try Task.checkCancellation()
        let response = try await limiter.execute(request, via: transport)
        guard (200..<300).contains(response.status) else {
            struct Failure: Decodable { let code: Int? }
            let failure = try? JSONDecoder().decode(Failure.self, from: response.body)
            throw RESTError.http(status: response.status, code: failure?.code)
        }
        return response.body
    }

    func decode<T: Decodable>(_ type: T.Type, from request: RESTRequest) async throws -> T {
        let body = try await execute(request)
        return try JSONDecoder().decode(type, from: body)
    }

    func register(
        _ command: ApplicationCommand, application: ApplicationID,
        guild: GuildID?
    ) async throws -> CommandID {
        struct Created: Decodable { let id: CommandID }
        let scope = guild.map { "/guilds/\($0)" } ?? ""
        let route = guild == nil ? "applications/:id/commands" : "applications/:id/guilds/:id/commands"
        let request = RESTRequest(
            method: .post, path: "applications/\(application)\(scope)/commands",
            body: try JSONEncoder().encode(command), route: route,
            majorID: guild?.description ?? "")
        return try await decode(Created.self, from: request).id
    }
}
