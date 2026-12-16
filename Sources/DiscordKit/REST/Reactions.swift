extension RESTClient {
    func react(_ emoji: Emoji, to id: MessageID, in channel: ChannelID) async throws {
        _ = try await execute(
            .channel(
                channel, .put, "messages/\(id)/reactions/\(emoji.pathComponent)/@me",
                route: "messages/:id/reactions/:emoji/@me"))
    }

    func removeReaction(_ emoji: Emoji, from id: MessageID, in channel: ChannelID, by user: UserID?)
        async throws
    {
        let userPath = user?.description ?? "@me"
        let route = "messages/:id/reactions/:emoji/" + (user == nil ? "@me" : ":user")
        _ = try await execute(
            .channel(
                channel, .delete, "messages/\(id)/reactions/\(emoji.pathComponent)/\(userPath)",
                route: route))
    }

    func clearReactions(_ emoji: Emoji?, from id: MessageID, in channel: ChannelID) async throws {
        let suffix = try emoji.map { "/" + (try $0.pathComponent) } ?? ""
        let route = "messages/:id/reactions" + (emoji == nil ? "" : "/:emoji")
        _ = try await execute(.channel(channel, .delete, "messages/\(id)/reactions\(suffix)", route: route))
    }

    func reactors(
        _ emoji: Emoji, on id: MessageID, in channel: ChannelID,
        after: UserID?, limit: Int
    ) async throws -> [DiscordUser] {
        guard (1...100).contains(limit) else { throw RESTError.invalidReactionLimit(limit) }
        let query = "limit=\(limit)" + (after.map { "&after=\($0)" } ?? "")
        let path = try "messages/\(id)/reactions/\(emoji.pathComponent)?\(query)"
        return try await decode(
            [DiscordUser].self, from: .channel(channel, .get, path, route: "messages/:id/reactions/:emoji"))
    }
}
