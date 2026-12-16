/// An independent cursor for each iteration. Breaking out makes no further requests.
public struct MessageHistory: AsyncSequence, Sendable {
    public typealias Element = Message
    let channel: TextChannel

    public func makeAsyncIterator() -> Iterator { Iterator(channel: channel) }

    public struct Iterator: AsyncIteratorProtocol {
        private let channel: TextChannel
        private var buffered = ArraySlice<Message>()
        private var before: MessageID?
        private var finished = false

        fileprivate init(channel: TextChannel) { self.channel = channel }

        public mutating func next() async throws -> Message? {
            try Task.checkCancellation()
            if let message = buffered.popFirst() { return message }
            guard !finished else { return nil }

            // A failed fetch terminates this iterator. Never loop on a repeated page.
            finished = true
            let page: [Message]
            if let before {
                page = try await channel.messages(before: before, limit: 100)
            } else {
                page = try await channel.messages(limit: 100)
            }
            try Task.checkCancellation()
            guard let oldest = page.last else { return nil }
            if let before, oldest.id.rawValue >= before.rawValue {
                throw RESTError.invalidHistoryCursor
            }
            before = oldest.id
            finished = page.count < 100
            buffered = page[...]
            return buffered.popFirst()
        }
    }
}
