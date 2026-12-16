import Foundation

public enum GatewayError: Error, Equatable, Sendable {
    case connectionFailed
    case closed(UInt16?)
    case bufferOverflow
    case alreadyRunning
    case invalidHello
}

actor Gateway {
    let token: String
    let intents: Intents
    let connect: Socket.Connect
    private var sequence: Int?

    init(token: String, intents: Intents, connect: @escaping Socket.Connect) {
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
        try await socket.send(String(decoding: frame, as: UTF8.self))
    }

    func run(_ receive: @Sendable (DispatchEvent) throws -> Void) async throws {
        let socket = try await connect("wss://gateway.discord.gg/?v=10&encoding=json")
        defer { socket.close(1000) }
        var heartbeat: Task<Void, Never>?
        defer { heartbeat?.cancel() }
        for try await text in socket.frames {
            try Task.checkCancellation()
            let frame = try JSONDecoder().decode(GatewayFrame.self, from: Data(text.utf8))
            switch frame {
            case .hello(let interval):
                guard interval > 0, heartbeat == nil else { throw GatewayError.invalidHello }
                try await send(2, Identify(token: token, intents: intents), on: socket)
                heartbeat = Task {
                    do {
                        while !Task.isCancelled {
                            try await Task.sleep(for: .milliseconds(interval))
                            try await send(1, sequence, on: socket)
                        }
                    } catch {
                        if !Task.isCancelled { socket.close(4000) }
                    }
                }
            case .heartbeat:
                try await send(1, sequence, on: socket)
            case .dispatch(let number, let event):
                sequence = number
                try receive(event)
            case .invalidSession, .reconnect:
                throw GatewayError.closed(nil)
            case .acknowledged, .unknown:
                break
            }
        }
        try Task.checkCancellation()
    }
}
