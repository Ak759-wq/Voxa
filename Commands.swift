import Foundation

enum QuickApp: String, CaseIterable {
    case antigravity = "Antigravity"
    case calculator = "Calculator", text = "TextEdit", finder = "Finder", preview = "Preview", notes = "Notes", safari = "Safari"
    case chrome = "Google Chrome", calendar = "Calendar", mail = "Mail", music = "Music"
    case messages = "Messages", maps = "Maps", reminders = "Reminders", settings = "System Settings"
    case whatsapp = "WhatsApp", photos = "Photos", firefox = "Firefox", code = "Visual Studio Code"
    var bundle: String {
        switch self {
        case .chrome: return "com.google.Chrome"
        case .calendar: return "com.apple.iCal"
        case .mail: return "com.apple.mail"
        case .music: return "com.apple.Music"
        case .messages: return "com.apple.MobileSMS"
        case .maps: return "com.apple.Maps"
        case .reminders: return "com.apple.reminders"
        case .settings: return "com.apple.systempreferences"
        case .whatsapp: return "net.whatsapp.WhatsApp"
        case .photos: return "com.apple.Photos"
        case .firefox: return "org.mozilla.firefox"
        case .antigravity: return "com.google.antigravity"
        case .code: return "com.microsoft.VSCode"
        case .calculator: return "com.apple.calculator"
        case .text: return "com.apple.TextEdit"
        case .finder: return "com.apple.finder"
        case .preview: return "com.apple.Preview"
        case .notes: return "com.apple.Notes"
        case .safari: return "com.apple.Safari"
        }
    }
}

enum AppOperation: String {
    case quit = "Quit", hide = "Hide", show = "Show"
}

// A normal quit request can be declined or delayed by a save dialog.
// Keep dispatch and verification separate so an accepted request isn't reported as success.
struct RunningTarget {
    let identifier: String
    let stopped: () -> Bool
    let hidden: () -> Bool
    let active: () -> Bool
    let request: (AppOperation) -> Bool
}

extension QuickApp {
    static func isAntigravity(name:String?,pathName:String?) -> Bool {
        let known = ["antigravity","antigravityide","googleantigravity"]
        return [name,pathName].compactMap{$0}.contains { known.contains(SpokenApp.key($0)) }
    }
    func matches(_ id:String) -> Bool {
        id.lowercased() == bundle.lowercased() ||
            (self == .antigravity && id.lowercased() == "com.google.antigravity-ide") ||
            (self == .whatsapp && id.lowercased() == "net.whatsapp.whatsappdesktop")
    }
    @MainActor func performVerified(_ op:AppOperation, among targets:[RunningTarget], polls:Int = 24) async throws -> String {
        try Task.checkCancellation()
        if self == .finder && op == .quit { throw Issue("Finder stays running. Try Hide Finder.") }
        let matches = targets.filter { self.matches($0.identifier) && !$0.stopped() }
        guard let target = matches.first else {
            // The requested end state already holds. Do not interrupt a sequence.
            if op == .quit { return rawValue + " is already closed." }
            throw Issue(rawValue + " is not running. Try Open " + rawValue + ".")
        }
        guard matches.count == 1 else { throw Issue("Multiple copies of " + rawValue + " are running. No action taken.") }
        func complete() -> Bool {
            switch op {
            case .quit: return target.stopped()
            case .hide: return !target.stopped() && target.hidden()
            case .show: return !target.stopped() && !target.hidden() && target.active()
            }
        }
        if !complete() && !target.request(op) {
            throw Issue(rawValue + " did not accept the " + op.rawValue.lowercased() + " request.")
        }
        for _ in 0..<polls {
            if complete() { break }
            try await Task.sleep(for:.milliseconds(125))
        }
        try Task.checkCancellation()
        guard complete() else {
            throw Issue(op == .quit ? rawValue + " is still running. Check for a save or quit prompt." : "Could not verify " + op.rawValue.lowercased() + " for " + rawValue + ".")
        }
        switch op {
        case .quit: return rawValue + " quit."
        case .hide: return rawValue + " is hidden."
        case .show: return rawValue + " is active."
        }
    }
}

