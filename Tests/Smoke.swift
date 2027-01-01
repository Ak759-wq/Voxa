import AppKit

// Only the test binary replaces the microphone with final transcripts.
// The real SwiftUI panel, live coordinator and macOS launcher run normally.
@MainActor enum Smoke {
    static var started = false
    static var turn = 0
    static let commands = ["Open Calculator", "Open TextEdit"]

    static func simulate(ready: (Bool) -> Void, partial: @escaping (String) -> Void,
                         done: @escaping (Result<String,Error>) -> Void) {
        ready(true)
        guard turn < commands.count else { return }
        let command = commands[turn]
        turn += 1
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(300))
            partial(command)
            done(.success(command))
        }
    }

    static func run(_ session: Session) {
        guard !started else { return }
        started = true
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1))
            Panel(session: session).startLive(direct: true)
            var lastStatus = ""
            for _ in 0..<250 {
                try? await Task.sleep(for: .milliseconds(100))
                if lastStatus != session.status {
                    lastStatus = session.status
                    print(lastStatus)
                }
                if session.history.filter({ $0.hasPrefix("Verified · ") }).count >= 2,
                   session.live, session.listening, !session.busy {
                    print("Both native launches verified and listening resumed")
                    exit(0)
                }
            }
            print("Smoke failed at turn", turn, session.phase, session.status, session.history)
            exit(1)
        }
    }
}
