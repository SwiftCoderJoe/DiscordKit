import DiscordKit
import Foundation

@main
enum EchoBot {
    static func main() async throws {
        let environment = ProcessInfo.processInfo.environment
        guard let token = environment["DISCORD_TOKEN"], !token.isEmpty else {
            print("Set DISCORD_TOKEN to run EchoBot.")
            return
        }
        let client = Client(token: token, intents: [.guilds, .messages, .directMessages, .messageContent])

        if let value = environment["DISCORD_GUILD_ID"] {
            guard let guild = GuildID(value) else {
                print("DISCORD_GUILD_ID must be an unsigned integer.")
                return
            }
            client.commands(in: guild) {
                SlashCommand("ping", description: "Check the bot") { interaction in
                    try await interaction.reply("Pong!")
                }
            }
        }

        // Subscribe before starting the connection so the first event can't race setup.
        let events = client.events
        async let connection: Void = client.run()
        for try await event in events {
            switch event {
            case .ready(let bot):
                print("Connected as \(bot.username)")
            case .message(let message) where !message.author.isBot:
                if message.content.hasPrefix("echo ") {
                    let text = String(message.content.dropFirst(5))
                    if !text.isEmpty { try await message.reply(text, allowedMentions: .none) }
                } else if message.content == "last10" {
                    let messages = try await message.channel.messages(limit: 10)
                    let text = messages.map(\.content).filter { !$0.isEmpty }.joined(separator: "\n")
                    if !text.isEmpty {
                        try await message.reply(String(text.prefix(2000)), allowedMentions: .none)
                    }
                }
            default:
                break
            }
        }
        try await connection
    }
}
