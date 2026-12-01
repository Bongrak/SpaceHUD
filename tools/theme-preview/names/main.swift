import AppKit
import SwiftUI
// HUD 제목 예시를 화면에 띄우지 않고 PNG로 그린다(일반 앱 이름만).
// 실제 앱과 같은 길: SpaceNames가 키·기본 이름을 만들고 SettingsStore.displayName(for:)이 제목을 고른다.
// 사용: names <출력.png>
let out = CommandLine.arguments[1]
let app = NSApplication.shared
app.setActivationPolicy(.prohibited)

func sym(_ n: String, _ c: NSColor) -> NSImage? {
    NSImage(systemSymbolName: n, accessibilityDescription: nil)?
        .withSymbolConfiguration(NSImage.SymbolConfiguration(paletteColors: [c]))
}

MainActor.assumeIsolated {
    let store = SettingsStore.shared   // 이 실행 파일의 저장소(앱과 다름). 끝에 되돌린다.
    let saved = store.customNames
    defer { store.customNames = saved }

    let infos: [SpaceNames.SpaceInfo] = [
        .init(isFullScreen: false, bundleIDs: [], appNames: []),
        .init(isFullScreen: true, bundleIDs: ["com.apple.Safari", "com.apple.Notes"], appNames: ["Safari", "메모"]),
        .init(isFullScreen: false, bundleIDs: [], appNames: []),
        .init(isFullScreen: true, bundleIDs: ["com.apple.mail", "com.apple.iCal"], appNames: ["메일", "캘린더"]),
    ]
    let keys = SpaceNames.keys(infos, displayUUID: "SAMPLE")
    store.setCustomName("개발", forKey: keys[2])
    store.setCustomName("일정 정리", forKey: keys[3])

    let wins: [[WindowItem]] = [
        [WindowItem(id: "a", pid: 1, appName: "Finder", title: "다운로드", isFocused: true, icon: sym("folder.fill", .systemBlue))],
        [WindowItem(id: "b", pid: 2, appName: "Safari", title: "Apple", isFocused: true, icon: sym("safari", .systemBlue)),
         WindowItem(id: "c", pid: 3, appName: "메모", title: "회의 메모", isFocused: false, icon: sym("note.text", .systemYellow))],
        [WindowItem(id: "d", pid: 4, appName: "Xcode", title: "MyApp", isFocused: true, icon: sym("hammer.fill", .systemBlue)),
         WindowItem(id: "e", pid: 5, appName: "터미널", title: "zsh", isFocused: false, icon: sym("terminal.fill", .gray))],
        [WindowItem(id: "f", pid: 6, appName: "메일", title: "받은 편지함", isFocused: true, icon: sym("envelope.fill", .systemBlue)),
         WindowItem(id: "g", pid: 7, appName: "캘린더", title: "12월", isFocused: false, icon: sym("calendar", .systemRed))],
    ]
    let labels = ["일반 데스크톱(이름 없음 → 기본)", "분할 전체화면(이름 없음 → 'A 및 B')", "일반 데스크톱(이름 '개발')", "분할 전체화면(이름 '일정 정리'가 우선)"]

    var tiles: [AnyView] = []
    for i in 0..<infos.count {
        let apps = infos[i].appNames
        let snap = SpaceSnapshot(spaceIndex: i + 1, totalSpaces: 4, spaceID: UInt64(i + 1), isFullScreen: infos[i].isFullScreen,
                                 fullScreenAppName: nil, windows: wins[i], screenFrame: .zero, visibleFrame: .zero,
                                 displayUUID: "SAMPLE", nameKey: keys[i],
                                 defaultTitle: SpaceNames.defaultTitle(index: i + 1, isFullScreen: infos[i].isFullScreen, apps: apps))
        let vm = HUDViewModel()
        vm.isVisible = true
        vm.chipsVisible = true
        vm.spaceIndex = snap.spaceIndex
        vm.totalSpaces = snap.totalSpaces
        vm.spaceTitle = store.displayName(for: snap)
        vm.windows = snap.windows
        tiles.append(AnyView(VStack(alignment: .leading, spacing: 4) {
            Text("\(i + 1). \(labels[i])  →  제목 '\(vm.spaceTitle)'")
                .font(.system(size: 12, weight: .semibold)).foregroundColor(.white.opacity(0.85))
            SpaceHUDCardBody(vm: vm, theme: .midnight, cardOpacity: 0.94, useLiveGlass: false)
                .frame(width: 580, height: 150)
        }))
    }
    let root = VStack(alignment: .leading, spacing: 10) { ForEach(0..<tiles.count, id: \.self) { tiles[$0] } }
        .padding(16)
        .background(LinearGradient(colors: [Color(red: 0.08, green: 0.14, blue: 0.30), Color(red: 0.24, green: 0.15, blue: 0.42)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing))
    let host = NSHostingView(rootView: root)
    let size = host.fittingSize
    host.frame = NSRect(origin: .zero, size: size)
    let win = NSWindow(contentRect: NSRect(origin: NSPoint(x: -10000, y: -10000), size: size), styleMask: [.borderless], backing: .buffered, defer: false)
    win.contentView = host
    host.layoutSubtreeIfNeeded()
    RunLoop.current.run(until: Date().addingTimeInterval(0.6))
    host.layoutSubtreeIfNeeded()
    let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
    host.cacheDisplay(in: host.bounds, to: rep)
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
    print("wrote", out)
}
