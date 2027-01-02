import AppKit
import ApplicationServices

@MainActor struct DesktopAction {
    let scope: ControlScope
    let target: Target
    let node: AXUIElement
    let role: String
    let title: String
    let before: String
    let caret: Int
    let created: TimeInterval
    var description: String {
        let label = title == "practice.flag" ? "Agenda ready" : title
        let operation: String
        switch scope.kind {
        case .type: operation = "Insert “\(scope.text)” at character \(caret) without pressing Return"
        case .click: operation = "Press \(label)"
        case .up,.down: operation = scope.kind.rawValue + " by 15% of the scrollbar range"
        }
        return "\(operation)\n\(target.label)\nApproval expires after 20 seconds."
    }

    static func element(_ node: AXUIElement, _ key: String) -> AXUIElement? {
        guard let v = Training.attribute(node,key), CFGetTypeID(v) == AXUIElementGetTypeID() else { return nil }
        return (v as! AXUIElement)
    }
    static func make(_ scope: ControlScope, target: Target, mode: Mode) throws -> DesktopAction {
        let point = try scope.mark.position(in:target.frame)
        guard AXIsProcessTrusted() else { throw Issue("Accessibility is not active for this copy. Check Settings → Verify access.") }
        guard mode == .execute, scope.pid == target.pid, scope.bundle == target.bundle,
              scope.window == target.id, AXIsProcessTrusted(),
              NSRunningApplication(processIdentifier:target.pid)?.bundleIdentifier == target.bundle,
              target.visible(at:point) else {
            throw Issue("Uncover the marked spot and capture the selected window again. The target must be visible and unchanged.")
        }
        let app = AXUIElementCreateApplication(target.pid)
        AXUIElementSetMessagingTimeout(app,0.3)
        var hit: AXUIElement?
        guard AXUIElementCopyElementAtPosition(app,Float(point.x),Float(point.y),&hit) == .success,
              var n = hit else { throw Issue("No accessible control at this spot.") }
        var secure = false
        for _ in 0..<18 {
            let r = Training.attribute(n,"AXRole") as? String ?? ""
            let sub = Training.attribute(n,"AXSubrole") as? String ?? ""
            if sub.contains("Secure") || r.contains("Secure") { secure = true }
            if scope.kind == .click && ["AXButton","AXCheckBox"].contains(r) { break }
            if scope.kind == .type && ["AXTextArea","AXTextField"].contains(r) { break }
            if (scope.kind == .up || scope.kind == .down), let bar = element(n,"AXVerticalScrollBar") {
                n = bar; break
            }
            guard let next = element(n,"AXParent") else { break }
            n = next
        }
        var pid: pid_t = 0
        guard AXUIElementGetPid(n,&pid) == .success, pid == target.pid,
              let window = element(n,"AXWindow"),
              let pos = Training.attribute(window,"AXPosition"), CFGetTypeID(pos) == AXValueGetTypeID(),
              let size = Training.attribute(window,"AXSize"), CFGetTypeID(size) == AXValueGetTypeID() else {
            throw Issue("Cannot verify the owning window.")
        }
        var origin = CGPoint.zero
        var dimensions = CGSize.zero
        guard AXValueGetValue(pos as! AXValue,.cgPoint,&origin),
              AXValueGetValue(size as! AXValue,.cgSize,&dimensions),
              CGRect(origin:origin,size:dimensions) == target.frame,
              (Training.attribute(n,"AXEnabled") as? NSNumber)?.boolValue != false else {
            throw Issue("The target moved or is disabled.")
        }
        let role = Training.attribute(n,"AXRole") as? String ?? ""
        let title = ["AXTitle","AXDescription","AXHelp"].compactMap { Training.attribute(n,$0) as? String }.first { !$0.isEmpty } ?? ""
        let label = target.bundle == Policy.fixture ? (Training.attribute(n,"AXIdentifier") as? String ?? "") : title
        try scope.authorize(mode:mode,role:role,title:label,secure:secure)
        var caret = 0
        var before = ""
        switch scope.kind {
        case .type:
            var range = CFRange(location:0,length:0)
            guard let sel = Training.attribute(n,"AXSelectedTextRange"), CFGetTypeID(sel) == AXValueGetTypeID(),
                  AXValueGetValue(sel as! AXValue,.cfRange,&range), range.length == 0, range.location >= 0,
                  let value = Training.attribute(n,"AXValue") as? String, value.utf16.count <= 50000,
                  range.location <= value.utf16.count else { throw Issue("Set a caret with no selection in a short, editable document.") }
            caret = range.location
            before = value
        case .up,.down:
            guard let value = Training.attribute(n,"AXValue") as? NSNumber,
                  (0...1).contains(value.doubleValue) else { throw Issue("No readable vertical scrollbar.") }
            before = value.stringValue
        case .click:
            if role == "AXCheckBox" { before = try Training.value(n) ? "1" : "0" }
        }
        return DesktopAction(scope:scope,target:target,node:n,role:role,title:label,before:before,caret:caret,
                             created:ProcessInfo.processInfo.systemUptime)
    }