enum Intent: Equatable {
    case appControl(AppOperation,QuickApp), unsupportedApp
    case open(QuickApp), agenda(String), input(GestureKind,String), ask, stop, settings, pointer
    static func normalized(_ lower:String) -> String {
        var phrase = lower.split(whereSeparator:{ $0.isWhitespace || $0 == "," }).joined(separator:" ")
        for prefix in ["hey voxa ","hey ether ","voxa ","ether ","can you ","could you ","would you ","please "] where phrase.hasPrefix(prefix) {
            phrase.removeFirst(prefix.count)
        }
        if phrase.hasSuffix(" please") { phrase.removeLast(7) }
        return phrase
    }
    static func parse(_ transcript: String) -> Intent {
        let raw = transcript.trimmingCharacters(in:.whitespacesAndNewlines)
        let lower = raw.lowercased().trimmingCharacters(in:CharacterSet(charactersIn:" .?!"))
        let phrase = normalized(lower)
        if ["stop","cancel","stop voxa","stop listening","end live","end hands-free"].contains(phrase) { return .stop }
        if ["settings","open voxa settings","open ether settings"].contains(phrase) { return .settings }
        if ["show pointer","show the pointer","test pointer","where is the pointer","show cursor","show my cursor","where is my cursor"].contains(phrase) { return .pointer }
        let operations:[String:AppOperation] = ["close":.quit,"quit":.quit,"exit":.quit,"hide":.hide,"show":.show,"unhide":.show]
        let verb = String(phrase.prefix { $0 != " " })
        let operation = operations[verb]
        let prefixes = operation == nil ? ["open up ","open ","launch ","start ","switch to ","bring up "] : [verb + " "]
        for prefix in prefixes where phrase.hasPrefix(prefix) {
            var name = String(phrase.dropFirst(prefix.count))
            if name.hasPrefix("the ") { name.removeFirst(4) }
            if name.hasSuffix(" app") && !["whats app","what’s app","what's app"].contains(name) { name.removeLast(4) }
            name = name.replacingOccurrences(of:"’",with:"'")
            let aliases: [String:QuickApp] = ["anti gravity":.antigravity,"anti-gravity":.antigravity,"google antigravity":.antigravity,"antigravity ide":.antigravity,"anti gravity ide":.antigravity,"vscode":.code,"v s code":.code,"v.s. code":.code,"vs. code":.code,"chrome":.chrome,"text edit":.text,"what's app":.whatsapp,"whats app":.whatsapp,"vs code":.code,"apple music":.music,"settings":.settings,"mac settings":.settings,"system setting":.settings,"system preferences":.settings]
            if let app = aliases[name] ?? QuickApp.allCases.first(where:{ $0.rawValue.lowercased() == name }) {
                if let operation { return .appControl(operation,app) }
                return .open(app)
            }
        }
        if operation != nil && verb != "show" { return .unsupportedApp }
        for prefix in ["create a meeting agenda for ","create an agenda for ","agenda for "] where lower.hasPrefix(prefix) {
            let topic = String(raw.dropFirst(prefix.count)).trimmingCharacters(in:.whitespacesAndNewlines)
            if !topic.isEmpty { return .agenda(topic) }
        }
        if phrase == "scroll down" { return .input(.down,"") }
        if phrase == "scroll up" { return .input(.up,"") }
        if lower.hasPrefix("type ") { return .input(.type,String(raw.dropFirst(5))) }
        if phrase.hasPrefix("click ") || phrase.hasPrefix("press ") || phrase.hasPrefix("tap ") { return .input(.click,"") }
        return .ask
    }
}

