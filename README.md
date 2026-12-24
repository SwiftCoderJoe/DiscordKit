# DiscordKit

DiscordKit is a Swift 6 library for writing Discord bots. It supports messages, reactions, slash commands with string and integer options, and a gateway connection shared by independent event subscribers.

This branch is experimental. See [Migrating to next](MIGRATION.md) for the breaking changes.

## Listen for events

Create a client with your bot token. Subscribe before starting the connection so the first event reaches your loop.

```swift
import DiscordKit

func runBot(token: String) async throws {
    let client = Client(token: token, intents: [.guilds, .messages, .messageContent])
    let events = client.events
    async let connection: Void = client.run()

    for try await event in events {
        switch event {
        case .ready(let bot):
            print("Connected as \(bot.username)")
        case .message(let message) where !message.author.isBot && message.content == "ping":
            try await message.channel.send("Pong!")
        default:
            break
        }
    }
    try await connection
}
```

Each read of `client.events` creates a new subscription. Use a separate subscription for each consumer. Leaving a loop leaves the connection running. To stop the bot, cancel the task running `client.run()`. The `async let` above also cancels its child when the enclosing function returns early or throws.

## Work with messages

A message is an immutable snapshot. Sending, replying and editing return the resulting message. You can ignore the result when you only need the action.

```swift
let reply = try await message.reply("Working…")
let updated = try await reply.edit("Done!")
try await updated.react("👍")
try await updated.react(.custom(name: "wave", id: emojiID))
```

Use `message.removeReaction("👍")` for your own reaction or pass `by: userID` to remove someone else's. Use `removeAllReactions(for:)` to clear one emoji or `removeAllReactions()` to clear everything. Messages also support `pin()`, `unpin()` and `delete()`. Bulk deletion accepts 2–100 distinct IDs and is subject to [Discord’s two-week limit](https://docs.discord.com/developers/resources/message#bulk-delete-messages).

DiscordKit keeps Discord’s default mention behavior. Pass `allowedMentions: .none` when echoing text to prevent mentions from pinging people. Use `.only(users: [userID])` for a specific audience. These controls apply to message sends, replies, edits and interaction responses.

### Read attachments and embeds

Read `message.attachments` for typed attachment IDs, filenames, byte counts, CDN URLs, content types and optional image or voice metadata. Read `message.embeds` for preview text, fields, attribution, images, thumbnails and video. The same properties on a partial `MessageUpdate` distinguish an omitted value (`nil`) from removal (`[]`). These are incoming snapshots only. DiscordKit never fetches their contents. Treat links as untrusted, check actual media types and sizes before processing, and refresh expired Discord URLs by fetching the message again.

### Read history

Use `channel.messages(limit: 10)` for a single page. Pass `before:`, `after:` or `around:` with a `MessageID` to choose a position. For longer searches, `history` fetches pages of up to 100 messages on demand, newest first.

```swift
for try await message in channel.history {
    if message.isPinned {
        print(message.content)
        break
    }
}
```

### Observe changes

Creation still arrives as `.message(Message)`. Other events are available through `client.events` and never trigger a lookup.

| Event | Payload |
| --- | --- |
| `.messageUpdated` | A partial update. Missing content is `nil`, while an explicit empty string stays empty. |
| `.messageDeleted` | The message and channel IDs, plus the guild ID when available. |
| `.messagesDeleted` | A list of message IDs for one channel. |
| `.reaction` | A change of `.added`, `.removed`, `.removedEmoji` or `.removedAll` and the affected IDs. |

Enable `.messageReactions` for guild reactions and `.directMessageReactions` for DMs. You can pass an event’s emoji straight to `message.react(_:)`. To load a complete message after an edit, call `try await client.channel(update.channelID).message(id: update.id)`.

## Declare commands

Declare commands before starting the client. By default, DiscordKit registers them **globally**. Use `client.commands(in: guildID)` to limit registration to one guild.