    func perform(current: ControlScope, mode: Mode) async throws -> String {
        _ = try await target.resolve()
        try Task.checkCancellation()
        let fresh = try Self.make(current,target:target,mode:mode)
        guard CFEqual(node,fresh.node), fresh.before == before, fresh.caret == caret,
              fresh.role == role, fresh.title == title else { throw Issue("Control or content changed. Review again.") }
        let point = try scope.mark.position(in:target.frame)
        let start = NSEvent.mouseLocation
        let error = Issue("Input paused. Pointer moved, keyboard used or target changed.")
        for _ in 0..<4 {
            try await Task.sleep(for:.milliseconds(60))
            guard start == NSEvent.mouseLocation, NSEvent.pressedMouseButtons == 0,
                  CGEventSource.secondsSinceLastEventType(.combinedSessionState,eventType:.keyDown) > 0.2,
                  target.visible(at:point) else { throw error }
        }
        _ = try await target.resolve()
        try Task.checkCancellation()
        guard start == NSEvent.mouseLocation, NSEvent.pressedMouseButtons == 0,
              CGEventSource.secondsSinceLastEventType(.combinedSessionState,eventType:.keyDown) > 0.2 else { throw error }
        let last = try Self.make(current,target:target,mode:mode)
        guard CFEqual(last.node,node), last.before == before, last.caret == caret,
              last.title == title, last.role == role else { throw error }
        try scope.validate(current:current,elapsed:ProcessInfo.processInfo.systemUptime-created,
                           cancelled:Task.isCancelled,permitted:AXIsProcessTrusted())
        let status: AXError
        var expected = ""
        switch scope.kind {
        case .click:
            status = AXUIElementPerformAction(node,"AXPress" as CFString)
        case .type:
            expected = (before as NSString).replacingCharacters(in:NSRange(location:caret,length:0),with:scope.text)
            status = AXUIElementSetAttributeValue(node,"AXSelectedText" as CFString,scope.text as CFString)
        case .up,.down:
            let old = Double(before) ?? 0
            let next = min(1,max(0,old + (scope.kind == .up ? -0.15 : 0.15)))
            guard old != next else { throw Issue("Already at that edge.") }
            status = AXUIElementSetAttributeValue(node,"AXValue" as CFString,NSNumber(value:next))
        }
        guard status == .success else { throw Issue("macOS declined this action. No fallback input was sent.") }
        try await Task.sleep(for:.milliseconds(300))
        let value = Training.attribute(node,"AXValue")
        switch scope.kind {
        case .type:
            if value as? String == expected { return "Verified · Text inserted" }
        case .up,.down:
            if let now = (value as? NSNumber)?.doubleValue, let old = Double(before),
               (scope.kind == .up ? now < old : now > old) { return "Verified · Scrolled" }
        case .click:
            if role == "AXCheckBox", let checked = (value as? NSNumber)?.boolValue, checked != (before == "1") {
                return "Verified · Checkbox changed"
            }
        }
        return "Dispatched · Check the result before continuing"
    }
}

