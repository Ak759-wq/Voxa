import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@main struct Check {
    static func main() async throws {
        voiceCases()
        try browserCases()
        try await followUpCases()
        try await currentPageCases()
        try await videoCases()
        try await discoveryCases()
        liveCases()
        continuousVoiceCases()
        try await appControlCases()
        try await harnessCases()
        accessTests()
        try checkRules()
        try actionTests()
        func check(_ test: @autoclosure () throws -> Bool) rethrows {
            if try !test() { fatalError("test failed") }
        }
        let local = Connection(service:.local,base:"https://untrusted.invalid",key:"secret",model:"test")
        let req = try local.request(question:"Q",jpeg:Data([1,2,3]))
        check(req.value(forHTTPHeaderField:"Authorization") == nil)
        check(req.url?.absoluteString == "http://127.0.0.1:11434/v1/chat/completions")
        check(String(decoding:req.httpBody!,as:UTF8.self).contains("AQID"))
        for service in [Service.router,.google] {
            let c = Connection(service:service,base:"https://untrusted.invalid",key:" abc ",model:"test")
            let test = try c.request(question:"PRIVATE",jpeg:nil)
            check(test.url?.absoluteString == service.endpoint + "/chat/completions")
            check(test.value(forHTTPHeaderField:"Authorization") == "Bearer abc")
            check(!String(decoding:test.httpBody!,as:UTF8.self).contains("PRIVATE"))
            check((try? Connection(service:service,base:"",key:"",model:"a").request(question:"",jpeg:nil)) == nil)
        }
        for base in ["http://example.org","https://me@example.org","https://example.org?token=bad",""] {
            check((try? Connection(service:.custom,base:base,key:"x",model:"a").request(question:"",jpeg:nil)) == nil)
        }
        try check(Advice.parse("{\"answer\":\"yes\",\"x\":30,\"y\":90}").x == 30)
        try check(Advice.parse("{\"answer\":\"yes\",\"x\":30,\"y\":1001}").x == nil)
        try check(Advice.parse("unknown").x == nil)
        if CommandLine.arguments.contains("--mock") {
            let available = try await Catalog.local()
            check(available == ["vision"])
            guard case .plan(let plan) = try await local.plan("Bring Calculator forward"),
                  plan.steps == [AppStep(.calculator,.show)], plan.review(confirmQuit:false) else { fatalError() }
            print("Loopback text-only planner request and reviewed response passed.")
            let down = try await local.nextScreenStep("find overview",history:[],jpeg:Data([1]))
            let point = try await local.nextScreenStep("find overview",history:["Scrolled down"],jpeg:Data([2]))
            precondition(down.action == "down" && point.action == "point" && point.label == "Overview")
            print("Two simulated local screen model turns with updated image and history passed.")
            let ok = try await local.ask("ok",jpeg:Data([1]))
            check(ok.answer == "hello")
            do { _ = try await local.ask("limit",jpeg:Data([1])); fatalError() }
            catch { check(error.localizedDescription.contains("Rate limit")) }
        }
        print("Passed")
    }
}

func accessTests() {
    for initial in [false,true] {
        var state = ScreenAccess()
        state.refresh(initial)
        precondition(state.usable == initial)
        state.check = .listed(0)
        precondition(state.usable && state.description == "No eligible windows")
        state.check = .listed(4)
        state.refresh(initial)
        precondition(state.usable && state.description == "Window list available")
        state.check = .captured
        precondition(state.usable && state.description == "Capture succeeded")
        let failure = ScreenAccess.failure("Window list",NSError(domain:"SCStreamErrorDomain",code:-3801))
        state.check = .failed(failure.summary)
        precondition(!state.usable && failure.summary.contains("-3801"))
        state.refresh(!initial)
        precondition(state.check == .untested)
    }
    print("Screen verification: 12 state checks passed")
}
