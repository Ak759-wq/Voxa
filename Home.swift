import ApplicationServices
import UniformTypeIdentifiers
import SwiftUI
import Speech
import AVFoundation

extension Panel {
    var logo: some View {
        Image(nsImage:NSApp.applicationIconImage).resizable().scaledToFit()
    }

    func startLive(direct: Bool = false) {
        guard !session.busy, !session.listening, !session.live else { return }
        session.settings = false
        session.home = true
        session.compact = true
        session.speechRetry = SpeechRetry()
        session.reconnectAt = 0
        session.directLive = direct
        session.live = true
        session.question = ""
        session.status = "Starting hands-free…"
        session.nextListen?.cancel()
        // One coordinator owns the whole session. No recursive rearming from callbacks.
        session.nextListen = Task { @MainActor in
            var cycle = LiveCycle()
            while !Task.isCancelled && session.live {
                try? await Task.sleep(for:.milliseconds(40))
                guard !Task.isCancelled, session.live else { return }
                let visible = session.compact && session.mainWindow?.isVisible == true && session.mainWindow?.isMiniaturized == false
                if ProcessInfo.processInfo.systemUptime < session.reconnectAt { continue }
                let waiting = session.pendingSend != nil || session.textReview != nil || session.planReview != nil || session.approval != nil || session.action != nil || session.confirmCloud
                if visible && session.listening && !session.busy && !waiting && !session.pendingWindow,
                   session.nextCommand.hasPending {
                    if let next = session.nextCommand.take(now:ProcessInfo.processInfo.systemUptime) {
                        receiveLive(next,queued:true)
                    } else { session.status = "Queued commands expired. Please repeat." }
                    continue
                }
                let working = session.busy || session.speech.isSpeaking || session.listening
                switch cycle.next(active:session.live,visible:visible,reviewing:waiting,working:working,
                                  pendingWindow:session.pendingWindow,now:ProcessInfo.processInfo.systemUptime) {
                case .end: session.endLive(); return
                case .wait: continue
                case .listen:
                    if session.pendingWindow {
                        session.pendingWindow = false
                        session.status = "Window request skipped. Listening again."
                    }
                    voiceToggle()
                }
            }
        }
    }
    var useLocal: Bool { SpeechSupport.modern && !legacySpeech }
    func requestVoice() {
        let selected = language
        let local = useLocal
        session.run(local ? "Preparing language files…" : "Checking voice access") {
            if local {
                session.preparedLanguage = ""
                try await VoiceInput.requestMicrophone()
                try Task.checkCancellation()
                let message = try await SpeechSupport.prepare(selected)
                try Task.checkCancellation()
                session.preparedLanguage = selected
                return message
            }
            try await VoiceInput.requestPermissions()
            return "Microphone and Speech Recognition granted. Press Start live or Talk once."
        }
    }
    var accessButton: some View {
        Button(useLocal ? "Prepare local speech" : "Enable microphone & speech") { requestVoice() }
            .disabled(session.listening || session.busy)
    }
    var voiceGranted: Bool {
        AVCaptureDevice.authorizationStatus(for:.audio) == .authorized &&
        (useLocal ? session.preparedLanguage == language : SFSpeechRecognizer.authorizationStatus() == .authorized)
    }

    func receiveLive(_ words:String,queued:Bool = false) {
        guard session.live, session.listening, session.compact, session.mainWindow?.isVisible == true,
              session.mainWindow?.isMiniaturized == false else { return }
        if !queued { session.speechRetry = SpeechRetry() }
        if Intent.parse(words) == .stop { session.stop(); return }
        if ChatRequest.parse(words) != nil && (session.busy || queued || session.nextCommand.hasPending) {
            session.status = "Wait for the action to finish, then repeat the message."
            return
        }
        if case .input(.type,_) = Intent.parse(words), session.busy || queued || session.nextCommand.hasPending {
            session.status = "Wait for the current action, then repeat Type at the intended caret."
            return
        }
        if session.busy || (!queued && session.nextCommand.hasPending) {
            let accepted = session.nextCommand.offer(words,now:ProcessInfo.processInfo.systemUptime)
            session.status = accepted ? "Next command queued" : "Queue full. Repeat your last command."
            return
        }
        session.listening = false
        session.question = words
        runCommand()
        guard session.live else { return }
        let reviewing = session.pendingSend != nil || session.planReview != nil || session.textReview != nil || session.pendingWindow || session.confirmCloud
        if reviewing || session.settings || !session.compact || !session.voice.streaming {
            session.voice.cancel()
            session.nextCommand = NextCommand()
            if !session.busy { session.phase = "Ready" }
            return
        }
        session.listening = true
        if !session.busy { session.phase = "Listening" }
    }

