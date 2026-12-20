import Foundation

/// A well-known site a link goes to: its name, logo and brand colour.
struct LinkSite: Equatable, Sendable {
    /// Key of the logo in `SiteLogos.paths`, or of the letter badge for sites without one.
    let id: String
    let name: String
    /// Other names search finds the site by ("twitter" for X).
    var otherNames: [String] = []
    /// The brand colour, 0xRRGGBB.
    let color: UInt32
    /// Black logos (X, GitHub…) are drawn in the text colour, so they show in dark mode.
    var monochrome = false
    /// Sites without a free logo (LinkedIn, Amazon, Slack) show these letters in the brand colour.
    var badge: String? = nil
}

/// What a link to a known site points at: "@user · Post", "apple/swift · PR #12".
struct LinkInfo: Equatable, Sendable {
    let site: LinkSite
    /// The formatted title for the list, or nil when the link says nothing more than the site.
    let heading: String?
    /// The kind of page ("Post", "Profile"), for the detail's Page row.
    let page: String?

    /// The text search reads besides the address: the site's names and the formatted title.
    var searchText: String {
        ([site.name] + site.otherNames + [heading].compactMap { $0 }).joined(separator: "\n")
    }
}

extension LinkInfo {
    /// The site and title of a link, or nil for sites Trove does not know.
    static func of(_ url: URL) -> LinkInfo? {
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
              var host = url.host()?.lowercased() else { return nil }
        for prefix in ["www.", "m.", "mobile."] where host.hasPrefix(prefix) { host.removeFirst(prefix.count) }
        let path = url.pathComponents.filter { $0 != "/" && !$0.isEmpty }
        let query = Dictionary(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?
            .compactMap { item in item.value.map { (item.name, $0) } } ?? [], uniquingKeysWith: { first, _ in first })
        return LinkParser(host: host, path: path, query: query).info
    }
}

/// The rules for each site. `host` is lower-case, without "www.", "m." or "mobile.".
struct LinkParser {
    let host: String
    let path: [String]
    let query: [String: String]

    func on(_ domains: String...) -> Bool {
        domains.contains { host == $0 || host.hasSuffix("." + $0) }
    }

    func part(_ index: Int) -> String? { path.indices.contains(index) ? path[index] : nil }

    var info: LinkInfo? {
        if on("x.com", "twitter.com") { return x }
        if on("instagram.com") { return instagram }
        if on("threads.net", "threads.com") { return threads }
        if on("linkedin.com") { return linkedIn }
        if on("youtube.com", "youtu.be") { return youTube }
        if on("tiktok.com") { return tikTok }
        if on("facebook.com", "fb.com", "fb.watch") { return facebook }
        if on("github.com") { return gitHub }
        if host == "gist.github.com" { return LinkInfo(site: Sites.github, heading: part(0).map { "@" + $0 }, page: L("Gist")) }
        if on("reddit.com", "redd.it") { return reddit }
        if host.hasSuffix("wikipedia.org") { return wikipedia }
        if isGoogleMaps { return googleMaps }
        if host == "docs.google.com" { return googleDocs }
        if host == "drive.google.com" { return googleDrive }
        if on("spotify.com", "spotify.link") { return spotify }
        if on("notion.so", "notion.site", "notion.com") { return notion }
        if on("figma.com") { return figma }
        if on("medium.com") { return medium }
        if on("stackoverflow.com") { return stackOverflow }
        if on("wa.me", "whatsapp.com") { return whatsApp }
        if on("t.me", "telegram.me", "telegram.org") { return telegram }
        if on("discord.gg", "discord.com", "discordapp.com") { return discord }
        if on("zoom.us") { return zoom }
        if host.contains("pinterest.") || host == "pin.it" { return pinterest }
        if on("twitch.tv") { return twitch }
        if on("bsky.app") { return bluesky }
        if on("mastodon.social", "mastodon.online", "mstdn.social") { return mastodon }
        if isAmazon { return amazon }
        if on("slack.com") { return slack }
        return nil
    }

    // MARK: Social