// Live dictation. Only WhatsApp can receive focus-checked Unicode events.
@MainActor enum FocusedDictation {
    static func insert(_ text:String, target:pid_t, expectedField:AXUIElement? = nil) async throws -> String {
        guard AXIsProcessTrusted() else { throw Issue("Allow Accessibility for Voxa to insert text.") }
        guard let app = NSWorkspace.shared.frontmostApplication, app.isActive,
              app.processIdentifier == target, app.processIdentifier != ProcessInfo.processInfo.processIdentifier,
              let bundle = app.bundleIdentifier else { throw Issue("Click an editable field outside Voxa and repeat Type.") }
        let owner = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(owner,0.2)
        let ide = QuickApp.antigravity.matches(bundle)
        if bundle == "com.google.Chrome" || ide {
            AXUIElementSetAttributeValue(owner,"AXManualAccessibility" as CFString,kCFBooleanTrue)
            if ide { try await Task.sleep(for:.milliseconds(150)) }
        }
        let unavailable = Issue("Click the message box or a regular editable field. Leave the caret there.")
        guard let field = DesktopAction.element(owner,"AXFocusedUIElement") else { throw unavailable }
        if let expectedField {
            guard CFEqual(field,expectedField), (Training.attribute(field,"AXValue") as? String) == "" else {
                throw Issue("WhatsApp composer changed. Draft cancelled.")
            }
        }
        AXUIElementSetMessagingTimeout(field,0.2)
        func attr(_ name:String) -> CFTypeRef? { Training.attribute(field,name) }
        var pid:pid_t = 0
        let secure = (attr("AXSubrole") as? String ?? "").lowercased().contains("secure")
            || (attr("AXProtectedContent") as? NSNumber)?.boolValue == true
        guard AXUIElementGetPid(field,&pid) == .success, pid == app.processIdentifier,
              DictationRule.allows(text,bundle:bundle,role:attr("AXRole") as? String ?? "",secure:secure)
        else { throw Issue("Unsupported field, secure content or sensitive phrase. Nothing inserted.") }
        var writable:DarwinBoolean = false
        var range = CFRange(location:0,length:0)
        let direct = AXUIElementIsAttributeSettable(field,"AXSelectedText" as CFString,&writable) == .success && writable.boolValue
        let selectionValue = attr("AXSelectedTextRange")
        var hasCaret = false
        if let selection = selectionValue, CFGetTypeID(selection) == AXValueGetTypeID(),
           AXValueGetValue(selection as! AXValue,.cfRange,&range) {
            guard range.length == 0, range.location >= 0 else { throw Issue("Deselect text before dictating.") }
            hasCaret = true
        }
        let initial = attr("AXValue") as? String
        if QuickApp.whatsapp.matches(bundle) || ide {
            let label = ide ? "Antigravity" : "WhatsApp"
            let hint = ["AXTitle","AXDescription","AXPlaceholderValue"].compactMap { attr($0) as? String }.joined(separator:" ").lowercased()
            guard !hint.contains("search"), !hint.contains("terminal"), !hint.contains("password") else {
                throw Issue("Click the chat composer and repeat Type.")
            }
            guard attr("AXSubrole") as? String != "AXSearchField",
                  (attr("AXEnabled") as? NSNumber)?.boolValue != false,
                  (attr("AXSelectedText") as? String ?? "").isEmpty,
                  hasCaret || initial == "" || (initial == nil && (attr("AXSelectedText") as? String) == "") else {
                throw Issue("Click an empty message field. Check for selected text.")
            }
            let events = try DictationRule.chunks(text)
            for units in events {
                try Task.checkCancellation()
                guard app.isActive, !app.isTerminated, AXIsProcessTrusted(),
                      NSEvent.modifierFlags.intersection([.command,.control,.option,.shift]).isEmpty,
                      let current = DesktopAction.element(owner,"AXFocusedUIElement"), CFEqual(current,field),
                      (attr("AXSubrole") as? String ?? "").lowercased().contains("secure") == false,
                      (attr("AXProtectedContent") as? NSNumber)?.boolValue != true,
                      (attr("AXSelectedText") as? String ?? "").isEmpty, app.isActive,
                      let down = CGEvent(keyboardEventSource:nil,virtualKey:0,keyDown:true),
                      let up = CGEvent(keyboardEventSource:nil,virtualKey:0,keyDown:false)
                else { throw Issue("Input interrupted. Check the draft before repeating.") }
                for event in [down,up] {
                    event.flags = []
                    units.withUnsafeBufferPointer { buffer in
                        event.keyboardSetUnicodeString(stringLength:units.count,unicodeString:buffer.baseAddress)
                    }
                    event.postToPid(pid)
                }
                try await Task.sleep(for:.milliseconds(24))
            }
            try await Task.sleep(for:.milliseconds(120))
            if let before = initial, let after = attr("AXValue") as? String,
               before != after && after.contains(text) { return label + " draft inserted." }
            return "Check the draft in " + label + ". Insertion unverified."
        }
        guard direct, hasCaret, let selection = selectionValue,
              let before = initial, before.utf16.count <= 50000, range.location <= before.utf16.count
        else { throw Issue("Place a caret without selecting text. This field must support Accessibility insertion.") }
        let expected = (before as NSString).replacingCharacters(in:NSRange(location:range.location,length:0),with:text)
        guard app.isActive, let current = DesktopAction.element(owner,"AXFocusedUIElement"), CFEqual(current,field),
              let now = attr("AXSelectedTextRange"), CFEqual(now,selection), app.isActive,
              AXUIElementSetAttributeValue(field,"AXSelectedText" as CFString,text as CFString) == .success
        else { throw Issue("Focus changed or the field declined insertion.") }
        return attr("AXValue") as? String == expected ? "Inserted text in " + (app.localizedName ?? "the focused field") : "Insertion sent. Check the field before repeating."
    }
}