    func voiceToggle() {
        guard !session.busy, session.textReview == nil, session.planReview == nil, session.action == nil, !session.confirmCloud, session.approval == nil else { return }
        if session.listening {
            if session.phase == "Listening" {
                session.phase = "Transcribing"
                session.status = "Finishing transcript…"
                session.voice.finish()
            } else { session.cancelVoice() }
            return
        }
        session.speech.stopSpeaking(at:.immediate)
        session.listening = true
        session.phase = "Connecting"
        if !session.live { session.question = "" }
        session.reply = nil
        session.status = useLocal ? "Preparing on-device speech. The first start may download language files…" : "Connecting to Apple Speech…"
        let direct = session.live && session.directLive
        let modern = useLocal && !direct
        if direct { session.status = "Allow Microphone and Speech Recognition for Direct live." }
        let handler: ((String)->Void)? = session.live && modern ? { transcript in
            receiveLive(transcript)
        } : nil
        var recognizerStarted = false
        session.voice.start(locale:language,useLocal:modern,allowServer:!direct && onlineSpeech,systemChoice:direct && directServer,echo:session.live && !direct && reduceEcho,hints:SpeechHints.list(voiceTerms),longPauses:longPauses,liveTurn:handler,partial:{ text in
            if !session.busy { session.question = text }
        },ready:{ local in
            recognizerStarted = session.live
            if modern { session.preparedLanguage = language }
            session.phase = "Listening"
            if direct { session.status = local ? "Direct live · On device" : "Direct live · Apple online speech allowed" }
            else if session.live { session.status = "Say a command, then pause." }
            else { session.status = local ? "Listening on this Mac · Pause to finish" : "Listening with Apple Speech · Pause to finish" }
        },done:{ result in
            session.listening = false
            session.phase = "Ready"
            switch result {
            case .failure(let error):
                if error is InputStall && session.live {
                    let now = ProcessInfo.processInfo.systemUptime
                    session.nextCommand = NextCommand()
                    session.question = ""
                    if let delay = session.speechRetry.reconnectDelay(now:now) {
                        session.reconnectAt = now + Double(delay) / 1000
                        session.status = "Reconnecting microphone…"
                    } else {
                        session.endLive()
                        session.status = error.localizedDescription
                    }
                    return
                }
                if error is Silence && session.live {
                    session.status = "Waiting for speech · Check Sound → Input if the microphone stays silent."
                    return
                }
                if error is IncompleteSpeech && session.live {
                    session.status = error.localizedDescription
                    session.question = ""
                    return
                }
                if session.live, session.speechRetry.allow(started:recognizerStarted,now:ProcessInfo.processInfo.systemUptime) {
                    session.status = "Speech interrupted. Reconnecting. Repeat the last phrase."
                    return
                }
                session.endLive()
                session.status = error.localizedDescription + (modern ? " Expand and try Direct live." : "")
            case .success(let transcript):
                session.speechRetry = SpeechRetry()
                session.question = transcript
                session.status = "Transcript ready. Edit it or press Run."
                if session.live || autoRun { runCommand() }
            }
        })
    }

    func performAppStep(_ step:AppStep) async throws -> String {
        let app = step.app
        let workspace = NSWorkspace.shared
        try Task.checkCancellation()
        if let operation = step.operation {
            let targets = workspace.runningApplications.compactMap { running -> RunningTarget? in
                guard let id = running.bundleIdentifier else { return nil }
                let namedIDE = app == .antigravity && running.activationPolicy == .regular &&
                    QuickApp.isAntigravity(name:running.localizedName,pathName:running.bundleURL?.deletingPathExtension().lastPathComponent)
                guard app.matches(id) || namedIDE else { return nil }
                return RunningTarget(identifier:namedIDE ? app.bundle : id, stopped:{ running.isTerminated },
                    hidden:{ running.isHidden }, active:{ running.isActive }, request:{ action in
                        switch action {
                        case .quit: return running.terminate()
                        case .hide: return running.hide()
                        case .show:
                            if running.isHidden { _ = running.unhide() }
                            return running.activate(options:[])
                        }
                    })
            }
            return try await app.performVerified(operation,among:targets)
        }
        guard let path = workspace.urlForApplication(withBundleIdentifier:app.bundle)
            ?? (app == .antigravity ? workspace.urlForApplication(withBundleIdentifier:"com.google.antigravity-ide") : nil)
            ?? (app == .whatsapp ? workspace.urlForApplication(withBundleIdentifier:"net.whatsapp.WhatsAppDesktop") : nil)
        else { throw Issue(app.rawValue + " could not be located.") }
        let launched = try await MacLaunch.open(path)
        try Task.checkCancellation()
        guard app.matches(launched.bundleIdentifier ?? ""), !launched.isTerminated else { throw Issue("Launch could not be verified.") }
        if launched.isHidden { _ = launched.unhide() }
        _ = launched.activate(options:[])
        for poll in 0...32 {
            try Task.checkCancellation()
            if launched.isActive && !launched.isHidden && !launched.isTerminated {
                session.pointer.highlightWindow(of:launched)
                return app.rawValue + " is active."
            }
            if poll < 32 { try await Task.sleep(for:.milliseconds(poll < 4 ? 50 : 100)) }
        }
        throw Issue(app.rawValue + " did not become active. Check its window.")
    }

    func runPlan(_ plan:AppPlan) {
        session.planReview = nil
        session.run("App controls") {
            return try await plan.run(progress:{ index,step in
                session.phase = "Step \(index)/\(plan.steps.count)"
                session.status = step.label
                session.pointer.hide()
            }, verified:{ step in
                session.browserContext.record(step,at:ProcessInfo.processInfo.systemUptime)
                session.appContext.record(step,at:ProcessInfo.processInfo.systemUptime)
                session.history.insert("Verified · " + step.label,at:0)
            },perform:performAppStep)
        }
    }

    func readLink(_ pid:pid_t, expected:URL?, chrome:Bool, videoOnly:Bool) async throws -> URL {
        if chrome, let expected, let result = try await VisibleVideo.lookup(expected) {
            session.linkSource = "Chrome reader"
            session.status = "Video located in Chrome"
            return result
        }
        guard AXIsProcessTrusted() else { throw Issue("Allow Accessibility for Voxa or connect the YouTube reader.") }
        session.linkSource = "Accessibility"
        session.status = "Reading visible browser links via Accessibility"
        return try await Deadline<URL>.run(.milliseconds(2200),message:"Browser did not expose links. For YouTube, check the Chrome reader.") {
            try await VideoResults.first(pid,expected:expected,confirmedChrome:chrome,videoOnly:videoOnly)
        }
    }

