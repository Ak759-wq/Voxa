import Foundation
#if os(macOS)
import AppKit
#endif

@MainActor func followUpCases() async throws {
    #if os(macOS)
    if NSWorkspace.shared.urlForApplication(withBundleIdentifier:"com.google.Chrome") != nil {
        var error:NSDictionary?
        guard let script = NSAppleScript(source:ChromeTab.script), script.compileAndReturnError(&error) else {
            throw Issue("Chrome script compilation failed: " + String(describing:error))
        }
        print("Chrome AppleScript compiled without navigating or opening tabs.")
    }
    #endif
    var segment = LiveSegments()
    let meter = TurnMeter()
    meter.sample(rms:0.04,at:5)
    segment.accept("Open Chrome",final:false,now:5)
    precondition(!segment.finalShortcut && segment.take() == nil)
    segment.accept("Open Chrome",final:true,now:5.1)
    precondition(segment.finalShortcut && meter.waiting(at:5.43,sinceChange:0.43,live:true,finalShortcut:segment.finalShortcut))
    precondition(!meter.waiting(at:5.47,sinceChange:0.47,live:true,finalShortcut:segment.finalShortcut))
    precondition(meter.waiting(at:5.47,sinceChange:0.47,live:true))
    precondition(segment.take() == "Open Chrome")
    for text in ["Quit Chrome","Type words","Search for Swift","Click Next"] {
        segment.accept(text,final:true,now:6)
        precondition(!segment.finalShortcut)
        _ = segment.take()
    }
    for (a,b) in [("Open Chrome.","Open YouTube"),("Open YouTube","Search Apna College"),("Search Apna College","Play the first video"),("Open Settings","Privacy and Security")] {
        var stream = LiveSegments()
        precondition(stream.accept(a,final:true,now:1) == nil)
        precondition(stream.accept(b,final:false,now:1.1) == nil)
        precondition(stream.accept(b,final:true,now:1.2) == a)
        precondition(stream.take() == b && stream.take() == nil)
    }
    var dictation = LiveSegments()
    dictation.accept("Type Open Chrome",final:true,now:1)
    precondition(dictation.accept("Open YouTube",final:true,now:1.1) == nil)
    precondition(dictation.take() == "Type Open Chrome Open YouTube")
    print("Rapid final speech pairs and intact dictation passed.")
    var browser = BrowserContext()
    var recent = AppContext()
    func route(_ words:String, front:QuickApp? = nil, now:Double = 3) throws -> LocalRoute {
        try LocalRoute.resolve(words,context:browser,recent:recent.recent(at:now),now:now,foreground:front)
    }
    guard case .app(let settings) = try route("Open Settings") else { fatalError("Settings") }
    recent.record(settings.steps[0],at:1)
    browser.record(settings.steps[0],at:1)
    for (phrase,key) in [("Open Privacy and Security","privacy and security"),("Privacy & Security","privacy and security"),("Go to Microphone","microphone"),("Open Wi-Fi","wi fi"),("Click on General","general"),("Software update","software update"),("Open Accessibility","accessibility")] {
        guard case .pane(let pane) = try route(phrase), pane.target == SettingsPane.panes[key] else { fatalError(phrase) }
    }
    guard case .pane = try route("Open Bluetooth",front:.settings,now:200),
          case .other(.settings) = try route("Open Voxa settings"),
          case .installed("purge") = try route("Open Purge"),
          case .installed = try route("Open Bluetooth",front:.chrome,now:200) else { fatalError("Context collision") }
    for (_,value) in SettingsPane.panes { precondition(URL(string:"x-apple.systempreferences:"+value) != nil) }
    browser.record(AppStep(.chrome),at:2)
    var tabID = "42"
    var address = "https://www.youtube.com/"
    var changes:[String] = []
    let driver = ChromeTab { id,previous,destination in
        let snapshot = tabID+"\t"+address
        if !destination.isEmpty {
            precondition(id == tabID && previous == address)
            address = destination
            changes.append(address)
        }
        return snapshot
    }
    guard case .web(let home) = try route("Open YT"), home.pageStep == .open else { fatalError("Home") }
    let tab = try await driver.current(id:nil,expected:home.url)
    browser.record(home,at:3)
    guard case .web(let search) = try route("Search Apna Collage"), search.pageStep == .replaceYouTube else { fatalError("Same tab") }
    let results = try await driver.navigate(tab,to:search.url)
    browser.record(search,at:3)
    guard case .web(let play) = try route("Play first video"), play.pageStep == .readResults, play.firstVideo else { fatalError("Follow-up") }
    let confirmed = try await driver.current(id:results.id,expected:play.url)
    let video = URL(string:"https://www.youtube.com/watch?v=abcdefghijk")!
    let end = try await driver.navigate(confirmed,to:video)
    precondition(end.id == tab.id && changes == ["https://www.youtube.com/results?search_query=apna%20collage",video.absoluteString])
    browser.record(home,at:3)
    for phrase in ["Play it","Play this video","Resume playback"] {
        guard case .resumeYouTube = try route(phrase,front:.chrome) else { fatalError(phrase) }
    }
    var calls = 0
    let fast = ChromeTab { id,prior,destination in
        calls += 1
        return id + "\t" + destination
    }
    let page = try await fast.navigate(tab,to:search.url)
    precondition(page.accepts(search.url) && calls == 1)
    let changed = ChromeTab { _,_,_ in "999\t" + search.url.absoluteString }
    do { _ = try await changed.navigate(tab,to:search.url); fatalError("Changed after dispatch") } catch is Issue {}
    print("Fast final speech boundary and single-call verified navigation passed.")
    tabID = "88"
    do { _ = try await driver.current(id:tab.id); fatalError("Changed tab") } catch is Issue {}
    precondition(ChromePage("12\thttps://www.youtube.com.attacker.invalid/") == nil)
    precondition(!results.accepts(URL(string:"https://www.youtube.com/results?search_query=other")!))
    do { _ = try await driver.navigate(end,to:URL(string:"https://example.org")!); fatalError("Unsafe destination") } catch is Issue {}
    precondition(changes.count == 2)
    print("Settings follow-ups, simulated Chrome same-tab search and first video, changed-tab and destination checks passed.")
}
