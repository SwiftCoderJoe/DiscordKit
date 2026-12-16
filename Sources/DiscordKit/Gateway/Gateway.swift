import Foundation

public enum GatewayError: Error, Equatable, Sendable {
    case connectionFailed
    case closed(UInt16?)
    case bufferOverflow
    case alreadyRunning
    case invalidHello
    case missedHeartbeat
    case invalidSession
}

actor Gateway {
    private let token: String
    private let intents: Intents
    private let connect: Socket.Connect
    typealias Receive = @Sendable (DispatchEvent) throws -> Void
    private let pause: @Sendable (Duration) async throws -> Void
    private var sequence: Int?
    private var session: Ready?
    private var attempts = 0
    private var receivedHello = false
    private var awaitingAck = false

    private struct Resume: Encodable {
        let token: String
        let sessionID: String
        let seq: Int
        enum CodingKeys: String, CodingKey {
            case token, seq
            case sessionID = "session_id"
        }
    }

    init(
        token: String, intents: Intents, connect: @escaping Socket.Connect,
        pause: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    ) {
        self.pause = pause
        self.token = token
        self.intents = intents
        self.connect = connect
    }

    private struct Identify: Encodable {
        let token: String
        let intents: Intents
        #if os(macOS)
            let properties = ["os": "macOS", "browser": "DiscordKit", "device": "DiscordKit"]
        #else
            let properties = ["os": "Linux", "browser": "DiscordKit", "device": "DiscordKit"]
        #endif
    }

    private struct Outbound<Body: Encodable>: Encodable {
        let op: Int
        let d: Body
    }

    private func send<T: Encodable>(_ op: Int, _ data: T, on socket: Socket) async throws {
        let frame = try JSONEncoder().encode(Outbound(op: op, d: data))
        do { try await socket.send(String(decoding: frame, as: UTF8.self)) } catch {
            throw GatewayError.connectionFailed
        }
    }

    private var endpoint: String {
        let fallback = "wss://gateway.discord.gg/?v=10&encoding=json"
        guard let session, var url = URLComponents(string: session.resumeURL),
            url.scheme == "wss", url.host?.hasSuffix(".discord.gg") == true,
            url.user == nil, url.password == nil
        else { return fallback }
        url.query = "v=10&encoding=json"
        return url.string ?? fallback
    }

    func run(_ receive: @escaping Receive) async throws {
        session = nil
        sequence = nil
        attempts = 0
        while true {
            try Task.checkCancellation()
            do {
                let socket = try await connect(endpoint)
                try await listen(on: socket, receive: receive)
                return
            } catch let error as GatewayError {
                try Task.checkCancellation()
                switch error {
                case .closed(4004), .closed(4010), .closed(4011), .closed(4012),
                    .closed(4013), .closed(4014), .bufferOverflow, .alreadyRunning, .invalidHello:
                    throw error
                case .closed(4007), .closed(4009), .invalidSession:
                    session = nil
                    sequence = nil
                default: break
                }
                guard attempts < 5 else { throw error }
                let backoff = 1 << attempts
                attempts += 1
                // Space out fresh Identify requests even after a very short session.
                try await pause(.seconds(max(session == nil ? 5 : 1, backoff)))
            }
        }
    }

    private func listen(on socket: Socket, receive: @escaping Receive) async throws {
        receivedHello = false
        awaitingAck = false
        var closeCode: UInt16 = 1000
        defer { socket.close(closeCode) }
        let (intervals, hello) = AsyncStream<Int>.makeStream()
        defer { hello.finish() }
        do {
            try await withThrowingTaskGroup(of: Bool.self) { group in
                defer { group.cancelAll() }
                group.addTask {
                    try await self.read(socket, hello: hello, receive: receive)
                    return true
                }
                group.addTask {
                    for await interval in intervals {
                        try await self.heartbeat(on: socket, interval: interval)
                    }
                    return false
                }
                group.addTask {
                    try await Task.sleep(for: .seconds(15))
                    guard await self.receivedHello else { throw GatewayError.connectionFailed }
                    return false
                }
                while let finished = try await group.next() {
                    if finished { break }
                }
            }
            try Task.checkCancellation()
        } catch {
            if !Task.isCancelled { closeCode = 4000 }
            throw error
        }
    }

    private func heartbeat(on socket: Socket, interval: Int) async throws {
        try await Task.sleep(for: .milliseconds(Int.random(in: 0..<interval)))
        while true {
            try Task.checkCancellation()
            guard !awaitingAck else { throw GatewayError.missedHeartbeat }
            try await sendHeartbeat(on: socket)
            try await Task.sleep(for: .milliseconds(interval))
        }
    }

    private func sendHeartbeat(on socket: Socket) async throws {
        awaitingAck = true
        try await send(1, sequence, on: socket)
    }

    private func read(
        _ socket: Socket, hello: AsyncStream<Int>.Continuation,
        receive: Receive
    ) async throws {
        for try await text in socket.frames {
            try Task.checkCancellation()
            let frame = try JSONDecoder().decode(GatewayFrame.self, from: Data(text.utf8))
            switch frame {
            case .hello(let interval):
                guard (1...3_600_000).contains(interval), !receivedHello else {
                    throw GatewayError.invalidHello
                }
                receivedHello = true
                if let session, let sequence {
                    try await send(
                        6, Resume(token: token, sessionID: session.sessionID, seq: sequence), on: socket)
                } else {
                    try await send(2, Identify(token: token, intents: intents), on: socket)
                }
                hello.yield(interval)
            case .heartbeat:
                try await sendHeartbeat(on: socket)
            case .acknowledged:
                awaitingAck = false
            case .dispatch(let number, let event):
                sequence = number
                switch event {
                case .ready(let ready):
                    session = ready
                    attempts = 0
                case .resumed: attempts = 0
                default: break
                }
                try receive(event)
            case .invalidSession(let resumable):
                throw resumable ? GatewayError.closed(nil) : GatewayError.invalidSession
            case .reconnect:
                throw GatewayError.closed(nil)
            case .unknown: break
            }
        }
        try Task.checkCancellation()
    }
}
