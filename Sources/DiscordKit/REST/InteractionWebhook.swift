import Foundation

/// All requests here use the interaction token, never the bot Authorization header.
struct InteractionWebhook: Sendable {
    let application: ApplicationID
    let interaction: InteractionID
    let token: String
    let rest: RESTClient

    func acknowledge(_ content: String?, ephemeral: Bool, mentions: AllowedMentions = .discordDefault)
        async throws
    {
        struct Callback: Encodable {
            let type: Int
            let data: MessageBody
        }
        let body = Callback(
            type: content == nil ? 5 : 4,
            data: MessageBody(content, mentions: mentions, ephemeral: ephemeral))
        let request = RESTRequest(
            method: .post, path: "interactions/\(interaction)/\(token)/callback",
            body: try JSONEncoder().encode(body), route: "interactions/:id/:token/callback",
            majorID: interaction.description, authenticated: false)
        _ = try await rest.execute(request)
    }

    private func request(_ method: RESTRequest.Method, target: String? = nil, body: MessageBody? = nil) throws
        -> RESTRequest
    {
        let suffix = target.map { "/messages/\($0)" } ?? ""
        return RESTRequest(
            method: method, path: "webhooks/\(application)/\(token)" + suffix,
            body: try body.map { try JSONEncoder().encode($0) },
            route: "webhooks/:id/:token" + (target == nil ? "" : "/messages/:id"),
            majorID: interaction.description, authenticated: false)
    }

    func message(_ method: RESTRequest.Method, target: String? = nil, body: MessageBody? = nil) async throws
        -> Message
    {
        let request = try request(method, target: target, body: body)
        let payload = try await rest.decode(MessagePayload.self, from: request)
        return Message(payload, rest: rest, webhook: self, isOriginal: target == "@original")
    }

    func delete(target: String) async throws {
        _ = try await rest.execute(request(.delete, target: target))
    }
}
