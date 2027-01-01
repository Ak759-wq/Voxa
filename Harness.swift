import Foundation

struct AppStep: Equatable {
    let app: QuickApp
    let operation: AppOperation? // nil opens or activates the app
    var label: String { (operation?.rawValue ?? "Open") + " " + app.rawValue }
    init(_ app:QuickApp, _ operation:AppOperation? = nil) {
        self.app = app
        self.operation = operation
    }
    init?(_ intent:Intent) {
        switch intent {
        case .open(let app): self.init(app)
        case .appControl(let operation,let app): self.init(app,operation)
        default: return nil
        }
    }
}

struct AppContext {
    private var last: (QuickApp,TimeInterval)?
    mutating func record(_ step:AppStep, at now:TimeInterval) {
        last = step.operation == .quit ? nil : (step.app,now)
    }
    func recent(at now:TimeInterval) -> QuickApp? {
        guard let (app,time) = last, now >= time, now-time < 45 else { return nil }
        return app
    }
}

struct AppPlan {
    let steps:[AppStep]
    let proposed:Bool
    let created:TimeInterval
    var summary:String { steps.enumerated().map { "\($0.offset+1). " + $0.element.label }.joined(separator:"\n") }
    // This release changes direct commands to opt-out execution. A separate
    // preference avoids carrying over the old default-on quit prompt.
    static let askBeforeQuitDefault = false
    func review(confirmQuit:Bool = AppPlan.askBeforeQuitDefault) -> Bool {
        proposed || (confirmQuit && steps.contains { $0.operation == .quit })
    }
    init(_ steps:[AppStep], proposed:Bool = false, now:TimeInterval = ProcessInfo.processInfo.systemUptime) throws {
        guard (1...5).contains(steps.count) else { throw Issue("Use one to five app steps.") }
        guard !steps.contains(AppStep(.finder,.quit)) else { throw Issue("Finder stays running. Try Hide Finder.") }
        for (a,b) in zip(steps,steps.dropFirst()) where a == b { throw Issue("Repeated step. Nothing ran.") }
        self.steps = steps
        self.proposed = proposed
        self.created = now
    }
    static func local(_ text:String, recent:QuickApp?) throws -> AppPlan? {
        guard text.count <= 1200 else { return nil }
        let phrase = Intent.normalized(text.lowercased().trimmingCharacters(in:CharacterSet(charactersIn:" .?!")))
        let pieces = phrase.replacingOccurrences(of:" and then ",with:" then ")
            .replacingOccurrences(of:" and ",with:" then ").components(separatedBy:" then ")
        var steps:[AppStep] = []
        var previous = recent
        for part in pieces {
            var intent = Intent.parse(part)
            if ["hide it","show it","unhide it","close it","quit it","open it"].contains(part) {
                guard let app = previous else { throw Issue("Name the app first. For example, say Hide WhatsApp.") }
                intent = Intent.parse(String(part.dropLast(2)) + app.rawValue)
            }
            guard let step = AppStep(intent) else { return nil }
            steps.append(step)
            previous = step.operation == .quit ? nil : step.app
        }
        return try AppPlan(steps)
    }

    // Re-resolve on every step. Polling is read-only. Never resend an action on timeout.
    @MainActor func run(now:TimeInterval = ProcessInfo.processInfo.systemUptime,
                        progress:(Int,AppStep)->Void, verified:(AppStep)->Void,
                        perform:(AppStep) async throws -> String) async throws -> String {
        guard now >= created, now-created < 60 else { throw Issue("Review expired. Repeat the request.") }
        var last = ""
        for (index,step) in steps.enumerated() {
            try Task.checkCancellation()
            progress(index+1,step)
            do {
                last = try await perform(step)
                try Task.checkCancellation()
                verified(step)
            } catch is CancellationError { throw CancellationError() }
            catch { throw Issue("Stopped at \(index+1)/\(steps.count) · " + error.localizedDescription) }
        }
        return steps.count == 1 ? last : "Verified \(steps.count) steps · " + last
    }
}

