import Foundation

// Fixed AppleScript, URLs passed as data. Does not need JavaScript from Apple Events.
struct ChromeTab {
    typealias Request = (String,String,String) async throws -> String
    let send:Request
    static let system = ChromeTab(send:call)
    static let script = """
    on run argv
        set expectedID to item 1 of argv
        set oldAddress to item 2 of argv
        set voxaNewURL to item 3 of argv
        set voxaSeparator to ASCII character 9
        tell application id "com.google.Chrome"
            if (count of windows) is 0 then return "missing"
            set activePage to active tab of front window
            set voxaTabKey to (id of activePage) as text
            set currentAddress to (URL of activePage) as text
            if expectedID is not "" and expectedID is not voxaTabKey then return "changed"
            if voxaNewURL is not "" then
                considering case
                    if currentAddress is not oldAddress then return "changed"
                end considering
                set URL of activePage to voxaNewURL
                activate
                if ((id of active tab of front window) as text) is not voxaTabKey then return "changed"
                set currentAddress to (URL of active tab of front window) as text
            end if
            return voxaTabKey & voxaSeparator & currentAddress
        end tell
    end run
    """
    private static func call(id:String, prior:String = "", destination:String = "") async throws -> String {
        try Task.checkCancellation()
        let process = Process()
        process.executableURL = URL(fileURLWithPath:"/usr/bin/osascript")
        process.arguments = ["-e",script,id,prior,destination]
        let out = Pipe()
        process.standardOutput = out
        process.standardError = out
        try process.run()
        defer { if process.isRunning { process.terminate() } }
        let limit = ProcessInfo.processInfo.systemUptime + 3
        while process.isRunning {
            try await Task.sleep(for:.milliseconds(12))
            if ProcessInfo.processInfo.systemUptime > limit { throw Issue("Chrome timed out. Check the macOS Automation prompt.") }
        }
        try Task.checkCancellation()
        let reply = String(decoding:out.fileHandleForReading.readDataToEndOfFile(),as:UTF8.self)
            .trimmingCharacters(in:.whitespacesAndNewlines)
        guard process.terminationStatus == 0 else {
            if reply.contains("-1743") { throw Issue("Allow Voxa to control Chrome in System Settings → Privacy & Security → Automation.") }
            throw Issue("Could not read Chrome’s active tab. Check Automation access and keep a Chrome window open.")
        }
        guard reply != "changed", reply != "missing" else { throw Issue("Chrome tab changed. Return to your YouTube tab.") }
        return reply
    }

    func current(id:String?, expected:URL? = nil) async throws -> ChromePage {
        for attempt in 0..<14 {
            let reply = try await send(id ?? "","","")
            if let page = ChromePage(reply) {
                if let id, id != page.id { throw Issue("Chrome tab changed. Return to the YouTube tab.") }
                if expected.map({ page.accepts($0) }) ?? true { return page }
            }
            try await Task.sleep(for:.milliseconds(attempt < 3 ? 65 : 150))
        }
        throw Issue("Expected YouTube page not visible. Check the tab and any consent screen.")
    }

    func navigate(_ page:ChromePage, to destination:URL) async throws -> ChromePage {
        guard YouTubeLink.watch(destination) == destination ||
              (destination.host == "www.youtube.com" && YouTubeLink.sameResults(destination,destination)) else {
            throw Issue("Unexpected destination.")
        }
        let reply = try await send(page.id,page.url.absoluteString,destination.absoluteString)
        try Task.checkCancellation()
        if let updated = ChromePage(reply) {
            guard updated.id == page.id else { throw Issue("Chrome tab changed. Return to the YouTube tab.") }
            if updated.accepts(destination) { return updated }
        }
        return try await current(id:page.id,expected:destination)
    }
}