struct VisibleLabel {
    let text: String
    let mark: Mark
    static func match(_ command: String, in labels: [VisibleLabel]) -> Mark? {
        let clean = Intent.normalized(command.lowercased().trimmingCharacters(in:CharacterSet(charactersIn:" .?!")))
        guard let prefix = ["show me ","point to ","click ","press ","tap "].first(where:clean.hasPrefix) else { return nil }
        let label = String(clean.dropFirst(prefix.count))
        guard !label.isEmpty else { return nil }
        let hits = labels.filter { $0.text.lowercased().trimmingCharacters(in:.whitespacesAndNewlines) == label }
        return hits.count == 1 ? hits.first?.mark : nil
    }
}

enum ListeningGate {
    enum Decision { case end, wait, listen }
    static func next(active: Bool, visible: Bool, reviewing: Bool, working: Bool, pendingWindow: Bool = false) -> Decision {
        if !active || !visible { return .end }
        if pendingWindow || reviewing || working { return .wait }
        return .listen
    }
}

// A partial hypothesis replaces the previous partial. Only final segments persist.
struct SpeechText {
    private var committed = ""
    mutating func receive(_ segment:String, final:Bool) -> String {
        let current = segment.trimmingCharacters(in:.whitespacesAndNewlines)
        let whole = [committed,current].filter { !$0.isEmpty }.joined(separator:" ")
        if final { committed = whole }
        return whole
    }
}

// Fixed HTTPS destinations. Never pass dictated URLs or model output to Launch Services.
struct WebLaunch: Equatable {
    let site: String
    var browser: QuickApp?
    var searchURL: URL? = nil
    var firstVideo = false
    var pageStep:PageStep = .open
    var url: URL { searchURL ?? URL(string:"https://" + site + "/")! }

    static func parse(_ text:String, recent:QuickApp?) -> WebLaunch? {
        var words = Intent.normalized(text.lowercased().trimmingCharacters(in:CharacterSet(charactersIn:" .?!")))
        let prefixes = ["open up ","open ","go to ","visit ","launch ","start ","take me to "]
        guard let prefix = prefixes.first(where:words.hasPrefix) else { return nil }
        words.removeFirst(prefix.count)
        let browsers:[QuickApp] = [.chrome,.safari,.firefox]
        var chosen = recent.flatMap { browsers.contains($0) ? $0 : nil }
        for browser in browsers {
            let name = browser.rawValue.lowercased()
            for alias in (browser == .chrome ? [name,"chrome"] : [name]) {
                for marker in [" in "," on "," using "] where words.hasSuffix(marker + alias) {
                    words.removeLast(marker.count + alias.count)
                    chosen = browser
                }
                for suffix in [" and then open "," and open "," then open "," and go to "] where words.hasPrefix(alias + suffix) {
                    words.removeFirst(alias.count + suffix.count)
                    chosen = browser
                }
            }
        }
        let sites = [
            "yt":"www.youtube.com","y t":"www.youtube.com","youtube":"www.youtube.com","you tube":"www.youtube.com","youtube music":"music.youtube.com",
            "google":"www.google.com","gmail":"mail.google.com","google mail":"mail.google.com",
            "google drive":"drive.google.com","google docs":"docs.google.com","google maps":"maps.google.com",
            "github":"github.com","git hub":"github.com","chatgpt":"chatgpt.com","chat gpt":"chatgpt.com",
            "whatsapp web":"web.whatsapp.com","wikipedia":"www.wikipedia.org","reddit":"www.reddit.com"
        ]
        words = words.replacingOccurrences(of:" dot com",with:".com")
        if words.hasPrefix("www.") { words.removeFirst(4) }
        guard let host = sites[words] ?? sites.values.first(where:{ $0 == words || $0 == "www." + words }) else { return nil }
        return WebLaunch(site:host,browser:chosen)
    }
}

struct LiveCycle {
    var windowWait = WindowWait()
    mutating func next(active:Bool, visible:Bool, reviewing:Bool, working:Bool,
                       pendingWindow:Bool, now:TimeInterval) -> ListeningGate.Decision {
        let expired = windowWait.expired(pending:pendingWindow,working:working || reviewing,now:now)
        return ListeningGate.next(active:active,visible:visible,reviewing:reviewing,
                                  working:working,pendingWindow:pendingWindow && !expired)
    }
}