    private var x: LinkInfo {
        let reserved: Set = ["home", "explore", "search", "i", "settings", "messages", "notifications", "compose", "login", "intent", "share"]
        let site = Sites.x
        if part(0) == "hashtag", let tag = part(1) { return LinkInfo(site: site, heading: "#" + tag, page: L("Hashtag")) }
        guard let user = part(0), !reserved.contains(user.lowercased()) else {
            if part(0) == "search", let q = query["q"] { return LinkInfo(site: site, heading: "“\(q)”", page: L("Search results")) }
            return LinkInfo(site: site, heading: nil, page: nil)
        }
        if part(1) == "status" { return LinkInfo(site: site, heading: "@\(user) · " + L("Post"), page: L("Post")) }
        return LinkInfo(site: site, heading: "@" + user, page: L("Profile"))
    }

    private var instagram: LinkInfo {
        let site = Sites.instagram
        let kinds = ["p": L("Post"), "reel": L("Reel"), "reels": L("Reel"), "tv": L("Video")]
        if let first = part(0), let kind = kinds[first] { return LinkInfo(site: site, heading: kind, page: kind) }
        if part(0) == "stories", let user = part(1) { return LinkInfo(site: site, heading: "@\(user) · " + L("Story"), page: L("Story")) }
        let reserved: Set = ["explore", "accounts", "direct", "about", "legal", "developer"]
        guard let user = part(0), !reserved.contains(user) else { return LinkInfo(site: site, heading: nil, page: nil) }
        if let second = part(1), let kind = kinds[second] { return LinkInfo(site: site, heading: "@\(user) · " + kind, page: kind) }
        return LinkInfo(site: site, heading: "@" + user, page: L("Profile"))
    }

    private var threads: LinkInfo { handlePost(Sites.threads, handle: part(0), post: part(1) == "post") }

    private var tikTok: LinkInfo {
        if host.hasPrefix("vm.") || host.hasPrefix("vt.") { return LinkInfo(site: Sites.tiktok, heading: L("Video"), page: L("Video")) }
        guard let first = part(0), first.hasPrefix("@") else { return LinkInfo(site: Sites.tiktok, heading: nil, page: nil) }
        if part(1) == "video" { return LinkInfo(site: Sites.tiktok, heading: "\(first) · " + L("Video"), page: L("Video")) }
        return LinkInfo(site: Sites.tiktok, heading: first, page: L("Profile"))
    }

    private var bluesky: LinkInfo {
        guard part(0) == "profile", let handle = part(1) else { return LinkInfo(site: Sites.bluesky, heading: nil, page: nil) }
        return handlePost(Sites.bluesky, handle: "@" + handle, post: part(2) == "post")
    }

    private var mastodon: LinkInfo { handlePost(Sites.mastodon, handle: part(0), post: part(1) != nil) }

    /// "@user" for a profile, "@user · Post" for one of its posts.
    private func handlePost(_ site: LinkSite, handle: String?, post: Bool) -> LinkInfo {
        guard let handle, handle.hasPrefix("@") else { return LinkInfo(site: site, heading: nil, page: nil) }
        return post ? LinkInfo(site: site, heading: "\(handle) · " + L("Post"), page: L("Post"))
                    : LinkInfo(site: site, heading: handle, page: L("Profile"))
    }

    private var linkedIn: LinkInfo {
        let site = Sites.linkedin
        switch part(0) {
        case "in": return LinkInfo(site: site, heading: part(1).map { Self.personName($0) }, page: L("Profile"))
        case "company": return LinkInfo(site: site, heading: part(1).map { Self.words($0, capitalized: true) }, page: L("Company"))
        case "school": return LinkInfo(site: site, heading: part(1).map { Self.words($0, capitalized: true) }, page: L("School"))
        case "posts":
            // "jane-doe-12ab_some-words-activity-71234…": the author comes before the underscore.
            let author = part(1)?.split(separator: "_").first.map { Self.personName(String($0)) }
            return LinkInfo(site: site, heading: author.map { "\($0) · " + L("Post") } ?? L("Post"), page: L("Post"))
        case "feed": return LinkInfo(site: site, heading: part(1) == "update" ? L("Post") : nil, page: part(1) == "update" ? L("Post") : nil)
        case "jobs": return LinkInfo(site: site, heading: L("Job"), page: L("Job"))
        case "pulse": return LinkInfo(site: site, heading: part(1).map { Self.sentence(Self.dropTrailingID($0)) }, page: L("Article"))
        default: return LinkInfo(site: site, heading: nil, page: nil)
        }
    }

