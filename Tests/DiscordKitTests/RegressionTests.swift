import Foundation
import Testing

@testable import DiscordKit

@Test func clientReleases() {
    weak var previous: Client?
    do {
        let client = Client(token: "offline")
        previous = client
    }
    #expect(previous == nil)
}

@Test func snowflakesRoundTrip() throws {
    let id = ChannelID(UInt64.max)
    let data = try JSONEncoder().encode(id)
    #expect(String(decoding: data, as: UTF8.self) == "\"18446744073709551615\"")
    #expect(try JSONDecoder().decode(ChannelID.self, from: data) == id)
    #expect(UserID("-1") == nil)
    #expect(throws: DecodingError.self) {
        try JSONDecoder().decode(UserID.self, from: Data("\"bad\"".utf8))
    }
}

func interaction(_ json: String) throws -> InteractionPayload {
    try JSONDecoder().decode(InteractionPayload.self, from: Data(json.utf8))
}

@Test func directMessage() throws {
    let event = try interaction(
        #"{"id":"1","application_id":"2","user":{"id":"7","username":"Alex"},"token":"offline","type":2,"data":{"id":"3","name":"ping"},"channel":{"id":"4","type":1}}"#
    )
    #expect(event.user.username == "Alex")
    #expect(event.member == nil)
    #expect(event.guildID == nil)
    #expect(event.channel.type == .directMessage)
}

@Test func guild() throws {
    let event = try interaction(
        #"{"id":"1","application_id":"2","user":{"id":"7","username":"Alex"},"token":"offline","type":2,"data":{"id":"3","name":"ping"},"channel":{"id":"4","type":0},"guild_id":"5"}"#
    )
    #expect(event.guildID == GuildID(5))
    #expect(event.channel.type == .guildText)
}
