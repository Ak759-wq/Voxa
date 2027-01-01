import AppKit
import ScreenCaptureKit
import Vision
import ApplicationServices

struct Target: Identifiable {
    let id: CGWindowID
    let pid: pid_t
    let bundle: String
    let label: String
    let frame: CGRect
    init?(_ window: SCWindow) {
        guard let app = window.owningApplication, app.processID != getpid(),
              window.windowLayer == 0, window.isOnScreen, window.frame.width > 100,
              window.frame.height > 80, !app.bundleIdentifier.isEmpty,
              !["password","keychain","authenticator","wallet"].contains(where:{ app.bundleIdentifier.lowercased().contains($0) })
        else { return nil }
        id = window.windowID
        pid = app.processID
        bundle = app.bundleIdentifier
        label = app.applicationName + " · " + (window.title ?? "Window") + " #\(id)"
        frame = window.frame
    }
    static func windows() async throws -> [SCWindow] {
        try Task.checkCancellation()
        do {
            let result = try await SCShareableContent.excludingDesktopWindows(true,onScreenWindowsOnly:true)
            try Task.checkCancellation()
            return result.windows
        } catch {
            try Task.checkCancellation()
            throw ScreenAccess.failure("Window list",error)
        }
    }
    func resolve() async throws -> SCWindow {
        guard let w = try await Self.windows().first(where: { $0.windowID == id }),
              let fresh = Target(w), fresh.pid == pid, fresh.bundle == bundle,
              fresh.label == label, fresh.frame == frame else { throw Issue("Window changed. Refresh the list.") }
        return w
    }
}
struct Snapshot {
    let id = UUID()
    let target: Target
    let image: CGImage
    let jpeg: Data
    let text: String
    let labels: [VisibleLabel]
    static func take(_ target: Target) async throws -> Snapshot {
        let window = try await target.resolve()
        try Task.checkCancellation()
        let filter = SCContentFilter(desktopIndependentWindow:window)
        let config = SCStreamConfiguration()
        config.ignoreShadowsSingleWindow = true
        let ratio = min(2,1600/max(target.frame.width,target.frame.height))
        config.width = Int(target.frame.width*ratio)
        config.height = Int(target.frame.height*ratio)
        config.showsCursor = false
        let image: CGImage
        do {
            image = try await SCScreenshotManager.captureImage(contentFilter:filter,configuration:config)
        } catch {
            try Task.checkCancellation()
            throw ScreenAccess.failure("Window capture",error)
        }
        try Task.checkCancellation()
        guard let jpeg = NSBitmapImageRep(cgImage:image).representation(using:.jpeg,properties:[.compressionFactor:0.86])
        else { throw Issue("Could not encode the selected window.") }
        let ocr = VNRecognizeTextRequest()
        ocr.recognitionLevel = .accurate
        try VNImageRequestHandler(cgImage:image,options:[:]).perform([ocr])
        let labels = (ocr.results ?? []).compactMap { observation -> VisibleLabel? in
            guard let candidate = observation.topCandidates(1).first else { return nil }
            let box = observation.boundingBox
            return VisibleLabel(text:candidate.string,mark:Mark(x:Double(box.midX) * 1000, y:(1 - Double(box.midY)) * 1000))
        }
        let text = labels.map(\.text).joined(separator:"\n")
        return Snapshot(target:target,image:image,jpeg:jpeg,text:text,labels:labels)
    }
}

// The sole action is a fixed, reversible change in the separate training app.
@MainActor enum Training {
    static func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element,name as CFString,&value) == .success else { return nil }
        return value
    }
    static func checkbox(_ target: Target) throws -> AXUIElement {
        guard target.bundle == Policy.fixture, AXIsProcessTrusted(),
              NSRunningApplication(processIdentifier:target.pid)?.bundleIdentifier == Policy.fixture else {
            throw Issue("Open the fixture and enable Accessibility for this exercise.")
        }
        let app = AXUIElementCreateApplication(target.pid)
        AXUIElementSetMessagingTimeout(app,0.4)
        guard let windows = attribute(app,"AXWindows") as? [AXUIElement], windows.count == 1,
              let window = windows.first, attribute(window,"AXTitle") as? String == "Voxa Practice" else {
            throw Issue("Expected one practice window.")
        }
        var queue = [window]
        for _ in 0..<80 {
            guard let node = queue.popLast() else { break }
            if attribute(node,"AXRole") as? String == "AXCheckBox",
               attribute(node,"AXIdentifier") as? String == "practice.flag",
               (attribute(node,"AXEnabled") as? NSNumber)?.boolValue == true { return node }
            queue += attribute(node,"AXChildren") as? [AXUIElement] ?? []
        }
        throw Issue("Practice checkbox unavailable.")
    }
    static func value(_ node: AXUIElement) throws -> Bool {
        guard let n = attribute(node,"AXValue") as? NSNumber else { throw Issue("Cannot verify checkbox.") }
        return n.boolValue
    }
    static func apply(_ shot: Snapshot, _ approval: Approval, from: Bool) async throws -> String {
        let t = shot.target
        _ = try await t.resolve()
        let control = try checkbox(t)
        guard try value(control) == from else { throw Issue("Checkbox changed. Review again.") }
        try approval.validate(mode:.execute,bundle:t.bundle,id:shot.id,target:t.id,process:t.pid,
                              now:ProcessInfo.processInfo.systemUptime,stopped:Task.isCancelled)
        guard AXIsProcessTrusted(),
              AXUIElementPerformAction(control,"AXPress" as CFString) == .success else {
            throw Issue("Practice action unavailable. Check the fixture.")
        }
        try await Task.sleep(for:.milliseconds(350))
        guard try value(checkbox(t)) != from else { throw Issue("Dispatched but change unverified. Inspect the checkbox.") }
        return "Verified · Practice checkbox " + (from ? "cleared" : "checked")
    }
}
