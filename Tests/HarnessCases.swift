import Foundation

@MainActor func harnessCases() async throws {
    let meter = TurnMeter()
    precondition(meter.waiting(at:1,sinceChange:1))
    precondition(!meter.waiting(at:2,sinceChange:2))
    meter.sample(rms:0.03,at:3)
    precondition(meter.waiting(at:3.8,sinceChange:2))
    meter.sample(rms:0.0001,at:4)
    precondition(!meter.waiting(at:4.3,sinceChange:2))
    precondition(meter.waiting(at:4.4,sinceChange:0.1))
    var wait = WindowWait()
    precondition(!wait.expired(pending:true,working:false,now:1))
    precondition(!wait.expired(pending:true,working:true,now:22))
    precondition(!wait.expired(pending:true,working:false,now:23))
    precondition(wait.expired(pending:true,working:false,now:43))
    let sequence = try AppPlan.local("Open Calculator, then hide it and then open Notes.",recent:nil)!
    precondition(sequence.steps == [AppStep(.calculator),AppStep(.calculator,.hide),AppStep(.notes)])
    precondition(!sequence.review() && !sequence.review(confirmQuit:true))
    let close = try AppPlan.local("Close WhatsApp",recent:nil)!
    precondition(!close.review() && close.steps == [AppStep(.whatsapp,.quit)])
    let lateQuit = try AppPlan.local("Open Notes then close WhatsApp",recent:nil)!
    precondition(!lateQuit.review() && lateQuit.review(confirmQuit:true))
    let followUpQuit = try AppPlan.local("Close it",recent:.whatsapp)!
    precondition(!followUpQuit.review() && followUpQuit.review(confirmQuit:true))
    var running = true
    var quitRequests = 0
    let process = RunningTarget(identifier:"net.whatsapp.WhatsApp",stopped:{ !running },
                                hidden:{ false },active:{ true },request:{ operation in
        precondition(operation == .quit)
        quitRequests += 1
        running = false
        return true
    })
    var localSteps:[AppStep] = []
    let direct = try AppPlan.local("Close WhatsApp and open Chrome",recent:nil)!
    precondition(!direct.review())
    for _ in 0..<2 {
        _ = try await direct.run(progress:{ _,_ in },verified:{ localSteps.append($0) }) { step in
            if let op = step.operation { return try await step.app.performVerified(op,among:[process],polls:0) }
            precondition(!running && step.app == .chrome)
            return "Chrome active"
        }
    }
    precondition(quitRequests == 1 && localSteps == direct.steps + direct.steps)
    print("Direct quit, repeated quit, optional review and continued execution passed.")
    precondition((try? AppPlan.local("Close WhatsApp",recent:nil))?.review(confirmQuit:true) == true)
    precondition((try? AppPlan.local("Open Calculator and delete my files",recent:nil)) == nil)
    precondition((try? AppPlan.local("Open Notes then open Notes",recent:nil)) == nil)
    precondition((try? AppPlan.local("Open Calculator then quit Finder",recent:nil)) == nil)
    precondition((try? AppPlan.local("Close it",recent:nil)) == nil)
    precondition((try? AppPlan(Array(repeating:AppStep(.notes),count:6))) == nil)
    var context = AppContext()
    context.record(AppStep(.whatsapp),at:100)
    let follow = try AppPlan.local("Hide it",recent:context.recent(at:110))
    precondition(follow?.steps == [AppStep(.whatsapp,.hide)])
    precondition(context.recent(at:145) == nil)
    context.record(AppStep(.whatsapp,.quit),at:111)
    precondition(context.recent(at:112) == nil)

    var sent:[AppStep] = []
    var verified:[AppStep] = []
    let ok = try await sequence.run(progress:{ _,_ in },verified:{ verified.append($0) }) { step in
        sent.append(step)
        return "ok"
    }
    precondition(sent == sequence.steps && verified == sent && ok.contains("3 steps"))
    sent = []; verified = []
    do {
        _ = try await sequence.run(progress:{ _,_ in },verified:{ verified.append($0) }) { step in
            sent.append(step)
            if sent.count == 2 { throw Issue("refused") }
            return "ok"
        }
        fatalError("continued despite refused step")
    } catch { precondition(error.localizedDescription.contains("2/3")) }
    precondition(sent.count == 2 && verified == [AppStep(.calculator)])
    do {
        _ = try await sequence.run(now:sequence.created+61,progress:{ _,_ in },verified:{ _ in }) { _ in fatalError("expired") }
        fatalError("expired plan accepted")
    } catch { precondition(error.localizedDescription.contains("expired")) }
    let cancelled = Task { @MainActor in
        try await sequence.run(progress:{ _,_ in },verified:{ _ in fatalError("cancelled step verified") }) { _ in
            withUnsafeCurrentTask { $0?.cancel() }
            return "late result"
        }
    }
    do { _ = try await cancelled.value; fatalError("cancel ignored") } catch is CancellationError {}
    let ask = "Could you bring Chrome to the front?"
    let example = #"{"steps":[{"action":"show","app":"Google Chrome"}]}"#
    guard case .plan(let proposed) = try TextTurn.parse(example,request:ask) else { fatalError() }
    precondition(proposed.review(confirmQuit:false) && proposed.steps == [AppStep(.chrome,.show)])
    for raw in [
        #"{"steps":[{"action":"quit","app":"Google Chrome"}]}"#,
        #"{"steps":[{"action":"open","app":"Mail"}]}"#,
        #"{"steps":[{"action":"open","app":"Google Chrome","args":"arbitrary"}]}"#,
        #"{"steps":[{"action":"shell","app":"Google Chrome"}]}"#,
        #"{"answer":"done","steps":[]}"#, "bad json", "{}"
    ] { precondition((try? TextTurn.parse(raw,request:ask)) == nil) }
    precondition(TextTurn.shouldPlan("How do I write a thank you?",hasWindow:false))
    precondition(!TextTurn.shouldPlan("Explain this screen",hasWindow:false))
    precondition(!TextTurn.shouldPlan("Describe it",hasWindow:true))
    precondition(TextTurn.shouldPlan("Ask AI why the sky is blue",hasWindow:true))
    let c = Connection(service:.local,base:"",key:"",model:"vision")
    precondition((try? c.request(question:"my password",jpeg:nil,planning:true)) == nil)
    precondition((try? c.request(question:ask,jpeg:Data([1]),planning:true)) == nil)
    print("Plan checks passed: sequence, context, failure, expiry, cancellation, model validation and routing.")
}
