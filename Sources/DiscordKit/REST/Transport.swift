import AsyncHTTPClient
import Foundation

public enum RESTError: Error, Equatable, Sendable {
    case invalidMessageLimit(Int)
    case invalidReactionLimit(Int)
    case invalidBulkDeletion
    case invalidEmoji
    case invalidHistoryCursor
    case http(status: Int, code: Int?)
    case rateLimited(retryAfter: Double?)
    case transport
}

struct RESTRequest: Sendable {
    enum Method: String, Sendable {
        case get = "GET"
        case post = "POST"
        case put = "PUT"
        case patch = "PATCH"
        case delete = "DELETE"
    }

    let method: Method
    let path: String
    let body: Data?
    let route: String
    let majorID: String
    let authenticated: Bool

    init(
        method: Method, path: String, body: Data? = nil, route: String,
        majorID: String, authenticated: Bool = true
    ) {
        self.method = method
        self.path = path
        self.body = body
        self.route = method.rawValue + " " + route
        self.majorID = majorID
        self.authenticated = authenticated
    }
}

struct RESTResponse: Sendable {
    let status: Int
    var body = Data()
    var bucket: String?
    var remaining: Int?
    var resetAfter: Double?
    var retryAfter: Double?
    var global = false
}

typealias Transport = @Sendable (RESTRequest) async throws -> RESTResponse

extension RESTClient {
    static func discordTransport(token: String) -> Transport {
        { request in
            var http = HTTPClientRequest(url: "https://discord.com/api/v10/" + request.path)
            http.method = .init(rawValue: request.method.rawValue)
            http.headers.add(
                name: "User-Agent", value: "DiscordBot (https://github.com/SwiftCoderJoe/DiscordKit, 1.0)")
            if request.authenticated {
                http.headers.add(name: "Authorization", value: "Bot " + token)
            }
            if let body = request.body {
                http.headers.add(name: "Content-Type", value: "application/json")
                http.body = .bytes(body)
            }

            do {
                let result = try await HTTPClient.shared.execute(http, timeout: .seconds(30))
                let data = try await result.body.collect(upTo: 16 * 1024 * 1024)
                let headers = result.headers
                var response = RESTResponse(
                    status: Int(result.status.code), body: Data(data.readableBytesView))
                response.bucket = headers.first(name: "X-RateLimit-Bucket")
                response.remaining = headers.first(name: "X-RateLimit-Remaining").flatMap { Int($0) }
                response.resetAfter = headers.first(name: "X-RateLimit-Reset-After").flatMap { Double($0) }
                response.retryAfter = headers.first(name: "Retry-After").flatMap { Double($0) }
                response.global = headers.first(name: "X-RateLimit-Global") == "true"
                return response
            } catch {
                try Task.checkCancellation()
                // Transport errors can contain a URL with an interaction token.
                throw RESTError.transport
            }
        }
    }
}
