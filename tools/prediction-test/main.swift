import Foundation

// 화면 없이 SpacePredictor(실제 앱과 같은 파일)를 시험한다. 화면·스페이스를 건드리지 않는다.
// macOS 흉내
//  - 키보드: 넘김 애니메이션(0.35초) 중 들어온 키는 버린다(실측: 아주 빠르게 4번 → 2번).
//  - 트랙패드: 넘김 중 쓸기를 이어서 받는다(--debug 로그 실측: 0.375초 간격 두 번 → 두 칸).
//  - 확정 이벤트(1401/workspace)는 마지막 입력 ~1.05초 뒤 한 번 온다(--debug 로그 실측).
//  - CGSGetActiveSpace가 언제 바뀌는지는 이 맥에서 못 쟀다. 세 경우를 다 돌린다:
//    start(키를 받는 순간), end(애니메이션 끝), lump(마지막 입력 1.0초 뒤 한꺼번에).

var failures = 0
func check(_ name: String, _ ok: Bool, _ detail: String) {
    print("\(ok ? "PASS" : "FAIL")  \(name) — \(detail)")
    if !ok { failures += 1 }
}

enum ActiveUpdate: String, CaseIterable { case start, end, lump }

struct FakeMac {
    var target: Int            // 맥이 결국 갈 곳(0부터)
    var reported: Int          // CGSGetActiveSpace가 돌려주는 값
    let count: Int
    let animation: TimeInterval = 0.35
    let update: ActiveUpdate
    let chains: Bool           // 트랙패드처럼 넘김 중 입력을 이어 받는가
    var busyUntil: TimeInterval = -1
    var changes: [(TimeInterval, Int)] = []   // (시각, 값) 예약된 활성 값 바뀜
    var lastInput: TimeInterval = 0

    init(start: Int, count: Int, update: ActiveUpdate, chains: Bool = false) {
        target = start; reported = start; self.count = count; self.update = update; self.chains = chains
    }

    mutating func active(at t: TimeInterval) -> Int {
        if update == .lump {
            if t >= lastInput + 1.0 { reported = target }
        } else {
            for (when, v) in changes where when <= t { reported = v }
            changes.removeAll { $0.0 <= t }
        }
        return reported
    }
    mutating func input(_ delta: Int, at t: TimeInterval) {
        _ = active(at: t)
        lastInput = t
        guard chains || t >= busyUntil else { return }     // 키보드: 애니메이션 중이면 버림
        let next = max(0, min(count - 1, target + delta))
        guard next != target else { return }
        target = next
        busyUntil = t + animation
        changes.append((update == .start ? t : t + animation, next))
    }
}

/// AppDelegate와 같은 규칙: move면 그 번호를 띄우고, 확정 이벤트가 오면 실제 번호와 다를 때 실제로 바꾼다.
struct Sim {
    var mac: FakeMac
    var predictor = SpacePredictor()
    var shown: Int
    var settled: Int           // 앱 캐시의 확정 스페이스(확정 이벤트 때만 바뀜). 앱은 핑 때 이 값을 쓴다.
    var seen: [Int] = []
    var log: [String] = []
    let base = Date(timeIntervalSince1970: 1_000_000)
    let window: TimeInterval

    init(mac: FakeMac, trackpad: Bool = false) {
        self.mac = mac; shown = mac.target; settled = mac.target
        window = trackpad ? SpacePredictor.trackpadDropWindow : SpacePredictor.keyboardDropWindow
    }

    /// pingLag: 키가 먼저 맥에 들어가고 핑이 이만큼 늦게 도착(음수 아님). 0이면 핑 먼저.
    mutating func press(_ delta: Int, at t: TimeInterval, pingLag: TimeInterval = 0) {
        if pingLag > 0 { mac.input(delta, at: t) }
        let pt = t + pingLag
        let real = mac.active(at: pt)       // 기록용(앱은 핑 때 CGSGetActiveSpace를 읽지 않는다)
        let d = predictor.predict(display: "A", realIndex: settled, count: mac.count, delta: delta,
                                  targetIndex: nil, dropWindow: window, now: base + pt)
        if case .move(let i) = d { shown = i }
        if pingLag == 0 { mac.input(delta, at: t) }
        seen.append(shown + 1)
        log.append(String(format: "t=%.3f %@ real=%d → %@ HUD=%d", pt, delta > 0 ? "R" : "L", real + 1, "\(d)", shown + 1))
    }

