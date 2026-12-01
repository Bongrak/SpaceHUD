import Foundation

// UI strings: English is the key and the fallback, Korean lives in Resources/ko.lproj/Localizable.strings.
// The app follows the system language (Korean → Korean, anything else → English, CFBundleDevelopmentRegion = en).
// Foundation only, so the test harnesses (tools/prediction-test, tools/monitor-test) can compile it too.
enum Loc {
    /// The bundle strings come from. The app uses Bundle.main. Tools and tests without an app bundle can point it
    /// at one language folder with SPACEHUD_LPROJ=/path/to/Resources/ko.lproj (read once, before the first string).
    static let bundle: Bundle = {
        if let path = ProcessInfo.processInfo.environment["SPACEHUD_LPROJ"], let b = Bundle(path: path) { return b }
        return .main
    }()
}

/// Localized string for an English key. Not for the 0ms HUD path: use `HotStrings` there.
func L(_ key: String) -> String {
    Loc.bundle.localizedString(forKey: key, value: key, table: nil)
}

/// Localized format string filled with `args` (`%d`, `%@`, `%.1f`, positional `%1$@` …).
func LF(_ key: String, _ args: CVarArg...) -> String {
    String(format: L(key), arguments: args)
}

/// Strings used while the HUD is on screen, looked up once so the 0ms path never pays for a bundle lookup.
enum HotStrings {
    /// "Desktop 3" (default name of a normal desktop)
    static let desktopFormat = L("Desktop %d")
    /// Joins full-screen app names like Mission Control: "Safari and Notes"
    static let appsJoiner = L(" and ")
    static let noWindows = L("No open windows")
    /// "3 open windows"
    static let windowCountFormat = L("%d open windows")
    static let oneWindow = L("1 open window")
    /// "+4 more" chip when the rows are full
    static let moreFormat = L("+%d more")

    static func desktop(_ index: Int) -> String { String(format: desktopFormat, index) }
    static func windowCount(_ n: Int) -> String { n == 1 ? oneWindow : String(format: windowCountFormat, n) }
    static func more(_ hidden: Int) -> String { String(format: moreFormat, hidden) }
}
