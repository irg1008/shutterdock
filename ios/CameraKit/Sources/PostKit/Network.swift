import Foundation

/// The places whose links the app knows. Any other link works too, under its own address.
public enum Network: String, CaseIterable, Sendable {
    case instagram = "Instagram", tiktok = "TikTok", threads = "Threads", x = "X"
    case facebook = "Facebook", flickr = "Flickr", pinterest = "Pinterest"

    private var hosts: [String] {
        switch self {
        case .instagram: ["instagram.com", "instagr.am"]
        case .tiktok: ["tiktok.com"]
        case .threads: ["threads.net", "threads.com"]
        case .x: ["x.com", "twitter.com"]
        case .facebook: ["facebook.com", "fb.com", "fb.watch"]
        case .flickr: ["flickr.com", "flic.kr"]
        case .pinterest: ["pinterest.com", "pin.it"]
        }
    }

    public init?(link: URL) {
        guard let host = link.host()?.lowercased() else { return nil }
        // Pinterest has an address for many countries, such as pinterest.es.
        if host.split(separator: ".").contains("pinterest") {
            self = .pinterest
            return
        }
        guard let found = Self.allCases.first(where: { $0.hosts.contains { host == $0 || host.hasSuffix("." + $0) } }) else { return nil }
        self = found
    }
}

public enum PostLink {
    /// Who shared the link and from where, which nobody needs to open it.
    private static let trackers: Set<String> = ["igsh", "igshid", "fbclid", "mibextid", "xmt", "_t", "_r", "rdid"]

    /// The first web link in a text, or nil. The "https://" may be missing if the text is nothing but the link.
    public static func find(in text: String) -> URL? {
        let words = text.split(whereSeparator: \.isWhitespace)
        if let word = words.first(where: { $0.lowercased().hasPrefix("https://") || $0.lowercased().hasPrefix("http://") }) {
            return clean(String(word))
        }
        guard words.count == 1, let word = words.first, word.contains("."), !word.contains(":"), !word.contains("@") else { return nil }
        return clean("https://" + word)
    }

    /// Such as "instagram.com/p/abc".
    public static func short(_ link: URL) -> String {
        let host = name(of: link)
        let path = link.path()
        return path == "/" ? host : host + path
    }

    /// Such as "Instagram", or "example.com" for places the app doesn't know.
    public static func place(of link: URL) -> String { Network(link: link)?.rawValue ?? name(of: link) }

    private static func name(of link: URL) -> String {
        let host = link.host()?.lowercased() ?? ""
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    private static func clean(_ text: String) -> URL? {
        guard var parts = URLComponents(string: text), let host = parts.host, host.contains("."), !host.hasPrefix("."), !host.hasSuffix(".")
        else { return nil }
        let kept = parts.queryItems?.filter { !trackers.contains($0.name) && !$0.name.hasPrefix("utm_") } ?? []
        if kept.count != parts.queryItems?.count ?? 0 { parts.queryItems = kept.isEmpty ? nil : kept }
        return parts.url
    }
}