    mutating func confirm(at t: TimeInterval) {
        let real = mac.active(at: t)
        settled = real
        predictor.confirm(display: "A", realIndex: real, now: base + t)
        if shown != real { shown = real }
        log.append(String(format: "t=%.3f confirm real=%d HUD=%d", t, real + 1, shown + 1))
    }
    var end: String { "HUD \(shown + 1)번, 실제 \(mac.target + 1)번" }
}

for mode in ActiveUpdate.allCases {
    let m = "[활성값 \(mode.rawValue)]"

    // 1) 1번에서 Ctrl+→ 4번 빠르게(0.05초 간격) + 확정 1번
    var s = Sim(mac: FakeMac(start: 0, count: 6, update: mode))
    for i in 0..<4 { s.press(1, at: 0.05 * Double(i)) }
    let before = s.shown
    s.confirm(at: 0.15 + 1.05)
    if mode == .start { s.log.forEach { print("      " + $0) } }
    check("\(m) 키보드 빠른 4번 + 확정", before == 1 && s.shown == 1 && s.mac.target == 1,
          "확정 전 HUD \(before + 1)번, \(s.end) (예전 규칙이면 HUD 5번)")

    // 2) 키가 먼저 들어가고 핑이 5ms 늦게 도착, 빠른 4번
    var s2 = Sim(mac: FakeMac(start: 0, count: 6, update: mode))
    for i in 0..<4 { s2.press(1, at: 0.05 * Double(i), pingLag: 0.005) }
    let b2 = s2.shown
    s2.confirm(at: 0.155 + 1.05)
    check("\(m) 키 먼저·핑 5ms 늦게, 빠른 4번", b2 == 1 && s2.shown == 1 && s2.mac.target == 1, "확정 전 HUD \(b2 + 1)번, \(s2.end)")

    // 3) 핑-확정 4번 반복
    var s3 = Sim(mac: FakeMac(start: 0, count: 6, update: mode))
    for i in 0..<4 { let t = 1.5 * Double(i); s3.press(1, at: t); s3.confirm(at: t + 1.05) }
    check("\(m) 핑-확정 4번 반복", s3.seen == [2, 3, 4, 5] && s3.shown == 4 && s3.mac.target == 4, "핑마다 HUD \(s3.seen), \(s3.end)")

    // 4) 천천히 연타 0.4초·0.5초·0.6초 간격 ×4 (확정은 마지막 뒤 한 번) — 맥이 다 받아 4칸
    for gap in [0.4, 0.5, 0.6] {
        var s4 = Sim(mac: FakeMac(start: 0, count: 6, update: mode))
        for i in 0..<4 { s4.press(1, at: gap * Double(i)) }
        s4.confirm(at: gap * 3 + 1.05)
        check("\(m) 키보드 천천히 \(gap)초 ×4", s4.seen == [2, 3, 4, 5] && s4.shown == 4 && s4.mac.target == 4, "핑마다 HUD \(s4.seen), \(s4.end)")
    }

    // 5) 트랙패드 연속 쓸기 0.2초 간격 ×3 (맥이 이어서 받음)
    var s5 = Sim(mac: FakeMac(start: 0, count: 6, update: mode, chains: true), trackpad: true)
    for i in 0..<3 { s5.press(1, at: 0.2 * Double(i)) }
    s5.confirm(at: 0.4 + 1.05)
    check("\(m) 트랙패드 연속 0.2초 ×3", s5.seen == [2, 3, 4] && s5.shown == 3 && s5.mac.target == 3, "쓸기마다 HUD \(s5.seen), \(s5.end)")

    // 6) 트랙패드 0.375초 간격 ×2 (--debug 로그와 같은 간격)
    var s6 = Sim(mac: FakeMac(start: 0, count: 6, update: mode, chains: true), trackpad: true)
    s6.press(1, at: 0); s6.press(1, at: 0.375); s6.confirm(at: 0.375 + 1.06)
    check("\(m) 트랙패드 0.375초 ×2", s6.seen == [2, 3] && s6.shown == 2 && s6.mac.target == 2, "쓸기마다 HUD \(s6.seen), \(s6.end)")

    // 7) 5번에서 Ctrl+← 3번 빠르게
    var s7 = Sim(mac: FakeMac(start: 4, count: 6, update: mode))
    for i in 0..<3 { s7.press(-1, at: 0.04 * Double(i)) }
    s7.confirm(at: 0.08 + 1.05)
    check("\(m) 5번에서 Ctrl+← 3번 빠르게", s7.seen == [4, 4, 4] && s7.shown == 3 && s7.mac.target == 3, "핑마다 HUD \(s7.seen), \(s7.end)")
}

