import Foundation

enum GestureKind: String, CaseIterable {
    case click = "Click", type = "Type", up = "Scroll up", down = "Scroll down"
}
struct Mark: Equatable {
    let x: Double
    let y: Double
    func position(in frame: CGRect) throws -> CGPoint {
        guard x > 0, y > 0, x < 1000, y < 1000, frame.width > 0, frame.height > 0 else {
            throw Issue("Choose a point inside the window.")
        }
        return CGPoint(x:frame.minX + x * frame.width/1000, y:frame.minY + y * frame.height/1000)
    }
    static func cocoa(_ point: CGPoint, primaryHeight: CGFloat) -> CGPoint {
        CGPoint(x:point.x,y:primaryHeight-point.y)
    }
}
struct ControlScope: Equatable {
    let observation: UUID
    let pid: Int32
    let window: UInt32
    let bundle: String
    let mark: Mark
    let kind: GestureKind
    let text: String

    func authorize(mode: Mode, role: String, title: String, secure: Bool) throws {
        let practice = bundle == Policy.fixture
        let editor = bundle == "com.apple.TextEdit"
        let viewer = bundle == "com.apple.Preview"
        let finder = bundle == "com.apple.finder"
        let calculator = bundle == "com.apple.calculator"
        guard mode == .execute, !secure, practice || editor || viewer || finder || calculator else {
            throw Issue("Use Execute in Practice, TextEdit, Calculator, Finder or Preview. Secure fields are blocked.")
        }
        switch kind {
        case .type:
            guard (editor && role == "AXTextArea") || (practice && role == "AXTextField"),
                  !text.isEmpty, text.count <= 500, !Policy.privateText(text),
                  text.rangeOfCharacter(from:.controlCharacters) == nil else {
                throw Issue("Use a single non-sensitive line in a TextEdit document or the practice title.")
            }
        case .click:
            let label = title.lowercased()
            let common = ["zoom in","zoom out","next page","previous page","actual size","thumbnails"]
            let navigation = ["back","forward","icon view","list view","column view","gallery view"]
            let digits = ["0","1","2","3","4","5","6","7","8","9","zero","one","two","three","four","five","six","seven","eight","nine"]
            guard (calculator && role == "AXButton" && digits.contains(label)) ||
                (practice && role == "AXCheckBox" && title == "practice.flag") ||
                (role == "AXButton" && ((viewer && common.contains(label)) || (finder && navigation.contains(label)))) else {
                throw Issue("Unsupported click. Choose a Calculator digit, Preview zoom or page button, Finder navigation button or practice checkbox.")
            }
        case .up, .down:
            guard !calculator, role == "AXScrollBar" else { throw Issue("Select a vertically scrollable area.") }
        }
    }
    func validate(current: ControlScope, elapsed: Double, cancelled: Bool, permitted: Bool) throws {
        guard self == current, elapsed >= 0, elapsed < 20, !cancelled, permitted else {
            throw Issue("Cancelled, expired or changed. Review the target again.")
        }
    }
}

enum DictationRule {
    // Preserve grapheme boundaries and keep each event below the 20-unit limit.
    static func chunks(_ text:String) throws -> [[UInt16]] {
        var result:[[UInt16]] = []
        var current:[UInt16] = []
        for character in text {
            let units = Array(String(character).utf16)
            guard units.count <= 16 else { throw Issue("Use simpler characters in this draft.") }
            if current.count + units.count > 16 { result.append(current); current = [] }
            current += units
        }
        if !current.isEmpty { result.append(current) }
        return result
    }
    static func allows(_ text:String, bundle:String, role:String, secure:Bool) -> Bool {
        let apps = ["com.apple.TextEdit","com.apple.Notes","com.google.Chrome","com.apple.Safari",
                    "org.mozilla.firefox","com.apple.iWork.Pages","net.whatsapp.WhatsApp",Policy.fixture]
        let chat = QuickApp.whatsapp.matches(bundle) || QuickApp.antigravity.matches(bundle)
        let roles = chat ? ["AXTextArea","AXTextField"] : ["AXTextArea","AXTextField","AXSearchField"]
        return (apps.contains(bundle) || chat) && roles.contains(role)
            && !secure && !text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty
            && text.count <= 500 && !Policy.privateText(text) && text.rangeOfCharacter(from:.controlCharacters) == nil
    }
}

struct ChatRequest: Equatable {
    let name: String
    let body: String
    let send: Bool

    static func parse(_ raw: String) -> ChatRequest? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let patterns = [
            #"^(send|draft) (?:a )?(?:whats['’]?\s*app )?message to (.+?)(?:\s+(?:on|via) whats['’]?\s*app)?(?:\s+(?:saying|that says|with text)\s+|[:,]\s*)(.+)$"#,
            #"^(send|draft) (?:a )?whats['’]?\s*app to (.+?)(?:\s+saying\s+|[:,]\s*)(.+)$"#,
            #"^(message|whats['’]?\s*app) (.+?)(?:\s+on whats['’]?\s*app)?(?:\s+saying\s+|[:,]\s*)(.+)$"#,
            #"^(send|draft) (.+?) to (.+?) on whats['’]?\s*app[.!?]?$"#
        ]
        for (index, pattern) in patterns.enumerated() {
            guard let regex = try? NSRegularExpression(pattern:pattern,options:.caseInsensitive),
                  let hit = regex.firstMatch(in:text,range:NSRange(text.startIndex...,in:text)) else { continue }
            let source = text as NSString
            let name = source.substring(with:hit.range(at:index == 3 ? 3 : 2)).trimmingCharacters(in:.whitespaces)
            let body = source.substring(with:hit.range(at:index == 3 ? 2 : 3)).trimmingCharacters(in:.whitespaces)
            guard !name.isEmpty, name.count <= 60, !body.isEmpty else { return nil }
            return ChatRequest(name:name,body:body,send:source.substring(with:hit.range(at:1)).lowercased() == "send")
        }
        return nil
    }
}