    private var facebook: LinkInfo {
        let site = Sites.facebook
        if host == "fb.watch" || part(0) == "watch" { return LinkInfo(site: site, heading: L("Video"), page: L("Video")) }
        switch part(0) {
        case "groups": return LinkInfo(site: site, heading: L("Group"), page: L("Group"))
        case "events": return LinkInfo(site: site, heading: L("Event"), page: L("Event"))
        case "share", "story.php", "permalink.php", "photo.php", "photo": return LinkInfo(site: site, heading: L("Post"), page: L("Post"))
        case nil, "profile.php", "login", "home.php", "marketplace": return LinkInfo(site: site, heading: nil, page: nil)
        case let name?:
            let page = part(1) == "posts" || part(1) == "videos" ? L("Post") : L("Page")
            return LinkInfo(site: site, heading: page == L("Post") ? "\(name) · " + page : name, page: page)
        }
    }

    private var reddit: LinkInfo {
        let site = Sites.reddit
        if host == "redd.it" { return LinkInfo(site: site, heading: L("Post"), page: L("Post")) }
        switch part(0) {
        case "r":
            guard let sub = part(1) else { break }
            if part(2) == "comments" || part(2) == "s" {
                let title = part(4).map { " · " + Self.sentence($0) } ?? ""
                return LinkInfo(site: site, heading: "r/\(sub)" + title, page: L("Post"))
            }
            return LinkInfo(site: site, heading: "r/" + sub, page: L("Community"))
        case "u", "user":
            if let user = part(1) { return LinkInfo(site: site, heading: "u/" + user, page: L("Profile")) }
        default: break
        }
        return LinkInfo(site: site, heading: nil, page: nil)
    }

    private var pinterest: LinkInfo {
        let site = Sites.pinterest
        if host == "pin.it" || part(0) == "pin" { return LinkInfo(site: site, heading: "Pin", page: "Pin") }
        let reserved: Set = ["search", "ideas", "today", "settings", "business"]
        guard let user = part(0), !reserved.contains(user) else { return LinkInfo(site: site, heading: nil, page: nil) }
        if let board = part(1) { return LinkInfo(site: site, heading: "\(user)/\(board)", page: L("Board")) }
        return LinkInfo(site: site, heading: user, page: L("Profile"))
    }

    private var twitch: LinkInfo {
        let site = Sites.twitch
        if host.hasPrefix("clips.") { return LinkInfo(site: site, heading: L("Clip"), page: L("Clip")) }
        if part(0) == "videos" { return LinkInfo(site: site, heading: L("Video"), page: L("Video")) }
        let reserved: Set = ["directory", "search", "settings", "downloads", "p", "jobs"]
        guard let channel = part(0), !reserved.contains(channel) else { return LinkInfo(site: site, heading: nil, page: nil) }
        if part(1) == "clip" { return LinkInfo(site: site, heading: "\(channel) · " + L("Clip"), page: L("Clip")) }
        if part(1) == "videos" || part(1) == "video" { return LinkInfo(site: site, heading: "\(channel) · " + L("Video"), page: L("Video")) }
        return LinkInfo(site: site, heading: channel, page: L("Channel"))
    }

    // MARK: Video and music

    private var youTube: LinkInfo {
        let site = Sites.youtube
        let time = query["t"].flatMap(Self.timestamp).map { " · " + $0 } ?? ""
        if host == "youtu.be" { return LinkInfo(site: site, heading: L("Video") + time, page: L("Video")) }
        switch part(0) {
        case "watch": return LinkInfo(site: site, heading: (query["list"] != nil ? L("Video in a playlist") : L("Video")) + time, page: L("Video"))
        case "shorts": return LinkInfo(site: site, heading: L("Shorts"), page: L("Shorts"))
        case "live": return LinkInfo(site: site, heading: L("Live stream") + time, page: L("Live stream"))
        case "playlist": return LinkInfo(site: site, heading: L("Playlist"), page: L("Playlist"))
        case "results": return LinkInfo(site: site, heading: query["search_query"].map { "“\($0)”" }, page: L("Search results"))
        case let first? where first.hasPrefix("@"): return LinkInfo(site: site, heading: first, page: L("Channel"))
        case "c", "user": return LinkInfo(site: site, heading: part(1), page: L("Channel"))
        default: return LinkInfo(site: site, heading: nil, page: nil)
        }
    }

