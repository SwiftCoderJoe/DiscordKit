import Foundation

enum MessageCursor {
    case before(MessageID)
    case after(MessageID)
    case around(MessageID)

    var query: String {
        switch self {
        case .before(let id): "before=\(id)"
        case .after(let id): "after=\(id)"
        case .around(let id): "around=\(id)"
        }
    }
}

extension RESTRequest {
    static func channel(
        _ id: ChannelID, _ method: Method, _ path: String,
        route: String, body: Data? = nil
    ) -> Self {
        RESTRequest(
            method: method, path: "channels/\(id)/\(path)", body: body,
            route: "channels/:id/" + route, majorID: id.description)
    }
}

extension RESTClient {
    private func message(from request: RESTRequest) async throws -> Message {
        Message(try await decode(MessagePayload.self, from: request), rest: self)
    }

    func message(_ id: MessageID, in channel: ChannelID) async throws -> Message {
        try await message(from: .channel(channel, .get, "messages/\(id)", route: "messages/:id"))
    }

    func messages(in channel: ChannelID, limit: Int, cursor: MessageCursor? = nil) async throws -> [Message] {
        guard (1...100).contains(limit) else { throw RESTError.invalidMessageLimit(limit) }
        let query = "limit=\(limit)" + (cursor.map { "&" + $0.query } ?? "")
        let request = RESTRequest.channel(channel, .get, "messages?\(query)", route: "messages")
        return try await decode([MessagePayload].self, from: request).map { Message($0, rest: self) }
    }

    func send(
        _ text: String, to channel: ChannelID, mentions: AllowedMentions = .discordDefault,
        replyingTo: MessageID? = nil
    ) async throws -> Message {
        let body = MessageBody(text, mentions: mentions, replyingTo: replyingTo)
        return try await message(
            from: .channel(
                channel, .post, "messages", route: "messages",
                body: JSONEncoder().encode(body)))
    }

    func edit(_ id: MessageID, in channel: ChannelID, body: MessageBody) async throws -> Message {
        try await message(
            from: .channel(
                channel, .patch, "messages/\(id)", route: "messages/:id",
                body: JSONEncoder().encode(body)))
    }

    func delete(_ id: MessageID, in channel: ChannelID) async throws {
        _ = try await execute(.channel(channel, .delete, "messages/\(id)", route: "messages/:id"))
    }

    func deleteMessages(_ ids: [MessageID], in channel: ChannelID) async throws {
        guard (2...100).contains(ids.count), Set(ids).count == ids.count else {
            throw RESTError.invalidBulkDeletion
        }
        let body = try JSONEncoder().encode(["messages": ids])
        _ = try await execute(
            .channel(
                channel, .post, "messages/bulk-delete",
                route: "messages/bulk-delete", body: body))
    }

    func setPinned(_ pinned: Bool, message: MessageID, in channel: ChannelID) async throws {
        _ = try await execute(
            .channel(
                channel, pinned ? .put : .delete,
                "messages/pins/\(message)", route: "messages/pins/:id"))
    }

    func triggerTyping(in channel: ChannelID) async throws {
        _ = try await execute(.channel(channel, .post, "typing", route: "typing"))
    }
}