// 8) 멀티모니터: A 확정은 B 예측을 안 지움
do {
    var p = SpacePredictor()
    let base = Date(timeIntervalSince1970: 0)
    let w = SpacePredictor.keyboardDropWindow
    let a = p.predict(display: "A", realIndex: 0, count: 4, delta: 1, targetIndex: nil, dropWindow: w, now: base)
    let b = p.predict(display: "B", realIndex: 1, count: 3, delta: 1, targetIndex: nil, dropWindow: w, now: base + 0.05)
    p.confirm(display: "A", realIndex: 1, now: base + 1.1)
    let kept = p.display == "B" && p.index == 2
    check("멀티모니터 디스플레이별 예측", a == .move(1) && b == .move(2) && kept, "A \(a), B \(b), A 확정 뒤 B 예측 유지=\(kept)")
}

// 9) Ctrl+숫자, 끝 칸
do {
    var p = SpacePredictor()
    let base = Date(timeIntervalSince1970: 0)
    let w = SpacePredictor.keyboardDropWindow
    let n = p.predict(display: "A", realIndex: 0, count: 4, delta: 0, targetIndex: 3, dropWindow: w, now: base)
    let bad = p.predict(display: "A", realIndex: 0, count: 4, delta: 0, targetIndex: 9, dropWindow: w, now: base + 1)
    var q = SpacePredictor()
    let edge = q.predict(display: "A", realIndex: 3, count: 4, delta: 1, targetIndex: nil, dropWindow: w, now: base)
    check("Ctrl+숫자·끝 칸", n == .move(2) && bad == SpacePredictor.Decision.none && edge == SpacePredictor.Decision.none,
          "Ctrl+3 \(n), Ctrl+9 \(bad), 끝에서 → \(edge)")
}

// 10) 데스크톱 이름 키(SpaceNames, 실제 앱과 같은 파일): 일반은 모니터 안 순번, 전체화면은 앱 조합
do {
    typealias I = SpaceNames.SpaceInfo
    let desk = I(isFullScreen: false, bundleIDs: [], appNames: [])
    let xcodeTerm = I(isFullScreen: true, bundleIDs: ["com.apple.dt.Xcode", "com.apple.Terminal"], appNames: ["Xcode", "Terminal"])
    let termXcode = I(isFullScreen: true, bundleIDs: ["com.apple.Terminal", "com.apple.dt.Xcode"], appNames: ["Terminal", "Xcode"])
    let safari = I(isFullScreen: true, bundleIDs: ["com.apple.Safari"], appNames: ["Safari"])
    let before = SpaceNames.keys([desk, xcodeTerm, desk, safari], displayUUID: "D1")
    check("키: 일반=순번, 전체화면=앱 조합",
          before == ["desk:D1:1", "apps:com.apple.Terminal,com.apple.dt.Xcode", "desk:D1:2", "apps:com.apple.Safari"], "\(before)")
    // 전체화면을 풀었다 다시 만들면 새 칸이 맨 뒤에 생기고 좌우가 바뀔 수도 있다
    let after = SpaceNames.keys([desk, desk, safari, termXcode], displayUUID: "D1")
    check("키: 분할 전체화면 다시 만들어 맨 뒤로(좌우 바뀜)", after[3] == before[1] && after[0] == before[0] && after[1] == before[2],
          "\(after)")
    let other = SpaceNames.keys([desk, desk], displayUUID: "D2")
    check("키: 모니터 B 1번은 모니터 A 1번과 다름", other[0] != before[0] && other[0] == "desk:D2:1", "\(other)")
    let unknown = SpaceNames.keys([desk, I(isFullScreen: true, bundleIDs: [], appNames: []), I(isFullScreen: true, bundleIDs: [], appNames: [])], displayUUID: "D1")
    check("키: 앱을 모르는 전체화면 칸끼리 안 겹침", unknown[1] != unknown[2], "\(unknown)")
    let byName = SpaceNames.keys([I(isFullScreen: true, bundleIDs: [], appNames: ["메모", "Safari"])], displayUUID: "D1")
    check("키: 번들 ID 없으면 앱 이름", byName == ["apps:name:Safari,메모"], "\(byName)")

    check("기본 이름: 분할 'A 및 B'", SpaceNames.defaultTitle(index: 2, isFullScreen: true, apps: ["Xcode", "Terminal"]) == "Xcode 및 Terminal"
          && SpaceNames.defaultTitle(index: 3, isFullScreen: true, apps: ["Safari", "Safari"]) == "Safari"
          && SpaceNames.defaultTitle(index: 4, isFullScreen: false, apps: []) == "데스크탑 4",
          "\(SpaceNames.defaultTitle(index: 2, isFullScreen: true, apps: ["Xcode", "Terminal"]))")
    // 미션 컨트롤이 쓰는 칸 정보(TileSpaces)를 왼쪽부터
    let tiles: [String: Any] = ["TileLayoutManager": ["TileSpaces": [
        ["appName": "Terminal", "TileRect": ["X": 1884, "Y": 0]],
        ["appName": "Xcode", "TileRect": ["X": 0, "Y": 0]]]]]
    check("타일 앱 이름 왼쪽부터", SpaceNames.tileAppNames(tiles) == ["Xcode", "Terminal"], "\(SpaceNames.tileAppNames(tiles))")
    check("칸 주인 pid(하나·배열)", SpaceNames.ownerPIDs(["pid": 12]) == [12] && SpaceNames.ownerPIDs(["pid": [5, 6]]) == [5, 6],
          "\(SpaceNames.ownerPIDs(["pid": [5, 6]]))")
}