    private var spotify: LinkInfo {
        let site = Sites.spotify
        // open.spotify.com/intl-tr/track/…
        let rest = part(0)?.hasPrefix("intl-") == true ? Array(path.dropFirst()) : path
        let kinds = ["track": L("Song"), "album": L("Album"), "playlist": L("Playlist"), "artist": L("Artist"),
                     "episode": L("Episode"), "show": L("Podcast")]
        guard let kind = rest.first.flatMap({ kinds[$0] }) else { return LinkInfo(site: site, heading: nil, page: nil) }
        return LinkInfo(site: site, heading: kind, page: kind)
    }

    // MARK: Work and code

    private var gitHub: LinkInfo {
        let site = Sites.github
        let reserved: Set = ["settings", "notifications", "explore", "marketplace", "topics", "login", "features", "pulls",
                             "issues", "search", "sponsors", "orgs", "codespaces", "new", "trending", "collections"]
        guard let owner = part(0), !reserved.contains(owner) else { return LinkInfo(site: site, heading: nil, page: nil) }
        guard let repo = part(1) else { return LinkInfo(site: site, heading: owner, page: L("Profile")) }
        let name = "\(owner)/\(repo)"
        switch part(2) {
        case "pull":
            if let n = part(3) { return LinkInfo(site: site, heading: "\(name) · PR #\(n)", page: L("Pull request")) }
        case "issues":
            if let n = part(3) { return LinkInfo(site: site, heading: "\(name) · " + L("Issue") + " #\(n)", page: L("Issue")) }
        case "discussions":
            if let n = part(3) { return LinkInfo(site: site, heading: "\(name) · #\(n)", page: L("Discussion")) }
        case "commit":
            if let sha = part(3) { return LinkInfo(site: site, heading: "\(name) · \(sha.prefix(7))", page: L("Commit")) }
        case "releases":
            if part(3) == "tag", let tag = part(4) { return LinkInfo(site: site, heading: "\(name) · \(tag)", page: L("Release")) }
            return LinkInfo(site: site, heading: name, page: L("Release"))
        case "blob", "tree":
            if let file = path.dropFirst(4).last { return LinkInfo(site: site, heading: "\(name) · \(file)", page: part(2) == "blob" ? L("File") : L("Folder")) }
        default: break
        }
        return LinkInfo(site: site, heading: name, page: L("Repository"))
    }

    private var googleDocs: LinkInfo {
        switch part(0) {
        case "document": LinkInfo(site: Sites.googleDocs, heading: L("Document"), page: L("Document"))
        case "spreadsheets": LinkInfo(site: Sites.googleSheets, heading: L("Spreadsheet"), page: L("Spreadsheet"))
        case "presentation": LinkInfo(site: Sites.googleSlides, heading: L("Presentation"), page: L("Presentation"))
        case "forms": LinkInfo(site: Sites.googleForms, heading: L("Form"), page: L("Form"))
        default: LinkInfo(site: Sites.googleDocs, heading: nil, page: nil)
        }
    }

    private var googleDrive: LinkInfo {
        let site = Sites.googleDrive
        if path.contains("folders") { return LinkInfo(site: site, heading: L("Folder"), page: L("Folder")) }
        if part(0) == "file" || part(0) == "open" { return LinkInfo(site: site, heading: L("File"), page: L("File")) }
        return LinkInfo(site: site, heading: nil, page: nil)
    }

    private var notion: LinkInfo {
        // "Meeting-Notes-0a1b2c…" (the id is 32 hex digits at the end).
        guard let last = path.last else { return LinkInfo(site: Sites.notion, heading: nil, page: nil) }
        let title = Self.dropTrailingID(last)
        return LinkInfo(site: Sites.notion, heading: title.isEmpty ? nil : Self.words(title), page: L("Page"))
    }

