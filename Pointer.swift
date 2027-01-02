import SwiftUI
import AppKit

// This panel is an annotation only. It never moves the user's mouse.
@MainActor final class Pointer {
    private var panel: NSPanel?
    private var animation: Task<Void,Never>?
    func hide() {
        animation?.cancel()
        animation = nil
        panel?.orderOut(nil)
        panel = nil
    }
    func locate() {
        guard let height = NSScreen.screens.first?.frame.height else { return }
        let cursor = NSEvent.mouseLocation
        show(CGPoint(x:cursor.x,y:height-cursor.y),target:nil)
    }
    // Use only window geometry for launch feedback, never an image.
    func highlightWindow(of app:NSRunningApplication) {
        guard let rows = CGWindowListCopyWindowInfo([.optionOnScreenOnly,.excludeDesktopElements],kCGNullWindowID) as? [[String:Any]] else { return }
        for row in rows {
            guard row[kCGWindowOwnerPID as String] as? Int32 == app.processIdentifier,
                  row[kCGWindowLayer as String] as? Int == 0,
                  let dict = row[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation:dict as CFDictionary),
                  frame.width > 100, frame.height > 80 else { continue }
            show(CGPoint(x:frame.minX+60,y:frame.minY+54),target:nil)
            return
        }
    }
    func show(_ point: CGPoint, target: Target?) {
        hide()
        guard let height = NSScreen.screens.first?.frame.height else { return }
        let end = Mark.cocoa(point,primaryHeight:height)
        let p = NSPanel(contentRect:CGRect(x:0,y:0,width:24,height:26),
                        styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        p.level = .statusBar
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.ignoresMouseEvents = true
        p.hidesOnDeactivate = false
        p.collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary,.ignoresCycle]
        p.contentView = NSHostingView(rootView:Beacon())
        panel = p
        let reduce = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        p.alphaValue = reduce ? 1 : 0.76
        animation = Task { @MainActor [weak self] in
            // The tip lands at the target immediately. Only opacity changes.
            guard !Task.isCancelled else { return }
            p.setFrameOrigin(CGPoint(x:end.x-4,y:end.y-22))
            p.orderFrontRegardless()
            if !reduce {
                await NSAnimationContext.runAnimationGroup { context in
                    context.duration = 0.11
                    p.animator().alphaValue = 1
                }
            }
            for _ in 0..<(target == nil ? 8 : 16) {
                guard !Task.isCancelled else { return }
                if let target, !target.visible(at:point) { break }
                try? await Task.sleep(for:.milliseconds(250))
            }
            if !Task.isCancelled { self?.hide() }
        }
    }
}

// The pointer has a fixed (4,4) tip and a split tail matching the icon.
private struct PointerHead: Shape {
    func path(in rect:CGRect) -> Path {
        var path = Path()
        path.move(to:CGPoint(x:4,y:4))
        path.addLine(to:CGPoint(x:20,y:13))
        path.addQuadCurve(to:CGPoint(x:19.5,y:15),control:CGPoint(x:21.5,y:14.2))
        path.addLine(to:CGPoint(x:13,y:15.6))
        path.addLine(to:CGPoint(x:9.5,y:21))
        path.addQuadCurve(to:CGPoint(x:7.7,y:20.5),control:CGPoint(x:8.3,y:22.6))
        path.closeSubpath()
        return path
    }
}

struct Beacon: View {
    var body: some View {
        PointerHead()
            .fill(LinearGradient(colors:[Ink.violet,Ink.accent,Color(red:0.01,green:0.22,blue:0.25)],
                                 startPoint:.topLeading,endPoint:.bottomTrailing))
            .overlay(PointerHead().stroke(.white,style:StrokeStyle(lineWidth:1.6,lineJoin:.round)))
            .shadow(color:.black.opacity(0.55),radius:1.4,y:1)
            .frame(width:24,height:26)
    }
}

extension Target {
    func visible(at point: CGPoint) -> Bool {
        guard let rows = CGWindowListCopyWindowInfo([.optionOnScreenOnly,.excludeDesktopElements],kCGNullWindowID) as? [[String:Any]] else { return false }
        for row in rows {
            guard let dict = row[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation:dict as CFDictionary),
                  bounds.contains(point), let number = row[kCGWindowNumber as String] as? UInt32,
                  let owner = row[kCGWindowOwnerPID as String] as? Int32 else { continue }
            if owner == getpid(), (row[kCGWindowLayer as String] as? Int) == Int(NSWindow.Level.statusBar.rawValue) { continue }
            return number == id && owner == pid && bounds == frame
        }
        return false
    }
}

struct FloatingStyle: NSViewRepresentable {
    let compact: Bool
    let session: Session
    final class Host: NSView {
        weak var session: Session?
        var requested = false
        var applied: Bool?
        var previous: NSRect?
        override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); apply() }
        func apply() {
            guard let w = window else { return }
            session?.mainWindow = w
            guard applied != requested else { return }
            applied = requested
            w.level = requested ? .floating : .normal
            w.isMovableByWindowBackground = requested
            if requested, let area = w.screen?.visibleFrame ?? NSScreen.main?.visibleFrame {
                previous = w.frame
                w.setFrame(NSRect(x:area.midX-235,y:area.maxY-169,width:470,height:157),display:true,animate:false)
            } else if let previous { w.setFrame(previous,display:true,animate:false) }
        }
    }
    func makeNSView(context: Context) -> Host { Host() }
    func updateNSView(_ view: Host, context: Context) {
        view.session = session
        view.requested = compact
        DispatchQueue.main.async { view.apply() }
    }
}