enum TextTurn {
    case answer(String), plan(AppPlan)
    static let prompt = """
    You are a Mac assistant. You have only the user's text. Never claim to have performed an action.
    For questions, ambiguous tasks or unsupported requests reply with {"answer":"brief helpful response"}.
    Only for an explicit request to control named apps, propose {"steps":[{"action":"open","app":"Calculator"}]}.
    Allowed actions: open, hide, show. No quitting, typing, clicking or other actions. Use 1 to 5 steps.
    Use only apps named in the request. Supported names: \(QuickApp.allCases.map { $0.rawValue }.joined(separator:", ")).
    Return a single JSON object without Markdown.
    """
    static func parse(_ raw:String, request:String) throws -> TextTurn {
        var body = raw.trimmingCharacters(in:.whitespacesAndNewlines)
        if body.hasPrefix("```"), body.hasSuffix("```") {
            body = body.components(separatedBy:"\n").dropFirst().dropLast().joined(separator:"\n")
        }
        let invalid = Issue("Invalid model reply. Nothing ran. Try a direct app command.")
        guard body.utf8.count < 16000, let object = try? JSONSerialization.jsonObject(with:Data(body.utf8)) as? [String:Any],
              object.count == 1 else { throw invalid }
        if let answer = object["answer"] as? String, !answer.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty {
            return .answer(String(answer.prefix(1600)))
        }
        guard let rows = object["steps"] as? [[String:String]], (1...5).contains(rows.count) else { throw invalid }
        let normalized = " " + request.lowercased().split(whereSeparator:{ !$0.isLetter && !$0.isNumber }).joined(separator:" ") + " "
        let steps = try rows.map { row -> AppStep in
            guard row.count == 2, let action = row["action"], let name = row["app"], !name.isEmpty,
                  let app = QuickApp(rawValue:name) else { throw invalid }
            var aliases = [name.lowercased()]
            if app == .chrome { aliases.append("chrome") }
            if app == .text { aliases.append("text edit") }
            if app == .whatsapp { aliases.append("whats app") }
            guard aliases.contains(where:{ normalized.contains(" " + $0 + " ") }) else { throw invalid }
            switch action {
            case "open": return AppStep(app)
            case "show": return AppStep(app,.show)
            case "hide": return AppStep(app,.hide)
            default: throw invalid
            }
        }
        return .plan(try AppPlan(steps,proposed:true))
    }
}

extension TextTurn {
    static func shouldPlan(_ text:String,hasWindow:Bool) -> Bool {
        let value = text.lowercased().trimmingCharacters(in:.whitespacesAndNewlines)
        if value.hasPrefix("ask ai ") || value.hasPrefix("plan ") { return true }
        if hasWindow { return false }
        return !["screen","window","point to ","show me ","where is ","what is this","what’s this","what's this","this button","this page","this document","visible","screenshot"].contains(where:value.contains)
    }
}

// Audio activity can postpone an endpoint, never create a command. Buffer data
// stays on the tap thread. A busy lock can skip a meter reading without blocking audio.
final class TurnMeter: @unchecked Sendable {
    private let lock = NSLock()
    private var lastBuffer: TimeInterval?
    func inputStatus(at now: TimeInterval) -> String {
        lock.lock()
        defer { lock.unlock() }
        guard let lastBuffer, now - lastBuffer < 1 else { return "No input" }
        if let lastVoice, now - lastVoice < 0.55 { return "Sound" }
        return "Quiet"
    }
    private var noise = 0.002
    private var lastVoice: TimeInterval?
    func sample(rms:Double,at time:TimeInterval) {
        guard rms.isFinite, rms >= 0, lock.try() else { return }
        defer { lock.unlock() }
        lastBuffer = time
        if rms > max(0.006,noise * 3) { lastVoice = time }
        let weight = rms < noise ? 0.15 : 0.015
        noise += (min(rms,noise * 2)-noise)*weight
    }
    func waiting(at now:TimeInterval,sinceChange:TimeInterval,live:Bool = false,finalShortcut:Bool = false,longPauses:Bool = false) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if live && longPauses {
            guard let lastVoice else { return sinceChange < 1.1 }
            return sinceChange < 0.4 || now-lastVoice < 0.9
        }
        if live && finalShortcut && lastVoice == nil { return sinceChange < 0.32 }
        guard let lastVoice else { return sinceChange < (live ? 0.65 : 1.55) }
        if live && finalShortcut { return sinceChange < 0.20 || (now-lastVoice < 0.45 && sinceChange < 0.80) }
        return sinceChange < (live ? 0.24 : 0.55) || now-lastVoice < (live ? 0.60 : 1.2)
    }
}

struct WindowWait {
    var since: TimeInterval?
    mutating func expired(pending:Bool,working:Bool,now:TimeInterval) -> Bool {
        guard pending && !working else { since = nil; return false }
        guard let start = since else { since = now; return false }
        return now-start >= 20
    }
}

