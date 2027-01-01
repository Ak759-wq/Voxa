import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

enum Mode: String, CaseIterable {
    case observe = "Observe", guide = "Guide", preview = "Preview", execute = "Execute"
    var instruction: String {
        switch self {
        case .observe: return "Describe the window. Return null coordinates."
        case .guide: return "Explain one safe step and mark the visible target."
        case .preview: return "Propose a short numbered plan without taking action. Mark only the first safe step."
        case .execute: return ""
        }
    }
}

struct Policy {
    static let fixture = "local.voxa.fixture"
    static let dailyLimit = 20
    static func privateText(_ value: String) -> Bool {
        let pattern = #"(?i)(@|password|passcode|secret|api[ _-]?key|bearer\s|otp\b|token\b|sk-[a-z0-9-]{8,}|AIza[\w-]+|(?:\d[ .()-]*){7,}|[a-zA-Z0-9_-]{28,})"#
        return value.range(of:pattern,options:.regularExpression) != nil
    }
    static func permitCloud(bundle: String, text: String, prompt: String) throws {
        let allowed = [fixture,"com.apple.TextEdit","com.apple.Preview","com.apple.iWork.Pages"]
        guard allowed.contains(bundle), !text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty,
              !privateText(text), !privateText(prompt) else {
            throw Issue("Cloud blocked. Use local mode for this app, sensitive content or unreadable text.")
        }
    }
    static func permit(_ c: Connection, free: Bool, catalog: [String], count: Int) throws {
        if c.service == .local {
            guard !c.model.lowercased().contains("cloud") else { throw Issue("Select a local Ollama model.") }
            return
        }
        guard count < dailyLimit else { throw Issue("Daily cloud request limit reached.") }
        guard !free || (c.service == .router && catalog.contains(c.model) && c.model.hasSuffix(":free")) else {
            throw Issue("Free-only mode requires a verified free OpenRouter model or local Ollama.")
        }
    }
    static func freeVision(_ data: Data) throws -> [String] {
        guard let root = try JSONSerialization.jsonObject(with:data) as? [String:Any],
              let rows = root["data"] as? [[String:Any]] else { throw Issue("Unknown model catalog.") }
        return rows.compactMap { row -> String? in
            guard let id = row["id"] as? String, id.hasSuffix(":free"),
                  let arch = row["architecture"] as? [String:Any],
                  let inputs = arch["input_modalities"] as? [String], inputs.contains("image"),
                  let outputs = arch["output_modalities"] as? [String], outputs.contains("text"),
                  let prices = row["pricing"] as? [String:String],
                  prices["prompt"] != nil, prices["completion"] != nil,
                  prices.values.allSatisfy({ Double($0) == 0 }) else { return nil }
            return id
        }.sorted()
    }
}

struct Approval {
    let observation: UUID
    let window: UInt32
    let pid: Int32
    let created: TimeInterval
    func validate(mode: Mode, bundle: String, id: UUID, target: UInt32, process: Int32,
                  now: TimeInterval, stopped: Bool) throws {
        guard mode == .execute, bundle == Policy.fixture, !stopped,
              observation == id, window == target, pid == process, now >= created, now-created < 20 else {
            throw Issue("Approval expired or target changed. Preview again.")
        }
    }
}

enum Catalog {
    static func read(_ address: String, payload: [String:String]? = nil) async throws -> Data {
        let session = URLSession(configuration:.ephemeral,delegate:NoRedirect(),delegateQueue:nil)
        defer { session.invalidateAndCancel() }
        var req = URLRequest(url:URL(string:address)!,timeoutInterval:12)
        if let payload {
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField:"Content-Type")
            req.httpBody = try JSONSerialization.data(withJSONObject:payload)
        }
        let (data,response) = try await session.data(for:req)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw Issue("Model lookup failed.") }
        return data
    }
    static func router() async throws -> [String] {
        try Policy.freeVision(await read("https://openrouter.ai/api/v1/models"))
    }
    static func local() async throws -> [String] {
        let root = "http://127.0.0.1:11434/api/"
        let data = try await read(root+"tags")
        let json = try JSONSerialization.jsonObject(with:data) as? [String:Any]
        var names = [String]()
        for row in (json?["models"] as? [[String:Any]] ?? []).prefix(40) {
            try Task.checkCancellation()
            guard let name = row["name"] as? String, !name.lowercased().contains("cloud") else { continue }
            let detail = try await read(root+"show",payload:["model":name])
            let fields = try JSONSerialization.jsonObject(with:detail) as? [String:Any]
            if fields?["remote_host"] == nil, fields?["remote_model"] == nil,
               (fields?["capabilities"] as? [String])?.contains("vision") == true {
                names.append(name)
            }
        }
        return names.sorted()
    }
}

enum Agenda {
    static func render(_ topic: String) throws -> String {
        let name = topic.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !name.isEmpty, name.count <= 100, name.rangeOfCharacter(from:.controlCharacters) == nil else {
            throw Issue("Use a single topic of 1–100 characters.")
        }
        return """
        Meeting agenda — \(name)

        1. Agree on the outcome (5 min)
        2. Review progress and blockers (10 min)
        3. Decide next steps, owners and dates (10 min)

        Decisions:
        Action items:
        """
    }
    static func save(_ text: String, folder: URL) throws -> URL {
        try Task.checkCancellation()
        let out = folder.appendingPathComponent("Agenda-" + UUID().uuidString + ".txt")
        let data = Data(text.utf8)
        try data.write(to:out,options:.withoutOverwriting)
        guard try Data(contentsOf:out) == data else { throw Issue("File saved but verification failed.") }
        return out
    }
}
