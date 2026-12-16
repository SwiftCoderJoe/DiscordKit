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
        return RESTResponse(status: 200, body: Data(sampleMessage.utf8),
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
