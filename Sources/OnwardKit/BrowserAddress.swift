// From Friday (Coucou), MIT License, Copyright (c) 2026 Louis Raillé. See CREDITS.md.
import Foundation

// MARK: - What is typed in the browser's address field, and the tabs kept between launches
//
// Pure: what typed text means (an address to open, or words to search for) and which tabs
// are remembered. Tested in tests/BrowserTests.swift.

public enum BrowserAddress {
    /// Where words that are not an address are searched for.
    public static let searchPrefix = "https://www.google.com/search?q="

    /// The page for what was typed: the address when it is one ("github.com/pulls",
    /// "https://x.test", "localhost:3000"), else a search for the words. nil for nothing.
    public static func resolve(_ typed: String) -> URL? {
        let text = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        if let url = web(text) { return url }
        if !text.contains(where: \.isWhitespace), let host = hostPart(text) {
            // A name on this Mac or a bare number address is plain http; a site is https.
            let local = host == "localhost" || host.hasSuffix(".localhost") || isNumbers(host)
            if local || looksLikeSite(host), let url = web((local ? "http://" : "https://") + text) { return url }
        }
        return search(text)
    }

    /// A full http(s) address with a host, and nothing else (no file, no script, no password in it).
    public static func web(_ text: String) -> URL? {
        guard let url = URL(string: text), let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http",
              let host = url.host, !host.isEmpty, url.user == nil, url.password == nil else { return nil }
        return url
    }

    public static func search(_ words: String) -> URL? {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&+=?#")
        guard let query = words.addingPercentEncoding(withAllowedCharacters: allowed) else { return nil }
        return URL(string: searchPrefix + query)
    }

    /// The host of text with no scheme: what comes before the first "/", "?" or "#", without a port.
    private static func hostPart(_ text: String) -> String? {
        let end = text.firstIndex { "/?#".contains($0) } ?? text.endIndex
        var host = String(text[..<end]).lowercased()
        if let colon = host.lastIndex(of: ":") {
            let port = host[host.index(after: colon)...]
            guard !port.isEmpty, port.allSatisfy(\.isNumber) else { return nil }
            host = String(host[..<colon])
        }
        return host.isEmpty ? nil : host
    }

    private static func isNumbers(_ host: String) -> Bool {
        let parts = host.split(separator: ".", omittingEmptySubsequences: false)
        return parts.count == 4 && parts.allSatisfy { !$0.isEmpty && $0.count <= 3 && $0.allSatisfy(\.isNumber) && (Int($0) ?? 256) <= 255 }
    }

    /// "linear.app", "news.ycombinator.com": labels of letters, digits and hyphens, and an
    /// ending of two letters or more. "3.14" and "hello" are not.
    private static func looksLikeSite(_ host: String) -> Bool {
        let labels = host.split(separator: ".", omittingEmptySubsequences: false)
        guard labels.count >= 2, let last = labels.last, last.count >= 2, last.allSatisfy(\.isLetter) else { return false }
        return labels.allSatisfy { label in
            !label.isEmpty && !label.hasPrefix("-") && !label.hasSuffix("-") && label.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" }
        }
    }

    /// What the address field shows for a page: its address, or nothing for an empty tab.
    public static func shown(_ url: URL?) -> String {
        guard let url, url.absoluteString != "about:blank" else { return "" }
        return url.absoluteString
    }

    /// A tab's name when its page has none: the site.
    public static func name(_ url: URL?) -> String {
        guard let host = url?.host, !host.isEmpty else { return "" }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    // MARK: Tabs kept between launches

    /// How many tabs are brought back at most.
    public static let mostTabs = 30

    /// What is remembered of the open tabs: their web addresses, in order, and which one is in
    /// front. Only addresses: nothing of what a page shows.
    public struct Kept: Equatable, Sendable {
        public var addresses: [String] = []
        public var front = 0
    }

    public static func kept(addresses: [URL?], front: Int) -> Kept {
        var kept = Kept()
        for (index, url) in addresses.enumerated() {
            guard let url, web(url.absoluteString) != nil, kept.addresses.count < mostTabs else { continue }
            if index == front { kept.front = kept.addresses.count }
            kept.addresses.append(url.absoluteString)
        }
        return kept
    }

    /// The tabs to bring back from what was stored (addresses, front); anything else stored
    /// there is dropped.
    public static func restored(addresses: Any?, front: Any?) -> (urls: [URL], front: Int) {
        let urls = ((addresses as? [String]) ?? []).compactMap(web).prefix(mostTabs)
        let index = (front as? Int) ?? 0
        return (Array(urls), urls.indices.contains(index) ? index : 0)
    }
}