enum SpokenApp {
    static let vocabulary = QuickApp.allCases.map { $0.rawValue } + [
        "Close Antigravity","Open Antigravity","Open the first link","Play the first video","Play first video","YouTube","VS Code","Open VS Code","Visual Studio Code","Open WhatsApp","Open YouTube","Search YouTube","On YouTube search","Open the first video","Open Settings","Search Chrome","Purge","Open Purge","Voxa","OpenRouter","scroll down"
    ]
    static func name(in command:String) -> String? {
        let phrase = Intent.normalized(command.lowercased().trimmingCharacters(in:CharacterSet(charactersIn:" .?!")))
        guard let prefix = ["open up ","open ","launch ","start ","switch to ","bring up "].first(where:phrase.hasPrefix) else { return nil }
        var name = String(phrase.dropFirst(prefix.count))
        if name.hasPrefix("the ") { name.removeFirst(4) }
        if name.hasSuffix(".app") || name.hasSuffix(" app") { name.removeLast(4) }
        guard !name.isEmpty, name.count <= 70, !name.contains("/"), !name.contains(":") else { return "" }
        return name
    }
    static func key(_ text:String) -> String {
        text.lowercased().filter { !$0.isWhitespace && $0 != "." }
    }
    enum Match:Equatable { case item(Int), code, unknown, ambiguous }
    static func match(_ name:String, installed:[String], codeAvailable:Bool) -> Match {
        let wanted = key(name)
        guard !wanted.isEmpty else { return .unknown }
        let hits = installed.indices.filter { key(installed[$0]) == wanted }
        if hits.count > 1 { return .ambiguous }
        if let index = hits.first { return .item(index) }
        if codeAvailable && ["vsco","vscode","vscod","vscodes","visualstudiocode"].contains(wanted) { return .code }
        return .unknown
    }
}


enum InstalledApps {
    // Enumerate shallow, local app folders off the UI thread. Never descend into bundles.
    static func matches(_ name:String, running:[URL], folders:[URL]? = nil) async -> [URL] {
        let files = FileManager.default
        let home = files.homeDirectoryForCurrentUser.appendingPathComponent("Applications")
        let roots = folders ?? [URL(fileURLWithPath:"/Applications"),URL(fileURLWithPath:"/System/Applications"),home]
        var candidates = Set<URL>()
        let wanted = SpokenApp.key(name)
        func inspect(_ url:URL) {
            guard url.pathExtension.lowercased() == "app" else { return }
            let file = url.deletingPathExtension().lastPathComponent
            if SpokenApp.key(file) == wanted { candidates.insert(url.standardizedFileURL); return }
            guard let bundle = Bundle(url:url) else { return }
            for key in ["CFBundleDisplayName","CFBundleName"] {
                if let value = bundle.object(forInfoDictionaryKey:key) as? String, SpokenApp.key(value) == wanted {
                    candidates.insert(url.standardizedFileURL); return
                }
            }
        }
        for url in running { inspect(url) }
        let keys:[URLResourceKey] = [.isDirectoryKey,.isSymbolicLinkKey,.isPackageKey]
        func scan(_ folder:URL, nested:Bool) {
            let entries = (try? files.contentsOfDirectory(at:folder,includingPropertiesForKeys:keys,options:.skipsHiddenFiles)) ?? []
            for url in entries {
                if Task.isCancelled { return }
                guard let values = try? url.resourceValues(forKeys:Set(keys)), values.isSymbolicLink != true else { continue }
                if url.pathExtension.lowercased() == "app" { inspect(url) }
                else if !nested && values.isDirectory == true && values.isPackage != true { scan(url,nested:true) }
            }
        }
        for root in roots { scan(root,nested:false) }
        return Array(candidates)
    }
}
