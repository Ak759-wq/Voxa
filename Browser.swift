import Foundation

enum SearchSite:String,CaseIterable {
    case youtube = "www.youtube.com", google = "www.google.com", github = "github.com", wiki = "www.wikipedia.org"
    static let aliases:[(String,SearchSite)] = [
        ("youtube",.youtube),("you tube",.youtube),("yt",.youtube),("y t",.youtube),
        ("google",.google),("github",.github),("git hub",.github),("wikipedia",.wiki)
    ]
    func address(_ query:String) throws -> URL {
        let base:String
        switch self {
        case .youtube: base = "https://www.youtube.com/results?search_query="
        case .google: base = "https://www.google.com/search?q="
        case .github: base = "https://github.com/search?q="
        case .wiki: base = "https://en.wikipedia.org/wiki/Special:Search?search="
        }
        let safe = CharacterSet.alphanumerics.union(CharacterSet(charactersIn:"-_.~"))
        guard !query.isEmpty, query.count <= 300, !Policy.privateText(query),
              query.rangeOfCharacter(from:.controlCharacters) == nil,
              query.range(of:#"\bthen\b|\band (open|send|type|delete|click|buy|pay|close|quit|play|download)\b"#,options:.regularExpression) == nil,
              let encoded = query.addingPercentEncoding(withAllowedCharacters:safe),
              let result = URL(string:base+encoded) else {
            throw Issue("Use one short, non-sensitive search at a time.")
        }
        return result
    }
}

struct BrowserContext {
    private var lastBrowser:(QuickApp, TimeInterval)?
    private var lastResults:WebLaunch?
    private var lastSite:(SearchSite,TimeInterval)?
    static let browsers:[(String,QuickApp)] = [("google chrome",.chrome),("chrome",.chrome),("safari",.safari),("firefox",.firefox)]
    mutating func record(_ step:AppStep, at time:TimeInterval) {
        guard Self.browsers.contains(where:{$0.1 == step.app}) else { lastSite = nil; return }
        if step.operation == .quit || step.operation == .hide {
            if lastBrowser?.0 == step.app { self = BrowserContext() }
            return
        }
        if step.app != lastBrowser?.0 { lastSite = nil }
        lastBrowser = (step.app,time)
    }
    mutating func record(_ web:WebLaunch, at time:TimeInterval) {
        lastResults = web.site == SearchSite.youtube.rawValue && web.searchURL?.path == "/results" ? web : nil
        lastBrowser = web.browser.map { ($0,time) }
        lastSite = SearchSite(rawValue:web.site).map { ($0,time) }
    }
    func hasYouTube(at now:TimeInterval) -> Bool {
        guard let (site,time) = lastSite else { return false }
        return site == .youtube && now >= time && now - time < 90
    }
    func hasRecentResults(at now:TimeInterval) -> Bool { hasYouTube(at:now) && lastResults != nil }
    func resolve(_ text:String, at now:TimeInterval, foreground:QuickApp? = nil) throws -> WebLaunch? {
        let current = lastBrowser.flatMap { now >= $0.1 && now-$0.1 < 180 ? $0.0 : nil }
        let source = lastSite.flatMap { now >= $0.1 && now-$0.1 < 90 ? $0.0 : nil }
        var browser = current ?? (Self.browsers.contains { $0.1 == foreground } ? foreground : nil)
        var words = Intent.normalized(text.lowercased().trimmingCharacters(in:.whitespacesAndNewlines.union(.init(charactersIn:" .?!"))))
        for prefix in ["and then ","then ","now "] where words.hasPrefix(prefix) { words.removeFirst(prefix.count) }
        if let home = WebLaunch.parse(words,recent:browser) { return home }
        for (alias,app) in Self.browsers {
            for start in ["open ","launch ","start "] {
                for join in [" and then "," then "," and ",". ", " "] {
                    let prefix = start + alias + join
                    if words.hasPrefix(prefix) {
                        let rest = String(words.dropFirst(prefix.count))
                        if rest.hasPrefix("play ") || rest.hasPrefix("search ") || rest.hasPrefix("go to ") || rest.hasPrefix("visit ") {
                            words = rest; browser = app
                        }
                    }
                }
            }
            for pre in ["in ","on ","using "] where words.hasPrefix(pre+alias+" ") {
                words.removeFirst(pre.count+alias.count+1); browser = app
            }
            for pre in [" in "," on "," using "," with "] where words.hasSuffix(pre+alias) {
                words.removeLast(pre.count+alias.count); browser = app
            }
        }
        if let home = WebLaunch.parse(words,recent:browser) { return home }
        var site:SearchSite?
        var first = false
        // An explicit site can come before the verb, after it or after the query.
        outer: for (alias,engine) in SearchSite.aliases {
            for lead in ["on ","in ","on the ","","open "] {
                for join in [" and then "," and "," then ",". "," "] {
                    let prefix = lead + alias + join
                    guard words.hasPrefix(prefix) else { continue }
                    let tail = String(words.dropFirst(prefix.count))
                    if ["search ","find ","look up ","play ","open the first "].contains(where:tail.hasPrefix) {
                        words = tail; site = engine; break outer
                    }
                }
            }
        }
        for (alias,engine) in SearchSite.aliases where engine == .youtube {
            for ending in [" on "+alias," in "+alias," on the "+alias] where words.hasSuffix(ending) {
                words.removeLast(ending.count); site = engine
            }
        }
        let ordinal = #"(?:open|play|click|start)(?: on)? (?:the )?(?:first|1st|top|number one)(?: video| vidoe| result| one| link| search result)?"#
        if words.range(of:"^"+ordinal+"$",options:.regularExpression) != nil || (words == "play it" && source == .youtube) {
            guard source == .youtube, var prior = lastResults, site == nil || site == .youtube else {
                throw Issue("Search YouTube for a topic first.")
            }
            prior.firstVideo = true
            prior.pageStep = .readResults
            prior.browser = browser
            return prior
        }
        if let suffix = words.range(of:"[. ]+(?:and then |then |and )?"+ordinal+"$",options:.regularExpression) {
            words.removeSubrange(suffix); first = true
        }
        if words.hasPrefix("search and play ") {
            words.removeFirst("search and play ".count); first = true
        } else if words.hasPrefix("play ") {
            words.removeFirst(5); first = true
        } else if words.hasPrefix("find "), site != nil || source == .youtube {
            words.removeFirst(5)
        } else if words.hasPrefix("search ") {
            words.removeFirst(7)
        } else if words.hasPrefix("look up ") {
            words.removeFirst(8)
        } else if words.hasPrefix("google ") {
            words.removeFirst(7); site = .google
        } else if words.hasPrefix("for "), source != nil {
            site = source
        } else if words == "search" {
            throw Issue("Say Search for followed by a topic.")
        } else { return nil }
        guard text.rangeOfCharacter(from:.controlCharacters) == nil else { throw Issue("Use a single line for search.") }
        for (alias,app) in Self.browsers {
            for pre in ["on ","in ","using ",""] where words.hasPrefix(pre+alias+" ") {
                words.removeFirst(pre.count+alias.count+1); browser = app
            }
        }
        if words.hasPrefix("on the youtube ") { words.removeFirst(7) }
        if words.hasPrefix("on the yt ") { words.removeFirst(7) }
        if words.hasPrefix("about ") { words.removeFirst(6) }
        if site == nil {
            match: for (alias,engine) in SearchSite.aliases {
                for pre in ["on ","in ",""] {
                    let key = pre + alias
                    if words == key || words.hasPrefix(key+" ") {
                        site = engine
                        words = String(words.dropFirst(key.count)).trimmingCharacters(in:.whitespaces)
                        break match
                    }
                }
                for suffix in [" on "+alias," in "+alias] where words.hasSuffix(suffix) {
                    site = engine; words.removeLast(suffix.count); break match
                }
            }
        }
        if (site == .youtube || (site == nil && source == .youtube)), words.hasSuffix(" and play it") {
            words.removeLast(" and play it".count); first = true
        }
        if first && (words.isEmpty || words == "for") { throw Issue("Name a video to play on YouTube.") }
        if let site, words.isEmpty || words == "for" { return WebLaunch(site:site.rawValue,browser:browser) }
        if words.hasPrefix("for ") { words.removeFirst(4) }
        guard !words.isEmpty, words != "for" else { throw Issue("Say Search for followed by a topic.") }
        let engine = site ?? (first ? .youtube : source ?? .google)
        if first && engine != .youtube { throw Issue("First video works with YouTube searches only.") }
        let reuse = source == .youtube && engine == .youtube && current == .chrome && browser == .chrome
        return WebLaunch(site:engine.rawValue,browser:browser,searchURL:try engine.address(words),firstVideo:first,
                         pageStep:reuse ? .replaceYouTube : .open)
    }
}

// Voice and typed input share this decision before a provider can be consulted.
enum LocalRoute {
    case pauseYouTube, checkScreen, resumeYouTube, checkYouTube, visibleLink(videoOnly:Bool), address(URL), pane(SettingsPane), web(WebLaunch), app(AppPlan), installed(String), other(Intent)
    static func resolve(_ raw:String, context:BrowserContext, recent:QuickApp?, now:TimeInterval,
                        foreground:QuickApp? = nil) throws -> LocalRoute {
        let text = raw.trimmingCharacters(in:.whitespacesAndNewlines)
        let phrase = Intent.normalized(text.lowercased().trimmingCharacters(in:CharacterSet(charactersIn:" .?!")))
        if ["check screen","check the screen","check my screen","what can you see"].contains(phrase) { return .checkScreen }
        if ["pause","pause it","pause video","pause this video","pause the video","pause youtube","pause youtube video","pause the youtube video","stop the video"].contains(phrase) { return .pauseYouTube }
        if ["resume","resume it","unpause","unpause the video","continue playing"].contains(phrase) { return .resumeYouTube }
        if ["check youtube","check you tube","check yt"].contains(phrase) { return .checkYouTube }
        if case .input(.type,let value) = Intent.parse(text) { return .other(.input(.type,value)) }
        if ["play it","play this","play the video","play this video","resume video","resume the video","resume playback"].contains(phrase) {
            if context.hasRecentResults(at:now), let results = try context.resolve("play it",at:now,foreground:foreground) {
                return .web(results)
            }
            return .resumeYouTube
        }
        let ordinal = #"^(?:(?:now|then|and then) )?(?:open|click|play|start|select|follow)(?: on)? (?:the )?(?:first|1st|top|number one) (link|result|search result|video|vidoe|one)(?: on (?:youtube|you tube|yt))?$"#
        if phrase.range(of:ordinal,options:.regularExpression) != nil {
            let video = phrase.contains("video") || phrase.contains("vidoe") || phrase.contains("play ") || phrase.contains("youtube") || phrase.contains(" yt")
            if !video { return .visibleLink(videoOnly:false) }
            if !context.hasRecentResults(at:now) {
                guard context.hasYouTube(at:now) || BrowserContext.browsers.contains(where:{$0.1 == foreground}) else {
                    throw Issue("Bring a YouTube page to the front and repeat the command.")
                }
                return .visibleLink(videoOnly:true)
            }
        }
        if let web = try context.resolve(text,at:now,foreground:foreground) { return .web(web) }
        if let pane = SettingsPane.resolve(phrase,inSettings:foreground == .settings || (foreground == nil && recent == .settings)) {
            return .pane(pane)
        }
        var command = text
        for prefix in ["and then ","then ","now "] where phrase.hasPrefix(prefix) {
            let rest = String(phrase.dropFirst(prefix.count))
            if SpokenApp.name(in:rest) != nil || AppStep(Intent.parse(rest)) != nil { command = rest }
        }
        if let app = try AppPlan.local(command,recent:recent) { return .app(app) }
        let intent = Intent.parse(command)
        if case .ask = intent, let url = try LinkAddress.parse(text) { return .address(url) }
        if case .ask = intent, let name = SpokenApp.name(in:command) { return .installed(name) }
        return .other(intent)
    }
}

// Only inspect links inside the requested results page. Rebuild the destination
// from an 11-character ID so page-controlled redirects and tracking are discarded.
enum YouTubeLink {
    private static func components(_ url:URL, path:String) -> [URLQueryItem]? {
        guard let parts = URLComponents(url:url,resolvingAgainstBaseURL:false),
              parts.scheme == "https", ["www.youtube.com","youtube.com","m.youtube.com"].contains(parts.host ?? ""),
              parts.user == nil, parts.password == nil, parts.port == nil, parts.path == path else { return nil }
        return parts.queryItems
    }
    static func sameResults(_ page:URL, _ expected:URL) -> Bool {
        func query(_ url:URL) -> String? {
            let items = components(url,path:"/results")?.filter { $0.name == "search_query" }
            guard items?.count == 1 else { return nil }
            return items?.first?.value?.replacingOccurrences(of:"+",with:" ")
        }
        guard let topic = query(expected), !topic.isEmpty else { return false }
        return query(page) == topic
    }
    static func watch(_ link:URL) -> URL? {
        guard let items = components(link,path:"/watch"),
              !items.contains(where:{$0.name == "list"}),
              items.filter({$0.name == "v"}).count == 1,
              let id = items.first(where:{$0.name == "v"})?.value,
              id.utf8.count == 11, id.range(of:"^[A-Za-z0-9_-]{11}$",options:.regularExpression) != nil else { return nil }
        return URL(string:"https://www.youtube.com/watch?v="+id)
    }
}
