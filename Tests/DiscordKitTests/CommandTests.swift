import Foundation
import Testing

@testable import DiscordKit

private let invocation = """
    {"op":0,"s":44,"t":"INTERACTION_CREATE","d":{
        "id":"9","type":2,"application_id":"2","user":{"id":"7","username":"Alex"},"token":"test","channel":{"id":"4","type":1},
        "data":{"id":"5","name":"echo","options":[
            {"type":3,"name":"text","value":"test"},{"type":4,"name":"count","value":2}
        ]}
    }}
    """

@Test func builderRegistersAndRoutesCommands() async throws {
    let requests = Recorder<String>()
    let client = Client(
        token: "offline", intents: [],
        connect: { _ in
            scriptedSocket([hello, ready, ready, invocation])
        },
        transport: { request in
            await requests.record(request.path)
            if request.path.hasSuffix("/callback") {
                let data = try #require(request.body)
                let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
                #expect((json?["data"] as? [String: String])?["content"] == "testtest")
                return RESTResponse(status: 204)
            }
            if request.path.contains("/guilds/") {
                return RESTResponse(status: 201, body: Data(#"{"id":"6"}"#.utf8))
            }
            return RESTResponse(status: 200, body: Data(#"{"id":"5"}"#.utf8))
        })
    client.commands {
        SlashCommand(
            "echo", description: "Repeat text",
            options: [
                .string(name: "text", description: "Message", required: true),
                .integer(name: "count", description: "Times", minimum: 1, maximum: 3),
            ]
        ) { interaction in
            let text = try #require(interaction.string("text"))
            #expect(interaction.string("count") == nil)
            try await interaction.reply(String(repeating: text, count: interaction.integer("count") ?? 1))
        }
    }
    client.commands(in: GuildID(8)) {
        SlashCommand("ping", description: "Ping") { _ in Issue.record("Wrong handler") }
    }
    try await client.run()
    #expect(
        await requests.values == [
            "applications/2/commands", "applications/2/guilds/8/commands", "interactions/9/test/callback",
        ])
}

@Test func duplicateCommandsFailBeforePosting() async {
    let client = offlineClient { _ in scriptedSocket([hello, ready]) }
    let command = SlashCommand("ping", description: "Ping") { _ in }
    client.register(command)
    client.commands { command }
    await #expect(throws: CommandError.duplicate(name: "ping", guild: nil)) {
        try await client.run()
    }
}

@Test func optionsUseDiscordKeys() throws {
    let option = CommandOption.integer(name: "n", description: "Count", minimum: 1, maximum: 5)
    let data = try JSONEncoder().encode(option)
    let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
    #expect(json?["min_value"] as? Int == 1)
    #expect(json?["max_value"] as? Int == 5)
    #expect(json?["type"] as? Int == 4)
}
