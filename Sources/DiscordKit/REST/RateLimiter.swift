import Foundation

/// One limiter is shared by all channel handles and interactions from the same client.
actor RateLimiter {
    private struct Bucket: Hashable {
        let name: String
        let majorID: String
    }

    private struct Limit: Decodable {
        let retryAfter: Double?
        let global: Bool?
        enum CodingKeys: String, CodingKey {
            case retryAfter = "retry_after"
            case global
        }
    }

    private let clock = ContinuousClock()
    private var names: [String: String] = [:]
    private var blocked: [Bucket: ContinuousClock.Instant] = [:]
    private var botCooldown: ContinuousClock.Instant?
    private var starts: [ContinuousClock.Instant] = []
    private var active: [Bucket: [AsyncStream<Void>.Continuation]] = [:]

    private func bucket(for request: RESTRequest) -> Bucket {
        Bucket(name: names[request.route] ?? request.route, majorID: request.majorID)
    }

    // Serialize only matching buckets. Recheck after each suspension, since a response
    // can supply a new bucket mapping or move a deadline while a task waits.
    private func acquire(_ request: RESTRequest) async throws -> Bucket {
        while true {
            try Task.checkCancellation()
            let key = bucket(for: request)
            if active[key] != nil {
                let (wait, wake) = AsyncStream<Void>.makeStream()
                active[key]?.append(wake)
                for await _ in wait {}
                continue
            }
            let now = clock.now
            starts.removeAll { $0 + .seconds(1) <= now }
            var deadline = blocked[key] ?? now
            // Interaction callbacks and webhooks use independent limits.
            if request.authenticated { deadline = max(deadline, botCooldown ?? now) }
            if request.authenticated, starts.count >= 50 {
                deadline = max(deadline, starts[0] + .seconds(1))
            }
            if deadline > now {
                try await clock.sleep(until: deadline)
                continue
            }
            active[key] = []
            if request.authenticated { starts.append(now) }
            return key
        }
    }

    private func send(_ request: RESTRequest, via transport: Transport) async throws -> RESTResponse {
        let key = try await acquire(request)
        defer {
            for waiter in active.removeValue(forKey: key) ?? [] {
                waiter.finish()
            }
        }
        let response = try await transport(request)
        if let name = response.bucket { names[request.route] = name }
        let bucket = bucket(for: request)
        let now = clock.now
        blocked = blocked.filter { $0.value > now }
        if response.remaining == 0, let reset = response.resetAfter, reset.isFinite, reset > 0,
            reset <= 86_400
        {
            blocked[bucket] = max(blocked[bucket] ?? now, now + .seconds(reset))
        }
        guard response.status == 429 else { return response }
        let limit = try? JSONDecoder().decode(Limit.self, from: response.body)
        guard let delay = limit?.retryAfter ?? response.retryAfter ?? response.resetAfter,
            delay.isFinite, delay >= 0, delay <= 86_400
        else {
            throw RESTError.rateLimited(retryAfter: nil)
        }
        let until = now + .seconds(delay)
        if request.authenticated, response.global || limit?.global == true {
            botCooldown = max(botCooldown ?? now, until)
        } else {
            blocked[bucket] = max(blocked[bucket] ?? now, until)
        }
        throw RESTError.rateLimited(retryAfter: delay)
    }

    func execute(_ request: RESTRequest, via transport: Transport) async throws -> RESTResponse {
        var retries = 0
        while true {
            do {
                return try await send(request, via: transport)
            } catch RESTError.rateLimited(.some) where retries < 3 {
                retries += 1
            }
        }
    }
}
