import Foundation

// Treat typed URLs as data. Keep path case and reject non-web schemes, credentials,
// local hosts, explicit ports and command strings containing whitespace.
enum LinkAddress {
    static func allowed(_ url:URL) -> Bool {
        guard let p = URLComponents(url:url,resolvingAgainstBaseURL:false),
              p.scheme?.lowercased() == "https", p.user == nil, p.password == nil, p.port == nil,
              let host = p.host?.lowercased(), host.count <= 253,
              host.range(of:#"^(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z]{2,63}$"#,options:.regularExpression) != nil,
              ![".local",".internal",".localhost",".lan",".home"].contains(where:host.hasSuffix) else { return false }
        return true
    }
    static func parse(_ raw:String) throws -> URL? {
        var value = raw.trimmingCharacters(in:.whitespacesAndNewlines)
        if value.lowercased().hasPrefix("please ") { value.removeFirst(7) }
        if let lead = ["open the link ","open link ","open ","visit ","go to "].first(where:value.lowercased().hasPrefix) {
            value.removeFirst(lead.count)
        } else if !value.lowercased().hasPrefix("https://") { return nil }
        if value.hasSuffix(".") { value.removeLast() }
        value = value.replacingOccurrences(of:" dot ",with:".",options:.caseInsensitive)
        let explicit = value.contains("://")
        if !explicit {
            guard let domain = value.split(separator:"/").first, domain.contains("."),
                  !domain.contains(" "), !domain.lowercased().hasSuffix(".app") else { return nil }
            value = "https://" + value
        }
        guard value.count < 2048, !value.contains("\\"), value.rangeOfCharacter(from:.whitespacesAndNewlines.union(.controlCharacters)) == nil,
              let url = URL(string:value), allowed(url) else { throw Issue("Use a single HTTPS address with a public domain name.") }
        return url
    }
}

struct PageLink {
    let destination:URL
    let frame:CGRect
    // Prefer visible content in reading order, independent of DOM order.
    static func first(_ candidates:[PageLink], in viewport:CGRect) -> URL? {
        let visible = candidates.filter { $0.frame.width > 1 && $0.frame.height > 1 && viewport.intersects($0.frame) }
        guard let top = visible.map({ $0.frame.minY }).min() else { return nil }
        return visible.filter { $0.frame.minY <= top + 6 }.min { $0.frame.minX < $1.frame.minX }?.destination
    }
    static func samePage(_ page:URL,_ expected:URL) -> Bool {
        page == expected || YouTubeLink.sameResults(page,expected)
    }
    static func candidate(_ link:URL, page:URL, videoOnly:Bool) -> URL? {
        guard LinkAddress.allowed(page), LinkAddress.allowed(link), page != link else { return nil }
        if ["youtube.com","www.youtube.com","m.youtube.com"].contains(page.host ?? "") {
            return YouTubeLink.watch(link)
        }
        guard !videoOnly, link.fragment == nil || link.path != page.path || link.host != page.host else { return nil }
        return link
    }
}

enum SpeechHints {
    static func list(_ raw:String) -> [String] {
        var hints = ["Hey Voxa","Hey Voxa pause the video","Hey Voxa scroll down"] + SpokenApp.vocabulary
        for part in raw.split(separator:",") {
            let term = part.trimmingCharacters(in:.whitespacesAndNewlines)
            if !term.isEmpty && term.count <= 48 && !Policy.privateText(term) && !hints.contains(term) && hints.count < 80 {
                hints.append(term)
            }
        }
        return hints
    }
}

enum PlaybackControl:Equatable {
    case play, pause, other
    static func classify(_ label:String) -> PlaybackControl {
        switch label.lowercased().trimmingCharacters(in:.whitespacesAndNewlines) {
        case "play (k)": return .play
        case "pause (k)": return .pause
        default: return .other
        }
    }
    static func requested(_ words:String) -> Bool {
        words.range(of:#"(?i)\bplay\b"#,options:.regularExpression) != nil
    }
}

// An optional Chrome native-messaging host returns only a single video ID and
// the source URL. Never execute a URL supplied by a page or by the host.
enum VisibleVideo {
    static func validate(_ data:Data, nonce:String, expected:URL) throws -> URL? {
        let value = try JSONDecoder().decode([String:String].self,from:data)
        guard value["nonce"] == nonce else { return nil }
        guard let raw = value["page"], let page = URL(string:raw),
              ["www.youtube.com","youtube.com"].contains(page.host ?? ""),
              LinkAddress.allowed(page), PageLink.samePage(page,expected) else {
            throw Issue("YouTube page changed. Keep the intended tab in front.")
        }
        guard let id = value["video"], id.utf8.count == 11,
              id.range(of:"^[a-zA-Z0-9_-]{11}$",options:.regularExpression) != nil,
              let url = URL(string:"https://www.youtube.com/watch?v="+id) else {
            throw Issue("YouTube is connected but no visible video was found. Check consent or scroll to a video.")
        }
        return YouTubeLink.watch(url)
    }
    static func play(_ video:URL,pause:Bool = false) async throws -> String? {
        guard YouTubeLink.watch(video) == video, let id = video.query?.dropFirst(2), id.count == 11 else { return nil }
        let root = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Voxa/Links")
        guard FileManager.default.fileExists(atPath:root.path) else { return nil }
        let request = root.appendingPathComponent("request")
        let response = root.appendingPathComponent("response")
        let nonce = UUID().uuidString
        let raw = nonce + (pause ? "|pause|" : "|") + String(id) + "|" + String(Date().timeIntervalSince1970 + 1.8)
        try Task.checkCancellation()
        try raw.write(to:request,atomically:true,encoding:.utf8)
        defer {
            if (try? String(contentsOf:request,encoding:.utf8)) == raw {
                try? FileManager.default.removeItem(at:request)
                try? FileManager.default.removeItem(at:response)
            }
        }
        for _ in 0..<56 {
            try await Task.sleep(for:.milliseconds(35))
            guard let data = try? Data(contentsOf:response), data.count <= 8192,
                  let result = try? JSONDecoder().decode([String:String].self,from:data),
                  result["nonce"] == nonce, let page = result["page"].flatMap({ URL(string:$0) }),
                  YouTubeLink.watch(page) == video else { continue }
            if pause {
                guard result["state"] == "paused" else { throw Issue("YouTube did not confirm pause.") }
                return "YouTube player is paused."
            }
            switch result["state"] {
            case "playing": return "YouTube player is playing."
            case "blocked": return "Chrome blocked playback. Click Play in the video once."
            case "pending": return "Video opened. Player is still loading."
            default: return nil
            }
        }
        return nil
    }

    static func lookup(_ page:URL) async throws -> URL? {
        guard page.host == "www.youtube.com" else { return nil }
        let root = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Voxa/Links")
        guard FileManager.default.fileExists(atPath:root.path) else { return nil }
        let request = root.appendingPathComponent("request")
        let response = root.appendingPathComponent("response")
        let nonce = UUID().uuidString
        try nonce.write(to:request,atomically:true,encoding:.utf8)
        defer {
            if (try? String(contentsOf:request,encoding:.utf8)) == nonce {
                try? FileManager.default.removeItem(at:request)
                try? FileManager.default.removeItem(at:response)
            }
        }
        var connected = false
        for attempt in 0..<74 {
            try await Task.sleep(for:.milliseconds(35))
            if let data = try? Data(contentsOf:response), data.count <= 8192,
               let message = try? JSONDecoder().decode([String:String].self,from:data), message["nonce"] == nonce {
                if message["state"] == "loading" { connected = true }
                else { return try validate(data,nonce:nonce,expected:page) }
            }
            if !connected && attempt >= 31 { break }
        }
        if connected { throw Issue("Chrome helper connected, but no tab reply. Refresh YouTube in a regular Chrome window.") }
        return nil
    }
}
