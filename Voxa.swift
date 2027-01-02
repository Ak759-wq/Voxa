import SwiftUI
import Combine
import ApplicationServices
import AVFoundation

@main @MainActor struct Voxa: App {
    @StateObject private var session = Session()
    var body: some Scene {
        Window("VOXA 0.7.6",id:"main") {
            Panel(session:session)
                .frame(minWidth:session.compact ? 448 : 640,idealWidth:session.compact ? 470 : 740,minHeight:session.compact ? 120 : 565,idealHeight:session.compact ? 124 : 780)
                .background(FloatingStyle(compact:session.compact,session:session))
                .onAppear {
                    session.recheck()
                    #if VOXA_SMOKE
                    Smoke.run(session)
                    #endif
                }
                .onDisappear { session.stop() }
        }.defaultSize(width:740,height:780)
        MenuBarExtra("VOXA",systemImage:session.live ? "mic.fill" : "wind") { Tray(session:session) }
    }
}

@MainActor struct Tray: View {
    @ObservedObject var session: Session
    @Environment(\.openWindow) var openWindow
    var body: some View {
        Text(session.live ? "Hands-free · " + session.phase : session.phase)
        if session.live { Button("End hands-free") { session.endLive() } }
        Button("Show VOXA") { openWindow(id:"main"); NSApp.activate(ignoringOtherApps:true) }
        Button("Float command bar") { session.settings = false; session.compact = true; openWindow(id:"main"); NSApp.activate(ignoringOtherApps:true) }.disabled(session.busy)
        Button("Settings") { session.compact = false; session.settings = true; openWindow(id:"main"); NSApp.activate(ignoringOtherApps:true) }.disabled(session.busy || session.listening)
        Button("Stop and clear") { session.stop() }
        Divider()
        Button("Quit") { session.stop(); NSApp.terminate(nil) }
    }
}

