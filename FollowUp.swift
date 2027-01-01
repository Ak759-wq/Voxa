import Foundation

// Only navigate to named panes. Never change a preference or accept arbitrary URL input.
struct SettingsPane {
    let title:String
    let target:String
    var url:URL { URL(string:"x-apple.systempreferences:" + target)! }
    static let panes:[String:String] = [
        "privacy and security":"com.apple.settings.PrivacySecurity.extension",
        "general":"com.apple.systempreferences.GeneralSettings",
        "about":"com.apple.SystemProfiler.AboutExtension",
        "software update":"com.apple.Software-Update-Settings.extension",
        "storage":"com.apple.settings.Storage",
        "login items":"com.apple.LoginItems-Settings.extension",
        "date and time":"com.apple.Date-Time-Settings.extension",
        "language and region":"com.apple.Localization-Settings.extension",
        "sharing":"com.apple.Sharing-Settings.extension",
        "time machine":"com.apple.Time-Machine-Settings.extension",
        "accessibility":"com.apple.Accessibility-Settings.extension",
        "wi fi":"com.apple.wifi-settings-extension",
        "network":"com.apple.Network-Settings.extension",
        "bluetooth":"com.apple.BluetoothSettings",
        "sound":"com.apple.Sound-Settings.extension",
        "battery":"com.apple.Battery-Settings.extension",
        "displays":"com.apple.Displays-Settings.extension",
        "appearance":"com.apple.Appearance-Settings.extension",
        "desktop and dock":"com.apple.Desktop-Settings.extension",
        "wallpaper":"com.apple.Wallpaper-Settings.extension",
        "notifications":"com.apple.Notifications-Settings.extension",
        "focus":"com.apple.Focus-Settings.extension",
        "keyboard":"com.apple.Keyboard-Settings.extension",
        "mouse":"com.apple.Mouse-Settings.extension",
        "trackpad":"com.apple.Trackpad-Settings.extension",
        "microphone":"com.apple.preference.security?Privacy_Microphone",
        "camera":"com.apple.preference.security?Privacy_Camera",
        "screen recording":"com.apple.preference.security?Privacy_ScreenCapture",
        "accessibility permissions":"com.apple.preference.security?Privacy_Accessibility",
        "automation":"com.apple.preference.security?Privacy_Automation",
        "speech recognition":"com.apple.preference.security?Privacy_SpeechRecognition",
        "full disk access":"com.apple.preference.security?Privacy_AllFiles",
        "location services":"com.apple.preference.security?Privacy_LocationServices"
    ]
    static func resolve(_ phrase:String, inSettings:Bool) -> SettingsPane? {
        var words = phrase.replacingOccurrences(of:"&",with:" and ").replacingOccurrences(of:"-",with:" ")
        words = Intent.normalized(words)
        var explicit = false
        for lead in ["and then ","then ","now ","open ","show ","go to ","click on ","click ","select ","the "] where words.hasPrefix(lead) { words.removeFirst(lead.count) }
        for prefix in ["system settings ","settings ","system preferences ","in settings ","in system settings "] where words.hasPrefix(prefix) {
            words.removeFirst(prefix.count); explicit = true
        }
        for lead in ["and then ","and ","then ","open ","go to ","show ","the "] where words.hasPrefix(lead) { words.removeFirst(lead.count) }
        for ending in [" in system settings"," in settings"," settings"," section"," pane"," tab"] where words.hasSuffix(ending) {
            words.removeLast(ending.count); explicit = true
        }
        let aliases = ["privacy":"privacy and security","privacy security":"privacy and security","wifi":"wi fi","display":"displays","login items and extensions":"login items","screen and system audio recording":"screen recording","screen capture":"screen recording","mic":"microphone"]
        let key = aliases[words] ?? words
        guard inSettings || explicit || key == "privacy and security", let target = panes[key] else { return nil }
        return SettingsPane(title:key.capitalized,target:target)
    }
}

enum PageStep:Equatable {
    case open, replaceYouTube, readResults
}

// Snapshot of the actual tab, never inferred solely from the last voice command.
struct ChromePage {
    let id:String
    let url:URL
    init?(_ reply:String) {
        let fields = reply.split(separator:"\t",maxSplits:1)
        guard fields.count == 2, Int(fields[0]) != nil,
              let url = URL(string:String(fields[1])), url.scheme == "https",
              ["www.youtube.com","youtube.com","m.youtube.com"].contains(url.host ?? ""),
              url.port == nil, url.user == nil, url.password == nil else { return nil }
        self.id = String(fields[0]); self.url = url
    }
    func accepts(_ expected:URL) -> Bool {
        if url == expected { return true }
        if expected.path == "/results" { return YouTubeLink.sameResults(url,expected) }
        if expected.path == "/watch" { return YouTubeLink.watch(url) == expected }
        return url.path == "/" && expected.path == "/"
    }
}
