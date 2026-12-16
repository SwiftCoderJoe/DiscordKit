public enum InteractionError: Error, Equatable, Sendable {
    case alreadyAcknowledged
    case originalResponsePending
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
