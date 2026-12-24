import Foundation
import Testing
@testable import DiscordKit

@Test func attachmentAndEmbedSnapshots() throws {
    let data = #"""
        {"id":"2","channel_id":"1","author":{"id":"3","username":"alex"},"content":"",
         "timestamp":"2026-12-15T16:00:00Z",
         "attachments":[{"id":"42","filename":"cat.png","url":"https://cdn.example/cat.png?x=2",
            "size":123,"content_type":"image/png","width":32,"height":24,"description":"cat","ephemeral":true},
            {"id":"43","filename":"clip.ogg","size":12,"url":"https://cdn.example/audio","duration_secs":1.5}],
         "embeds":[{"type":"gifv","title":"cat","author":{"name":"sam","icon_url":"https://example/icon"},
            "video":{"url":"https://example/cat","proxy_url":"https://proxy/cat","height":16},
            "fields":[{"name":"hello","value":"there","inline":true}]},{"type":"future_type"}]}
        """#
    let payload = try JSONDecoder().decode(MessagePayload.self, from: Data(data.utf8))
    let message = Message(payload, rest: RESTClient { _ in throw RESTError.transport })
    let photo = try #require(message.attachments.first)
    #expect(photo.id == AttachmentID(42))
    #expect(photo.contentType == "image/png")
    #expect(photo.url.query == "x=2")
    #expect(photo.isEphemeral && photo.height == 24)
    #expect(message.attachments.last?.durationSeconds == 1.5)
    let preview = try #require(message.embeds.first)
    #expect(preview.video?.proxyURL == "https://proxy/cat")
    #expect(preview.author?.iconURL == "https://example/icon")
    #expect(preview.fields?.first?.isInline == true)
    #expect(message.embeds.last?.type == "future_type")
}

@Test func partialMediaIsDistinctFromRemoval() throws {
    let json = #"{"id":"2","channel_id":"1","embeds":[{"description":"preview"}]}"#
    let update = try JSONDecoder().decode(MessageUpdate.self, from: Data(json.utf8))
    #expect(update.attachments == nil)
    #expect(update.embeds?.first?.description == "preview")
    let empty = #"{"id":"2","channel_id":"1","attachments":[],"embeds":[]}"#
    let cleared = try JSONDecoder().decode(MessageUpdate.self, from: Data(empty.utf8))
    #expect(cleared.attachments?.isEmpty == true)
    #expect(cleared.embeds?.isEmpty == true)
}