@MainActor final class Session: ObservableObject {
    weak var mainWindow: NSWindow?
    let pointer = Pointer()
    @Published var service: Service = Service.local
    @Published var model: String = Service.local.model
    @Published var base: String = ""
    @Published var free: Bool = true
    @Published var choices: [String] = [String]()
    @Published var mode: Mode = Mode.guide
    @Published var kind: GestureKind = GestureKind.click
    @Published var topic: String = ""
    @Published var previous: Bool = false
    @Published var testing: Bool = false
    var appContext = AppContext()
    var browserContext = BrowserContext()
    var chromeTabID:String?
    @Published var unmatchedApp:String?
    @Published var planReview: AppPlan?
    @Published var textReview: String?
    @Published var pendingWindow = false
    @Published var compact = false
    @Published var mark: Mark?
    @Published var action: DesktopAction?
    @Published var insertion = ""
    @Published var preparedLanguage = ""
    let voice = VoiceInput()
    @Published var settingsPage = 0
    @Published var home = true
    @Published var listening = false
    @Published var live = false
    @Published var directLive = false
    @Published var pendingSend: WhatsAppDraft?
    var reconnectAt: TimeInterval = 0
    var speechRetry = SpeechRetry()
    var linkSource = ""
    var nextCommand = NextCommand()
    var nextListen: Task<Void,Never>?
    func endLive() {
        nextListen?.cancel()
        nextListen = nil
        live = false
        directLive = false
        nextCommand = NextCommand()
        if listening { cancelVoice() }
    }
    @Published var talkKey = false
    @Published var agendaOpen = false
    @Published var settings = false
    @Published var phase = "Idle"
    @Published var status = "Ready · Set up voice or type a command."
    @Published var screenState = ScreenAccess()
    @Published var axReport = "Not tested"
    @Published var speechReport = "Speech test pending"
    @Published var micReport = "Not tested"
    var screen: Bool { screenState.usable }
    @Published var access = false
    @Published var registered = false
    @Published var busy = false
    @Published var history = [String]()
    @Published var shot: Snapshot?
    @Published var reply: Advice?
    @Published var question = ""
    @Published var approval: Approval?
    @Published var confirmCloud = false
    @Published var windows = [Target]()
    @Published var selected: UInt32 = 0
    @Published var key = ""
    private let hotkey = StopKey()
    let speech = AVSpeechSynthesizer()
    private var task: Task<Void,Never>?
    private var observers = [NSObjectProtocol]()
    init() {
        for name in [Notification.Name.halt,NSApplication.willResignActiveNotification] {
            observers.append(NotificationCenter.default.addObserver(forName:name,object:nil,queue:.main) { [weak self] n in
                Task { @MainActor in
                    if n.name == .halt { self?.stop() }
                    else { self?.action = nil; self?.approval = nil; self?.confirmCloud = false }
                }
            })
        }
        for name in [NSWorkspace.screensDidSleepNotification, NSWorkspace.sessionDidResignActiveNotification] {
            observers.append(NSWorkspace.shared.notificationCenter.addObserver(forName:name,object:nil,queue:.main) { [weak self] _ in
                Task { @MainActor in self?.stop() }
            })
        }
    }
    @Published var lastCheck: Date?
    func recheck() {
        let hadHint = screenState.hint
        let hadAccess = access
        screenState.refresh(CGPreflightScreenCaptureAccess())
        access = AXIsProcessTrusted()
        registered = hotkey.register()
        talkKey = hotkey.voiceRegistered
        if hadHint && !screenState.hint { clear(); windows = []; selected = 0 }
        if hadAccess != access { axReport = access ? "Trusted · verify to test" : "Not trusted by macOS" }
        if hadAccess && !access { action = nil; approval = nil }
        lastCheck = Date()
    }
    func requestAccessibility() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String:true]
        _ = AXIsProcessTrustedWithOptions(options as CFDictionary)
        recheck()
    }
    func listWindows() async throws -> String {
        let list = try await Target.windows().compactMap { Target($0) }
        try Task.checkCancellation()
        windows = list
        screenState.check = .listed(list.count)
        if !list.contains(where:{ $0.id == selected }) { selected = 0; clear() }
        return list.isEmpty ? "ScreenCaptureKit responded. Open a visible window and refresh." :
            "Found \(list.count) windows. Choose one in Workspace and press Capture."
    }
    func verifyAccess() {
        recheck()
        axReport = access ? "Trusted" : "Not trusted by macOS"
        if access, let finder = NSRunningApplication.runningApplications(withBundleIdentifier:"com.apple.finder").first {
            let app = AXUIElementCreateApplication(finder.processIdentifier)
            AXUIElementSetMessagingTimeout(app,0.4)
            var result: CFTypeRef?
            let code = AXUIElementCopyAttributeValue(app,"AXRole" as CFString,&result)
            axReport = code == .success ? "Finder role read OK" : "Trusted · Finder read returned \(code.rawValue)"
        }
        screenState.check = .untested
        run("Checking access") { try await self.listWindows() }
    }
    func clear() {
        planReview = nil
        textReview = nil
        pointer.hide(); mark = nil; action = nil; insertion = ""
        shot = nil; reply = nil; approval = nil; confirmCloud = false
        speech.stopSpeaking(at:.immediate)
    }
    func cancelVoice() {
        nextListen?.cancel()
        nextListen = nil
        live = false
        directLive = false
        nextCommand = NextCommand()
        voice.cancel()
        listening = false
        question = ""
        phase = "Ready"; status = "Voice cancelled"
    }
    func stop() {
        pendingSend = nil
        cancelVoice()
        appContext = AppContext()
        browserContext = BrowserContext()
        chromeTabID = nil
        unmatchedApp = nil
        task?.cancel()
        clear()
        pendingWindow = false
        windows = []; selected = 0; question = ""; key = ""
        phase = "Stopped"; status = "Stopped · Already dispatched actions may have completed."
    }
    func run(_ label: String, after: (@MainActor () -> Void)? = nil, _ work: @escaping @MainActor () async throws -> String) {
        guard !busy else { return }
        busy = true; phase = label; status = label + "…"
        task = Task { @MainActor in
            var success = false
            defer {
                busy = false; task = nil
                if success && !Task.isCancelled { after?() }
            }
            let start = Date()
            do {
                try Task.checkCancellation()
                let result = try await work()
                try Task.checkCancellation()
                status = result; phase = listening ? "Listening" : "Ready"; success = true
                history.insert(label + " · " + result + String(format:" · %.2fs",-start.timeIntervalSinceNow),at:0)
            } catch {
                if !Task.isCancelled {
                    if let failure = error as? ScreenFailure {
                        screenState.check = .failed(failure.summary)
                        clear(); windows = []; selected = 0
                    }
                    nextCommand.retainIndependent()
                    status = error.localizedDescription; phase = listening ? "Listening" : "Stopped"
                    history.insert(label + " · " + error.localizedDescription + String(format:" · %.2fs",-start.timeIntervalSinceNow),at:0)
                }
            }
            history = Array(history.prefix(15))
        }
    }
}

@MainActor struct Panel: View {
    @ObservedObject var session: Session
    @AppStorage("appControls.askBeforeQuit") var confirmQuit = AppPlan.askBeforeQuitDefault
    @AppStorage("voice.focused") var focusedTyping = false
    @AppStorage("voice.auto") var autoRun = true
    @AppStorage("voice.legacy") var legacySpeech = false
    @AppStorage("voice.directServer") var directServer = false
    @AppStorage("voice.online") var onlineSpeech = false
    @AppStorage("voice.terms") var voiceTerms = ""
    @AppStorage("voice.autoAgent") var autoAgent = false
    @AppStorage("voice.echo") var reduceEcho = true
    @AppStorage("voice.longPauses") var longPauses = false
    @AppStorage("voice.locale") var language = "en-US"
    @AppStorage("day") private var day = ""
    @AppStorage("cloudAttempts") private var attempts = 0
    var today: String { String(Int(Date().timeIntervalSince1970/86400)) }
    var count: Int { day == today ? attempts : 0 }
    var address: String { session.service == .custom ? session.base : session.service.endpoint }
    var connection: Connection { Connection(service:session.service,base:session.base,key:session.key,model:session.model) }
    private var cloudMessage: String {
        let content: String = session.testing
            ? "Text test only."
            : "Share the entire pictured window and question. OCR checks can miss secrets. Use only non-sensitive demo data."
        let pricing: String = session.free ? "Free only" : "Charges may apply."
        return [content, address, session.model, pricing].joined(separator: "\n")
    }
    private var modeSelection: SwiftUI.Binding<Mode> { $session.mode }
    private var actionSelection: SwiftUI.Binding<GestureKind> { $session.kind }
    private var topicText: SwiftUI.Binding<String> { $session.topic }