@MainActor struct WhatsAppDraft {
    let request: ChatRequest
    let app: NSRunningApplication
    let window: AXUIElement
    let field: AXUIElement
    let created: TimeInterval

    private static func string(_ node: AXUIElement, _ key: String) -> String {
        Training.attribute(node,key) as? String ?? ""
    }
    private static func labels(_ node: AXUIElement) -> [String] {
        ["AXTitle","AXDescription","AXValue","AXPlaceholderValue"].map {
            string(node,$0).trimmingCharacters(in:.whitespacesAndNewlines).lowercased()
        }
    }
    private static func frame(_ node: AXUIElement) -> CGRect? {
        guard let origin = Training.attribute(node,"AXPosition"),
              let size = Training.attribute(node,"AXSize"),
              CFGetTypeID(origin) == AXValueGetTypeID(), CFGetTypeID(size) == AXValueGetTypeID() else { return nil }
        var p = CGPoint.zero
        var s = CGSize.zero
        guard AXValueGetValue(origin as! AXValue,.cgPoint,&p),
              AXValueGetValue(size as! AXValue,.cgSize,&s) else { return nil }
        return CGRect(origin:p,size:s)
    }
    private static func check(_ app: NSRunningApplication, _ window: AXUIElement) throws {
        try Task.checkCancellation()
        let owner = AXUIElementCreateApplication(app.processIdentifier)
        guard app.isActive, !app.isTerminated, QuickApp.whatsapp.matches(app.bundleIdentifier ?? ""),
              let current = DesktopAction.element(owner,"AXFocusedWindow"), CFEqual(current,window),
              AXIsProcessTrusted() else { throw Issue("WhatsApp focus changed. Stopped.") }
    }
    private static func controls(_ window: AXUIElement) async throws -> [AXUIElement] {
        var queue = [window]
        var index = 0
        while index < queue.count && index < 650 {
            let item = queue[index]
            index += 1
            if index % 20 == 0 { try Task.checkCancellation(); await Task.yield() }
            let role = string(item,"AXRole")
            if ["AXStaticText","AXTextArea","AXTextField","AXImage"].contains(role) { continue }
            if let children = (Training.attribute(item,"AXVisibleChildren") as? [AXUIElement])
                ?? (Training.attribute(item,"AXChildren") as? [AXUIElement]) {
                queue.append(contentsOf:children.prefix(80))
            }
        }
        return Array(queue.prefix(650))
    }
    private static func header(_ nodes: [AXUIElement], _ bounds: CGRect, _ name: String) -> Bool {
        nodes.contains { node in
            guard let f = frame(node), f.midX > bounds.minX + bounds.width * 0.35,
                  f.midY >= bounds.minY, f.midY < bounds.minY + 110,
                  ["AXStaticText","AXButton","AXHeading"].contains(string(node,"AXRole")) else { return false }
            return labels(node).contains(name.lowercased())
        }
    }
    static func prepare(_ request: ChatRequest) async throws -> Self {
        guard let app = NSWorkspace.shared.frontmostApplication, QuickApp.whatsapp.matches(app.bundleIdentifier ?? "") else {
            throw Issue("Bring WhatsApp to the front.")
        }
        let owner = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(owner,0.25)
        try await Task.sleep(for:.milliseconds(300))
        guard let window = DesktopAction.element(owner,"AXFocusedWindow"), let bounds = frame(window) else {
            throw Issue("Open the WhatsApp Chats window and try again.")
        }
        try check(app,window)
        var nodes = try await controls(window)
        if !header(nodes,bounds,request.name) {
            let searches = nodes.filter { node in
                let role = string(node,"AXRole")
                return role == "AXSearchField" || (role == "AXTextField" &&
                    (string(node,"AXSubrole") == "AXSearchField" || labels(node).contains(where:{ $0.contains("search") })))
            }
            try check(app,window)
            guard searches.count == 1, let search = searches.first,
                  let f = frame(search), f.midX < bounds.midX,
                  AXUIElementSetAttributeValue(search,"AXFocused" as CFString,kCFBooleanTrue) == .success,
                  AXUIElementSetAttributeValue(search,"AXValue" as CFString,request.name as CFString) == .success else {
                throw Issue("Open the chat manually. Voxa could not verify the WhatsApp search field.")
            }
            try await Task.sleep(for:.milliseconds(650))
            try check(app,window)
            guard string(search,"AXValue").lowercased() == request.name.lowercased() else {
                throw Issue("Chat search changed. Stopped.")
            }
            var matches: [AXUIElement] = []
            for item in try await controls(window) {
                guard let pos = frame(item), pos.midX < f.maxX, pos.midY > f.maxY,
                      labels(item).contains(request.name.lowercased()) else { continue }
                var row = item
                for _ in 0..<6 {
                    if ["AXRow","AXCell","AXButton"].contains(string(row,"AXRole")) {
                        if !matches.contains(where:{ CFEqual($0,row) }) { matches.append(row) }
                        break
                    }
                    guard let parent = DesktopAction.element(row,"AXParent") else { break }
                    row = parent
                }
            }
            try check(app,window)
            guard matches.count == 1, let row = matches.first else {
                throw Issue("No unique exact match. Open the intended WhatsApp chat and repeat the command.")
            }
            guard AXUIElementPerformAction(row,"AXPress" as CFString) == .success ||
                    AXUIElementSetAttributeValue(row,"AXSelected" as CFString,kCFBooleanTrue) == .success else {
                throw Issue("Select the WhatsApp search result manually.")
            }
            try await Task.sleep(for:.milliseconds(450))
            nodes = try await controls(window)
        }
        try check(app,window)
        guard header(nodes,bounds,request.name) else { throw Issue("Chat header did not match the requested name. Stopped.") }
        let editors = nodes.filter { node in
            guard ["AXTextArea","AXTextField"].contains(string(node,"AXRole")),
                  string(node,"AXSubrole") != "AXSearchField", let f = frame(node) else { return false }
            return f.midY > bounds.maxY - 110 && f.midX > bounds.midX && f.midY < bounds.maxY
        }
        guard editors.count == 1, let field = editors.first,
              (Training.attribute(field,"AXValue") as? String) == "",
              AXUIElementSetAttributeValue(field,"AXFocused" as CFString,kCFBooleanTrue) == .success,
              let focused = DesktopAction.element(owner,"AXFocusedUIElement"), CFEqual(focused,field) else {
            throw Issue("Check for an existing draft or click the empty WhatsApp composer.")
        }
        _ = try await FocusedDictation.insert(request.body,target:app.processIdentifier,expectedField:field)
        try check(app,window)
        guard string(field,"AXValue") == request.body else { throw Issue("Check the WhatsApp draft before repeating. Nothing sent.") }
        return Self(request:request,app:app,window:window,field:field,created:ProcessInfo.processInfo.systemUptime)
    }
    func send() async throws -> String {
        guard request.send, ProcessInfo.processInfo.systemUptime - created < 45, !app.isTerminated else {
            throw Issue("Send review expired. Check the draft.")
        }
        _ = app.activate(options:[])
        try await Task.sleep(for:.milliseconds(300))
        try Self.check(app,window)
        let nodes = try await Self.controls(window)
        guard let bounds = Self.frame(window), Self.header(nodes,bounds,request.name),
              nodes.contains(where:{ CFEqual($0,field) }), let composer = Self.frame(field) else {
            throw Issue("The chat changed. Kept the draft.")
        }
        let buttons = nodes.filter { node in
            guard Self.string(node,"AXRole") == "AXButton", let f = Self.frame(node),
                  abs(f.midY - composer.midY) < 45, f.midX > composer.midX else { return false }
            return Self.labels(node).contains(where:{ ["send","send message"].contains($0) })
        }
        try Self.check(app,window)
        guard buttons.count == 1, Self.string(field,"AXValue") == request.body,
              AXUIElementPerformAction(buttons[0],"AXPress" as CFString) == .success else {
            throw Issue("Could not verify the draft or Send button. Check WhatsApp.")
        }
        try await Task.sleep(for:.milliseconds(350))
        return (Training.attribute(field,"AXValue") as? String) == "" ?
            "Pressed Send and the composer cleared." : "Send requested. Check WhatsApp before retrying."
    }
}
