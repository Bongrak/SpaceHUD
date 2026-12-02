import AppKit

// 화면 없이 SpaceMonitor·HUDChipMetrics·SettingsStore의 순수 계산을 시험한다(실제 앱과 같은 파일).
var failures = 0
func check(_ name: String, _ ok: Bool, _ detail: String) {
    print("\(ok ? "PASS" : "FAIL")  \(name) — \(detail)")
    if !ok { failures += 1 }
}

// 1) 모니터가 하나도 없을 때(모니터를 끄거나 뽑음): 예전엔 NSScreen.screens.first!에서 앱이 죽었다.
let none = SpaceMonitor.mouseScreen(in: [], mouse: NSPoint(x: 10, y: 10), main: nil)
check("모니터 0개", none == nil, "mouseScreen=\(String(describing: none)) (죽지 않고 nil)")

// 2) 미션 컨트롤 판정: 설명 문자열을 만들지 않아도(릴리스 경로) 결과·규칙이 같은가
func win(_ owner: String, _ layer: Int, _ x: Int, _ y: Int, _ w: Int, _ h: Int, _ num: Int = 1) -> [String: Any] {
    [kCGWindowOwnerName as String: owner, kCGWindowLayer as String: layer, kCGWindowNumber as String: num,
     kCGWindowBounds as String: CGRect(x: x, y: y, width: w, height: h).dictionaryRepresentation as NSDictionary]
}
let display = [CGRect(x: 0, y: 0, width: 2560, height: 1440)]
let cases: [(String, [[String: Any]], Bool)] = [
    ("평소 데스크톱(Dock 바 하나, 배경)", [win("Dock", 20, 0, 0, 2560, 1440), win("WindowManager", -2147483624, 0, 0, 2560, 1440)], false),
    ("W1 미션 컨트롤 화면 전체 layer 19", [win("Dock", 20, 0, 0, 2560, 1440), win("WindowManager", 19, 0, 0, 2560, 1440)], true),
    ("W2 스페이스 막대 layer 15", [win("WindowManager", 15, 400, 10, 300, 120)], true),
    ("스테이지 매니저 왼쪽 썸네일(아래쪽)", [win("WindowManager", 15, 10, 500, 200, 150)], false),
    ("D1 예전 Dock layer 18", [win("Dock", 18, 0, 0, 2560, 1440)], true),
    ("D2 예전 Dock 큰 창 둘", [win("Dock", 20, 0, 0, 2560, 1440), win("Dock", 19, 0, 0, 2560, 1440, 2)], true),
]
for (name, list, expect) in cases {
    let a = SpaceMonitor.classifyMissionControl(onScreenWindows: list, displayFrames: display, describe: true)
    let b = SpaceMonitor.classifyMissionControl(onScreenWindows: list, displayFrames: display, describe: false)
    check("MC \(name)", a.present == expect && b.present == expect && a.rule == b.rule && b.dock.isEmpty,
          "present=\(b.present) rule=\(b.rule)")
}

// 3) 도트: 16개 넘으면 현재 번호가 들어가는 16칸
let dotCases: [(Int, Int, ClosedRange<Int>)] = [(3, 5, 1...5), (1, 16, 1...16), (16, 16, 1...16),
                                                (5, 18, 1...16), (17, 18, 2...17), (18, 18, 3...18), (1, 0, 1...1)]
for (idx, total, expect) in dotCases {
    let r = HUDChipMetrics.dotRange(index: idx, total: total)
    check("도트 \(idx)/\(total)", r == expect && r.count <= 16 && (total < 1 || r.contains(idx)), "\(r)")
}

// 4) X/Y 미세 조정 범위: 저장값·버튼이 슬라이더 범위를 넘지 않는다
check("X 범위", SettingsStore.clamp(5000, SettingsStore.offsetXRange) == 600
      && SettingsStore.clamp(-5000, SettingsStore.offsetXRange) == -600
      && SettingsStore.clamp(.nan, SettingsStore.offsetXRange) == 0, "5000→600, -5000→-600, nan→0")
check("Y 범위", SettingsStore.clamp(450, SettingsStore.offsetYRange) == 400
      && SettingsStore.clamp(12, SettingsStore.offsetYRange) == 12, "450→400, 12→12")

