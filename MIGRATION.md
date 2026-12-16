# Migrating from dev to next

Use a Swift 6 toolchain. The package remains a single library product named `DiscordKit`. Applications can remove imports of Vapor previously used only for DiscordKit.

## Start and stop the bot

Replace `try await client.login()` with `try await client.run()`. The caller owns the connection task. Cancel that task for shutdown and handle `CancellationError`. If you only use callbacks, this is the only task you need.

For multiple consumers, take one subscription per listener before starting the connection. Each stream receives future events in order. The [README](README.md) shows the complete single-listener pattern.

```swift
let messages = client.events
let diagnostics = client.events
async let connection: Void = client.run()
```

Consume these streams in separate tasks. Keep the connection task in scope for as long as the bot should run. Releasing one subscription does not disconnect the others.

## Update call sites

| Previous call | Swift 6 call |
| --- | --- |
| `message.author.bot ?? false` | `message.author.isBot` |
| `message.channel.send(text)` | `try await message.channel.send(text)` |
| `client.send(text: text, to: channel)` | `try await channel.send(text)` |
| `try await channel.getMessage(id: id)` | `try await channel.message(id: id)` |
| `try await client.getMessages(in: channel)` | `try await channel.messages()` |
| `try await interaction.reply(saying: text)` | `try await interaction.reply(text)` |
| `client.onReady { ... }` | `client.onReady { bot in ... }` |
| `Snowflake(123)` | `GuildID(123)`, `ChannelID(123)`, or the matching resource type |

Sending a message returns the created `Message`. Both sends and replies wait for the HTTP response and propagate errors. A message limit must be between 1 and 100.

## Use typed identifiers and handles

The ID types share a generic `Snowflake<Tag>` with a `UInt64` raw value. String initialization is failable. JSON encodes IDs as decimal strings.

```swift
guard let channelID = ChannelID(input) else { return }
let channel = client.channel(channelID)
let messages = try await channel.messages(limit: 10)
```

`TextChannel` is a concrete handle. Its `kind` is optional because a message may supply only a channel ID. Public messages are immutable snapshots with a handle. DiscordKit decodes transport payloads internally, so callers no longer decode `Message` directly or provide a client through decoder context.

## Move declarations out of onReady

Replace `registerApplicationCommand` inside a ready callback with a declaration before `run()`. Pass the guild explicitly to preserve guild scope. The previous registration implementation ignored the guild argument, so check for old global commands in Discord.

```swift
let ping = SlashCommand("ping", description: "Check the bot") { interaction in
    try await interaction.reply("Pong!")
}
client.register(ping, in: guildID)
```

For several declarations use `client.commands(in: guildID) { ... }`. The command builder supports conditionals and loops. The current API handles slash commands with top-level string and integer options. Context menus, subcommands, autocomplete, components and modals are outside this release.

Handlers are `@Sendable` and may throw or suspend. Remove nested `Task` wrappers around network calls. Use an actor for shared mutable state. Prefer the channel and interaction handles passed to handlers. If a stored handler needs the client, capture it weakly to avoid a retain cycle.

## Update existing next clients

- Keep `.message` for message creation. Exhaustive event switches now also need `.messageUpdated`, `.messageDeleted`, `.messagesDeleted` and `.reaction`.
- Slash command handlers may overlap each other and message callbacks. Keep shared state isolated. Ready and message callbacks still execute in order.
- `interaction.reply` now returns an `InteractionResponse`. Existing statements can ignore it. For slow commands, call `let response = try await interaction.deferReply()` first, then `try await response.edit(text)`. DiscordKit leaves deferral to your code.
- The default mention behavior is unchanged. The example explicitly suppresses mentions when quoting other users.
