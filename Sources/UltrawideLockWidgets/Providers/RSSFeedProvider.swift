import Foundation

struct RSSHeadline: Identifiable, Equatable {
    var id: String { link.isEmpty ? title : link }
    let title: String
    let link: String
    let pubDate: String
}

/// Lightweight native XMLParser RSS 2.0 + Atom feed client (zero external dependencies).
@MainActor
final class RSSFeedProvider: ObservableObject {
    @Published var headlinesByURL: [String: [RSSHeadline]] = [:]
    @Published var errorsByURL: [String: String] = [:]

    static let presets: [(name: String, url: String)] = [
        ("Hacker News", "https://hnrss.org/frontpage"),
        ("MacRumors", "https://feeds.macrumors.com/MacRumors-All"),
        ("Ars Technica", "https://feeds.arstechnica.com/arstechnica/index"),
        ("BBC World", "https://feeds.bbci.co.uk/news/world/rss.xml"),
        ("The Verge", "https://www.theverge.com/rss/index.xml")
    ]

    func refresh(urlString: String, maxItems: Int = 6) async {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed) else {
            errorsByURL[trimmed] = "Invalid RSS URL"
            return
        }

        do {
            var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 12)
            req.setValue("LockWidgetsStudio/3.0", forHTTPHeaderField: "User-Agent")
            let (data, resp) = try await URLSession.shared.data(for: req)
            guard let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                throw URLError(.badServerResponse)
            }

            let parsed = FeedXMLDelegate.parse(data: data, limit: max(1, maxItems))
            headlinesByURL[trimmed] = parsed
            errorsByURL[trimmed] = nil
        } catch {
            errorsByURL[trimmed] = "Feed unavailable"
        }
    }

    nonisolated static func parseFeed(data: Data, maxItems: Int = 6) -> [RSSHeadline] {
        FeedXMLDelegate.parse(data: data, limit: max(1, maxItems))
    }

    private final class FeedXMLDelegate: NSObject, XMLParserDelegate {
        private var items: [RSSHeadline] = []
        private let limit: Int

        private var inItem = false
        private var currentTag = ""
        private var curTitle = ""
        private var curLink = ""
        private var curDate = ""

        init(limit: Int) { self.limit = limit }

        static func parse(data: Data, limit: Int) -> [RSSHeadline] {
            let parser = XMLParser(data: data)
            let delegate = FeedXMLDelegate(limit: limit)
            parser.delegate = delegate
            parser.parse()
            return delegate.items
        }

        func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
            let tag = elementName.lowercased()
            currentTag = tag
            if tag == "item" || tag == "entry" {
                inItem = true
                curTitle = ""
                curLink = ""
                curDate = ""
            } else if inItem && tag == "link", let href = attributeDict["href"], !href.isEmpty {
                curLink = href
            }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            guard inItem else { return }
            switch currentTag {
            case "title": curTitle += string
            case "link": if curLink.isEmpty { curLink += string }
            case "pubdate", "updated", "published": curDate += string
            default: break
            }
        }

        func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
            let tag = elementName.lowercased()
            if (tag == "item" || tag == "entry") && inItem {
                inItem = false
                let t = curTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                    .replacingOccurrences(of: "&amp;", with: "&")
                    .replacingOccurrences(of: "&quot;", with: "\"")
                    .replacingOccurrences(of: "&#39;", with: "'")
                let l = curLink.trimmingCharacters(in: .whitespacesAndNewlines)
                let d = curDate.trimmingCharacters(in: .whitespacesAndNewlines)
                if !t.isEmpty && items.count < limit {
                    items.append(RSSHeadline(title: t, link: l, pubDate: d))
                }
            }
            currentTag = ""
        }
    }
}