    private var figma: LinkInfo {
        let site = Sites.figma
        let kinds = ["file": L("Design"), "design": L("Design"), "board": L("FigJam board"), "proto": L("Prototype"), "slides": L("Presentation")]
        guard let kind = part(0).flatMap({ kinds[$0] }) else { return LinkInfo(site: site, heading: nil, page: nil) }
        return LinkInfo(site: site, heading: part(2).map { Self.words($0) } ?? kind, page: kind)
    }

    private var medium: LinkInfo {
        let site = Sites.medium
        guard let last = path.last else { return LinkInfo(site: site, heading: nil, page: nil) }
        if path.count == 1, last.hasPrefix("@") { return LinkInfo(site: site, heading: last, page: L("Profile")) }
        return LinkInfo(site: site, heading: Self.sentence(Self.dropTrailingID(last)), page: L("Article"))
    }

    private var stackOverflow: LinkInfo {
        let site = Sites.stackOverflow
        guard part(0) == "questions" || part(0) == "q" else { return LinkInfo(site: site, heading: nil, page: nil) }
        return LinkInfo(site: site, heading: part(2).map { Self.sentence($0) } ?? L("Question"), page: L("Question"))
    }

    private var slack: LinkInfo {
        let team = host.split(separator: ".").first.map(String.init).flatMap { $0 == "slack" || $0 == "app" ? nil : $0 }
        let message = part(0) == "archives" && part(2) != nil
        let page = message ? L("Message") : (part(0) == "archives" ? L("Channel") : nil)
        let title = [team, page].compactMap { $0 }.joined(separator: " · ")
        return LinkInfo(site: Sites.slack, heading: title.isEmpty ? nil : title, page: page)
    }

    // MARK: Messages and meetings

    private var whatsApp: LinkInfo {
        let site = Sites.whatsapp
        if host == "chat.whatsapp.com" { return LinkInfo(site: site, heading: L("Group invite"), page: L("Group invite")) }
        let number = host == "wa.me" ? part(0) : query["phone"]
        guard let number, number.allSatisfy(\.isNumber) else { return LinkInfo(site: site, heading: nil, page: nil) }
        return LinkInfo(site: site, heading: "+\(number) · " + L("Chat"), page: L("Chat"))
    }

    private var telegram: LinkInfo {
        let site = Sites.telegram
        guard let name = part(0) else { return LinkInfo(site: site, heading: nil, page: nil) }
        if name.hasPrefix("+") || name == "joinchat" { return LinkInfo(site: site, heading: L("Invite"), page: L("Invite")) }
        if part(1) != nil { return LinkInfo(site: site, heading: "@\(name) · " + L("Post"), page: L("Post")) }
        return LinkInfo(site: site, heading: "@" + name, page: L("Chat"))
    }

    private var discord: LinkInfo {
        let site = Sites.discord
        if host == "discord.gg" || part(0) == "invite" { return LinkInfo(site: site, heading: L("Invite"), page: L("Invite")) }
        if part(0) == "channels" {
            let page = path.count >= 4 ? L("Message") : L("Channel")
            return LinkInfo(site: site, heading: page, page: page)
        }
        return LinkInfo(site: site, heading: nil, page: nil)
    }

    private var zoom: LinkInfo {
        let site = Sites.zoom
        guard part(0) == "j" || part(0) == "my" || part(0) == "w" else { return LinkInfo(site: site, heading: nil, page: nil) }
        // 10 or 11 digits, shown the way Zoom writes them: "123 4567 8901".
        if let id = part(1), id.allSatisfy(\.isNumber), id.count >= 9 {
            let digits = Array(id)
            let groups = [String(digits[0..<3]), String(digits[3..<(digits.count - 4)]), String(digits[(digits.count - 4)...])]
            return LinkInfo(site: site, heading: L("Meeting") + " " + groups.joined(separator: " "), page: L("Meeting"))
        }
        return LinkInfo(site: site, heading: L("Meeting"), page: L("Meeting"))
    }

