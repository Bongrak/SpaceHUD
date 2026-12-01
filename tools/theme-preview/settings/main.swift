import AppKit
import SwiftUI
// 설정 창을 화면에 띄우지 않고(창을 앞으로 내지 않음, 화면 밖 좌표) PNG로 그린다.
// 사용: settings <출력.png> [미리보기 데스크톱 번호=3] [최대 줄 수] [높이]
//  높이를 주면 그 높이로 그린다(위 설정 칸 전체, 맨 아래 '데스크톱 이름' 절까지 보려면 1400 정도).
let out = CommandLine.arguments[1]
let space = CommandLine.arguments.count > 2 ? Int(CommandLine.arguments[2])! : 3
let rowsArg = CommandLine.arguments.count > 3 ? Int(CommandLine.arguments[3]) : nil
let heightArg = CommandLine.arguments.count > 4 ? Double(CommandLine.arguments[4]) : nil
let app = NSApplication.shared
app.setActivationPolicy(.prohibited)

/// '데스크톱 이름' 절 견본(일반 앱 이름만): 메인 모니터에 일반 데스크톱 둘 + 전체화면 + 분할 전체화면, 둘째 모니터 하나.
func sampleNames() -> SpaceNamesModel {
    let m = SpaceNamesModel()
    func e(_ i: Int, _ key: String, _ full: Bool, _ title: String, _ apps: [String], _ n: Int) -> SpaceLayoutEntry {
        SpaceLayoutEntry(index: i, nameKey: key, isFullScreen: full, defaultTitle: title, appNames: apps, windowCount: n)
    }
    let mainKeys = SpaceNames.keys([
        .init(isFullScreen: false, bundleIDs: [], appNames: []),
        .init(isFullScreen: false, bundleIDs: [], appNames: []),
        .init(isFullScreen: true, bundleIDs: ["com.apple.Safari", "com.apple.Notes"], appNames: ["Safari", L("Notes")]),
        .init(isFullScreen: true, bundleIDs: ["com.apple.mail"], appNames: [L("Mail")]),
    ], displayUUID: "SAMPLE-A")
    m.update(displays: [
        SpaceLayoutDisplay(uuid: "SAMPLE-A", isMain: true, spaces: [
            e(1, mainKeys[0], false, HotStrings.desktop(1), ["Safari", L("Notes"), "Finder", L("Calendar")], 6),
            e(2, mainKeys[1], false, HotStrings.desktop(2), ["Xcode", L("Terminal")], 3),
            e(3, mainKeys[2], true, SpaceNames.defaultTitle(index: 3, isFullScreen: true, apps: ["Safari", L("Notes")]), ["Safari", L("Notes")], 2),
            e(4, mainKeys[3], true, SpaceNames.defaultTitle(index: 4, isFullScreen: true, apps: [L("Mail")]), [L("Mail")], 1),
        ]),
        SpaceLayoutDisplay(uuid: "SAMPLE-B", isMain: false, spaces: [
            e(1, SpaceNames.deskKey(displayUUID: "SAMPLE-B", ordinal: 1), false, HotStrings.desktop(1), [], 0),
        ]),
    ], screenNames: ["SAMPLE-A": L("Built-in Retina Display"), "SAMPLE-B": L("External Display")])
    return m
}

MainActor.assumeIsolated {
    // 이 미리보기 실행 파일의 설정만 바뀐다(앱 설정과 다른 저장소). 끝에 되돌린다.
    let store = SettingsStore.shared
    let savedRows = store.maxChipRows
    let savedNames = store.customNames
    if let n = rowsArg { store.maxChipRows = n }
    defer { store.maxChipRows = savedRows; store.customNames = savedNames }
    let names = sampleNames()
    if heightArg != nil {
        // 이름 하나는 정한 상태, 예전 번호 이름 하나는 전체화면 칸에 걸려 보관된 상태로 그린다.
        store.customNames = [names.displays[0].spaces[1].nameKey: L("Coding"), "unplaced:5": L("Work")]
    }
    let preview = SettingsPreviewModel()
    preview.applySpace(space)
    let size = NSSize(width: 660, height: heightArg ?? 820)
    let host = NSHostingView(rootView: SettingsView(settings: SettingsStore.shared, preview: preview, spaceNames: names,
                                                    onTestLiveHUD: {}, height: size.height)
        // 캡처는 창 바탕 없이 투명하게 떠서 위쪽 글자가 검은 바탕에 묻힌다. 창 바탕색을 깐다.
        .background(Color(NSColor.windowBackgroundColor)))
    host.appearance = NSAppearance(named: .aqua)
    host.frame = NSRect(origin: .zero, size: size)
    let win = NSWindow(contentRect: NSRect(origin: NSPoint(x: -10000, y: -10000), size: size), styleMask: [.borderless], backing: .buffered, defer: false)
    win.contentView = host
    win.appearance = NSAppearance(named: .aqua)
    host.layoutSubtreeIfNeeded()
    RunLoop.current.run(until: Date().addingTimeInterval(1.0))
    host.layoutSubtreeIfNeeded()
    let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
    host.cacheDisplay(in: host.bounds, to: rep)
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
    print("wrote", out)
}