    func checkPlayer(_ pid:pid_t, _ video:URL, play:Bool) async throws -> String {
        guard play else { return "Opened the first video. Your browser controls autoplay." }
        if session.linkSource == "Chrome reader", let result = try await VisibleVideo.play(video) { return result }
        guard AXIsProcessTrusted() else { return "Video opened. Accessibility is needed to check playback." }
        session.phase = "Checking playback"
        return try await Deadline<String>.run(.milliseconds(1650),message:"Video opened. Playback unconfirmed.") {
            try await VideoResults.playback(pid,video:video,allowPlay:play)
        }
    }

    func openVisibleLink(videoOnly:Bool, checkOnly:Bool = false, resume:Bool = false, pause:Bool = false) {
        let play = resume || PlaybackControl.requested(session.question)
        session.clear()
        session.run(pause ? "Pausing video" : (resume ? "Resuming video" : (videoOnly ? "Finding the first video" : "Finding the first link"))) {
            let workspace = NSWorkspace.shared
            var active = workspace.frontmostApplication
            if NSApp.isActive, session.chromeTabID != nil, session.appContext.recent(at:ProcessInfo.processInfo.systemUptime) == .chrome {
                active = workspace.runningApplications.first { QuickApp.chrome.matches($0.bundleIdentifier ?? "") }
                _ = active?.activate(options:[])
            }
            guard let app = active, let bundle = app.bundleIdentifier,
                  let browser = [QuickApp.chrome,.safari,.firefox].first(where:{ $0.matches(bundle) }),
                  let path = app.bundleURL else {
                throw Issue("Keep Chrome, Safari or Firefox in front and repeat the command.")
            }
            let pid = app.processIdentifier
            let snapshot:String?
            if browser == .chrome {
                let pinned = !pause && !resume && !checkOnly && session.browserContext.hasYouTube(at:ProcessInfo.processInfo.systemUptime) ? session.chromeTabID : nil
                snapshot = try await ChromeTab.system.send(pinned ?? "","","")
            }
            else { snapshot = nil }
            let expected = snapshot.flatMap { value -> URL? in
                let parts = value.split(separator:"\t",maxSplits:1)
                return parts.count == 2 ? URL(string:String(parts[1])) : nil
            }
            if browser == .chrome {
                guard let expected, LinkAddress.allowed(expected) else { throw Issue("Open a public HTTPS page in Chrome.") }
                if videoOnly && !["youtube.com","www.youtube.com","m.youtube.com"].contains(expected.host ?? "") {
                    throw Issue("Bring YouTube to the front to play a video.")
                }
            }
            if resume || pause {
                guard let snapshot, let tab = ChromePage(snapshot), let current = YouTubeLink.watch(tab.url),
                      app.isActive, !app.isTerminated else {
                    throw Issue("Bring a YouTube video to the front in Chrome, or say Play the first video.")
                }
                try Task.checkCancellation()
                if pause {
                    if let result = try await VisibleVideo.play(current,pause:true) { return result }
                    guard AXIsProcessTrusted() else { throw Issue("Allow Accessibility for native player controls.") }
                    return try await VideoResults.playback(pid,video:current,allowPlay:false,pause:true)
                }
                session.linkSource = "Chrome reader"
                return try await checkPlayer(pid,current,play:true)
            }
            let url = try await readLink(pid,expected:expected,chrome:browser == .chrome,videoOnly:videoOnly)
            try Task.checkCancellation()
            // navigate checks the original tab ID and URL atomically before changing it.
            if let snapshot, checkOnly || ChromePage(snapshot) == nil || YouTubeLink.watch(url) == nil {
                let now = try await ChromeTab.system.send("","","")
                guard now == snapshot else { throw Issue("The active tab or page changed. Repeat the command.") }
            }
            try Task.checkCancellation()
            guard app.isActive, !app.isTerminated else { throw Issue("Browser focus changed. Link skipped.") }
            if checkOnly {
                if let snapshot, let tab = ChromePage(snapshot) {
                    session.chromeTabID = tab.id
                    let now = ProcessInfo.processInfo.systemUptime
                    session.appContext.record(AppStep(.chrome),at:now)
                    session.browserContext.record(WebLaunch(site:SearchSite.youtube.rawValue,browser:.chrome),at:now)
                }
                return session.linkSource + " found a visible video. Nothing opened."
            }
            if let snapshot, let tab = ChromePage(snapshot), YouTubeLink.watch(url) != nil {
                _ = try await ChromeTab.system.navigate(tab,to:url)
                try Task.checkCancellation()
                session.chromeTabID = tab.id
            } else {
                _ = try await MacLaunch.open(path,page:url)
                try Task.checkCancellation()
                session.chromeTabID = nil
            }
            session.browserContext.record(WebLaunch(site:url.host ?? "",browser:browser),at:ProcessInfo.processInfo.systemUptime)
            if let video = YouTubeLink.watch(url) { return try await checkPlayer(pid,video,play:play) }
            return "Opened link in " + browser.rawValue
        }
    }