    // MARK: Reference and shopping

    private var wikipedia: LinkInfo {
        let site = Sites.wikipedia
        let language = host.split(separator: ".").first.map(String.init).flatMap { $0 == "wikipedia" ? nil : $0.uppercased() }
        guard part(0) == "wiki", let article = part(1) else { return LinkInfo(site: site, heading: nil, page: nil) }
        let page = language.map { L("Article") + " · " + $0 } ?? L("Article")
        return LinkInfo(site: site, heading: article.replacingOccurrences(of: "_", with: " "), page: page)
    }

    private var isGoogleMaps: Bool {
        host == "maps.app.goo.gl" || host == "maps.google.com" || (host == "goo.gl" && part(0) == "maps")
            || (host.hasPrefix("google.") && part(0) == "maps")
    }

    private var googleMaps: LinkInfo {
        let site = Sites.googleMaps
        if let index = path.firstIndex(of: "place"), path.indices.contains(index + 1) {
            let name = path[index + 1].replacingOccurrences(of: "+", with: " ")
            return LinkInfo(site: site, heading: name, page: L("Place"))
        }
        if let q = query["q"] ?? query["query"] { return LinkInfo(site: site, heading: q, page: L("Place")) }
        if path.contains("dir") { return LinkInfo(site: site, heading: L("Directions"), page: L("Directions")) }
        return LinkInfo(site: site, heading: L("Map"), page: L("Map"))
    }

    private var isAmazon: Bool {
        host == "amzn.to" || host == "amzn.eu" || host == "a.co" || host.hasPrefix("amazon.") || host.hasPrefix("smile.amazon.")
    }

    private var amazon: LinkInfo {
        let site = Sites.amazon
        // amazon.com/Some-Product-Name/dp/B0…
        if let index = path.firstIndex(where: { $0 == "dp" || $0 == "gp" }) {
            let name = index > 0 ? Self.words(path[index - 1]) : L("Product")
            return LinkInfo(site: site, heading: name, page: L("Product"))
        }
        if host == "amzn.to" || host == "amzn.eu" || host == "a.co" { return LinkInfo(site: site, heading: L("Product"), page: L("Product")) }
        return LinkInfo(site: site, heading: nil, page: nil)
    }

    // MARK: Text helpers

    /// "jane-doe-12ab34" → "Jane Doe": LinkedIn adds a code with digits to taken names.
    static func personName(_ slug: String) -> String {
        var parts = slug.split(separator: "-").map(String.init)
        if parts.count > 1, let last = parts.last, last.contains(where: \.isNumber) { parts.removeLast() }
        return parts.map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: " ")
    }

    /// "best_clipboard-manager" → "Best clipboard manager".
    static func sentence(_ slug: String) -> String {
        let text = words(slug)
        return text.prefix(1).uppercased() + text.dropFirst()
    }

    /// Hyphens and underscores to spaces; with `capitalized`, each word starts with a capital.
    static func words(_ slug: String, capitalized: Bool = false) -> String {
        let parts = slug.split(whereSeparator: { $0 == "-" || $0 == "_" || $0 == "+" }).map(String.init)
        return (capitalized ? parts.map { $0.prefix(1).uppercased() + $0.dropFirst() } : parts).joined(separator: " ")
    }

    /// "Meeting-Notes-0a1b2c3d…" → "Meeting-Notes": drops a last part that is a long id
    /// (hex or digits, Medium's 12 characters, Notion's 32).
    static func dropTrailingID(_ slug: String) -> String {
        var parts = slug.split(separator: "-", omittingEmptySubsequences: false)
        if parts.count > 1, let last = parts.last, last.count >= 8,
           last.allSatisfy({ $0.isHexDigit }) || last.allSatisfy(\.isNumber) {
            parts.removeLast()
        } else if parts.count == 1, slug.count == 32, slug.allSatisfy(\.isHexDigit) {
            return ""
        }
        return parts.joined(separator: "-")
    }

    /// YouTube's t parameter ("42", "90s", "1m30s", "1h2m3s") as "0:42", "1:30", "1:02:03".
    static func timestamp(_ value: String) -> String? {
        var seconds = 0
        if let plain = Int(value) {
            seconds = plain
        } else {
            var number = ""
            for c in value {
                if c.isNumber { number.append(c); continue }
                guard let n = Int(number) else { return nil }
                switch c {
                case "h": seconds += n * 3600
                case "m": seconds += n * 60
                case "s": seconds += n
                default: return nil
                }
                number = ""
            }
            guard number.isEmpty else { return nil }
        }
        guard seconds > 0 else { return nil }
        let h = seconds / 3600, m = seconds / 60 % 60, s = seconds % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }
}

