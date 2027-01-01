import AppKit
import SwiftUI
import ApplicationServices

@MainActor enum FrontWindow {
    static func current(_ pid:pid_t) async throws -> Target {
        let windows = try await Target.windows()
        let targets = windows.compactMap { Target($0) }.filter { $0.pid == pid }
        guard let rows = CGWindowListCopyWindowInfo([.optionOnScreenOnly,.excludeDesktopElements],kCGNullWindowID) as? [[String:Any]],
              let row = rows.first(where:{ ($0[kCGWindowOwnerPID as String] as? Int32) == pid && ($0[kCGWindowLayer as String] as? Int) == 0 }),
              let id = row[kCGWindowNumber as String] as? UInt32, let target = targets.first(where:{$0.id == id}) else {
            throw Issue("No eligible front window. Check Screen Recording access and close floating dialogs.")
        }
        try check(target)
        return target
    }

    static func check(_ target:Target) throws {
        try Task.checkCancellation()
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier == target.pid,
              let rows = CGWindowListCopyWindowInfo([.optionOnScreenOnly,.excludeDesktopElements],kCGNullWindowID) as? [[String:Any]],
              let row = rows.first(where:{ ($0[kCGWindowOwnerPID as String] as? Int32) == target.pid && ($0[kCGWindowLayer as String] as? Int) == 0 }),
              row[kCGWindowNumber as String] as? UInt32 == target.id else { throw Issue("Focus changed. Stopped.") }
    }

    static func scroll(_ target:Target,down:Bool) throws {
        try check(target)
        guard AXIsProcessTrusted(), NSEvent.pressedMouseButtons == 0,
              NSEvent.modifierFlags.intersection([.command,.control,.option,.shift]).isEmpty else {
            throw Issue("Allow Accessibility and release keyboard modifiers and mouse buttons.")
        }
        let point = CGPoint(x:target.frame.midX,y:target.frame.minY+target.frame.height*0.64)
        guard target.visible(at:point), let event = CGEvent(scrollWheelEvent2Source:nil,units:.pixel,wheelCount:1,wheel1:down ? -460 : 460,wheel2:0,wheel3:0) else {
            throw Issue("Uncover the center of the target window to scroll.")
        }
        event.location = point
        event.flags = []
        event.postToPid(target.pid)
    }

    static func press(_ target:Target,at point:CGPoint,label:String) throws {
        try check(target)
        guard AXIsProcessTrusted(), target.visible(at:point) else { throw Issue("Uncover the label and allow Accessibility.") }
        let app = AXUIElementCreateApplication(target.pid)
        AXUIElementSetMessagingTimeout(app,0.15)
        var hit:AXUIElement?
        guard AXUIElementCopyElementAtPosition(app,Float(point.x),Float(point.y),&hit) == .success, var node = hit else {
            throw Issue("Label visible, but the app exposes no matching control.")
        }
        for _ in 0..<7 {
            let role = Training.attribute(node,"AXRole") as? String ?? ""
            if ScreenTask.canPress(label,role:role) {
                let names = ["AXTitle","AXDescription"].compactMap { Training.attribute(node,$0) as? String }
                var pid:pid_t = 0
                guard names.contains(where:{ScreenTask.key($0) == ScreenTask.key(label)}),
                      AXUIElementGetPid(node,&pid) == .success, pid == target.pid,
                      (Training.attribute(node,"AXEnabled") as? NSNumber)?.boolValue != false,
                      target.visible(at:point) else { break }
                try check(target)
                guard AXUIElementPerformAction(node,"AXPress" as CFString) == .success else { throw Issue("The app declined the press.") }
                return
            }
            guard let parent = DesktopAction.element(node,"AXParent") else { break }
            node = parent
        }
        throw Issue("Highlighted the text. No unique supported navigation control matched, so no click was sent.")
    }
}

extension Panel {
    func runScreenTask(_ task:ScreenTask) {
        guard let front = NSWorkspace.shared.frontmostApplication, front.processIdentifier != getpid() else {
            session.status = "Bring the target window forward before giving a live command."
            return
        }
        let pid = front.processIdentifier
        let name = front.localizedName ?? "App"
        let client = connection
        let execute = session.mode == .execute
        session.clear()
        session.run("Inspecting " + name) {
            let initial = try await FrontWindow.current(pid)
            if case .goal(let goal) = task {
                guard execute, client.service == .local, !Policy.privateText(goal),
                      try await Catalog.local().contains(client.model) else {
                    throw Issue("Agent needs Execute mode, a non-sensitive goal and an installed local Ollama vision model.")
                }
            }
            var history:[String] = []
            var previous:String?
            var lastPress:String?
            for turn in 0...3 {
                let target:Target
                if turn == 0 { target = initial } else { target = try await FrontWindow.current(pid) }
                try FrontWindow.check(target)
                guard target.id == initial.id else { throw Issue("Window changed. Stopped before the next step.") }
                session.phase = "Viewing " + name
                let shot = try await Snapshot.take(target)
                try FrontWindow.check(target)
                session.screenState.check = .captured
                if task == .inspect { return "Local capture · " + name + " · " + String(shot.labels.count) + " text regions. Image discarded." }
                if previous == shot.text {
                    return "No visible text change after the action. Stopped without repeating it."
                }
                if turn > 0 {
                    if case .scroll = task { return "Scrolled in " + name + ". Visible text changed." }
                    if case .press = task { return "Pressed the control. Visible text changed." }
                }
                var action = task
                var current = shot
                if case .goal(let goal) = task {
                    session.phase = "Planning " + String(turn+1)
                    let step = try await client.nextScreenStep(goal,history:history,jpeg:shot.jpeg)
                    try FrontWindow.check(target)
                    current = try await Snapshot.take(target)
                    try FrontWindow.check(target)
                    guard current.text == shot.text else { throw Issue("Screen changed while planning. Stopped.") }
                    switch step.action {
                    case "answer": return "Model · " + (step.answer ?? "")
                    case "up","down": action = .scroll(step.action == "down")
                    case "point": action = .find(step.label ?? "")
                    case "press": action = .press(step.label ?? "")
                    default: throw Issue("Invalid action.")
                    }
                }
                previous = current.text
                switch action {
                case .scroll(let down):
                    guard turn < 3 else { return "Reached three actions. Check the window." }
                    try FrontWindow.scroll(target,down:down)
                    history.append(down ? "Scrolled down" : "Scrolled up")
                case .find(let label), .press(let label):
                    guard let mark = try ScreenTask.unique(label,in:current.labels) else {
                        if case .find = task, turn < 3 {
                            try FrontWindow.scroll(target,down:true)
                            history.append("Scrolled down")
                            try await Task.sleep(for:.milliseconds(360))
                            continue
                        }
                        throw Issue("No exact visible match. Use the full label.")
                    }
                    let point = try mark.position(in:target.frame)
                    guard target.visible(at:point) else { throw Issue("The label is covered.") }
                    session.pointer.show(point,target:target)
                    guard case .press = action else { return "Found the label in " + name + "." }
                    guard execute else { return "Guide highlighted the label. Switch to Execute to press supported navigation controls." }
                    guard turn < 3, lastPress != ScreenTask.key(label) else { return "Stopped before repeating a press or exceeding three actions." }
                    try FrontWindow.press(target,at:point,label:label)
                    lastPress = ScreenTask.key(label)
                    history.append("Pressed " + label)
                default: throw Issue("Unsupported screen step.")
                }
                session.phase = "Checking result"
                try await Task.sleep(for:.milliseconds(360))
            }
            return "Action limit reached."
        }
    }
}