    func openSite(_ destination:WebLaunch) {
        let play = PlaybackControl.requested(session.question) || session.question.lowercased().contains("resume")
        session.clear()
        session.run("Opening " + destination.site) {
            let workspace = NSWorkspace.shared
            try Task.checkCancellation()
            let path:URL
            if let browser = destination.browser {
                guard let url = workspace.urlForApplication(withBundleIdentifier:browser.bundle) else {
                    throw Issue(browser.rawValue + " is unavailable.")
                }
                path = url
            } else {
                guard let url = workspace.urlForApplication(toOpen:destination.url) else { throw Issue("Check your default browser.") }
                path = url
            }
            let opened:NSRunningApplication
            switch destination.pageStep {
            case .open:
                opened = try await MacLaunch.open(path,page:destination.url)
                session.chromeTabID = nil
            case .replaceYouTube, .readResults:
                guard let target = destination.browser,
                      let running = workspace.runningApplications.first(where:{ target.matches($0.bundleIdentifier ?? "") }),
                      running.isActive || NSApp.isActive else {
                    throw Issue("Return to the YouTube tab and repeat your command.")
                }
                if !running.isActive { _ = running.activate(options:[]) }
                opened = running
            }
            try Task.checkCancellation()
            let id = opened.bundleIdentifier ?? ""
            guard !opened.isTerminated, destination.browser?.matches(id) != false else {
                throw Issue("Could not verify the browser.")
            }
            let browser = [QuickApp.chrome,.safari,.firefox].first { $0.matches(id) }
            var actual = destination
            actual.browser = browser
            var resultsTab:ChromePage?
            if browser == .chrome && destination.site == SearchSite.youtube.rawValue {
                session.status = "Checking the YouTube tab in Chrome…"
                let current = try await ChromeTab.system.current(id:session.chromeTabID,
                    expected:destination.pageStep == .replaceYouTube ? nil : destination.url)
                try Task.checkCancellation()
                if destination.pageStep == .replaceYouTube {
                    resultsTab = try await ChromeTab.system.navigate(current,to:destination.url)
                } else { resultsTab = current }
                try Task.checkCancellation()
                session.chromeTabID = current.id
            }
            if let browser { session.appContext.record(AppStep(browser),at:ProcessInfo.processInfo.systemUptime) }
            session.browserContext.record(actual,at:ProcessInfo.processInfo.systemUptime)
            guard destination.firstVideo else {
                return "Sent " + destination.site + " to " + (opened.localizedName ?? "your browser")
            }
            guard browser != nil else { throw Issue("Search opened. Use Chrome, Safari or Firefox for the first video.") }
            session.phase = "Finding first video"
            session.status = "Keep YouTube results in front."
            let pid = opened.processIdentifier
            let video = try await readLink(pid,expected:destination.url,chrome:resultsTab != nil,videoOnly:true)
            try Task.checkCancellation()
            guard opened.isActive, !opened.isTerminated else { throw Issue("Browser focus changed. Video skipped.") }
            if let tab = resultsTab {
                _ = try await ChromeTab.system.navigate(tab,to:video)
            } else {
                _ = try await MacLaunch.open(path,page:video)
            }
            session.browserContext.record(WebLaunch(site:SearchSite.youtube.rawValue,browser:browser),at:ProcessInfo.processInfo.systemUptime)
            return try await checkPlayer(pid,video,play:play)
        }
    }

    func openInstalled(_ name:String) {
        session.clear()
        guard !name.isEmpty, !Policy.privateText(name) else {
            session.status = "Use just the application name."; return
        }
        let shortcuts = UserDefaults.standard.dictionary(forKey:"appShortcuts") as? [String:String] ?? [:]
        if let path = shortcuts[SpokenApp.key(name)] {
            let saved = URL(fileURLWithPath:path)
            if Bundle(url:saved)?.bundleIdentifier != nil { launchInstalled(saved); return }
            session.nextCommand = NextCommand()
            session.unmatchedApp = name
            session.status = "Saved app moved. Match it again."
            return
        }
        let running = NSWorkspace.shared.runningApplications.compactMap { $0.bundleURL }
        session.run("Finding " + name) {
            let apps:[URL]
            do {
                apps = try await Deadline<[URL]>.run(.seconds(6),message:"App search timed out. Try Match app.") {
                    await InstalledApps.matches(name,running:running)
                }
            } catch {
                if !Task.isCancelled { session.unmatchedApp = name }
                throw error
            }
            try Task.checkCancellation()
            if apps.count == 1 { return try await activateInstalled(apps[0]) }
            if apps.isEmpty, SpokenApp.match(name,installed:[],codeAvailable:true) == .code,
               NSWorkspace.shared.urlForApplication(withBundleIdentifier:QuickApp.code.bundle) != nil {
                let result = try await performAppStep(AppStep(.code))
                session.appContext.record(AppStep(.code),at:ProcessInfo.processInfo.systemUptime)
                session.browserContext = BrowserContext()
                return result
            }
            session.nextCommand = NextCommand()
            session.unmatchedApp = name
            return "No unique match for “" + name + "”. Choose the app once."
        }
    }

    func launchInstalled(_ url:URL) {
        session.run("Opening app") { try await activateInstalled(url) }
    }

    func activateInstalled(_ url:URL) async throws -> String {
        guard url.pathExtension.lowercased() == "app", let id = Bundle(url:url)?.bundleIdentifier,
              id != Bundle.main.bundleIdentifier else { throw Issue("Cannot launch this app.") }
        let label = url.deletingPathExtension().lastPathComponent
        session.status = "Opening " + label
        try Task.checkCancellation()
        let app = try await MacLaunch.open(url)
        try Task.checkCancellation()
        guard app.bundleIdentifier == id, !app.isTerminated else { throw Issue("Could not verify launch.") }
        session.appContext = AppContext()
        session.browserContext = BrowserContext()
        if app.isHidden { _ = app.unhide() }
        if app.activationPolicy == .regular {
            _ = app.activate(options:[])
            for _ in 0..<15 {
                if app.isActive { session.pointer.highlightWindow(of:app); return label + " is active." }
                try await Task.sleep(for:.milliseconds(100))
            }
        }
        return label + " is running. Check the menu bar or Dock for its controls."
    }

