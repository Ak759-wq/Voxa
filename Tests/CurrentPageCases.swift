import Foundation

@MainActor func currentPageCases() async throws {
    let insert = try Decision.decode(#"{"action":"insert","text":"Hello Ajay!"}"#,goal:"Please type Hello Ajay!")
    precondition(insert == .insert("Hello Ajay!"))
    precondition((try? Decision.decode(#"{"action":"insert","text":"changed"}"#,goal:"type Hello")) == nil)
    precondition((try? Decision.decode(#"{"action":"launch","app":"Calculator"}"#,goal:"Explain the result")) == nil)
    precondition((try? Decision.decode(#"{"action":"send","text":"Hello"}"#,goal:"send Hello")) == nil)
    let input = TurnMeter()
    precondition(input.inputStatus(at: 0) == "No input")
    input.sample(rms: 0, at: 1)
    precondition(input.inputStatus(at: 1) == "Quiet")
    input.sample(rms: 0.2, at: 2)
    precondition(input.inputStatus(at: 2) == "Sound")
    precondition(input.inputStatus(at: 4) == "No input")
    precondition(PlaybackControl.classify("Play (k)") == .play)
    precondition(PlaybackControl.classify("Pause (k)") == .pause)
    precondition(PlaybackControl.classify("Play ad") == .other)
    precondition(PlaybackControl.requested("Play the first video"))
    precondition(!PlaybackControl.requested("Open the first link"))
    var context = BrowserContext()
    func resolve(_ words:String) throws -> LocalRoute {
        try LocalRoute.resolve(words,context:context,recent:.chrome,now:10,foreground:.chrome)
    }
    precondition(ScreenTask.parse("Scroll down") == .scroll(true))
    precondition(ScreenTask.parse("Scroll up") == .scroll(false))
    precondition(ScreenTask.parse("Find on screen Library") == .find("library"))
    precondition(ScreenTask.parse("Agent find the overview") == .goal("find the overview"))
    precondition(ScreenTask.canPress("Home",role:"AXLink"))
    for bad in ["Delete","Send","Buy","Pay","Allow"] { precondition(!ScreenTask.canPress(bad,role:"AXButton")) }
    let duplicate = VisibleLabel(text:"Home",mark:Mark(x:500,y:500))
    do { _ = try ScreenTask.unique("home",in:[duplicate,duplicate]); fatalError() } catch is Issue {}
    let step = try AgentStep.parse(#"{"action":"press","label":"Search"}"#)
    precondition(step.label == "Search")
    do { _ = try AgentStep.parse(#"{"action":"send","label":"Search"}"#); fatalError() } catch is Issue {}
    guard case .pauseYouTube = try resolve("Pause the video."), case .resumeYouTube = try resolve("Resume"),
          case .checkScreen = try resolve("Check screen") else { fatalError() }
    print("Screen routing, unique targets, agent actions and media intents passed.")
    guard case .web(let yt) = try resolve("Open YT") else { fatalError("YT") }
    context.record(yt,at:9)
    for request in ["Open the first link","Click on the first link.","Open first result"] {
        guard case .visibleLink(false) = try resolve(request) else { fatalError(request) }
    }
    for request in ["Play the first video","Play first video","Open the first video on YouTube","Play the 1st video."] {
        guard case .visibleLink(true) = try resolve(request) else { fatalError(request) }
    }
    let page = URL(string:"https://www.youtube.com/")!
    let example = URL(string:"https://example.org/Help")!
    let first = URL(string:"https://www.youtube.com/watch?v=abcdefghijkl")!
    let valid = URL(string:"https://www.youtube.com/watch?v=abcdefghijk")!
    let tracked = URL(string:valid.absoluteString+"&t=30")!
    precondition(PageLink.candidate(example,page:page,videoOnly:false) == nil)
    precondition(PageLink.candidate(first,page:page,videoOnly:true) == nil)
    precondition(PageLink.candidate(tracked,page:page,videoOnly:false) == valid)
    precondition(PageLink.candidate(tracked,page:page,videoOnly:true) == valid)
    precondition(PageLink.candidate(page,page:example,videoOnly:true) == nil)
    precondition(PageLink.candidate(page,page:example,videoOnly:false) == page)
    let candidates = [PageLink(destination:example,frame:CGRect(x:1,y:-100,width:40,height:20)),
                      PageLink(destination:example,frame:CGRect(x:140,y:100,width:70,height:40)),
                      PageLink(destination:valid,frame:CGRect(x:10,y:102,width:50,height:40))]
    precondition(PageLink.first(candidates,in:CGRect(x:0,y:0,width:640,height:480)) == valid)
    precondition(PageLink.first(candidates,in:.zero) == nil)
    for request in ["open example dot org/Help","Open https://example.org/Help","Visit example.org/Help"] {
        guard case .address(let target) = try resolve(request), target == example else { fatalError(request) }
    }
    for bad in ["http://example.org","https://127.0.0.1","https://example.org@evil.com","file:///tmp/test","https://localhost","https://example.org:8080","https://example.org and quit"] {
        do { if case .address = try resolve("Open "+bad) { fatalError(bad) } } catch is Issue {}
    }
    guard case .other(.input(.type,_)) = try resolve("Type https://example.org") else { fatalError("typing") }
    for request in ["Close Antigravity","close anti gravity","Quit Google Antigravity","close Antigravity IDE"] {
        guard case .app(let plan) = try resolve(request), plan.steps == [AppStep(.antigravity,.quit)] else { fatalError(request) }
    }
    precondition(QuickApp.isAntigravity(name:"Antigravity",pathName:nil))
    precondition(!QuickApp.isAntigravity(name:"Antigravity Helper",pathName:"Antigravity Helper (GPU)"))
    var stopped = false
    let target = RunningTarget(identifier:"com.google.Antigravity",stopped:{stopped},hidden:{false},active:{true},request:{ op in
        stopped = op == .quit
        return stopped
    })
    _ = try await QuickApp.antigravity.performVerified(.quit,among:[target])
    precondition(stopped)
    let terms = SpeechHints.list("Apna College,Apna College,secret,Example")
    precondition(terms.filter{$0 == "Apna College"}.count == 1 && !terms.contains("secret"))
    let meter = TurnMeter()
    meter.sample(rms:0.05,at:3)
    precondition(meter.waiting(at:3.7,sinceChange:0.6,live:true,finalShortcut:true,longPauses:true))
    precondition(!meter.waiting(at:3.95,sinceChange:0.8,live:true,finalShortcut:true,longPauses:true))
    guard case .checkYouTube = try resolve("Check YouTube.") else { fatalError() }
    for phrase in ["Type buried website for weather","Type search YouTube for weather","Type open Chrome"] {
        guard case .other(.input(.type,let line)) = try resolve(phrase) else { fatalError(phrase) }
        precondition(line == String(phrase.dropFirst(5)))
        precondition(DictationRule.allows(line,bundle:"com.google.Chrome",role:"AXTextField",secure:false))
    }
    for (line,bundle,role,secure) in [("hello","com.apple.Terminal","AXTextArea",false),("hello","com.apple.TextEdit","AXTextArea",true),("hello","com.google.Chrome","AXButton",false),("secret","com.apple.Notes","AXTextArea",false),("a\nb","com.apple.Notes","AXTextArea",false)] {
        precondition(!DictationRule.allows(line,bundle:bundle,role:role,secure:secure))
    }
    print("Type routing and focused field rules passed.")
    let background = TurnMeter()
    background.sample(rms:0.08,at:9)
    precondition(!background.waiting(at:9.1,sinceChange:0.85,live:true,finalShortcut:true))
    precondition(background.waiting(at:9.1,sinceChange:0.85,live:true,finalShortcut:false))
    for bundle in ["net.whatsapp.WhatsApp","net.whatsapp.WhatsAppDesktop","net.whatsapp.WhatsAppdesktop"] {
        precondition(DictationRule.allows("Hi there",bundle:bundle,role:"AXTextArea",secure:false))
        precondition(!DictationRule.allows("Hi there",bundle:bundle,role:"AXSearchField",secure:false))
        precondition(!DictationRule.allows("Hi there",bundle:bundle,role:"AXTextField",secure:true))
        precondition(!DictationRule.allows("Hi\rthere",bundle:bundle,role:"AXTextField",secure:false))
    }
    let multilingual = "Hello demo team 👩🏽‍💻 नमस्ते everybody!"
    let units = try DictationRule.chunks(multilingual)
    precondition(units.allSatisfy{$0.count <= 16} && units.map{String(decoding:$0,as:UTF16.self)}.joined() == multilingual)
    print("WhatsApp variants, secure fields, Return rejection and Unicode chunks passed.")
    for id in ["com.google.antigravity", "com.google.antigravity-ide"] {
        precondition(DictationRule.allows("Summarize this",bundle:id,role:"AXTextArea",secure:false))
        precondition(!DictationRule.allows("Hello",bundle:id,role:"AXSearchField",secure:false))
        precondition(!DictationRule.allows("Hello",bundle:id,role:"AXTextArea",secure:true))
    }
    precondition(ChatRequest.parse("Send a WhatsApp message to Alex Kim saying See you at five.") ==
        ChatRequest(name:"Alex Kim",body:"See you at five.",send:true))
    precondition(ChatRequest.parse("Message Alex on WhatsApp saying Hello") ==
        ChatRequest(name:"Alex",body:"Hello",send:false))
    precondition(ChatRequest.parse("Send Hi to Alex on WhatsApp") ==
        ChatRequest(name:"Alex",body:"Hi",send:true))
    precondition(ChatRequest.parse("Type send hi to Alex on WhatsApp") == nil)
    precondition(ChatRequest.parse("Open WhatsApp") == nil)
    var retry = SpeechRetry()
    precondition(retry.reconnectDelay(now:0) == 450)
    precondition(retry.reconnectDelay(now:4) == 1000)
    precondition(retry.reconnectDelay(now:9) == 2000)
    precondition(retry.reconnectDelay(now:15) == nil)
    precondition(retry.reconnectDelay(now:47) == 450)
    print("Message routing, Antigravity field rules and microphone recovery passed.")
    precondition(!retry.allow(started:false,now:0))
    precondition(retry.allow(started:true,now:1))
    precondition(!retry.allow(started:true,now:3))
    precondition(retry.allow(started:true,now:32))
    var speech = LiveSegments()
    speech.accept("Play the first video.",final:false,now:1)
    precondition(!speech.finalShortcut)
    speech.accept("Play the first video.",final:true,now:2)
    precondition(speech.finalShortcut)
    var q = NextCommand()
    precondition(q.offer("Play first video",now:0))
    precondition(q.offer("Close WhatsApp",now:1))
    precondition(q.offer("Open Calculator",now:2))
    q.retainIndependent()
    precondition(q.take(now:3) == "Open Calculator" && !q.hasPending)
    precondition(q.offer("Open Chrome",now:1))
    precondition(q.offer("Open Notes",now:4))
    precondition(q.take(now:6.5) == "Open Notes")
    let homeURL = URL(string:"https://www.youtube.com/")!
    let payload = try JSONEncoder().encode(["nonce":"abc","page":homeURL.absoluteString,"video":"abcdefghijk"])
    let match = try VisibleVideo.validate(payload,nonce:"abc",expected:homeURL)
    let stale = try VisibleVideo.validate(payload,nonce:"old",expected:homeURL)
    precondition(match == valid && stale == nil)
    do { _ = try VisibleVideo.validate(payload,nonce:"abc",expected:example); fatalError() } catch is Issue {}
    print("Independent queued commands, diagnostic, stale responses and page checks passed.")
    print("YouTube home, first link, viewport order, direct HTTPS, Antigravity quit, speech hints and long pauses passed.")
}
