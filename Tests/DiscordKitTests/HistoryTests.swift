import Foundation
import Testing

@testable import DiscordKit

private func page(_ ids: [Int]) -> RESTResponse {
    let messages = ids.map { id in
        sampleMessage.replacingOccurrences(of: #""id":"2""#, with: "\"id\":\"\(id)\"")
    }
    return RESTResponse(status: 200, body: Data(("[" + messages.joined(separator: ",") + "]").utf8))
}

@Test func cursorRequestsAreExclusive() async throws {
    let paths = Recorder<String>()
    let rest = RESTClient { request in
        await paths.record(request.path)
        return page([])
    }
    let channel = TextChannel(id: ChannelID(1), rest: rest)
    _ = try await channel.messages(before: MessageID(3), limit: 7)
    _ = try await channel.messages(after: MessageID(4))
    _ = try await channel.messages(around: MessageID(5))
    #expect(
        await paths.values == [
            "channels/1/messages?limit=7&before=3", "channels/1/messages?limit=10&after=4",
            "channels/1/messages?limit=10&around=5",
        ])
}

@Test func historyIsLazyAndIteratorsAreIndependent() async throws {
    let paths = Recorder<String>()
    let rest = RESTClient { request in
        await paths.record(request.path)
        return request.path.hasSuffix("before=4") ? page([3, 2, 1]) : page(Array((4...103).reversed()))
    }
    let history = TextChannel(id: ChannelID(1), rest: rest).history
    #expect(await paths.values.isEmpty)
    for try await message in history {
        #expect(message.id == MessageID(103))
        break
    }
    #expect(await paths.values.count == 1)
    var ids: [UInt64] = []
    for try await message in history { ids.append(message.id.rawValue) }
    #expect(ids == Array((UInt64(1)...103).reversed()))
    #expect(
        await paths.values == [
            "channels/1/messages?limit=100", "channels/1/messages?limit=100",
            "channels/1/messages?limit=100&before=4",
        ])
}

@Test func historyRejectsNonAdvancingCursor() async {
    let rest = RESTClient { _ in page(Array((1...100).reversed())) }
    let channel = TextChannel(id: ChannelID(1), rest: rest)
    await #expect(throws: RESTError.invalidHistoryCursor) {
        for try await _ in channel.history {}
    }
}

@Test func cancellationStopsBufferedHistory() async throws {
    let rest = RESTClient { _ in page([2, 1]) }
    let channel = TextChannel(id: ChannelID(1), rest: rest)
    let reader = Task {
        var iterator = channel.history.makeAsyncIterator()
        _ = try await iterator.next()
        withUnsafeCurrentTask { $0?.cancel() }
        _ = try await iterator.next()
    }
    await #expect(throws: CancellationError.self) { try await reader.value }
}