    @ViewBuilder var matchAppButton: some View {
        if let name = session.unmatchedApp {
            Button("Match app…") {
                session.endLive()
                NSApp.activate(ignoringOtherApps:true)
                let picker = NSOpenPanel()
                picker.allowedContentTypes = [.applicationBundle]
                picker.canChooseDirectories = false
                picker.allowsMultipleSelection = false
                picker.directoryURL = URL(fileURLWithPath:"/Applications")
                picker.message = "Choose the app to open whenever you say “Open " + name + "”."
                picker.prompt = "Remember and open"
                guard picker.runModal() == .OK, let url = picker.url,
                      let id = Bundle(url:url)?.bundleIdentifier, id != Bundle.main.bundleIdentifier else {
                    session.status = "No app saved."; return
                }
                var shortcuts = UserDefaults.standard.dictionary(forKey:"appShortcuts") as? [String:String] ?? [:]
                shortcuts[SpokenApp.key(name)] = url.path
                UserDefaults.standard.set(shortcuts,forKey:"appShortcuts")
                session.unmatchedApp = nil
                launchInstalled(url)
            }.disabled(session.busy)
        }
    }

    func runCommand() {
        guard !session.busy, !session.listening, session.planReview == nil, session.textReview == nil,
              !session.question.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else { return }
        session.pendingWindow = false
        session.reply = nil
        let text = session.question
        if let chat = ChatRequest.parse(text) {
            if session.voice.streaming { session.voice.cancel() }
            session.run("Opening WhatsApp") {
                guard AXIsProcessTrusted(), !Policy.privateText(chat.name), !Policy.privateText(chat.body),
                      chat.body.count <= 500, chat.body.rangeOfCharacter(from:.controlCharacters) == nil else {
                    throw Issue("Check Accessibility and use a non-sensitive single-line message.")
                }
                _ = try await performAppStep(AppStep(.whatsapp))
                let draft = try await WhatsAppDraft.prepare(chat)
                if chat.send {
                    session.pendingSend = draft
                    NSApp.activate(ignoringOtherApps:true)
                    return "Review the recipient and draft."
                }
                return "Draft ready in WhatsApp."
            }
            return
        }
        session.unmatchedApp = nil
        let now = ProcessInfo.processInfo.systemUptime
        let id = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? ""
        let front = [QuickApp.chrome,.safari,.firefox,.settings].first { $0.matches(id) }
        let intent:Intent
        do {
            switch try LocalRoute.resolve(text,context:session.browserContext,
                                          recent:session.appContext.recent(at:now),now:now,foreground:front) {
            case .pauseYouTube: openVisibleLink(videoOnly:true,pause:true); return
            case .checkScreen: runScreenTask(.inspect); return
            case .resumeYouTube: openVisibleLink(videoOnly:true,resume:true); return
            case .checkYouTube: openVisibleLink(videoOnly:true,checkOnly:true); return
            case .visibleLink(let videoOnly): openVisibleLink(videoOnly:videoOnly); return
            case .address(let url):
                openSite(WebLaunch(site:url.host ?? "",browser:front == .settings ? nil : front,searchURL:url))
                return
            case .pane(let pane):
                session.clear()
                session.run("Opening " + pane.title) {
                    try Task.checkCancellation()
                    guard NSWorkspace.shared.open(pane.url) else { throw Issue("macOS did not accept that Settings link.") }
                    let stamp = ProcessInfo.processInfo.systemUptime
                    session.appContext.record(AppStep(.settings),at:stamp)
                    session.browserContext = BrowserContext()
                    session.chromeTabID = nil
                    return "Requested System Settings → " + pane.title
                }
                return
            case .web(let web): openSite(web); return
            case .installed(let name): openInstalled(name); return
            case .app(let plan):
                session.clear()
                if plan.review(confirmQuit:confirmQuit) {
                    session.status = "Review the app actions."
                    session.planReview = plan
                } else { runPlan(plan) }
                return
            case .other(let other): intent = other
            }
        } catch { session.status = error.localizedDescription; return }
        if session.selected == 0, let action = ScreenTask.parse(text) {
            runScreenTask(action)
            return
        }
        switch intent {
        case .unsupportedApp, .appControl, .open:
            session.status = "Unsupported app command. Try Open Calculator or Hide WhatsApp."
        case .pointer:
            session.pointer.locate()
            session.status = "Small indigo pointer at your mouse position · No click sent"
        case .stop: session.stop()
        case .settings: session.compact = false; session.settings = true
        case .agenda(let topic):
            session.clear()
            session.mode = .execute; session.topic = topic
            session.compact = false; session.settings = false; session.home = false
            session.agendaOpen = true
            session.status = "Review your agenda and choose a folder to save it."
        case .ask, .input:
            if session.live, case .ask = intent, session.selected == 0,
               !["ask ai ","plan "].contains(where:text.lowercased().hasPrefix) {
                if autoAgent && session.service == .local && session.mode == .execute && !Policy.privateText(text) {
                    runScreenTask(.goal(text))
                } else {
                    session.status = "Try Ask AI for a question or Agent followed by a screen task."
                }
                return
            }
            if session.live, case .input(.type,let line) = intent, session.selected == 0 {
                guard focusedTyping && session.mode == .guide else {
                    session.status = "Enable Live dictation in Voice settings and use Guide. Then click a text field and repeat Type."
                    return
                }
                guard let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier else {
                    session.status = "Click the destination field and repeat Type."
                    return
                }
                session.run("Inserting draft") { try await FocusedDictation.insert(line,target:pid) }
                return
            }
            if session.live, case .input = intent, session.selected == 0 {
                session.status = "No target selected. Choose a window in Workspace for screen actions."
                return
            }
            // End the live stream before a screen capture, remote request or review.
            if session.voice.streaming { session.voice.cancel() }
            if case .ask = intent, TextTurn.shouldPlan(text,hasWindow:session.selected != 0) {
                requestText(text)
                return
            }
            if case .input(let kind,_) = intent, kind != .click, session.mode != .execute {
                session.status = "Choose Execute to review typing or scrolling."
                return
            }
            if case .input(.type,let words) = intent, Policy.privateText(words) {
                session.status = "Sensitive text detected. Enter it directly in the app."
                return
            }
            guard let target = session.windows.first(where:{$0.id == session.selected}) else {
                session.pendingWindow = session.compact
                session.status = session.compact ? "Screen command · List windows with ↻, choose one and press Run, or skip." : "Choose a window and press Run."
                if session.compact && session.windows.isEmpty && session.screen {
                    session.run("Listing windows") {
                        let summary = try await session.listWindows()
                        return session.windows.isEmpty ? summary : "Choose a window below and press Run."
                    }
                }
                return
            }
            session.clear()
            if case .input(let kind,let text) = intent {
                session.kind = kind; session.insertion = text
            }
            session.run("Observing",after:{
                if let shot = session.shot, session.mode != .observe,
                   let spot = VisibleLabel.match(session.question,in:shot.labels) {
                    session.mark = spot
                    if case .input(.click,_) = intent, session.mode == .execute {
                        reviewControl()
                    } else { pointNow() }
                } else if case .input(let kind,_) = intent, session.mode == .execute, kind != .click {
                    session.home = false
                    session.mark = Mark(x:500,y:500)
                    reviewControl()
                } else if case .input = intent {
                    session.status = session.mode == .execute
                        ? "No unique label found. Expand and select a spot to review."
                        : "Choose Execute for actions. Guide only highlights matching text."
                } else if session.service == .local {
                    submit(false)
                } else {
                    session.compact = false; session.home = false; session.settings = false
                    session.status = "Check this window, then press Ask to share it once."
                }
            }) {
                let snapshot = try await Snapshot.take(target)
                try Task.checkCancellation()
                guard session.selected == target.id else { throw Issue("Window or permission changed.") }
                session.screenState.check = .captured
                session.shot = snapshot
                return "Window captured"
            }
        }
    }

