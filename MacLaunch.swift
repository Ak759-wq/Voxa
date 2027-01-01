import AppKit
import ApplicationServices

enum MacLaunch {
    @MainActor static func open(_ app:URL, page:URL? = nil) async throws -> NSRunningApplication {
        try await Deadline<NSRunningApplication>.run(.seconds(8),message:"macOS has not confirmed the launch. Check the Dock or a system dialog.") {
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.activates = true
            if let page {
                return try await NSWorkspace.shared.open([page],withApplicationAt:app,configuration:configuration)
            }
            return try await NSWorkspace.shared.openApplication(at:app,configuration:configuration)
        }
    }
}

// Read only the active browser window. A watch link must be inside the exact
// YouTube results document. No coordinates, injected script or synthetic keystrokes.
enum VideoResults {
    private static func read(_ element:AXUIElement,_ key:String) -> CFTypeRef? {
        var value:CFTypeRef?
        AXUIElementSetMessagingTimeout(element,0.18)
        guard AXUIElementCopyAttributeValue(element,key as CFString,&value) == .success else { return nil }
        return value
    }
    private static func address(_ element:AXUIElement) -> URL? {
        for key in ["AXURL","AXDocument"] {
            let value = read(element,key)
            if let url = value as? URL { return url }
            if let string = value as? String, let url = URL(string:string) { return url }
        }
        return nil
    }
    private static func bounds(_ node:AXUIElement) -> CGRect? {
        guard let rawPosition = read(node,"AXPosition"), CFGetTypeID(rawPosition) == AXValueGetTypeID(),
              let rawSize = read(node,"AXSize"), CFGetTypeID(rawSize) == AXValueGetTypeID() else { return nil }
        var position = CGPoint.zero
        var size = CGSize.zero
        guard AXValueGetValue(rawPosition as! AXValue,.cgPoint,&position),
              AXValueGetValue(rawSize as! AXValue,.cgSize,&size), size.width > 1, size.height > 1 else { return nil }
        return CGRect(origin:position,size:size)
    }

    private static func focusedWindow(_ app:AXUIElement) -> CFTypeRef? {
        if let window = read(app,"AXFocusedWindow"), CFGetTypeID(window) == AXUIElementGetTypeID() { return window }
        let system = AXUIElementCreateSystemWide()
        guard let focus = read(system,"AXFocusedUIElement"), CFGetTypeID(focus) == AXUIElementGetTypeID() else { return nil }
        let element = focus as! AXUIElement
        var pid:pid_t = 0, other:pid_t = 0
        guard AXUIElementGetPid(app,&pid) == .success, pid > 0,
              AXUIElementGetPid(element,&other) == .success, pid == other,
              let window = read(element,"AXWindow"), CFGetTypeID(window) == AXUIElementGetTypeID(),
              AXUIElementGetPid(window as! AXUIElement,&other) == .success, other == pid else { return nil }
        return window
    }

    // Resolve a document from a hit-tested element in the browser's content
    // area. This reads Accessibility metadata only. No pointer event is sent.
    private static func contentRoot(_ window:AXUIElement, frame:CGRect, expected:URL) -> AXUIElement? {
        var pid:pid_t = 0
        guard AXUIElementGetPid(window,&pid) == .success else { return nil }
        let system = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(system,0.12)
        var hit:AXUIElement?
        guard AXUIElementCopyElementAtPosition(system,Float(frame.midX),Float(frame.midY),&hit) == .success,
              var current = hit else { return nil }
        for _ in 0..<20 {
            var owner:pid_t = 0
            guard !Task.isCancelled, AXUIElementGetPid(current,&owner) == .success, owner == pid else { return nil }
            if read(current,"AXRole") as? String == "AXWebArea",
               let docURL = address(current), PageLink.samePage(docURL,expected),
               let containing = read(current,"AXWindow"), CFEqual(containing,window) { return current }
            guard let parent = read(current,"AXParent"), CFGetTypeID(parent) == AXUIElementGetTypeID() else { break }
            current = parent as! AXUIElement
        }
        return nil
    }