// Only a final transcript can be dispatched. A partial replaced by its final
// counterpart is one segment, even when both have exactly the same text.
struct LiveSegments {
    private var committed = ""
    private var interim = ""
    private(set) var changed: TimeInterval = 0
    private(set) var needsFinal = false
    private(set) var finalShortcut = false
    var words: String { [committed,interim].filter { !$0.isEmpty }.joined(separator:" ") }
    // A new finalized command can arrive before the silence timer polls the previous one.
    // Split only a small set of complete, reversible app/browser commands. Never
    // extract an action from a dictated sentence or an interim hypothesis.
    @discardableResult
    mutating func accept(_ text:String, final:Bool, now:TimeInterval) -> String? {
        var previous:String?
        if final && !committed.isEmpty {
            let punctuation = CharacterSet(charactersIn:" .?!,")
            let first = Intent.normalized(committed.lowercased().trimmingCharacters(in:punctuation))
            let next = Intent.normalized(text.lowercased().trimmingCharacters(in:punctuation))
            let browser = ["open chrome","open google chrome","open youtube","open you tube","open yt"].contains(first)
            let search = first.hasPrefix("search ") && first.split(separator:" ").count >= 2
            let video = ["play first video","play the first video","open first video","open the first video"].contains(next)
            let startsSearch = next.hasPrefix("search ") && next.count > 7
            let nextSite = ["open youtube","open you tube","open yt"].contains(next)
            if (LiveInvocation.command(text,required:true) != nil && !first.hasPrefix("type ")) ||
               (browser && (video || startsSearch || nextSite)) || (search && video) ||
               (["open settings","open system settings"].contains(first) && SettingsPane.resolve(next,inSettings:true) != nil) {
                previous = committed
                self = LiveSegments()
            }
        }
        let before = words
        interim = text.trimmingCharacters(in:.whitespacesAndNewlines)
        needsFinal = !final
        if final { committed = words; interim = "" }
        finalShortcut = false
        if final {
            switch Intent.parse(committed) {
            case .open, .pointer, .stop: finalShortcut = true
            default:
                let command = Intent.normalized(committed.lowercased().trimmingCharacters(in:CharacterSet(charactersIn:" .?!")))
                finalShortcut = ["check youtube","open youtube","open yt","open first video","open the first video","play first video","play the first video"].contains(command)
            }
        }
        if words != before { changed = now }
        return previous
    }
    mutating func take() -> String? {
        guard !needsFinal, !committed.isEmpty else { return nil }
        let command = committed
        self = LiveSegments()
        return command
    }
}

struct SpeechRetry {
    private var previous:TimeInterval?
    mutating func allow(started:Bool, now:TimeInterval) -> Bool {
        guard started else { return false }
        if let previous, now - previous < 30 { return false }
        previous = now
        return true
    }
}

struct NextCommand {
    private var pending:[(String,TimeInterval)] = []
    var hasPending:Bool { !pending.isEmpty }
    mutating func offer(_ text:String, now:TimeInterval) -> Bool {
        guard pending.count < 3 else { return false }
        pending.append((text,now))
        return true
    }
    // After a failure never replay a relative, destructive or externally sent action.
    mutating func retainIndependent() {
        pending.removeAll { item in
            switch Intent.parse(item.0) {
            case .open, .pointer: return false
            default: return true
            }
        }
    }
    mutating func take(now:TimeInterval) -> String? {
        while !pending.isEmpty {
            let (text,time) = pending.removeFirst()
            if now >= time, now-time < 5 { return text }
            retainIndependent()
        }
        return nil
    }
}

// Launch Services can deliver its reply after a timeout or cancellation.
// Only the first completion may resume the caller.
@MainActor final class Deadline<Value> {
    private var continuation:CheckedContinuation<Value,Error>?
    private var worker:Task<Void,Never>?
    private var timer:Task<Void,Never>?
    private func finish(_ result:Result<Value,Error>) {
        guard let token = continuation else { return }
        continuation = nil
        worker?.cancel(); timer?.cancel()
        worker = nil; timer = nil
        token.resume(with:result)
    }
    static func run(_ duration:Duration, message:String,
                    operation:@escaping @MainActor () async throws -> Value) async throws -> Value {
        let gate = Deadline<Value>()
        return try await withTaskCancellationHandler(operation:{
            try Task.checkCancellation()
            return try await withCheckedThrowingContinuation { token in
                gate.continuation = token
                gate.worker = Task { @MainActor in
                    do {
                        try Task.checkCancellation()
                        let value = try await operation()
                        gate.finish(.success(value))
                    } catch { gate.finish(.failure(error)) }
                }
                gate.timer = Task { @MainActor in
                    do { try await Task.sleep(for:duration) } catch { return }
                    gate.finish(.failure(Issue(message)))
                }
            }
        },onCancel:{ Task { @MainActor in gate.finish(.failure(CancellationError())) } })
    }
}

// Match only a leading invocation. Preserve case and punctuation in dictated text.
enum LiveInvocation {
    static func command(_ transcript:String, required:Bool) -> String? {
        var words = transcript.trimmingCharacters(in:.whitespacesAndNewlines)
        if let prefix = words.range(of:#"(?i)^hey[\s,]+(?:voxa|vox[ -]+(?:a|uh)|aether|ether|æther)[\s,.!?:–—-]+"#,options:.regularExpression) {
            words.removeSubrange(prefix)
        } else if required { return nil }
        return words.isEmpty ? nil : words
    }
}
