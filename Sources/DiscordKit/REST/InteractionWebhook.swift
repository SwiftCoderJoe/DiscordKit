import Foundation

/// All requests here use the interaction token, never the bot Authorization header.
actor InteractionWebhook {
    private enum State { case fresh, acknowledging, deferred, responded }
    private var state = State.fresh
    private let application: ApplicationID
    private let interaction: InteractionID
    private let token: String
    private let rest: RESTClient

    init(application: ApplicationID, interaction: InteractionID, token: String, rest: RESTClient) {
        self.application = application
        self.interaction = interaction
        self.token = token
        self.rest = rest
    }

    /// Copies delivered to handlers and event subscribers share this acknowledgement.
    @discardableResult
    func acknowledge(_ content: String?, ephemeral: Bool, mentions: AllowedMentions = .discordDefault)
        async throws -> InteractionResponse
    {
        guard state == .fresh else { throw InteractionError.alreadyAcknowledged }
        try Task.checkCancellation()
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
        state = .acknowledging
        do {
            _ = try await rest.execute(request)
            state = content == nil ? .deferred : .responded
            return InteractionResponse(webhook: self)
        } catch {
            state = .fresh
            throw error
        }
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
        // Discord can treat a first follow-up as an edit of a deferred original,
        // ignoring the requested visibility. Require the edit to be explicit.
        if method == .post, state == .deferred { throw InteractionError.originalResponsePending }
        let request = try request(method, target: target, body: body)
        let payload = try await rest.decode(MessagePayload.self, from: request)
        if method == .patch, target == "@original" { state = .responded }
        return Message(payload, rest: rest, webhook: self, isOriginal: target == "@original")
    }

    func delete(target: String) async throws {
        _ = try await rest.execute(request(.delete, target: target))
        if target == "@original" { state = .responded }
    }
}