    private static func scan(_ app:AXUIElement, expected:URL?, videoOnly:Bool, end:TimeInterval,
                             confirmedChrome:Bool, sawPage:inout Bool) -> URL? {
        guard let window = focusedWindow(app), CFGetTypeID(window) == AXUIElementGetTypeID() else { return nil }
        let root = window as! AXUIElement
        guard let frame = bounds(root) else { return nil }
        var stack:[(AXUIElement,Bool)] = [(root,false)]
        if confirmedChrome, let expected, let document = contentRoot(root,frame:frame,expected:expected) {
            stack = [(document,false)]
        }
        var count = 0
        var document:AXUIElement?
        var page:URL?
        var viewport = frame
        var links:[PageLink] = []
        while let (node,inside) = stack.popLast(), count < 2400 {
            if Task.isCancelled { return nil }
            if ProcessInfo.processInfo.systemUptime >= end || links.count >= 14 { break }
            count += 1
            var below = inside
            let role = read(node,"AXRole") as? String
            if role == "AXWebArea" {
                guard document == nil, !inside, let current = address(node) ?? (confirmedChrome ? expected : nil),
                      LinkAddress.allowed(current) else { continue }
                if let expected, !PageLink.samePage(current,expected) { continue }
                if let rect = bounds(node) { viewport = frame.intersection(rect) }
                if viewport.isEmpty { viewport = frame; continue }
                document = node
                page = current
                sawPage = true
                below = true
            }
            if inside && role == "AXGroup", let sub = read(node,"AXSubrole") as? String,
               ["AXLandmarkNavigation","AXLandmarkBanner","AXLandmarkContentInfo"].contains(sub) { continue }
            if inside, let page, role == "AXLink", let url = address(node),
               let candidate = PageLink.candidate(url,page:page,videoOnly:videoOnly),
               let rect = bounds(node), viewport.intersects(rect) {
                links.append(PageLink(destination:candidate,frame:rect))
                continue
            }
            if !below, let visible = read(node,"AXVisibleChildren") as? [AXUIElement], !visible.isEmpty {
                for child in visible.prefix(600).reversed() { stack.append((child,false)) }
            } else if let children = read(node,"AXChildren") as? [AXUIElement] {
                for child in children.prefix(600).reversed() { stack.append((child,below)) }
            }
        }
        guard let page, let document, let next = PageLink.first(links,in:viewport),
              let focused = focusedWindow(app), CFEqual(focused,window),
              let current = address(document) ?? (confirmedChrome ? expected : nil),
              PageLink.samePage(current,page) else { return nil }
        return next
    }
    static func first(_ pid:pid_t, expected:URL?, confirmedChrome:Bool, videoOnly:Bool = true) async throws -> URL {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app,0.25)
        if confirmedChrome { AXUIElementSetAttributeValue(app,"AXManualAccessibility" as CFString,kCFBooleanTrue) }
        let end = ProcessInfo.processInfo.systemUptime + 1.85
        var sawPage = false
        while ProcessInfo.processInfo.systemUptime < end {
            try Task.checkCancellation()
            if let result = scan(app,expected:expected,videoOnly:videoOnly,end:end,confirmedChrome:confirmedChrome,sawPage:&sawPage) {
                return result
            }
            try await Task.sleep(for:.milliseconds(160))
        }
        if sawPage {
            throw Issue(videoOnly ? "No visible YouTube video link found. Check consent or scroll to a regular video." : "No visible HTTPS link found in the page content.")
        }
        if confirmedChrome, expected?.host == "www.youtube.com" {
            throw Issue("No Chrome reader reply or accessible page. Pin Voxa in Chrome and check its badge. OFF means the Mac helper disconnected.")
        }
        throw Issue("No accessible browser document. Bring the intended page to the front and check Accessibility.")
    }
}

extension VideoResults {
    private static func control(_ node:AXUIElement) -> PlaybackControl {
        for key in ["AXDescription","AXTitle","AXHelp"] {
            if let title = read(node,key) as? String {
                let state = PlaybackControl.classify(title)
                if state != .other { return state }
            }
        }
        return .other
    }

    // Only a named player control in the exact watch document may be pressed.
    // Never send a blind toggle. It could pause an already playing video.
    static func playback(_ pid:pid_t, video:URL, allowPlay:Bool, pause:Bool = false) async throws -> String {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app,0.18)
        AXUIElementSetAttributeValue(app,"AXManualAccessibility" as CFString,kCFBooleanTrue)
        let end = ProcessInfo.processInfo.systemUptime + 1.4
        var pressed = false
        while ProcessInfo.processInfo.systemUptime < end {
            try await Task.sleep(for:.milliseconds(200))
            guard let window = focusedWindow(app), CFGetTypeID(window) == AXUIElementGetTypeID() else { continue }
            var stack:[(AXUIElement,AXUIElement?)] = [(window as! AXUIElement,nil)]
            if let frame = bounds(window as! AXUIElement),
               let doc = contentRoot(window as! AXUIElement,frame:frame,expected:video) {
                stack = [(doc,nil)]
            }
            var count = 0
            while let (node,parent) = stack.popLast(), count < 1200, ProcessInfo.processInfo.systemUptime < end {
                try Task.checkCancellation()
                count += 1
                var scope = parent
                let role = read(node,"AXRole") as? String
                if role == "AXWebArea" {
                    guard parent == nil, let url = address(node), YouTubeLink.watch(url) == video else { continue }
                    scope = node
                }
                if let document = scope, role == "AXButton" {
                    let state = control(node)
                    if pause && state == .play { return "Paused · YouTube shows the Play control." }
                    if !pause && state == .pause { return "Video opened. YouTube shows the Pause control." }
                    let wanted:PlaybackControl = pause ? .pause : .play
                    if state == wanted && (pause || allowPlay) && !pressed {
                        guard let active = read(app,"AXFrontmost") as? Bool, active,
                              let focused = focusedWindow(app), CFEqual(focused,window),
                              let url = address(document), YouTubeLink.watch(url) == video,
                              control(node) == wanted else { break }
                        try Task.checkCancellation()
                        pressed = true
                        if AXUIElementPerformAction(node,"AXPress" as CFString) != .success {
                            return "The browser declined the player action."
                        }
                        break
                    }
                }
                if let items = read(node,"AXChildren") as? [AXUIElement] {
                    for item in items.prefix(400).reversed() { stack.append((item,scope)) }
                }
            }
        }
        if pause { throw Issue("Pause unconfirmed. Check the YouTube player or optional reader.") }
        return "Video opened. Playback unconfirmed. Check the player or consent screen."
    }
}