// 5) 비공개 CGS 심볼: 동적으로 다 찾는가, 읽기 전용 호출이 되는가(스페이스를 만들거나 바꾸지 않음)
let missing = CGSPrivate.missingSymbols
check("CGS 심볼 10개 찾음", missing.isEmpty, missing.isEmpty ? "빠진 것 없음" : "빠짐: \(missing)")
let cid = CGSPrivate.mainConnectionID?() ?? 0
let active = CGSPrivate.getActiveSpace?(cid) ?? 0
let managed = (CGSPrivate.copyManagedDisplaySpaces?(cid)?.takeRetainedValue() as? [[String: Any]]) ?? []
check("CGS 읽기 호출", cid != 0 && active != 0 && !managed.isEmpty,
      "connection=\(cid) activeSpace=\(active) displays=\(managed.count)")
var setTags: Int64 = 0, clearTags: Int64 = 0
let wins = CGSPrivate.copyWindowsWithOptionsAndTags?(cid, 0, [active] as CFArray, 2, &setTags, &clearTags)?.takeRetainedValue() as? [Int]
check("CGS 창 목록 호출", wins != nil, "현재 스페이스 창 id \(wins?.count ?? -1)개")

// 6) 미션 컨트롤 판정: 작은/세로 모니터, 모니터 둘
let portrait = [CGRect(x: 0, y: 0, width: 700, height: 1000)]
let p1 = SpaceMonitor.classifyMissionControl(onScreenWindows: [win("WindowManager", 19, 0, 0, 700, 1000)], displayFrames: portrait)
check("MC 폭 700 세로 모니터 W1", p1.present, "rule=\(p1.rule) (예전 800x500 기준은 놓침)")
let two = [CGRect(x: 0, y: 0, width: 2560, height: 1440), CGRect(x: 2560, y: 0, width: 1920, height: 1080)]
let p2 = SpaceMonitor.classifyMissionControl(onScreenWindows: [win("Dock", 20, 0, 0, 2560, 1440), win("Dock", 20, 2560, 0, 1920, 1080, 2)], displayFrames: two)
check("MC 모니터 둘, 모니터마다 Dock 바 하나", !p2.present, "rule=\(p2.rule) (예전 D2는 평소에도 미션 컨트롤로 봄)")
let p3 = SpaceMonitor.classifyMissionControl(onScreenWindows: [win("Dock", 20, 0, 0, 2560, 1440), win("Dock", 19, 0, 0, 2560, 1440, 2)], displayFrames: two)
check("MC 모니터 둘, 한 모니터에 큰 Dock 창 둘", p3.present, "rule=\(p3.rule)")

// 7) HUD 위치: 큰 모니터에서 맞춘 오프셋을 작은 화면에서 써도 카드가 화면 안
let panel = CGSize(width: 558, height: 282)
let air = CGRect(x: 0, y: 0, width: 1470, height: 956)
let far = HUDPanelController.clampedOrigin(x: 735 - 279 + 2000, y: 600 - 900, panelSize: panel, screen: air)
check("위치 화면 밖 오프셋", far.x == 1470 - 558 + 34 && far.y == -34, "\(far) (패널 34pt까지만 밖, 카드는 안)")
let topNormal = HUDPanelController.clampedOrigin(x: 456, y: 956 - 37 - 282 + 16 - 4.5, panelSize: panel, screen: air)
check("위치 평소 상단 그대로", topNormal == NSPoint(x: 456, y: round(956 - 37 - 282 + 16 - 4.5)), "\(topNormal)")
let bottomNormal = HUDPanelController.clampedOrigin(x: 456, y: 0 - 8 + 4.5, panelSize: panel, screen: air)
check("위치 평소 하단(Dock 숨김) 그대로", bottomNormal == NSPoint(x: 456, y: round(-3.5)), "\(bottomNormal)")

// 8) 테마 값 캐시가 원래 값과 같은가
check("테마 캐시", HUDTheme.allCases.allSatisfy { $0.spec.cardRadius == $0.cardRadius && $0.isLight == $0.spec.isLight },
      "\(HUDTheme.allCases.count)개 테마")