```swift
client.commands {
    SlashCommand("ping", description: "Check the bot") { interaction in
        try await interaction.reply("Pong!")
    }

    SlashCommand("echo", description: "Repeat text", options: [
        .string(name: "text", description: "Message to repeat", required: true)
    ]) { interaction in
        guard let text = interaction.string("text") else { return }
        try await interaction.reply(text, allowedMentions: .none)
    }
}

try await client.run()
```

Use `client.register(command, in: guildID)` for an individual `SlashCommand`. A command with the same name in the same scope can update an existing Discord command. Removing a declaration leaves the remote command in place. DiscordKit registers commands on the first Ready for each application in a run. A resumed session reuses the command IDs.

## Respond to a command

`interaction.user` identifies the caller in a guild or DM. In a guild, `interaction.member` also exposes the nickname and role IDs. A quick `try await interaction.reply("Done")` returns a handle for fetching, editing or deleting the original response and sending follow-ups.

Discord [requires an initial response within three seconds](https://docs.discord.com/developers/interactions/receiving-and-responding#responding-to-an-interaction). For slower work, acknowledge first. The original response keeps the visibility chosen when you defer. Follow-ups have their own visibility.

```swift
client.commands {
    SlashCommand("report", description: "Count recent messages") { interaction in
        let response = try await interaction.deferReply(ephemeral: true)
        let recent = try await interaction.channel.messages(limit: 100)
        try await response.edit("Found \(recent.count) messages.")
        try await response.followUp("Requested by \(interaction.user.username)", ephemeral: true)
    }
}
```

Call `response.edit` to complete the deferred original before sending a follow-up. Calling it out of order throws `InteractionError.originalResponsePending` to prevent [Discord from treating the follow-up as the original reply](https://docs.discord.com/developers/interactions/receiving-and-responding#create-followup-message). The response token lasts up to 15 minutes. The same interaction is visible to event subscribers and the registered handler, and they share one acknowledgement. A second acknowledgement throws `InteractionError.alreadyAcknowledged`.

**Design note** — Deferral is manual for now. Revisit automatic deferral after testing real workloads, especially commands that decide between private and public replies late in the handler.

## Use callbacks

A bot can run entirely with callbacks. Synchronous closures work too.

```swift
client.onReady { bot in
    print(bot.username)
}

client.onMessage { message in
    guard !message.author.isBot, message.content == "last10" else { return }
    let recent = try await message.channel.messages(limit: 10)
    print(recent.map(\.content))
}

try await client.run()
```

The client snapshots declarations when `run()` starts. Ready and message callbacks run in order. Registered commands run independently, with up to 32 concurrent handlers per client. Both paths are separate from the gateway reader. Errors from user handlers are logged by type and later handlers continue. Command registration failures throw from `run()`. A registered command also appears in the event stream. Choose one place to reply.

## Run the example

The [EchoBot executable](Examples/EchoBot/EchoBot.swift) responds to `echo hello` and `last10`. Enable the [Message Content intent](https://docs.discord.com/developers/events/gateway#gateway-intents) for the bot. Set `DISCORD_TOKEN` in the process environment. Optionally set `DISCORD_GUILD_ID` to register a guild-only `/ping` command.

```sh
swift run EchoBot
```

Run `swift test` for the offline suite. Tests use simulated sockets and HTTP responses and require no Discord account.

## Runtime behavior

- One `run()` can be active per client. A concurrent call throws `GatewayError.alreadyRunning`. Subscribe again before restarting a stopped client.
- Each subscriber buffers 256 events. A slow subscriber receives `GatewayError.bufferOverflow` after draining its buffer. Overflow in the separate gateway or callback queues ends the run.
- The gateway handles heartbeat requests, detects missing acknowledgements, and attempts to resume recoverable sessions. It stops after five consecutive retries or a terminal close code. Permanent failures reach both the connection task and active streams.
- The REST client coordinates rate limits across handles from the same client. It tracks route buckets and global delays, and retries a 429 response up to three times when a retry interval is available. Separate clients and processes have independent limits.
- The example targets macOS 13 or later. The library uses AsyncHTTPClient and WebSocketKit. Live behavior still needs validation against a test bot.
