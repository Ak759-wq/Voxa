import Foundation

// A CoreGraphics hint is not evidence that a ScreenCaptureKit operation failed.
struct ScreenAccess {
    enum Check: Equatable {
        case untested, listed(Int), captured, failed(String)
    }
    var hint = false
    var check: Check = .untested
    mutating func refresh(_ value: Bool) {
        if hint != value { check = .untested }
        hint = value
    }
    var usable: Bool {
        switch check {
        case .listed, .captured: return true
        case .failed: return false
        case .untested: return hint
        }
    }
    var description: String {
        switch check {
        case .untested: return hint ? "Preflight OK · verify" : "Needs verification"
        case .listed(let count): return count == 0 ? "No eligible windows" : "Window list available"
        case .captured: return "Capture succeeded"
        case .failed: return "Check failed"
        }
    }
    static func failure(_ operation:String, _ error:Error) -> ScreenFailure {
        let ns = error as NSError
        return ScreenFailure(operation:operation,domain:ns.domain,code:ns.code,detail:ns.localizedDescription)
    }
}

struct ScreenFailure: LocalizedError {
    let operation: String
    let domain: String
    let code: Int
    let detail: String
    var summary: String { "\(operation) · \(domain) (\(code))" }
    var errorDescription: String? { summary + " · " + detail }
}