// 11) 예전 이름 키("1","2") 옮기기: 메인 모니터의 그 번호 칸이 일반 데스크톱이면 그 칸 키로
do {
    let mainKeys = ["desk:M:1", "desk:M:2", "apps:com.apple.Terminal,com.apple.dt.Xcode"]
    let old = ["1": "메인", "2": "개발", "7": "칸 없음"]
    let r = SpaceNames.migrateLegacy(old, mainKeys: mainKeys)
    check("이전: 모니터 하나, 일반 데스크톱 이름 그대로 옮김",
          r.moved == 2 && r.names["desk:M:1"] == "메인" && r.names["desk:M:2"] == "개발" && r.names["1"] == nil && r.names["2"] == nil,
          "\(r.names.sorted { $0.key < $1.key })")
    check("이전: 칸이 모자라면 남겨 둠(칸이 생기면 다시)", r.names["7"] == "칸 없음", "7 → \(r.names["7"] ?? "nil")")
    // 예전 번호가 지금 전체화면 칸을 가리키면(전체화면 자리는 다시 만들 때마다 바뀜) 그 앱 조합에 붙이지 않고 보관
    let fs = SpaceNames.migrateLegacy(["3": "오래된 이름"], mainKeys: mainKeys)
    check("이전: 전체화면 칸은 앱 조합에 안 붙이고 보관", fs.names == ["unplaced:3": "오래된 이름"], "\(fs.names)")
    let again = SpaceNames.migrateLegacy(r.names, mainKeys: mainKeys)
    check("이전: 두 번 해도 그대로", again.moved == 0 && again.names == r.names, "moved=\(again.moved)")
    let keep = SpaceNames.migrateLegacy(["1": "예전", "desk:M:1": "새 이름"], mainKeys: mainKeys)
    check("이전: 새 키 이름은 안 덮음", keep.names == ["desk:M:1": "새 이름"], "\(keep.names)")
    // 로그인 직후 CGS가 잠시 비어 빈 UUID 폴백("desk::1")이면 옮기지 않는다(옮기면 죽은 키로 가 이름이 사라짐)
    let early = SpaceNames.migrateLegacy(["1": "메인"], mainKeys: ["desk::1"])
    let earlyFull = SpaceNames.migrateLegacy(["1": "메인"], mainKeys: ["desk::1", "full::2"])
    let none = SpaceNames.migrateLegacy(["1": "메인"], mainKeys: [])
    check("이전: 빈 UUID 폴백·빈 목록이면 미룸", early.moved == 0 && early.names == ["1": "메인"] && earlyFull.moved == 0
          && none.moved == 0 && none.names == ["1": "메인"], "\(early.names)")
    let later = SpaceNames.migrateLegacy(early.names, mainKeys: ["desk:REAL:1"])
    check("이전: 진짜 UUID가 잡힌 뒤 옮김", later.names == ["desk:REAL:1": "메인"], "\(later.names)")
    check("이전: 새 키는 예전 키로 안 봄", !SpaceNames.isLegacyKey("desk:M:1") && !SpaceNames.isLegacyKey("unplaced:3")
          && SpaceNames.isLegacyKey("12") && !SpaceNames.isLegacyKey(""), "ok")
}

print(failures == 0 ? "\nALL PASS" : "\n\(failures) FAIL")
exit(failures == 0 ? 0 : 1)
