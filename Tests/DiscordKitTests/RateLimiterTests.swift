import Foundation
import Testing

@testable import DiscordKit

@Test func retryAfterAndGlobalCooldown() async throws {
    let calls = Recorder<String>()
    let rest = RESTClient { request in
        await calls.record(request.path)
        if await calls.values.count == 1 {
            return RESTResponse(status: 429, body: Data(#"{"retry_after":0.015,"global":true}"#.utf8))
        }
        return RESTResponse(status: 200, body: Data("[]".utf8))
    }
    let start = ContinuousClock.now
    _ = try await rest.messages(in: ChannelID(1), limit: 2)
    #expect(ContinuousClock.now - start >= .milliseconds(15))
    #expect(await calls.values.count == 2)
}

@Test func exhaustedBucketAppliesToOtherRoutes() async throws {
    let rest = RESTClient { request in
        if request.method == .get {
            return RESTResponse(status: 200, body: Data("[]".utf8), bucket: "shared", remaining: 1)
        }
        return RESTResponse(
            status: 200, body: Data(sampleMessage.utf8),
            bucket: "shared", remaining: 0, resetAfter: 0.02)
    }
    _ = try await rest.messages(in: ChannelID(1), limit: 1)
    let start = ContinuousClock.now
    _ = try await rest.send("test", to: ChannelID(1))
    _ = try await rest.messages(in: ChannelID(1), limit: 2)
    #expect(ContinuousClock.now - start >= .milliseconds(20))
}

@Test func persistentRateLimitStopsRetrying() async {
    let calls = Recorder<String>()
    let rest = RESTClient { request in
        await calls.record(request.path)
        return RESTResponse(status: 429, retryAfter: 0)
    }
    await #expect(throws: RESTError.rateLimited(retryAfter: 0)) {
        _ = try await rest.messages(in: ChannelID(1), limit: 10)
    }
    #expect(await calls.values.count == 4)
}

@Test func cancelledWaiterDoesNotBlockLaterRequests() async throws {
    let (started, signal) = AsyncStream<Void>.makeStream()
    let (gate, release) = AsyncStream<Void>.makeStream()
    let calls = Recorder<String>()
    let rest = RESTClient { request in
        await calls.record(request.path)
        if await calls.values.count == 1 {
            signal.finish()
            for await _ in gate {}
        }
        return RESTResponse(status: 200, body: Data("[]".utf8))
    }
    let first = Task { try await rest.messages(in: ChannelID(1), limit: 1) }
    defer { release.finish() }
    for await _ in started {}
    let waiting = Task { try await rest.messages(in: ChannelID(1), limit: 2) }
    await Task.yield()
    waiting.cancel()
    await #expect(throws: CancellationError.self) { _ = try await waiting.value }
    release.finish()
    _ = try await first.value
    _ = try await rest.messages(in: ChannelID(1), limit: 3)
    #expect(await calls.values.count == 2)
}

@Test func botCooldownDoesNotDelayInteractionAcknowledgement() async throws {
    let (blocked, signal) = AsyncStream<Void>.makeStream()
    let rest = RESTClient { request in
        if !request.authenticated { return RESTResponse(status: 204) }
        signal.finish()
        return RESTResponse(status: 429, retryAfter: 60, global: true)
    }
    let bot = Task { try await rest.messages(in: ChannelID(1), limit: 1) }
    defer { bot.cancel() }
    for await _ in blocked {}
    let webhook = InteractionWebhook(
        application: ApplicationID(2), interaction: InteractionID(3),
        token: "test", rest: rest)
    try await withThrowingTaskGroup(of: Void.self) { group in
        group.addTask { try await webhook.acknowledge("Hi", ephemeral: false) }
        group.addTask {
            try await Task.sleep(for: .seconds(2))
            Issue.record("The interaction was blocked by the bot-wide limit")
        }
        try await group.next()
        group.cancelAll()
    }
}