// 9) 데스크톱 이름 조회: HUD 0ms 경로에서 부르는 SettingsStore.displayName(for:)는 사전 한 번 찾기만
do {
    let store = SettingsStore.shared   // 이 시험 실행 파일의 설정 저장소(앱 설정과 다름). 끝에 되돌린다.
    let saved = store.customNames
    defer { store.customNames = saved }
    var names: [String: String] = [:]
    for i in 1...20 { names["desk:D1:\(i)"] = "이름 \(i)" }
    names["apps:com.apple.Terminal,com.apple.dt.Xcode"] = "개발"
    store.customNames = names
    func snap(_ key: String, _ idx: Int, _ title: String, full: Bool = false) -> SpaceSnapshot {
        SpaceSnapshot(spaceIndex: idx, totalSpaces: 20, spaceID: UInt64(idx), isFullScreen: full,
                      fullScreenAppName: full ? title : nil, windows: [], screenFrame: .zero, visibleFrame: .zero,
                      displayUUID: "D1", nameKey: key, defaultTitle: title)
    }
    let named = snap("desk:D1:3", 3, "데스크톱 3")
    let split = snap("apps:com.apple.Terminal,com.apple.dt.Xcode", 2, "Xcode 및 Terminal", full: true)
    let plainSplit = snap("apps:com.apple.Safari,com.apple.Notes", 5, "Safari 및 메모", full: true)
    let unnamed = snap("desk:D2:1", 1, "데스크톱 1")
    check("이름: 정한 이름 우선", store.displayName(for: named) == "이름 3" && store.displayName(for: split) == "개발",
          "\(store.displayName(for: named)), \(store.displayName(for: split))")
    check("이름: 분할 전체화면 기본 'A 및 B'", store.displayName(for: plainSplit) == "Safari 및 메모", store.displayName(for: plainSplit))
    check("이름: 모니터 B 1번은 기본 이름", store.displayName(for: unnamed) == "데스크톱 1", store.displayName(for: unnamed))
    store.setCustomName("  AI 개발  ", forKey: "desk:D2:1")
    let trimmed = store.displayName(for: unnamed)
    store.setCustomName("   ", forKey: "desk:D2:1")
    check("이름: 저장 때 공백 지움, 비우면 기본", trimmed == "AI 개발" && store.displayName(for: unnamed) == "데스크톱 1"
          && store.customNames["desk:D2:1"] == nil, "\(trimmed) → \(store.displayName(for: unnamed))")

    let snaps = [named, split, plainSplit, unnamed]
    let n = 400_000
    var sink = 0
    let t0 = DispatchTime.now().uptimeNanoseconds
    for i in 0..<n { sink &+= store.displayName(for: snaps[i & 3]).utf8.count }
    let per = Double(DispatchTime.now().uptimeNanoseconds - t0) / Double(n)
    check("이름 조회 시간", per < 2_000, String(format: "한 번 %.0f ns(%.4f ms), %d번 평균 (sink %d)", per, per / 1e6, n, sink))

    // 예전 키 옮기기(SettingsStore 경로): 모니터 하나일 때 이름이 사라지지 않음
    store.customNames = ["1": "메인"]
    let early = store.migrateLegacyNames(mainKeys: ["desk::1"])
    check("이름 이전 미룸(빈 UUID 폴백)", early == 0 && store.customNames == ["1": "메인"] && store.hasLegacyNames,
          "\(store.customNames)")
    store.customNames = ["1": "메인", "2": "개발"]
    let moved = store.migrateLegacyNames(mainKeys: ["desk:Main:1", "apps:com.apple.Terminal,com.apple.dt.Xcode"])
    check("이름 이전(설정 저장소)", moved == 2 && !store.hasLegacyNames
          && store.displayName(for: snap("desk:Main:1", 1, "데스크톱 1")) == "메인"
          && store.displayName(for: split) == "Xcode 및 Terminal" && store.unplacedLegacyNames.map { "\($0.0)=\($0.1)" } == ["2=개발"],
          "\(store.customNames.sorted { $0.key < $1.key }), 보관 \(store.unplacedLegacyNames)")
}

// 10) 이 맥의 실제 칸 배치(읽기만, 화면·스페이스를 바꾸지 않음): 이름 키와 기본 이름이 캐시에 들어오는가
do {
    let m = SpaceMonitor()
    let sync = m.captureSnapshotSync()
    var layout: [SpaceLayoutDisplay] = []
    m.onLayoutChange = { layout = $0 }
    m.refreshCacheAsync()
    let deadline = Date().addingTimeInterval(5)
    while layout.isEmpty && Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
    for d in layout {
        print("      모니터 \(d.uuid.prefix(8)) 메인=\(d.isMain)")
        for e in d.spaces { print("        \(e.index) \(e.isFullScreen ? "전체" : "일반") 기본='\(e.defaultTitle)' 키=\(e.nameKey) 창 \(e.windowCount)") }
    }
    let all = layout.flatMap { $0.spaces }
    check("실제 칸 배치 읽기", !layout.isEmpty && all.allSatisfy { !$0.nameKey.isEmpty && !$0.defaultTitle.isEmpty }
          && !sync.nameKey.isEmpty && !m.lastSyncMainKeys.isEmpty,
          "모니터 \(layout.count)개, 칸 \(all.count)개, 지금 칸 키=\(sync.nameKey) 기본='\(sync.defaultTitle)'")
}

print(failures == 0 ? "\nALL PASS" : "\n\(failures) FAIL")
exit(failures == 0 ? 0 : 1)
