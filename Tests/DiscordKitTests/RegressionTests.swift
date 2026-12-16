import Foundation
import XCTest
@testable import DiscordKit

final class RegressionTests: XCTestCase {
    func testClientReleases() {
        weak var previous: Client?
        do {
            let client = Client(token: "offline")
            previous = client
        }
        XCTAssertNil(previous, "client retained without login or callbacks")
    }

    private func decode(_ json: String) throws -> InteractionEvent {
        let decoder = JSONDecoder()
        decoder.userInfo[.contextManager] = ContextManager(client: Client(token: "offline"))
        return try decoder.decode(InteractionEvent.self, from: Data(json.utf8))
    }

    func testDM() throws {
        let event = try decode(#"{"id":"1","token":"offline","type":2,"data":{"id":"3"},"channel":{"id":"4","type":1}}"#)
        XCTAssertNil(event.guildID)
    }

    func testGuild() throws {
        let event = try decode(#"{"id":"1","token":"offline","type":2,"data":{"id":"3"},"channel":{"id":"4","type":0},"guild_id":"5"}"#)
        let channel = try XCTUnwrap(event.channel as? GuildChannel)
        XCTAssertEqual(channel.type, .guildChannel)
    }
}