/// The sites Trove knows. Names are brand names and stay in English.
enum Sites {
    static let x = LinkSite(id: "x", name: "X", otherNames: ["Twitter"], color: 0x000000, monochrome: true)
    static let instagram = LinkSite(id: "instagram", name: "Instagram", color: 0xFF0069)
    static let threads = LinkSite(id: "threads", name: "Threads", color: 0x000000, monochrome: true)
    static let facebook = LinkSite(id: "facebook", name: "Facebook", color: 0x0866FF)
    static let linkedin = LinkSite(id: "linkedin", name: "LinkedIn", color: 0x0A66C2, badge: "in")
    static let youtube = LinkSite(id: "youtube", name: "YouTube", color: 0xFF0000)
    static let tiktok = LinkSite(id: "tiktok", name: "TikTok", color: 0x000000, monochrome: true)
    static let github = LinkSite(id: "github", name: "GitHub", color: 0x181717, monochrome: true)
    static let reddit = LinkSite(id: "reddit", name: "Reddit", color: 0xFF4500)
    static let wikipedia = LinkSite(id: "wikipedia", name: "Wikipedia", otherNames: ["Vikipedi"], color: 0x000000, monochrome: true)
    static let googleMaps = LinkSite(id: "googlemaps", name: "Google Maps", otherNames: ["Haritalar"], color: 0x4285F4)
    static let googleDocs = LinkSite(id: "googledocs", name: "Google Docs", otherNames: ["Dokümanlar"], color: 0x4285F4)
    static let googleSheets = LinkSite(id: "googlesheets", name: "Google Sheets", otherNames: ["E-Tablolar"], color: 0x34A853)
    static let googleSlides = LinkSite(id: "googleslides", name: "Google Slides", otherNames: ["Slaytlar"], color: 0xFBBC04)
    static let googleForms = LinkSite(id: "googleforms", name: "Google Forms", otherNames: ["Formlar"], color: 0x7248B9)
    static let googleDrive = LinkSite(id: "googledrive", name: "Google Drive", color: 0x4285F4)
    static let spotify = LinkSite(id: "spotify", name: "Spotify", color: 0x1ED760)
    static let notion = LinkSite(id: "notion", name: "Notion", color: 0x000000, monochrome: true)
    static let figma = LinkSite(id: "figma", name: "Figma", color: 0xF24E1E)
    static let medium = LinkSite(id: "medium", name: "Medium", color: 0x000000, monochrome: true)
    static let stackOverflow = LinkSite(id: "stackoverflow", name: "Stack Overflow", color: 0xF58025)
    static let whatsapp = LinkSite(id: "whatsapp", name: "WhatsApp", color: 0x25D366)
    static let telegram = LinkSite(id: "telegram", name: "Telegram", color: 0x26A5E4)
    static let discord = LinkSite(id: "discord", name: "Discord", color: 0x5865F2)
    static let zoom = LinkSite(id: "zoom", name: "Zoom", color: 0x0B5CFF)
    static let pinterest = LinkSite(id: "pinterest", name: "Pinterest", color: 0xBD081C)
    static let twitch = LinkSite(id: "twitch", name: "Twitch", color: 0x9146FF)
    static let bluesky = LinkSite(id: "bluesky", name: "Bluesky", color: 0x1185FE)
    static let mastodon = LinkSite(id: "mastodon", name: "Mastodon", color: 0x6364FF)
    static let amazon = LinkSite(id: "amazon", name: "Amazon", color: 0xFF9900, badge: "a")
    static let slack = LinkSite(id: "slack", name: "Slack", color: 0xE01E5A, badge: "#")
}