    var voiceOptions: some View {
        VStack(alignment:.leading,spacing:12) {
            SectionTitle("Voice commands","waveform")
            Toggle("Reduce speaker echo during Live",isOn:$reduceEcho)
            Text("Use your Mac microphone or a headset. Speech from videos or nearby people can trigger actions. Use Talk once for manual control.").font(.caption).foregroundStyle(.secondary)
            Text("Front window commands").font(.headline)
            Text("With no window selected, try Check screen, Scroll down, or Find on screen followed by a label. Execute enables supported navigation clicks. Agent followed by a goal uses up to three actions with local Ollama vision.").font(.caption).foregroundStyle(.secondary)
            Toggle("Use local vision for unmatched live requests",isOn:$autoAgent)
            Text("In Execute with Ollama and no window selected, Voxa can read the front window and perform up to three navigation actions. Use headphones.").font(.caption)
            Toggle("Live dictation into the focused field",isOn:$focusedTyping)
            Text("In Guide with no window selected, click a field in WhatsApp, TextEdit, Notes or a supported browser and say Type followed by one line. Inserts immediately without pressing Return. Websites can see text you insert.").font(.caption).foregroundStyle(.secondary)
            Button("Forget app shortcuts") {
                UserDefaults.standard.removeObject(forKey:"appShortcuts")
                session.status = "App shortcuts cleared."
            }
            if SpeechSupport.modern {
                Toggle("Use legacy speech recognition",isOn:$legacySpeech)
                    .disabled(session.listening || session.busy || session.live)
            }
            if useLocal {
                Text("On-device transcription needs microphone access. Setup may download language files. The Speech Recognition privacy list can stay empty.").foregroundStyle(.secondary)
                if session.preparedLanguage == language { Label("Language ready · " + language,systemImage:"checkmark.circle.fill") }
                accessButton
            } else {
                Text("Legacy speech requires both Microphone and Speech Recognition access.").foregroundStyle(.secondary)
                if !voiceGranted { accessButton }
            }
            permission("Microphone",AVCaptureDevice.authorizationStatus(for:.audio) == .authorized,"Microphone",detail:VoiceInput.microphoneStatus)
            inputTest
            permission("Speech Recognition",SFSpeechRecognizer.authorizationStatus() == .authorized,"SpeechRecognition",detail:VoiceInput.speechStatus)
            Toggle("Let Apple choose online or local speech for Direct live",isOn:$directServer)
                .disabled(session.busy || session.listening)
            Text("When enabled, Direct live and its test may send microphone audio to Apple.").font(.caption)
            Button("Test Direct live speech",action:testDirectSpeech)
                .disabled(session.busy || session.listening)
            Text(session.speechReport).textSelection(.enabled)
            Picker("Speech language",selection:$language) {
                Text("English (US)").tag("en-US")
                Text("English (India)").tag("en-IN")
                Text("Hindi").tag("hi-IN")
            }
            Text("Vocabulary hints").font(.headline)
            TextField("Names separated by commas, e.g. Apna College, Antigravity",text:$voiceTerms)
                .textFieldStyle(.roundedBorder)
            Text("Use the closest speech language to your accent. Hints are saved on this Mac and shared with the selected speech recognizer. Keep secrets out.").font(.callout).foregroundStyle(.secondary)
            if useLocal { Toggle("Allow longer pauses during live commands",isOn:$longPauses) }
            Toggle("Run after I pause",isOn:$autoRun)
            Toggle("Ask before quitting apps",isOn:$confirmQuit)
            Text("Direct app commands run immediately, including sequences. Close and Quit ask the app to close all windows. Use Hide to leave it running. AI suggestions still need review.").font(.caption).foregroundStyle(.secondary)
            if !useLocal {
                Toggle("Allow Apple online recognition if local speech is unavailable",isOn:$onlineSpeech)
                Text("Online recognition can send audio to Apple.").foregroundStyle(.secondary)
            }
            Text("Turn off automatic run to edit the transcript first. Desktop actions still require review.").font(.callout).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder var microphone: some View {
        if session.live {
            Button { session.endLive() } label: {
                Label("End live",systemImage:"mic.fill")
            }.buttonStyle(.borderedProminent).tint(.red)
        } else if autoRun && !session.listening {
            Button(action:{ startLive() }) { Label("Start live",systemImage:"waveform") }
                .buttonStyle(.borderedProminent).tint(Ink.accent).disabled(session.busy)
                .help("Listen between commands until you stop · Control Option Space")
        } else { singleMicrophone }
    }
    var singleMicrophone: some View {
        Button {
            if !session.listening { session.compact = true }
            voiceToggle()
        } label: {
            Label(session.listening ? (session.phase == "Listening" ? "Finish" : "Cancel") : "Talk once",
                  systemImage:session.listening ? "waveform" : "mic.fill")
        }.buttonStyle(.borderedProminent).tint(session.listening ? Color.red : Ink.accent)
            .disabled(session.busy).help("Listen to one command")
    }
    private var composer: some View {
        HStack(spacing:10) {
            Image(systemName:"text.cursor").foregroundStyle(Ink.text)
            TextField("Type a command or start live…",text:$session.question,axis:.vertical)
                .lineLimit(1...4).textFieldStyle(.plain).font(.system(size:15))
                .disabled(session.listening || session.busy)
            if session.listening {
                Button("Cancel") { session.cancelVoice() }.buttonStyle(.borderless)
            } else {
                Button("Run",action:runCommand)
                    .disabled(session.question.isEmpty || session.busy).keyboardShortcut(.return,modifiers:.command)
            }
            microphone.controlSize(.large)
        }.padding(11).background(Ink.paper,in:RoundedRectangle(cornerRadius:13))
            .overlay(RoundedRectangle(cornerRadius:13).stroke(Ink.line.opacity(0.55),lineWidth:0.8))
            .shadow(color:Ink.accent.opacity(0.06),radius:6,y:3)
    }
    var hero: some View {
        VStack(alignment:.leading,spacing:14) {
            HStack(spacing:0) {
                VStack(alignment:.leading,spacing:7) {
                    Label("VOICE CONTROL",systemImage:"waveform").font(.system(size:11,weight:.bold)).tracking(1.2).foregroundStyle(Ink.text)
                    Text(session.listening ? session.phase + "…" : "How can I help?")
                        .font(.system(size:29,weight:.bold)).accessibilityAddTraits(.isHeader)
                    Text(autoRun ? "Start live to give commands in sequence." : "Check your transcript before running.")
                        .foregroundStyle(.secondary)
                }.layoutPriority(1)
                VoiceRibbon().frame(height:90)
            }
            composer
            if !session.listening && !session.live {
                HStack {
                    Button("Direct live") { startLive(direct:true) }
                        .disabled(session.busy)
                    Text("Apple Speech with echo reduction off. Use headphones to avoid commands from speakers.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            HStack {
                if autoRun && !session.listening {
                    Button { session.compact = true; voiceToggle() } label: { Label("Talk once",systemImage:"mic") }.disabled(session.busy)
                }
                Button {
                    session.pointer.locate()
                    session.status = "The indigo pointer marks your cursor."
                } label: { Label("Test pointer",systemImage:"cursorarrow.rays") }
                Spacer()
                Text(session.talkKey ? "⌃⌥Space   Voice" : (autoRun ? "Run after pause" : "Manual run")).foregroundStyle(.secondary)
            }.buttonStyle(.plain).foregroundStyle(Ink.text).font(.callout)
        }.padding(20)
            .background(LinearGradient(colors:[Ink.violet.opacity(0.12),Ink.accent.opacity(0.055),Color.cyan.opacity(0.09)],startPoint:.topLeading,endPoint:.bottomTrailing),in:RoundedRectangle(cornerRadius:20))
            .overlay(RoundedRectangle(cornerRadius:20).stroke(Ink.violet.opacity(0.18),lineWidth:1))
    }
    var homeScreen: some View {
        VStack(alignment:.leading,spacing:20) {
            hero
            matchAppButton
            if let answer = session.reply {
                Text(answer.answer).textSelection(.enabled).padding(12)
                    .frame(maxWidth:.infinity,alignment:.leading)
                    .background(.quaternary,in:RoundedRectangle(cornerRadius:12))
            }
            if !voiceGranted {
                HStack {
                    Label("Set up voice to use the microphone.",systemImage:"mic.badge.plus")
                    Spacer()
                    accessButton
                }.surface(12,radius:12)
            }
            HStack {
                Text("Quick actions").font(.system(size:16,weight:.semibold))
                Spacer()
                Label("On this Mac",systemImage:"desktopcomputer").foregroundStyle(.secondary).font(.callout)
            }
            HStack(spacing:12) {
                sample("Open Calculator","plus.forwardslash.minus","Open Calculator")
                sample("Open TextEdit","doc.text","Open TextEdit")
                sample("Two steps","list.bullet","Open Calculator then hide it")
            }.disabled(session.busy || session.listening)
            VStack(alignment:.leading,spacing:12) {
                HStack {
                    SectionTitle("Screen assistant","macwindow")
                    Spacer()
                    Button(session.service.rawValue + " · Settings") { session.settingsPage = 2; session.settings = true }
                }
                Text("Choose a window to ask questions, point to a control or review an action.").foregroundStyle(.secondary)
                if session.screen || !session.windows.isEmpty {
                    HStack {
                        Picker("Window",selection:$session.selected) {
                            Text("Choose a window").tag(UInt32(0))
                            ForEach(session.windows) { Text($0.label).tag($0.id) }
                        }.labelsHidden().onChange(of:session.selected) { _,_ in session.clear() }
                        Button(session.windows.isEmpty ? "List windows" : "Refresh") { refresh() }
                    }
                } else {
                    HStack {
                        Button("List windows") { refresh() }
                        Button("Set up screen access") { session.settingsPage = 1; session.settings = true }
                    }
                }
                Picker("Mode",selection:$session.mode) {
                    ForEach(Mode.allCases,id:\.self) { Text($0.rawValue).tag($0) }
                }.pickerStyle(.segmented).labelsHidden()
                if session.shot != nil {
                    Button("View captured window and controls") { session.home = false }
                }
            }.surface().disabled(session.busy || session.listening)
        }
    }
    func sample(_ label:String,_ symbol:String,_ prompt:String) -> some View {
        Button {
            session.question = prompt
            runCommand()
        } label: {
            VStack(alignment:.leading,spacing:10) {
                HStack {
                    Image(systemName:symbol).font(.system(size:16,weight:.medium)).foregroundStyle(Ink.text)
                    Spacer()
                    Image(systemName:"arrow.up.right").foregroundStyle(.secondary).font(.caption)
                }
                Text(label).font(.headline)
            }.surface(14,radius:13).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
}

extension Panel {
    var accessReport: String {
        let version = Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "?"
        let os = ProcessInfo.processInfo.operatingSystemVersionString
        var lines = ["Voxa \(version) · \(os)",
                     "CoreGraphics preflight: \(session.screenState.hint)",
                     "ScreenCaptureKit: " + session.screenState.description,
                     "Accessibility: " + session.axReport,
                     "Microphone: " + VoiceInput.microphoneStatus,
                     "Input test: " + session.micReport,
                     useLocal ? "Speech: on device · " + (session.preparedLanguage == language ? "ready" : "unchecked") : "Legacy speech: " + VoiceInput.speechStatus]
        if case .failed(let failure) = session.screenState.check { lines.append(failure) }
        return lines.joined(separator:"\n")
    }
    func testDirectSpeech() {
        guard !session.busy, !session.listening else { return }
        session.speechReport = "Checking microphone and speech access…"
        session.run("Testing Direct live") {
            let probe = VoiceInput()
            defer { probe.cancel(); if Task.isCancelled { session.speechReport = "Test cancelled" } }
            var result: String?
            var started: TimeInterval?
            var partialText = ""
            probe.start(locale:language, useLocal:false, allowServer:false,
                        systemChoice:directServer, echo:false, hints:SpeechHints.list(voiceTerms),
                        longPauses:false, liveTurn:nil, partial:{ text in
                partialText = text
                session.speechReport = "Hearing “" + text + "”"
            }, ready:{ _ in
                started = ProcessInfo.processInfo.systemUptime
                session.speechReport = "Say Open Calculator. This test only transcribes."
            }, done:{ outcome in
                switch outcome {
                case .success(let text): result = "Transcribed “" + text + "”"
                case .failure(let error): result = error.localizedDescription
                }
            })
            var heardSound = false
            var receivedAudio = false
            while result == nil {
                try await Task.sleep(for:.milliseconds(100))
                guard let started else { continue }
                let input = probe.inputStatus
                heardSound = heardSound || input == "Sound"
                receivedAudio = receivedAudio || input != "No input"
                if ProcessInfo.processInfo.systemUptime - started >= 10 && result == nil {
                    result = partialText.isEmpty ? "No transcript in 10 seconds." : "Only partial words received."
                }
            }
            let audio = heardSound ? "Sound detected" : (receivedAudio ? "Quiet audio" : "No audio buffers")
            let report = [language, audio, result ?? "Stopped"].joined(separator:" · ")
            session.speechReport = report
            return "Direct live speech test finished."
        }
    }
    var inputTest: some View {
        VStack(alignment:.leading,spacing:6) {
            Button("Test microphone for 3 seconds") {
                guard !session.busy else { return }
                session.micReport = "Testing"
                session.run("Speak now · Testing microphone") {
                    do {
                        let result = try await VoiceInput.testInput()
                        session.micReport = result
                        return result
                    } catch {
                        session.micReport = Task.isCancelled ? "Cancelled" : "Input failed (\((error as NSError).code))"
                        throw error
                    }
                }
            }
            Text("Speak during the test. It checks for sound without saving or transcribing audio.").font(.caption)
            Text(session.micReport).foregroundStyle(.secondary)
        }
    }
}
