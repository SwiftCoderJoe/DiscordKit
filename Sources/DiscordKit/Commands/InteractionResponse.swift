public enum InteractionError: Error, Equatable, Sendable {
    case alreadyAcknowledged
}

/// A handle to the original response, including an ephemeral response.
public struct InteractionResponse: Sendable {
    let webhook: InteractionWebhook

    public func message() async throws -> Message {
        try await webhook.message(.get, target: "@original")
    }

    @discardableResult
    public func edit(_ content: String, allowedMentions: AllowedMentions = .discordDefault) async throws
        -> Message
    {
        try await webhook.message(
            .patch, target: "@original", body: MessageBody(content, mentions: allowedMentions))
    }

    public func delete() async throws {
        try await webhook.delete(target: "@original")
    }

    /// Complete a deferred original with edit() before sending a separate follow-up.
    @discardableResult
    public func followUp(
        _ content: String, ephemeral: Bool = false,
        allowedMentions: AllowedMentions = .discordDefault
    ) async throws -> Message {
        try await webhook.message(
            .post, body: MessageBody(content, mentions: allowedMentions, ephemeral: ephemeral))
    }
}

/// Every copy of an interaction shares the same acknowledgement, including copies in event streams.
actor InteractionResponder {
    private let response: InteractionResponse
    private var claimed = false

    init(_ webhook: InteractionWebhook) {
        response = InteractionResponse(webhook: webhook)
    }

    func acknowledge(_ content: String?, ephemeral: Bool, mentions: AllowedMentions) async throws
        -> InteractionResponse
    {
        guard !claimed else { throw InteractionError.alreadyAcknowledged }
        try Task.checkCancellation()
        claimed = true
        do {
            try await response.webhook.acknowledge(content, ephemeral: ephemeral, mentions: mentions)
            return response
        } catch {
            claimed = false
            throw error
        }
    }
}
