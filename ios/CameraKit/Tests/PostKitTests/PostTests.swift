import Foundation
import Testing

@testable import PostKit

struct PostTests {
    @Test(arguments: [
        ("https://www.instagram.com/p/Abc-1/?igsh=xyz&utm_source=qr", "Instagram", "https://www.instagram.com/p/Abc-1/"),
        ("https://vm.tiktok.com/ZN123/", "TikTok", "https://vm.tiktok.com/ZN123/"),
        ("https://www.threads.com/@me/post/1?xmt=a", "Threads", "https://www.threads.com/@me/post/1"),
        ("https://x.com/me/status/1", "X", "https://x.com/me/status/1"),
        ("https://m.facebook.com/story.php?story_fbid=1&id=2&mibextid=z", "Facebook", "https://m.facebook.com/story.php?story_fbid=1&id=2"),
        ("https://es.pinterest.com/pin/1/", "Pinterest", "https://es.pinterest.com/pin/1/"),
        ("https://www.pinterest.es/pin/1/", "Pinterest", "https://www.pinterest.es/pin/1/"),
        ("https://flic.kr/p/abc", "Flickr", "https://flic.kr/p/abc"),
        ("https://www.example.com/photo", "Example", "https://www.example.com/photo"),
        ("https://www.behance.net/gallery/1", "Behance", "https://www.behance.net/gallery/1"),
        ("https://me.example.co.uk/a", "Example", "https://me.example.co.uk/a"),
        ("https://youtu.be/abc", "YouTube", "https://youtu.be/abc"),
        ("https://192.168.1.2/a", "192.168.1.2", "https://192.168.1.2/a"),
        // Not Instagram, whatever it calls itself.
        ("https://notinstagram.com/p/1", "Notinstagram", "https://notinstagram.com/p/1"),
        ("https://instagram.com.example.org/p/1", "Example", "https://instagram.com.example.org/p/1"),
    ]) func linksSayWhereTheyAreFrom(_ text: String, _ place: String, _ clean: String) throws {
        let link = try #require(PostLink.find(in: text))
        #expect(PostLink.place(of: link) == place)
        #expect(link.absoluteString == clean)
    }

    @Test func findsLinksInTexts() {
        #expect(PostLink.find(in: "Look at this!\nhttps://x.com/me/status/1 wow")?.host() == "x.com")
        #expect(PostLink.find(in: " instagram.com/p/1 ")?.absoluteString == "https://instagram.com/p/1")
        for text in ["", "hello", "me@example.com", "javascript:alert(1)", "file:///etc/hosts", "Nice photo. Really.", "https://"] {
            #expect(PostLink.find(in: text) == nil, "\(text)")
        }
    }

    @Test func shortLinksFitOnALine() throws {
        #expect(PostLink.short(try #require(URL(string: "https://www.instagram.com/p/1"))) == "instagram.com/p/1")
        #expect(PostLink.short(try #require(URL(string: "https://example.com/"))) == "example.com")
    }

    @Test func aPostBelongsToAllItsPhotos() throws {
        var records = PhotoRecords()
        var post = Post(app: "Instagram")
        records.save(post, for: ["a", "b"])
        post.link = URL(string: "https://instagram.com/p/1")
        records.save(post, for: ["a"])
        #expect(records.posts["a"] == [post] && records.posts["b"] == [post])
        records.remove(post, from: "a")
        #expect(records.posts["a"] == nil && records.posts["b"] == [post])
    }

    @Test func notesComeAndGo() {
        var records = PhotoRecords()
        records.setNote("\n One line\nand another \n", for: "a")
        #expect(records.notes["a"] == "One line\nand another")
        records.setNote("  ", for: "a")
        #expect(records.isEmpty)
    }

    @Test func aNetworkCanHaveItsOwnDescription() {
        var text = Description("Harbor at dusk")
        #expect(text[.x] == "Harbor at dusk" && text.networks.isEmpty)
        text[.x] = "Harbor"
        text[nil] = "Harbor at dusk, in December"
        #expect(text[.x] == "Harbor" && text[.instagram] == "Harbor at dusk, in December" && text.networks == [.x])
        // The same text again is no version of its own.
        text[.x] = "Harbor at dusk, in December"
        #expect(text.networks.isEmpty)
        text[.threads] = "Short"
        text.useText(on: .threads)
        #expect(text.networks.isEmpty)
    }

    @Test func photosThatGoOutTogetherShareADescription() {
        var records = PhotoRecords()
        records.setDescription(Description(" Mine\n"), for: ["c"])
        records.setDescription(Description("Ours"), for: ["a", "b"])
        #expect(records.descriptions["a"]?.text == "Ours" && records.descriptions["c"]?.text == "Mine")
        // One that was written for a photo alone isn't lost.
        records.setDescription(Description("New"), for: ["a", "b", "c"])
        #expect(records.descriptions["b"]?.text == "New" && records.descriptions["c"]?.text == "Mine")
        #expect(records.description(for: ["d", "c"])?.text == "Mine")
        records.setDescription(Description("  "), for: ["a", "b"])
        records.setDescription(Description(), for: ["c"])
        #expect(records.isEmpty)
    }

    @Test func filesFromBeforeDescriptionsStillOpen() throws {
        let records = try JSONDecoder().decode(PhotoRecords.self, from: Data(#"{"posts":{},"notes":{"a":"Kept"}}"#.utf8))
        #expect(records.notes == ["a": "Kept"] && records.descriptions.isEmpty)
    }

    @Test func backupsAddAndNeverReplace() throws {
        var old = PhotoRecords()
        let post = Post(app: "Flickr", date: Date(timeIntervalSince1970: 1000))
        old.save(post, for: ["a"])
        old.setNote("Old", for: "a")
        old.setNote("Kept", for: "b")
        var text = Description("Old")
        text[.x] = "Short"
        old.setDescription(text, for: ["a", "b"])
        let backup = try JSONDecoder().decode(PhotoRecords.self, from: JSONEncoder().encode(old))
        #expect(backup == old)
        var now = PhotoRecords()
        now.setNote("New", for: "a")
        now.setDescription(Description("New"), for: ["a"])
        now.add(backup)
        now.add(backup)
        #expect(now.notes == ["a": "New", "b": "Kept"])
        #expect(now.posts["a"] == [post])
        #expect(now.descriptions == ["a": Description("New"), "b": text])
    }

    @Test func sharesOfEarlierVersionsBecomePosts() throws {
        let old = Data(#"{"a":[{"app":"Instagram","date":1000},{"app":"Marked by you","date":2000}]}"#.utf8)
        let records = try PhotoRecords(earlier: old)
        #expect(records.posts["a"]?.map(\.app) == ["Instagram", "Another app"])
        #expect(records.posts["a"]?.first?.network == .instagram)
    }
}
