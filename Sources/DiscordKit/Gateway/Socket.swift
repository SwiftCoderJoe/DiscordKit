import NIOCore
import NIOPosix
import NIOWebSocket
import WebSocketKit

struct Socket: Sendable {
    typealias Connect = @Sendable (String) async throws -> Socket
    let frames: AsyncThrowingStream<String, Error>
    let send: @Sendable (String) async throws -> Void
    let close: @Sendable (UInt16) -> Void

    static func connect(to url: String) async throws -> Socket {
        // Install onText synchronously during upgrade so Hello cannot be lost.
        let (connections, pending) = AsyncThrowingStream<Socket, Error>.makeStream()
        let timeout = MultiThreadedEventLoopGroup.singleton.next().scheduleTask(in: .seconds(20)) {
            pending.finish(throwing: GatewayError.connectionFailed)
        }
        defer { timeout.cancel() }
        let upgrade: EventLoopFuture<Void> = WebSocket.connect(
            to: url, configuration: .init(maxFrameSize: 1 << 20),
            on: MultiThreadedEventLoopGroup.singleton
        ) { ws in
            let (frames, incoming) = AsyncThrowingStream<String, Error>.makeStream(
                bufferingPolicy: .bufferingOldest(256)
            )
            ws.onText { _, text in
                if case .dropped = incoming.yield(text) {
                    incoming.finish(throwing: GatewayError.bufferOverflow)
                }
            }
            ws.onClose.whenComplete { [weak ws] _ in
                let code = ws?.closeCode.map { UInt16(webSocketErrorCode: $0) }
                incoming.finish(throwing: GatewayError.closed(code))
            }
            let socket = Socket(
                frames: frames, send: { try await ws.send($0) },
                close: { ws.close(code: .unknown($0), promise: nil) })
            if case .terminated = pending.yield(socket) {
                socket.close(1000)
            }
            pending.finish()
        }
        upgrade.whenFailure { _ in pending.finish(throwing: GatewayError.connectionFailed) }
        for try await socket in connections { return socket }
        throw CancellationError()
    }
}