    func lookup() {
        session.choices = []
        session.run("Discovering models") {
            let found = session.service == .local ? try await Catalog.local() : try await Catalog.router()
            try Task.checkCancellation()
            session.choices = found
            if !found.contains(session.model) { session.model = found.first ?? "" }
            return found.isEmpty ? "No matching models found." : "Found \(found.count) vision models."
        }
    }
    func requestText(_ text:String) {
        session.clear()
        session.pendingWindow = false
        guard (1...1200).contains(text.count), !Policy.privateText(text) else {
            session.status = "Text request blocked. Use a shorter, non-sensitive prompt."
            return
        }
        if session.service == .local { sendText(text) }
        else { session.textReview = text; session.status = "Review text before sharing." }
    }

    func sendText(_ text:String) {
        let c = connection
        let onlyFree = session.free
        session.run("Thinking") {
            _ = try c.request(question:text,jpeg:nil,planning:true)
            var catalog:[String] = []
            if c.service == .router && onlyFree { catalog = try await Catalog.router() }
            if c.service == .local {
                do {
                    let installed = try await Catalog.local()
                    guard installed.contains(c.model) else { throw Issue("Choose an installed local vision model in Settings.") }
                } catch is URLError { throw Issue("Start Ollama or select a provider in Settings. No action ran.") }
            }
            try Task.checkCancellation()
            try Policy.permit(c,free:onlyFree,catalog:catalog,count:count)
            guard session.question == text, session.service == c.service, session.model == c.model,
                  address == (c.service == .custom ? c.base : c.service.endpoint), session.free == onlyFree else {
                throw Issue("Request changed. Please retry.")
            }
            if c.service != .local { let next = count + 1; day = today; attempts = next }
            let result = try await c.plan(text)
            try Task.checkCancellation()
            guard session.question == text else { throw Issue("Discarded a stale reply.") }
            switch result {
            case .answer(let answer):
                session.reply = Advice(answer:answer,x:nil,y:nil)
                return "Text answer ready."
            case .plan(let plan):
                session.planReview = plan
                return "Review proposed steps."
            }
        }
    }
    func submit(_ test: Bool) {
        session.testing = test
        if !test && session.service != .local && session.compact {
            session.compact = false
            session.home = false
            session.status = "Review the screenshot, then press Ask again to share."
            return
        }
        if session.service == .local { send(test) }
        else { session.confirmCloud = true }
    }
    func send(_ test: Bool) {
        let c = connection
        let question = session.question
        let shot = test ? nil : session.shot
        session.reply = nil; session.mark = nil; session.pointer.hide()
        session.run(test ? "Testing" : "Planning") {
            if !test {
                guard let shot else { throw Issue("Refresh the window first.") }
                if session.service != .local {
                    try Policy.permitCloud(bundle:shot.target.bundle,text:shot.text,prompt:question)
                }
            }
            let catalog: [String]
            if session.service == .router && session.free { catalog = try await Catalog.router() }
            else if session.service == .local {
                let installed = try await Catalog.local()
                guard installed.contains(session.model) else { throw Issue("Choose an installed local vision model. Try Discover.") }
                catalog = []
            } else { catalog = [] }
            try Task.checkCancellation()
            try Policy.permit(c,free:session.free,catalog:catalog,count:count)
            _ = try c.request(question:"",jpeg:nil)
            if !test, let shot {
                _ = try await shot.target.resolve()
                try Task.checkCancellation()
                guard session.shot?.id == shot.id else { throw Issue("Snapshot changed. Capture again.") }
            }
            if session.service != .local {
                let next = count+1
                day = today; attempts = next
            }
            let instruction = session.mode == .execute ? Mode.guide.instruction : session.mode.instruction
            let result = try await c.ask(instruction + "\n" + question,jpeg:shot?.jpeg)
            try Task.checkCancellation()
            if test { return "Text connection passed. Image support still needs a real request." }
            session.reply = session.mode == .observe ? Advice(answer:result.answer,x:nil,y:nil) : result
            if let x = session.reply?.x, let y = session.reply?.y {
                session.mark = Mark(x:x,y:y)
                if session.mode == .execute { session.home = false }
                if session.mode == .guide || session.mode == .execute {
                    do { try await displayMark() } catch { return "Suggestion ready · Uncover the target and use Point." }
                }
            }
            return "Response received · No input sent"
        }
    }
    func refresh() {
        session.clear(); session.windows = []; session.selected = 0
        session.run("Listing windows") { try await session.listWindows() }
    }
    func capture() {
        guard let target = session.windows.first(where:{$0.id == session.selected}) else { return }
        session.clear()
        session.run("Observing") {
            let shot = try await Snapshot.take(target)
            try Task.checkCancellation()
            session.screenState.check = .captured
            session.shot = shot
            return "Review this snapshot before sharing."
        }
    }
    func prepare(_ shot: Snapshot) {
        do {
            session.previous = try Training.value(Training.checkbox(shot.target))
            session.approval = Approval(observation:shot.id,window:shot.target.id,pid:shot.target.pid,
                                        created:ProcessInfo.processInfo.systemUptime)
        } catch { session.status = error.localizedDescription }
    }
    func vault(_ work: () throws -> Void) {
        do { try work(); session.status = "Keychain updated." } catch { session.status = error.localizedDescription }
    }
    func permission(_ title:String, _ granted:Bool, _ pane:String, detail:String? = nil) -> some View {
        HStack {
            Image(systemName:granted ? "checkmark.circle.fill" : "circle").foregroundStyle(granted ? Ink.text : Color.secondary)
            Text(title)
            Spacer()
            Text(detail ?? (granted ? "Granted" : "Inactive for this app")).foregroundStyle(.secondary)
            Button("Settings ↗") { NSWorkspace.shared.open(URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_" + pane)!) }
        }
    }
    var desktopPermissions: some View {
        VStack(alignment:.leading,spacing:12) {
            SectionTitle("Mac permissions","lock.shield")
            Text("Screen Recording lets you choose and capture one window. Accessibility is needed for approved window actions. Reopen after granting access if needed.").foregroundStyle(.secondary)
            permission("Screen Recording",session.screen,"ScreenCapture",detail:session.screenState.description)
            permission("Accessibility",session.access,"Accessibility")
            HStack {
                if !session.screen { Button("Request screen access") { _ = CGRequestScreenCaptureAccess(); session.recheck() } }
                if !session.access { Button("Request Accessibility") { session.requestAccessibility() } }
                Button("Verify access") { session.verifyAccess() }
            }
            if let checked = session.lastCheck {
                HStack {
                    Text("Checked at " + checked.formatted(date:.omitted,time:.standard))
                    Spacer()
                    Button("Show running app in Finder") {
                        NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
                    }
                }
                Text(Bundle.main.bundleURL.path).font(.caption.monospaced()).textSelection(.enabled)
                Text(accessReport).textSelection(.enabled).font(.caption.monospaced())
                if !session.screen || !session.access {
                    Text("Already enabled? Quit VOXA with ⌘Q and reopen this exact app. An older copy can have the same name.").foregroundStyle(.secondary)
                }
            }
            if NSRunningApplication.runningApplications(withBundleIdentifier:Bundle.main.bundleIdentifier ?? "local.voxa.screenguide").count > 1 {
                Text("Multiple copies are open. Quit them all and reopen just this one.").foregroundStyle(.orange)

            }
        }
    }
    var setup: some View {
        VStack(alignment:.leading,spacing:14) {
            Text("Settings").font(.system(size:25,weight:.bold)).accessibilityAddTraits(.isHeader)
            Picker("Settings section",selection:$session.settingsPage) {
                Text("Voice").tag(0)
                Text("Permissions").tag(1)
                Text("Model & API key").tag(2)
            }.pickerStyle(.segmented).labelsHidden().controlSize(.large)
            switch session.settingsPage {
            case 1: desktopPermissions.surface()
            case 2: modelOptions.surface()
            default: voiceOptions.surface()
            }
        }
    }
    var modelOptions: some View {
        VStack(alignment:.leading,spacing:14) {
            SectionTitle("Model connection","cpu")
            Toggle("Free only · Local or verified OpenRouter :free models",isOn:$session.free)
            Picker("Provider",selection:$session.service) {
                ForEach(Service.allCases,id:\.self) { Text($0.rawValue).tag($0) }
            }.pickerStyle(.segmented).labelsHidden()
            .onChange(of:session.service) { _,new in
                session.key = ""; session.base = ""; session.model = new.model; session.choices = []; session.clear()
            }
            if session.service == .custom {
                TextField("Trusted HTTPS base URL including /v1",text:$session.base).onChange(of:session.base) { _,_ in session.key = "" }
            } else { Text(address).foregroundStyle(.secondary).textSelection(.enabled) }
            if session.service == .local || session.service == .router {
                HStack {
                    Button(session.service == .local ? "Discover installed models" : "Find free vision models") { lookup() }
                    if !session.choices.isEmpty {
                        Menu("Choose model") { ForEach(session.choices,id:\.self) { name in Button(name) { session.model = name } } }
                    }
                }
            }
            Text("Vision model ID").font(.headline)
            TextField("Vision model ID",text:$session.model)
            if session.service == .local {
                Text("Run Ollama locally. Try ollama pull qwen2.5vl:3b in Terminal first.").textSelection(.enabled)
            } else {
                Text("API key").font(.headline)
                SecureField("Your API key",text:$session.key)
                if session.service != .custom {
                    HStack {
                        Button("Save to Keychain") { vault { try Vault.store(session.key,session.service) } }.disabled(session.key.isEmpty)
                        Button("Load") { vault { session.key = try Vault.load(session.service) } }
                        Button("Forget") { vault { try Vault.delete(session.service); session.key = "" } }
                        Link("Get key ↗",destination:URL(string:session.service == .router ? "https://openrouter.ai/keys" : "https://aistudio.google.com/apikey")!)
                    }
                }
                Text("Cloud attempts today · \(count)/20. Provider retention and pricing apply. Gemini free access depends on your project. Custom keys stay in memory.").foregroundStyle(.secondary)
            }
            HStack {
                Button("Test with text") { submit(true) }
                Spacer()
                Button("Choose a window") { session.settings = false; session.home = false; refresh() }.buttonStyle(.borderedProminent).tint(Ink.accent)
            }
        }.textFieldStyle(.roundedBorder)
    }
    func displayMark() async throws {
        guard let shot = session.shot, let mark = session.mark, session.mode != .observe else { throw Issue("Select a target first.") }
        _ = try await shot.target.resolve()
        try Task.checkCancellation()
        let point = try mark.position(in:shot.target.frame)
        guard shot.target.visible(at:point) else { throw Issue("Uncover the target or move the bar aside.") }
        session.pointer.show(point,target:shot.target)
    }
    func pointNow() {
        session.run("Pointing") {
            try await displayMark()
            return "Highlighted · No input sent"
        }
    }
    func scope(_ shot:Snapshot) throws -> ControlScope {
        guard let mark = session.mark, session.registered, session.mode == .execute,
              session.selected == shot.target.id else { throw Issue("Select a spot in Execute and recheck Stop.") }
        return ControlScope(observation:shot.id,pid:shot.target.pid,window:shot.target.id,bundle:shot.target.bundle,
                            mark:mark,kind:session.kind,text:session.kind == .type ? session.insertion : "")
    }
    func reviewControl() {
        guard let shot = session.shot else { return }
        session.run("Checking control") {
            try await displayMark()
            let plan = try DesktopAction.make(scope(shot),target:shot.target,mode:session.mode)
            try Task.checkCancellation()
            session.action = plan
            return "Review the action and destination"
        }
    }
    var controlRow: some View {
        HStack {
            Picker("Action",selection:actionSelection) {
                ForEach(GestureKind.allCases,id:\.self) { Text($0.rawValue).tag($0) }
            }.labelsHidden().frame(width:115)
            if session.kind == .type {
                TextField("Text to insert",text:$session.insertion).textFieldStyle(.roundedBorder)
            }
            Spacer()
            Button("Point") { pointNow() }.disabled(session.mark == nil)
            Button("Review…") { reviewControl() }.buttonStyle(.borderedProminent).tint(Ink.accent)
                .disabled(session.mark == nil || !session.registered || (session.kind == .type && session.insertion.isEmpty))
        }
    }
    private var barWindow: some View {
        Picker("Window",selection:$session.selected) {
            Text("Choose window").tag(UInt32(0))
            ForEach(session.windows) { Text($0.label).tag($0.id) }
        }.labelsHidden().frame(maxWidth:.infinity)
            .onChange(of:session.selected) { _,_ in session.clear() }
            .disabled(session.busy || session.listening)
    }
    private var barFeedback: String {
        if session.pendingWindow && !session.busy && !session.windows.isEmpty {
            return session.selected == 0 ? "Select a window for Run, or use Text AI without a screenshot." : "Run uses this window. Text AI sends only your words."
        }
        return session.reply?.answer ?? session.status
    }
    var commandBar: some View {
        VStack(spacing:6) {
            HStack(spacing:7) {
                Button { session.pointer.locate() } label: {
                    Image(systemName:"cursorarrow.rays").foregroundStyle(Ink.text).font(.system(size:15,weight:.medium))
                }.buttonStyle(.plain).accessibilityLabel("Show pointer").help("Show pointer at your mouse")
                TextField("Speak or type",text:$session.question)
                    .font(.system(size:13,weight:.medium)).textFieldStyle(.plain)
                    .disabled(session.busy || session.listening)
                    .padding(.horizontal,9).padding(.vertical,6)
                    .background(Ink.paper,in:RoundedRectangle(cornerRadius:8))
                    .onSubmit { runCommand() }
                    .onChange(of:session.question) { _,new in
                        if session.pendingWindow && !session.busy {
                            switch Intent.parse(new) {
                            case .ask, .input: break
                            default: session.pendingWindow = false; session.endLive(); session.status = "Press Run for this command."
                            }
                        }
                    }
                if session.live && !session.busy {
                    if !session.directLive {
                        Button("Direct") {
                            session.endLive()
                            startLive(direct:true)
                        }.help("Switch to Apple Speech with echo reduction off. Use headphones.")
                    }
                    Button("Edit") {
                        let captured = session.question
                        session.endLive()
                        session.question = captured
                        session.status = "Voice paused. Edit the command and press Return."
                    }
                }
                if !session.pendingWindow { microphone }
                if !session.live || session.pendingWindow {
                    Button("Run") { runCommand() }
                        .disabled(session.busy || session.listening || session.question.isEmpty || (session.pendingWindow && session.selected == 0))
                }
                Button { session.compact = false } label: { Image(systemName:"arrow.up.left.and.arrow.down.right") }.accessibilityLabel("Expand").help("Expand")
                Button("Stop",role:.destructive) { session.stop() }.keyboardShortcut(.cancelAction)
            }
            HStack(spacing:6) {
                Picker("Mode",selection:modeSelection) {
                    ForEach(Mode.allCases,id:\.self) { Text($0.rawValue).tag($0) }
                }.labelsHidden().frame(width:90)
                barWindow
                Button { refresh() } label: { Image(systemName:"arrow.clockwise") }.accessibilityLabel("List windows").help("List windows")
                if session.pendingWindow {
                    Button("Text AI") { requestText(session.question) }
                    Button("Skip") { session.pendingWindow = false; session.question = ""; session.status = "Skipped" }
                } else if session.mark != nil {
                    Button("Point") { pointNow() }
                }
            }.disabled(session.busy || session.listening)
            HStack(spacing:6) {
                if session.busy { ProgressView().controlSize(.mini) }
                else if session.listening && session.phase == "Listening" {
                    TimelineView(.periodic(from: .now, by: 0.25)) { _ in
                        Text(session.voice.inputStatus == "No input" ? "Waiting for mic" : session.voice.inputStatus + " · Listening").foregroundStyle(Ink.text)
                    }
                }
                if session.busy || (session.listening && session.phase != "Listening") {
                    Text(session.listening && session.busy ? "Live · " + session.phase : session.phase).bold().foregroundStyle(Ink.text).lineLimit(1)
                }
                matchAppButton
                Text(barFeedback).lineLimit(2).help(barFeedback).frame(maxWidth:.infinity,alignment:.leading)
            }.font(.caption)
        }.controlSize(.small).padding(.horizontal,12).padding(.vertical,8).background(Ink.violet.opacity(0.055))
    }
    func preview(_ shot: Snapshot) -> some View {
        Image(decorative:shot.image,scale:1).resizable().scaledToFit()
            .overlay {
                GeometryReader { g in
                    Color.clear.contentShape(Rectangle()).onTapGesture { location in
                        guard session.mode != .observe, g.size.width > 0, g.size.height > 0 else { return }
                        session.pointer.hide()
                        session.mark = Mark(x:location.x*1000/g.size.width,y:location.y*1000/g.size.height)
                        session.status = "Spot selected · Point to view it on the desktop"
                    }
                }
                if let x = session.mark?.x, let y = session.mark?.y {
                    GeometryReader { g in
                        Circle().stroke(.white,lineWidth:6).frame(width:26,height:26)
                            .overlay(Circle().stroke(Ink.accent,lineWidth:3))
                            .position(x:g.size.width*x/1000,y:g.size.height*y/1000).allowsHitTesting(false)
                    }
                }
            }.clipShape(RoundedRectangle(cornerRadius:10))
    }
    func writeAgenda(_ text: String) {
        let picker = NSOpenPanel()
        picker.canChooseFiles = false
        picker.canChooseDirectories = true
        picker.allowsMultipleSelection = false
        picker.prompt = "Save new agenda here"
        picker.message = "Create one new text file and open it in TextEdit."
        guard picker.runModal() == .OK, let folder = picker.url else { return }
        session.run("Agenda") {
            guard let editor = NSWorkspace.shared.urlForApplication(withBundleIdentifier:"com.apple.TextEdit")
            else { throw Issue("TextEdit is unavailable.") }
            let writer = Task.detached { try Agenda.save(text,folder:folder) }
            let url = try await withTaskCancellationHandler(operation:{ try await writer.value },onCancel:{ writer.cancel() })
            try Task.checkCancellation()
            do {
                _ = try await NSWorkspace.shared.open([url],withApplicationAt:editor,configuration:NSWorkspace.OpenConfiguration())
            } catch { throw Issue("Agenda saved and verified. Open the new file manually in TextEdit.") }
            return "Verified new agenda file · Open requested in TextEdit"
        }
    }
    var workspace: some View {
        VStack(alignment:.leading,spacing:16) {
            HStack {
                Text("Workspace").font(.system(size:25,weight:.bold)).accessibilityAddTraits(.isHeader)
                Spacer()
                Label("Single window",systemImage:"macwindow").foregroundStyle(.secondary)
            }
            workspaceControls.surface()
        }
    }
    var workspaceControls: some View {
        VStack(alignment:.leading,spacing:14) {
            Picker("Mode",selection:modeSelection) {
                ForEach(Mode.allCases,id:\.self) { Text($0.rawValue).tag($0) }
            }.pickerStyle(.segmented).labelsHidden()
            if session.mode == .execute {
                DisclosureGroup("Local workflow · Create a meeting agenda",isExpanded:$session.agendaOpen) {
                    VStack(alignment:.leading,spacing:12) {
                        TextField("Meeting topic",text:topicText).textFieldStyle(.roundedBorder)
                        if let draft = try? Agenda.render(session.topic) {
                            Text(draft).textSelection(.enabled)
                            Button("Choose folder and save new file…") { writeAgenda(draft) }
                        } else { Text("Enter a short topic to preview the template. No model or capture required.") }
                    }.padding(.top,10)
                }
            }
            HStack {
                Button("Refresh") { refresh() }
                Picker("Window",selection:$session.selected) {
                    Text("Choose one window").tag(UInt32(0))
                    ForEach(session.windows) { Text($0.label).tag($0.id) }
                }.labelsHidden().onChange(of:session.selected) { _,_ in session.clear() }
                Button("Capture") { capture() }.buttonStyle(.borderedProminent).tint(Ink.accent).disabled(session.selected == 0)
            }
            if let shot = session.shot {
                preview(shot)
                HStack {
                    Text(shot.target.label).lineLimit(1)
                    Spacer()
                    Button("Discard") { session.clear() }
                }
                if session.mode == .execute {
                    Text("Pick a spot on the preview or ask for a target. Keep the spot visible on the desktop. Each action requires review.").foregroundStyle(.secondary)
                    controlRow
                    DisclosureGroup("Which controls work?") {
                        Text("Click Calculator digits, Preview page and zoom controls, Finder navigation or the practice checkbox. Insert text at the cursor in TextEdit or the practice title. For scrolling, mark the content inside a vertical scroll area. English button names and macOS Accessibility support are required.").textSelection(.enabled)
                    }
                    if shot.target.bundle == Policy.fixture {
                        Button("Practice shortcut · Review checkbox") { prepare(shot) }.disabled(!session.registered)
                    }
                } else if session.mode != .observe {
                    Button("Point on desktop") { pointNow() }.disabled(session.mark == nil)
                }
                Group {
                    DisclosureGroup("Read text locally · Apple Vision") {
                        Text(shot.text.isEmpty ? "No text recognized." : shot.text).textSelection(.enabled)
                    }
                    TextField("Ask about this window or use Mac Dictation…",text:$session.question,axis:.vertical)
                        .lineLimit(2...5).textFieldStyle(.roundedBorder).font(.title3)

                    HStack {
                        Text(session.model).foregroundStyle(.secondary)
                        Spacer()
                        Button("Ask " + session.service.rawValue) { submit(false) }.buttonStyle(.borderedProminent).tint(Ink.accent)
                            .disabled(session.question.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
                    }
                    if let answer = session.reply {
                        Text(answer.answer).textSelection(.enabled).font(.title3)
                        HStack {
                            Button("Read aloud") { session.speech.speak(AVSpeechUtterance(string:answer.answer)) }
                            Button("Mute") { session.speech.stopSpeaking(at:.immediate) }
                        }
                    }
                }
            } else {
                WindowGuide(mode:session.mode)
            }
        }
    }
    private var panelContent: some View {
        Group {
            if session.compact { commandBar }
            else { fullPanel }
        }
        .tint(Ink.text)
        .onReceive(NotificationCenter.default.publisher(for:NSApplication.didBecomeActiveNotification)) { _ in
            session.recheck()
        }
        .onReceive(NotificationCenter.default.publisher(for:.talk)) { _ in
            guard !session.busy, session.planReview == nil, session.textReview == nil, session.action == nil, session.approval == nil, !session.confirmCloud else { return }
            if session.live { session.endLive(); return }
            if !session.listening {
                session.settings = false
                session.home = true
                session.compact = true
                NSApp.activate(ignoringOtherApps:true)
                session.mainWindow?.makeKeyAndOrderFront(nil)
            }
            if autoRun && !session.listening { startLive() } else { voiceToggle() }
        }
        .onChange(of:session.question) { _,_ in session.reply = nil; session.mark = nil; if Intent.parse(session.question) != .pointer { session.pointer.hide() } }
        .onChange(of:session.settings) { _,open in if open { session.endLive(); session.clear() } }
        .onChange(of:session.compact) { _,floating in if !floating { session.pendingWindow = false; if session.live { session.endLive() } } }
        .onReceive(NotificationCenter.default.publisher(for:NSWindow.didMiniaturizeNotification)) { event in
            if (event.object as? NSWindow) === session.mainWindow { session.endLive() }
        }
        .onChange(of:session.mode) { _,new in
            session.approval = nil; session.action = nil; session.pointer.hide()
            if new == .observe { session.mark = nil; session.reply = nil }
        }
        .onChange(of:session.phase) { _,phase in if phase == "Stopped" && session.question.isEmpty { session.topic = "" } }
    }
    private var reviewedPanel: some View {
        panelContent.alert("Send text to " + session.service.rawValue + "?",isPresented:Binding(get:{ session.textReview != nil },set:{ if !$0 { session.textReview = nil } }),presenting:session.textReview) { text in
            Button("Cancel",role:.cancel) { session.status = "Text request cancelled." }
            Button("Send text once") { session.textReview = nil; sendText(text) }
        } message: { text in
            Text(verbatim:[text, address, session.model, session.free ? "Free only" : "Charges may apply.", "No screenshot or audio. Proposed actions need review."].joined(separator:"\n"))
        }
        .alert("Send this WhatsApp message?",isPresented:Binding(get:{ session.pendingSend != nil },set:{ if !$0 { session.pendingSend = nil } }),presenting:session.pendingSend) { draft in
            Button("Keep draft",role:.cancel) { session.status = "Kept in WhatsApp." }
            Button("Send") {
                session.pendingSend = nil
                session.run("Sending WhatsApp message") { try await draft.send() }
            }
        } message: { draft in
            Text(verbatim:draft.request.name + "\n" + draft.request.body)
        }
        .alert("Review app actions",isPresented:Binding(get:{ session.planReview != nil },set:{ if !$0 { session.planReview = nil } }),presenting:session.planReview) { plan in
            Button("Cancel",role:.cancel) { session.status = "Plan cancelled." }
            Button("Run once") { runPlan(plan) }
        } message: { plan in
            Text(verbatim:plan.summary + (plan.steps.contains(where:{ $0.operation == .quit }) ? "\nQuit asks the app to close all windows. Check for save prompts." : ""))
        }
    }
    private var actionPanel: some View {
        reviewedPanel
        .alert("Approve one action?",isPresented:Binding(get:{session.action != nil},set:{ if !$0 { session.action = nil } }),presenting:session.action) { plan in
            Button("Cancel",role:.cancel) { session.pointer.hide() }
            Button("Approve once") {
                guard let shot = session.shot, let current = try? scope(shot), !session.busy else { return }
                session.run("Executing") {
                    defer { session.clear() }
                    try await Task.sleep(for:.milliseconds(300))
                    return try await plan.perform(current:current,mode:session.mode)
                }
            }
        } message: { plan in Text(plan.description) }
    }
    private var cloudPanel: some View {
        actionPanel.alert("Send to \(session.service.rawValue)?",isPresented:$session.confirmCloud) {
            Button("Cancel",role:.cancel) {}
            Button("Send once") { send(session.testing) }
        } message: {
            Text(verbatim: cloudMessage)
        }
    }
    var body: some View {
        cloudPanel.alert("Change Agenda ready?",isPresented:Binding(get:{session.approval != nil},set:{ if !$0 { session.approval = nil } }),presenting:session.approval) { ticket in
            Button("Cancel",role:.cancel) {}
            Button(session.previous ? "Clear once" : "Check once") {
                guard let shot = session.shot, session.mode == .execute, session.registered else { return }
                session.clear()
                session.run("Practice") { try await Training.apply(shot,ticket,from:session.previous) }
            }
        } message: { _ in Text("Voxa Practice · Toggle one checkbox. Approval expires after 20 seconds.") }
    }
    func tab(_ title:String, _ icon:String, _ active:Bool, _ work:@escaping () -> Void) -> some View {
        Button(action:work) {
            Label(title,systemImage:icon).font(.system(size:13,weight:active ? .semibold : .regular))
                .foregroundStyle(active ? Ink.text : Color.primary)
                .padding(.horizontal,10).padding(.vertical,7)
                .background(active ? Ink.paper : Color.clear,in:RoundedRectangle(cornerRadius:8))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).disabled(session.listening || session.busy)
            .accessibilityAddTraits(active ? .isSelected : [])
    }
    private var navigation: some View {
        HStack(spacing:8) {
            logo.frame(width:35,height:35).accessibilityHidden(true)
            Text("Voxa").font(.system(size:17,weight:.bold))
            Spacer(minLength:4)
            HStack(spacing:1) {
                tab("Home","house",session.home && !session.settings) { session.settings = false; session.home = true }
                tab("Workspace","rectangle.on.rectangle",!session.home && !session.settings) { session.settings = false; session.home = false }
                tab("Settings","gearshape",session.settings) { session.settings = true; session.recheck() }
            }.padding(3).background(Color.primary.opacity(0.055),in:RoundedRectangle(cornerRadius:11))
            Spacer(minLength:4)
            Button { session.settings = false; session.compact = true } label: {
                Image(systemName:"rectangle.on.rectangle.angled").frame(width:20,height:18)
            }.keyboardShortcut("j",modifiers:[.command,.shift]).disabled(session.busy)
                .accessibilityLabel("Float command bar").help("Float command bar  ⇧⌘J")
            Button("Stop",role:.destructive) { session.stop() }.keyboardShortcut(.cancelAction)
        }.padding(.horizontal,19).padding(.vertical,12)
    }
    private var activity: some View {
        DisclosureGroup {
            if session.history.isEmpty { Text("Completed tasks will appear here.").foregroundStyle(.secondary) }
            ForEach(Array(session.history.enumerated()),id:\.offset) { row in
                Text(row.element).font(.callout).textSelection(.enabled).padding(.vertical,3)
            }
            if !session.history.isEmpty { Button("Clear history") { session.history = [] } }
        } label: {
            Label("Recent activity",systemImage:"clock.arrow.circlepath").font(.headline)
        }.surface(14,radius:12)
    }
    var fullPanel: some View {
        VStack(spacing:0) {
            navigation
            Divider()
            ScrollView {
                VStack(alignment:.leading,spacing:18) {
                    if session.settings { setup.disabled(session.busy || session.listening) }
                    else if session.home { homeScreen }
                    else { workspace.disabled(session.busy || session.listening) }
                    activity
                }.padding(22)
            }.background(Ink.violet.opacity(0.025))
            .id(session.settings ? "settings" : (session.home ? "home" : "workspace"))
            Divider()
            HStack(spacing:9) {
                if session.busy { ProgressView().controlSize(.small) }
                else { Image(systemName:session.listening ? "waveform" : "info.circle").foregroundStyle(Ink.text) }
                Text(session.status).textSelection(.enabled).font(.callout)
                Spacer()
                Text(session.registered ? "Stop  ⌥⌘." : "Global stop unavailable").foregroundStyle(.secondary).fixedSize()
            }.padding(.horizontal,20).padding(.vertical,11)
        }.background(Ink.canvas)
    }
}
