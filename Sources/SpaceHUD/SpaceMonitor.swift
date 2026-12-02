import AppKit
import CoreGraphics
import Foundation

// Private CoreGraphics (SkyLight) Space APIs (work without disabling SIP).
//
// Looked up at runtime instead of linked with @_silgen_name: a statically linked private symbol that a macOS
// update renames or removes makes dyld refuse to start the app before main. Looked up here, a missing symbol
// only turns that feature off and the callers' existing fallbacks take over (single-space snapshot,
// NSWorkspace notifications, canJoinAllSpaces panel). The thin wrappers keep the old call sites unchanged.
enum CGSPrivate {
    typealias MainConnectionIDFn = @convention(c) () -> Int32
    typealias GetActiveSpaceFn = @convention(c) (Int32) -> UInt64
    typealias CopyManagedDisplaySpacesFn = @convention(c) (Int32) -> Unmanaged<CFArray>?
    typealias CopyWindowsWithOptionsAndTagsFn = @convention(c) (
        Int32, Int32, CFArray, Int32, UnsafeMutablePointer<Int64>, UnsafeMutablePointer<Int64>
    ) -> Unmanaged<CFArray>?
    typealias RegisterConnectionNotifyProcFn = @convention(c) (Int32, CGSNotifyProc, UInt32, UnsafeMutableRawPointer?) -> Int32
    typealias SpaceCreateFn = @convention(c) (Int32, Int32, CFDictionary?) -> UInt64
    typealias SpaceDestroyFn = @convention(c) (Int32, UInt64) -> Int32
    typealias SpaceSetAbsoluteLevelFn = @convention(c) (Int32, UInt64, Int32) -> Int32
    typealias ShowSpacesFn = @convention(c) (Int32, CFArray) -> Void
    typealias AddWindowsToSpacesFn = @convention(c) (Int32, CFArray, CFArray) -> Void

    /// RTLD_DEFAULT: every image already loaded (AppKit pulls in CoreGraphics, which re-exports SkyLight).
    private static let searchAll = UnsafeMutableRawPointer(bitPattern: -2)

    private static func load<T>(_ name: String, as type: T.Type) -> T? {
        guard let p = dlsym(searchAll, name) else {
            hudLog("CGS symbol missing: \(name)")
            return nil
        }
        return unsafeBitCast(p, to: type)
    }

    static let mainConnectionID = load("CGSMainConnectionID", as: MainConnectionIDFn.self)
    static let getActiveSpace = load("CGSGetActiveSpace", as: GetActiveSpaceFn.self)
    static let copyManagedDisplaySpaces = load("CGSCopyManagedDisplaySpaces", as: CopyManagedDisplaySpacesFn.self)
    static let copyWindowsWithOptionsAndTags = load("CGSCopyWindowsWithOptionsAndTags", as: CopyWindowsWithOptionsAndTagsFn.self)
    static let registerConnectionNotifyProc = load("CGSRegisterConnectionNotifyProc", as: RegisterConnectionNotifyProcFn.self)
    static let spaceCreate = load("CGSSpaceCreate", as: SpaceCreateFn.self)
    static let spaceDestroy = load("CGSSpaceDestroy", as: SpaceDestroyFn.self)
    static let spaceSetAbsoluteLevel = load("CGSSpaceSetAbsoluteLevel", as: SpaceSetAbsoluteLevelFn.self)
    static let showSpaces = load("CGSShowSpaces", as: ShowSpacesFn.self)
    static let addWindowsToSpaces = load("CGSAddWindowsToSpaces", as: AddWindowsToSpacesFn.self)

    /// Names that did not resolve (for the screen-free harness and --debug).
    static var missingSymbols: [String] {
        let all: [(String, Bool)] = [
            ("CGSMainConnectionID", mainConnectionID != nil), ("CGSGetActiveSpace", getActiveSpace != nil),
            ("CGSCopyManagedDisplaySpaces", copyManagedDisplaySpaces != nil),
            ("CGSCopyWindowsWithOptionsAndTags", copyWindowsWithOptionsAndTags != nil),
            ("CGSRegisterConnectionNotifyProc", registerConnectionNotifyProc != nil),
            ("CGSSpaceCreate", spaceCreate != nil), ("CGSSpaceDestroy", spaceDestroy != nil),
            ("CGSSpaceSetAbsoluteLevel", spaceSetAbsoluteLevel != nil), ("CGSShowSpaces", showSpaces != nil),
            ("CGSAddWindowsToSpaces", addWindowsToSpaces != nil)
        ]
        return all.filter { !$0.1 }.map { $0.0 }
    }
}

private func CGSMainConnectionID() -> Int32 {
    CGSPrivate.mainConnectionID?() ?? 0
}

private func CGSGetActiveSpace(_ cid: Int32) -> UInt64 {
    guard cid != 0 else { return 0 }  // no WindowServer connection: never call into SkyLight with 0
    return CGSPrivate.getActiveSpace?(cid) ?? 0
}

private func CGSCopyManagedDisplaySpaces(_ cid: Int32) -> CFArray? {
    guard cid != 0 else { return nil }
    return CGSPrivate.copyManagedDisplaySpaces?(cid)?.takeRetainedValue()
}

private func CGSCopyWindowsWithOptionsAndTags(
    _ cid: Int32,
    _ owner: Int32,
    _ spaces: CFArray,
    _ options: Int32,
    _ setTags: UnsafeMutablePointer<Int64>,
    _ clearTags: UnsafeMutablePointer<Int64>
) -> CFArray? {
    guard cid != 0 else { return nil }
    return CGSPrivate.copyWindowsWithOptionsAndTags?(cid, owner, spaces, options, setTags, clearTags)?.takeRetainedValue()
}

typealias CGSNotifyProc = @convention(c) (
    UInt32,
    UnsafeMutableRawPointer?,
    UInt32,
    UnsafeMutableRawPointer?
) -> Void

/// Returns -1 when the symbol is missing.
private func CGSRegisterConnectionNotifyProc(
    _ cid: Int32,
    _ proc: CGSNotifyProc,
    _ event: UInt32,
    _ userData: UnsafeMutableRawPointer?
) -> Int32 {
    guard cid != 0 else { return -1 }
    return CGSPrivate.registerConnectionNotifyProc?(cid, proc, event, userData) ?? -1
}

struct WindowItem: Identifiable, Equatable {
    let id: String
    let pid: pid_t
    let appName: String
    let title: String
    let isFocused: Bool
    let icon: NSImage?

    static func == (lhs: WindowItem, rhs: WindowItem) -> Bool {
        lhs.id == rhs.id &&
        lhs.appName == rhs.appName &&
        lhs.title == rhs.title &&
        lhs.isFocused == rhs.isFocused
    }
}

struct SpaceEntry {
    let index: Int       // 1-based
    let id: UInt64
    let isFullScreen: Bool
    /// 이름 저장 키(SpaceNames.keys). 캐시를 채울 때 한 번 만든다.
    var nameKey: String = ""
    /// 전체화면 칸의 앱 이름(왼쪽부터). 보통 데스크톱은 빈 배열.
    var apps: [String] = []
    /// 사용자 이름이 없을 때 쓰는 기본 이름("데스크톱 2", "Safari 및 메모"). 캐시를 채울 때 만든다(HUD 경로에서 계산 안 함).
    var title: String = ""
}

/// 설정 창 '데스크톱 이름' 절에 보이는 칸 하나(백그라운드 캐시에서 만든다).
struct SpaceLayoutEntry: Equatable, Identifiable {
    let index: Int
    let nameKey: String
    let isFullScreen: Bool
    let defaultTitle: String
    /// 그 칸에 열린 앱(중복 없이, 앞 창 먼저)과 창 개수: 어떤 데스크톱인지 알아보는 힌트
    let appNames: [String]
    let windowCount: Int
    var id: Int { index }
}

struct SpaceLayoutDisplay: Equatable, Identifiable {
    let uuid: String
    let isMain: Bool
    let spaces: [SpaceLayoutEntry]
    var id: String { uuid }
}

struct SpaceSnapshot: Equatable {
    let spaceIndex: Int
    let totalSpaces: Int
    let spaceID: UInt64
    let isFullScreen: Bool
    let fullScreenAppName: String?
    let windows: [WindowItem]
    let screenFrame: CGRect
    let visibleFrame: CGRect
    /// Display the space belongs to ("Main" when displays share spaces, "" when unknown).
    var displayUUID: String = ""
    /// 이름 저장 키와 기본 이름. 캐시에 미리 만들어 둔 값을 그대로 옮겨 담는다.
    var nameKey: String = ""
    var defaultTitle: String = ""
}

private struct DisplaySpaces {
    let uuid: String
    var spaces: [SpaceEntry]
    var currentIndex: Int
    /// 메뉴 막대가 있는 모니터(예전 번호 이름 키를 옮겨 받는 쪽)
    var isMain: Bool = false
}

private struct DisplayCache {
    var displays: [DisplaySpaces] = []
    var windowsBySpaceID: [UInt64: [WindowItem]] = [:]
}

private struct ScreenGeometry {
    let frame: CGRect
    let visibleFrame: CGRect
}

/// Main-thread snapshot of the attached screens, keyed by display UUID, so background work never touches NSScreen.
private struct ScreenMap {
    var byUUID: [String: ScreenGeometry] = [:]
    var mouseUUID: String?
    var mouse: ScreenGeometry

    func geometry(for uuid: String?) -> ScreenGeometry {
        if let uuid = uuid, let g = byUUID[uuid] { return g }
        return mouse
    }
}

final class SpaceMonitor {
    private static let ignoredOwners: Set<String> = [
        "SpaceHUD",
        "Window Server",
        "WindowManager",
        "Dock",
        "Control Center",
        "Notification Center",
        "SystemUIServer",
        "Spotlight",
        "Wallpaper",
        "TextInputMenuAgent",
        "AutoFill",
        "OSDUIHelper",
        "screencaptureui",
        "UniversalControl"
    ]

    static let maxWindowsPerSpace = 60

    private let cid: Int32 = CGSMainConnectionID()
    private let cacheLock = NSLock()
    private let bgQueue = DispatchQueue(label: "com.bong.spacehud.cache", qos: .utility)

    private var iconCache: [pid_t: NSImage] = [:]
    private var cache = DisplayCache()
    private var refreshInFlight = false
    private var refreshPending = false

    // Display UUID per CGDirectDisplayID (rebuilt when screens change; main thread only)
    private var uuidByDisplayID: [CGDirectDisplayID: String] = [:]

    // 0ms prediction state (guarded by cacheLock). Keyboard pings during the macOS slide animation do not
    // advance it; trackpad swipes chain as before (see SpacePredictor).
    private var predictor = SpacePredictor()

    /// 마지막으로 알린 칸 배치(이름 키·힌트). cacheLock 안에서만 읽고 쓴다.
    private var lastLayout: [SpaceLayoutDisplay] = []
    /// 칸 배치가 바뀌면 메인 스레드에서 부른다(설정 창 목록, 예전 이름 키 옮기기). 2초 캐시마다가 아니라 바뀔 때만.
    var onLayoutChange: (([SpaceLayoutDisplay]) -> Void)?
    /// captureSnapshotSync가 읽은 메인 모니터 칸 키(앱 시작 때 예전 이름 키를 HUD보다 먼저 옮기려고).
    private(set) var lastSyncMainKeys: [String] = []

    func currentLayout() -> [SpaceLayoutDisplay] {
        cacheLock.lock()
        defer { cacheLock.unlock() }
        return lastLayout
    }

    func registerCGSNotifications(
        onSpaceEvent: @escaping (UInt32) -> Void,
        onMissionControlEvent: @escaping (UInt32) -> Void
    ) {
        SpaceMonitorCallbackBridge.shared.spaceHandler = onSpaceEvent
        SpaceMonitorCallbackBridge.shared.mcHandler = onMissionControlEvent
        let cb: CGSNotifyProc = { event, _, _, _ in
            DispatchQueue.main.async {
                if event >= 1204 && event <= 1207 {
                    SpaceMonitorCallbackBridge.shared.mcHandler?(event)
                } else {
                    SpaceMonitorCallbackBridge.shared.spaceHandler?(event)
                }
            }
        }
        for ev: UInt32 in [1400, 1401, 1402, 1204, 1205, 1206, 1207] {
            let err = CGSRegisterConnectionNotifyProc(cid, cb, ev, nil)
            // NSWorkspace.activeSpaceDidChangeNotification still covers confirmed switches if this fails.
            if err != 0 { hudLog("CGS notify register failed event=\(ev) err=\(err)") }
        }
    }

    func activeSpaceID() -> UInt64 {
        CGSGetActiveSpace(cid)
    }

    /// Checks whether Mission Control / App Exposé is currently on screen.
    ///
    /// Measured on macOS 27.2 (no Screen Recording permission, 2026-12-01): Mission Control is drawn by the
    /// `WindowManager` process, not the Dock. While it is open there are full-screen WindowManager windows at
    /// layer 19 (one per display; layer 18 during the open animation) plus the spaces bar (layer 14 strip,
    /// layer 15 thumbnails). Outside Mission Control WindowManager only owns negative-layer windows
    /// (wallpaper / full-screen backdrop), including during desktop slide animations and Dock reveal in a
    /// full-screen space. The Dock bar is a full-screen layer-20 Dock window on every normal desktop and in
    /// Mission Control alike, so it is never a signal by itself. Owner names and layers are readable without
    /// Screen Recording permission (only window titles are hidden).
    ///
    /// Rules (any one = Mission Control):
    ///  - W1: a large (>= 800x500) on-screen WindowManager window at layer 18...19
    ///  - W2: an on-screen WindowManager spaces-bar window at layer 14...15
    ///  - D1: a large on-screen Dock window at layer 18 (older macOS drew the MC backdrop in the Dock)
    ///  - D2: two or more large on-screen Dock windows at layer 18...20 (older macOS)
    /// With --debug every check logs one line: result, rule and every candidate window.
    func isMissionControlOverlayPresent() -> Bool {
        guard let rawList = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] else {
            return false
        }
        // Runs on every 0ms trigger: display bounds are cached until the screens change, and the per-window
        // description string is only built when it is logged.
        let (present, rule, described) = Self.classifyMissionControl(
            onScreenWindows: rawList, displayFrames: cachedDisplayFrames(), describe: hudDebugEnabled
        )
        hudLog("MC-check result=\(present) rule=\(rule) windows=[\(described)]")
        return present
    }

    /// Debug-only: the same decision, for the periodic MC-watch log line.
    func missionControlDiagnostics() -> String {
        let rawList = (CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]]) ?? []
        let (present, rule, described) = Self.classifyMissionControl(onScreenWindows: rawList)
        return "result=\(present) rule=\(rule) windows=[\(described)]"
    }

    private var displayFramesCache: [CGRect]?

    /// Main thread only. Cleared by invalidateScreens().
    private func cachedDisplayFrames() -> [CGRect] {
        if let f = displayFramesCache { return f }
        let f = Self.activeDisplayFrames()
        if !f.isEmpty { displayFramesCache = f }
        return f
    }

    private static func activeDisplayFrames() -> [CGRect] {
        var count: UInt32 = 0
        guard CGGetActiveDisplayList(0, nil, &count) == .success, count > 0 else { return [] }
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetActiveDisplayList(count, &ids, &count) == .success else { return [] }
        return ids.prefix(Int(count)).map { CGDisplayBounds($0) }
    }

    /// Pure decision on a CGWindowList-style array (testable without opening Mission Control).
    /// `displayFrames`: bounds of every active display in CG global coordinates (y grows down); read live when nil.
    static func classifyMissionControl(
        onScreenWindows rawList: [[String: Any]],
        displayFrames: [CGRect]? = nil,
        describe: Bool = true
    ) -> (present: Bool, rule: String, dock: String) {
        let frames = displayFrames ?? activeDisplayFrames()
        // The Mission Control spaces bar hugs the top of a display; Stage Manager's thumbnails sit on the left
        // side further down, so only windows starting within 220pt of the top of the display they are on count.
        func nearDisplayTop(_ r: CGRect) -> Bool {
            frames.contains { d in
                r.midX >= d.minX && r.midX < d.maxX && r.minY >= d.minY - 2 && r.minY < d.minY + 220
            }
        }
        // Index of the display a window sits on (by its centre); -1 when unknown (no display list).
        func displayIndex(_ r: CGRect) -> Int {
            frames.firstIndex { $0.contains(CGPoint(x: r.midX, y: r.midY)) } ?? -1
        }
        // Covers most of its display: catches full-screen overlays on displays narrower than 800pt
        // (portrait or small monitors), which the fixed 800x500 size test missed.
        func coversDisplay(_ r: CGRect) -> Bool {
            frames.contains { d in
                let i = d.intersection(r)
                return !i.isNull && i.width >= d.width * 0.7 && i.height >= d.height * 0.7
            }
        }
        var rule: String?
        var largeDock = 0
        var largeDockByDisplay: [Int: Int] = [:]
        var described: [String] = []

        for info in rawList {
            guard let owner = info[kCGWindowOwnerName as String] as? String,
                  owner == "WindowManager" || owner == "Dock" else { continue }
            let layer = (info[kCGWindowLayer as String] as? Int) ?? 0
            guard layer > 0 else { continue } // wallpaper / backdrops: never Mission Control
            let r = (info[kCGWindowBounds as String] as? NSDictionary).flatMap { CGRect(dictionaryRepresentation: $0) } ?? .zero
            if describe {
                let num = (info[kCGWindowNumber as String] as? Int) ?? 0
                described.append("\(owner)#\(num) L\(layer) \(Int(r.width))x\(Int(r.height))@\(Int(r.minX)),\(Int(r.minY))")
            }
            let isLarge = (r.width >= 800 && r.height >= 500) || coversDisplay(r)

            if owner == "WindowManager" {
                if rule == nil && isLarge && (layer == 18 || layer == 19) {
                    rule = "W1 WindowManager full-screen layer \(layer)"
                } else if rule == nil && (layer == 14 || layer == 15) && r.width >= 100 && r.height >= 60
                            && r.height <= 260 && nearDisplayTop(r) {
                    rule = "W2 WindowManager spaces bar layer \(layer)"
                }
            } else if isLarge && layer >= 18 && layer <= 20 {
                largeDock += 1
                largeDockByDisplay[displayIndex(r), default: 0] += 1
                if rule == nil && layer == 18 { rule = "D1 Dock full-screen layer 18" }
            }
        }
        // D2 (older macOS): two large Dock windows on the SAME display. With several monitors there can be one
        // layer-20 Dock bar window per display on a normal desktop, which must not read as Mission Control.
        if rule == nil, let most = largeDockByDisplay.values.max(), most >= 2 {
            rule = "D2 \(most) large Dock windows on one display"
        }
        let final = rule ?? (largeDock == 1 ? "none (lone Dock bar)" : "none")
        return (rule != nil, final, described.joined(separator: "; "))
    }

    /// Called on a confirmed space change: aligns the cached current index with WindowServer's active space
    /// (so the next prediction starts from the right place) and returns the cached snapshot for it.
    func syncConfirmedActiveSpace(activeID knownActiveID: UInt64? = nil) -> SpaceSnapshot? {
        let activeID = knownActiveID ?? CGSGetActiveSpace(cid)
        let screens = currentScreenMap()

        cacheLock.lock()
        defer { cacheLock.unlock() }

        guard let (dIdx, sIdx) = Self.locate(spaceID: activeID, in: cache.displays) else {
            return nil
        }
        cache.displays[dIdx].currentIndex = sIdx
        let display = cache.displays[dIdx]

        predictor.confirm(display: display.uuid, realIndex: sIdx, now: Date())

        return Self.makeSnapshot(
            display: display,
            index: sIdx,
            windows: cache.windowsBySpaceID,
            geometry: screens.geometry(for: display.uuid)
        )
    }

    /// Refreshes all spaces + windows into RAM on background queue so 0ms prediction never blocks main thread.
    /// Timer-driven refreshes (no completion) are coalesced while one is already running.
    /// `display`: report that display's current space to the completion instead of the global active space
    /// (the 0ms verify must compare the display the prediction was made on; with several monitors
    /// CGSGetActiveSpace can name another display's space).
    func refreshCacheAsync(
        resetPrediction: Bool = false,
        display preferredDisplay: String? = nil,
        completion: ((SpaceSnapshot) -> Void)? = nil
    ) {
        if completion == nil && !resetPrediction {
            cacheLock.lock()
            let busy = refreshInFlight
            if busy { refreshPending = true }
            cacheLock.unlock()
            if busy { return }
        }

        let screens = currentScreenMap()
        let frontPID = NSWorkspace.shared.frontmostApplication?.processIdentifier

        cacheLock.lock()
        refreshInFlight = true
        cacheLock.unlock()

        bgQueue.async { [weak self] in
            guard let self = self else { return }
            let activeID = CGSGetActiveSpace(self.cid)
            let rawDisplays = self.queryAllDisplaySpaces(activeSpaceID: activeID)
            let collected = self.collectWindows(spaceIDs: rawDisplays.flatMap { $0.spaces.map { $0.id } })

            var windowsByID: [UInt64: [WindowItem]] = [:]
            for d in rawDisplays {
                for (i, entry) in d.spaces.enumerated() {
                    let fpid = (entry.id == activeID || i == d.currentIndex) ? frontPID : nil
                    windowsByID[entry.id] = self.queryWindows(
                        windowIDs: collected.idsBySpace[entry.id] ?? [],
                        winMap: collected.info,
                        frontPID: fpid
                    )
                }
            }
            let displays = Self.finalizeTitles(rawDisplays, windows: windowsByID)
            let layout = Self.makeLayout(displays, windows: windowsByID)

            self.cacheLock.lock()
            let layoutChanged = layout != self.lastLayout
            if layoutChanged { self.lastLayout = layout }
            self.cache = DisplayCache(displays: displays, windowsBySpaceID: windowsByID)
            if resetPrediction {
                // Only clear prediction once real currentIndex is stored
                // AND no newer swipe prediction arrived while we were querying.
                self.predictor.resetAfterRefresh(now: Date())
            }
            self.refreshInFlight = false
            let rerun = self.refreshPending
            self.refreshPending = false
            self.cacheLock.unlock()

            if let completion = completion {
                let preferred = preferredDisplay.flatMap { uuid in
                    displays.firstIndex(where: { $0.uuid == uuid }).map { ($0, displays[$0].currentIndex) }
                }
                let target = preferred
                    ?? Self.locate(spaceID: activeID, in: displays)
                    ?? displays.firstIndex(where: { $0.uuid == screens.mouseUUID }).map { ($0, displays[$0].currentIndex) }
                    ?? (displays.isEmpty ? nil : (0, displays[0].currentIndex))
                if let (dIdx, sIdx) = target,
                   let snap = Self.makeSnapshot(
                       display: displays[dIdx],
                       index: sIdx,
                       windows: windowsByID,
                       geometry: screens.geometry(for: displays[dIdx].uuid)
                   ) {
                    DispatchQueue.main.async { completion(snap) }
                }
            }
            if layoutChanged {
                DispatchQueue.main.async { [weak self] in self?.onLayoutChange?(layout) }
            }
            if rerun {
                DispatchQueue.main.async { [weak self] in self?.refreshCacheAsync() }
            }
        }
    }

    /// 0.01ms memory-only prediction! Never calls any CGS/WindowServer API on the main thread.
    /// Steps from the pending prediction, else from the cached (last confirmed) space. Deliberately no fresh
    /// CGSGetActiveSpace read: Karabiner may hand the key to macOS a few ms before our ping arrives, and the fresh
    /// value would already be the new space (one desktop too far).
    /// Returns nil if it should not move: at the first/last space, a single-space display, or a keyboard ping
    /// inside `dropWindow` after the previous prediction (macOS drops those key presses).
    func instantPredictedSnapshot(delta: Int, targetIndex: Int? = nil, dropWindow: TimeInterval) -> SpaceSnapshot? {
        let screens = currentScreenMap()
        cacheLock.lock()
        defer { cacheLock.unlock() }

        guard let dIdx = Self.pickDisplay(cache.displays, preferredUUID: screens.mouseUUID) else { return nil }
        let display = cache.displays[dIdx]
        guard !display.spaces.isEmpty else { return nil }

        let decision = predictor.predict(
            display: display.uuid,
            realIndex: display.currentIndex,
            count: display.spaces.count,
            delta: delta,
            targetIndex: targetIndex,
            dropWindow: dropWindow,
            now: Date()
        )
        let chosenIdx: Int
        switch decision {
        case .move(let idx):
            chosenIdx = idx
        case .hold(let idx):
            hudLog("Predicted move held (real=\(display.currentIndex + 1), shown=\(idx + 1), delta=\(delta)): key dropped during slide")
            return nil
        case .none:
            hudLog("Predicted move ignored (real=\(display.currentIndex + 1), count=\(display.spaces.count), delta=\(delta), target=\(targetIndex.map(String.init) ?? "-"), display=\(display.uuid.prefix(8)))")
            return nil
        }

        return Self.makeSnapshot(
            display: display,
            index: chosenIdx,
            windows: cache.windowsBySpaceID,
            geometry: screens.geometry(for: display.uuid)
        )
    }

    func clearPrediction() {
        cacheLock.lock()
        predictor.clear()
        cacheLock.unlock()
    }

    /// Synchronous snapshot (used only at initial launch or explicit menu click)
    func captureSnapshotSync() -> SpaceSnapshot {
        let screens = currentScreenMap()
        let activeID = CGSGetActiveSpace(cid)
        let displays = queryAllDisplaySpaces(activeSpaceID: activeID)
        // 진짜 디스플레이 UUID가 잡힌 경우만(빈 UUID 폴백이면 예전 이름 옮기기를 미룬다)
        lastSyncMainKeys = displays.first(where: { $0.isMain && !$0.uuid.isEmpty })?.spaces.map { $0.nameKey } ?? []
        let located = Self.locate(spaceID: activeID, in: displays)
            ?? Self.pickDisplay(displays, preferredUUID: screens.mouseUUID).map { ($0, displays[$0].currentIndex) }

        let found: DisplaySpaces
        let idx: Int
        if let (dIdx, sIdx) = located {
            found = displays[dIdx]
            idx = sIdx
        } else {
            found = Self.fallbackDisplay(activeSpaceID: activeID)
            idx = 0
        }
        let entry = found.spaces[idx]
        let collected = collectWindows(spaceIDs: [entry.id])
        let frontPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let wins = queryWindows(
            windowIDs: collected.idsBySpace[entry.id] ?? [],
            winMap: collected.info,
            frontPID: frontPID
        )
        let display = Self.finalizeTitles([found], windows: [entry.id: wins])[0]
        let geometry = screens.geometry(for: display.uuid)
        return Self.makeSnapshot(display: display, index: idx, windows: [entry.id: wins], geometry: geometry)
            ?? SpaceSnapshot(
                spaceIndex: entry.index, totalSpaces: max(display.spaces.count, entry.index), spaceID: entry.id,
                isFullScreen: entry.isFullScreen, fullScreenAppName: nil, windows: wins,
                screenFrame: geometry.frame, visibleFrame: geometry.visibleFrame, displayUUID: display.uuid,
                nameKey: entry.nameKey, defaultTitle: HotStrings.desktop(entry.index)
            )
    }

    /// Must be called when screens are attached/detached/rearranged.
    func invalidateScreens() {
        uuidByDisplayID.removeAll()
        displayFramesCache = nil
    }

    // MARK: - Private Helpers

    private static func makeSnapshot(
        display: DisplaySpaces,
        index: Int,
        windows: [UInt64: [WindowItem]],
        geometry: ScreenGeometry
    ) -> SpaceSnapshot? {
        guard display.spaces.indices.contains(index) else { return nil }
        let entry = display.spaces[index]
        let wins = windows[entry.id] ?? []
        // 이름 키·기본 이름은 캐시를 채울 때 만든 문자열을 그대로 담는다(0ms 경로에서 새로 계산하지 않음).
        return SpaceSnapshot(
            spaceIndex: entry.index,
            totalSpaces: max(display.spaces.count, entry.index),
            spaceID: entry.id,
            isFullScreen: entry.isFullScreen,
            fullScreenAppName: entry.isFullScreen ? entry.title : nil,
            windows: wins,
            screenFrame: geometry.frame,
            visibleFrame: geometry.visibleFrame,
            displayUUID: display.uuid,
            nameKey: entry.nameKey,
            defaultTitle: entry.title
        )
    }

    /// 기본 이름을 채운다(백그라운드 캐시·시작 때만). 전체화면인데 칸 정보에 앱 이름이 없으면 그 칸 맨 앞 창의 앱.
    private static func finalizeTitles(_ displays: [DisplaySpaces], windows: [UInt64: [WindowItem]]) -> [DisplaySpaces] {
        displays.map { d in
            var d = d
            for i in d.spaces.indices {
                let e = d.spaces[i]
                var apps = e.apps
                if e.isFullScreen && apps.isEmpty, let first = windows[e.id]?.first?.appName { apps = [first] }
                d.spaces[i].title = SpaceNames.defaultTitle(index: e.index, isFullScreen: e.isFullScreen, apps: apps)
            }
            return d
        }
    }

    private static func makeLayout(_ displays: [DisplaySpaces], windows: [UInt64: [WindowItem]]) -> [SpaceLayoutDisplay] {
        displays.map { d in
            SpaceLayoutDisplay(uuid: d.uuid, isMain: d.isMain, spaces: d.spaces.map { e in
                let wins = windows[e.id] ?? []
                var seen = Set<String>()
                let apps = wins.map { $0.appName }.filter { seen.insert($0).inserted }
                return SpaceLayoutEntry(index: e.index, nameKey: e.nameKey, isFullScreen: e.isFullScreen,
                                        defaultTitle: e.title, appNames: apps, windowCount: wins.count)
            })
        }
    }

    private static func fallbackDisplay(activeSpaceID: UInt64) -> DisplaySpaces {
        DisplaySpaces(
            uuid: "",
            spaces: [SpaceEntry(index: 1, id: activeSpaceID, isFullScreen: false,
                                nameKey: SpaceNames.deskKey(displayUUID: "", ordinal: 1), title: HotStrings.desktop(1))],
            currentIndex: 0,
            isMain: true
        )
    }

    private static func locate(spaceID: UInt64, in displays: [DisplaySpaces]) -> (Int, Int)? {
        for (dIdx, d) in displays.enumerated() {
            if let sIdx = d.spaces.firstIndex(where: { $0.id == spaceID }) {
                return (dIdx, sIdx)
            }
        }
        return nil
    }

    /// Display the user is acting on: the one under the mouse; with "Displays have separate Spaces" off
    /// there is a single "Main" entry which is always used.
    private static func pickDisplay(_ displays: [DisplaySpaces], preferredUUID: String?) -> Int? {
        if displays.count == 1 { return 0 }
        if let uuid = preferredUUID, let i = displays.firstIndex(where: { $0.uuid == uuid }) {
            return i
        }
        return displays.isEmpty ? nil : 0
    }

    /// Screen under the mouse. nil when no display is attached at all (e.g. a Mac mini whose only monitor was
    /// switched off or unplugged, or the moment during a display reconfiguration): `NSScreen.screens` is empty.
    static func mouseScreen(in screens: [NSScreen], mouse: NSPoint, main: NSScreen?) -> NSScreen? {
        if let screen = screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) {
            return screen
        }
        return main ?? screens.first
    }

    /// Main thread only.
    private func currentScreenMap() -> ScreenMap {
        let screens = NSScreen.screens
        let mouseScreen = Self.mouseScreen(in: screens, mouse: NSEvent.mouseLocation, main: NSScreen.main)
        var map = ScreenMap(
            byUUID: [:],
            mouseUUID: nil,
            mouse: mouseScreen.map { ScreenGeometry(frame: $0.frame, visibleFrame: $0.visibleFrame) }
                ?? ScreenGeometry(frame: .zero, visibleFrame: .zero)
        )
        for screen in screens {
            guard let uuid = displayUUID(for: screen) else { continue }
            map.byUUID[uuid] = ScreenGeometry(frame: screen.frame, visibleFrame: screen.visibleFrame)
            if screen == mouseScreen { map.mouseUUID = uuid }
        }
        return map
    }

    /// 설정 창용: 디스플레이 UUID → 모니터 이름(예: "LG HDR WQHD"). 메인 스레드 전용, HUD 경로에서 부르지 않는다.
    func screenNamesByUUID() -> [String: String] {
        var out: [String: String] = [:]
        for screen in NSScreen.screens {
            if let uuid = displayUUID(for: screen) { out[uuid] = screen.localizedName }
        }
        return out
    }

    private func displayUUID(for screen: NSScreen) -> String? {
        guard let num = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
            return nil
        }
        let displayID = CGDirectDisplayID(num.uint32Value)
        if let cached = uuidByDisplayID[displayID] { return cached }
        guard let cfUUID = CGDisplayCreateUUIDFromDisplayID(displayID)?.takeRetainedValue() else {
            return nil
        }
        let uuid = CFUUIDCreateString(nil, cfUUID) as String
        uuidByDisplayID[displayID] = uuid
        return uuid
    }

    private func queryAllDisplaySpaces(activeSpaceID: UInt64) -> [DisplaySpaces] {
        let fallback = [Self.fallbackDisplay(activeSpaceID: activeSpaceID)]
        guard let displays = CGSCopyManagedDisplaySpaces(cid) as? [[String: Any]], !displays.isEmpty else {
            return fallback
        }
        // 메인 모니터 UUID(CG 함수라 백그라운드에서 불러도 된다)
        let mainUUID = CGDisplayCreateUUIDFromDisplayID(CGMainDisplayID())
            .map { CFUUIDCreateString(nil, $0.takeRetainedValue()) as String }

        var result: [DisplaySpaces] = []
        for display in displays {
            guard let rawSpaces = display["Spaces"] as? [[String: Any]], !rawSpaces.isEmpty else { continue }
            let uuid = (display["Display Identifier"] as? String) ?? ""
            let currentSpaceDict = display["Current Space"] as? [String: Any]
            let currentID = (currentSpaceDict?["id64"] as? NSNumber)?.uint64Value

            var entries: [SpaceEntry] = []
            entries.reserveCapacity(rawSpaces.count)
            var currentIdx = 0
            var infos: [SpaceNames.SpaceInfo] = []
            infos.reserveCapacity(rawSpaces.count)
            for s in rawSpaces {
                let isFull = ((s["type"] as? Int) ?? 0) != 0
                guard isFull else {
                    infos.append(SpaceNames.SpaceInfo(isFullScreen: false, bundleIDs: [], appNames: []))
                    continue
                }
                // 미션 컨트롤이 쓰는 칸 정보(분할 전체화면은 앱 둘, 왼쪽부터). 이름 키는 칸 주인 pid의 번들 ID 묶음.
                let running = SpaceNames.ownerPIDs(s).compactMap { NSRunningApplication(processIdentifier: $0) }
                var apps = SpaceNames.tileAppNames(s)
                if apps.isEmpty { apps = running.compactMap { $0.localizedName } }
                infos.append(SpaceNames.SpaceInfo(isFullScreen: true, bundleIDs: running.compactMap { $0.bundleIdentifier },
                                                  appNames: apps))
            }
            let keys = SpaceNames.keys(infos, displayUUID: uuid)
            for (idx, s) in rawSpaces.enumerated() {
                let sid = (s["id64"] as? NSNumber)?.uint64Value ?? 0
                entries.append(SpaceEntry(index: idx + 1, id: sid, isFullScreen: infos[idx].isFullScreen,
                                          nameKey: keys[idx], apps: infos[idx].appNames))
                if sid == currentID {
                    currentIdx = idx
                }
            }
            result.append(DisplaySpaces(uuid: uuid, spaces: entries, currentIndex: currentIdx,
                                        isMain: uuid == "Main" || uuid == mainUUID))
        }
        if !result.isEmpty && !result.contains(where: { $0.isMain }) { result[0].isMain = true }
        return result.isEmpty ? fallback : result
    }

    private func spaceWindowIDs(_ spaceID: UInt64) -> [Int] {
        var setTags: Int64 = 0
        var clearTags: Int64 = 0
        return (CGSCopyWindowsWithOptionsAndTags(
            cid,
            0,
            [spaceID] as CFArray,
            2,
            &setTags,
            &clearTags
        ) as? [Int]) ?? []
    }

    /// Window IDs per space, plus window info for exactly those windows
    /// (instead of copying the description of every window in the system on each refresh).
    private func collectWindows(spaceIDs: [UInt64]) -> (idsBySpace: [UInt64: [Int]], info: [Int: [String: Any]]) {
        var idsBySpace: [UInt64: [Int]] = [:]
        var all: [Int] = []
        var seen = Set<Int>()
        for sid in spaceIDs {
            let ids = spaceWindowIDs(sid)
            idsBySpace[sid] = ids
            for id in ids where id > 0 && id <= Int(UInt32.max) && seen.insert(id).inserted {
                all.append(id)
            }
        }
        var winMap: [Int: [String: Any]] = [:]
        guard !all.isEmpty else { return (idsBySpace, winMap) }

        // CGWindowListCreateDescriptionFromArray wants raw CGWindowID values stored in the array slots
        // (not CFNumbers), so build the CFArray by hand with no retain/release callbacks.
        var slots: [UnsafeRawPointer?] = all.map { UnsafeRawPointer(bitPattern: UInt(UInt32(truncatingIfNeeded: $0))) }
        let idArray = slots.withUnsafeMutableBufferPointer { buf in
            CFArrayCreate(kCFAllocatorDefault, buf.baseAddress, buf.count, nil)
        }
        let raw = (CGWindowListCreateDescriptionFromArray(idArray) as? [[String: Any]]) ?? []
        winMap.reserveCapacity(raw.count)
        for info in raw {
            if let num = info[kCGWindowNumber as String] as? Int {
                winMap[num] = info
            }
        }
        return (idsBySpace, winMap)
    }

    private func queryWindows(windowIDs spaceWindowIDs: [Int], winMap: [Int: [String: Any]], frontPID: pid_t?) -> [WindowItem] {

        struct RawWin {
            let number: Int
            let pid: pid_t
            let owner: String
            let title: String
        }

        var collected: [RawWin] = []
        for wid in spaceWindowIDs {
            guard let info = winMap[wid] else { continue }
            let layer = (info[kCGWindowLayer as String] as? Int) ?? -1
            guard layer == 0 else { continue }

            let alpha = (info[kCGWindowAlpha as String] as? Double) ?? 1.0
            guard alpha > 0.05 else { continue }

            guard let owner = info[kCGWindowOwnerName as String] as? String,
                  !owner.isEmpty,
                  !Self.ignoredOwners.contains(owner) else {
                continue
            }

            guard let boundsDict = info[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: boundsDict),
                  bounds.width >= 120, bounds.height >= 80 else {
                continue
            }

            let pid = (info[kCGWindowOwnerPID as String] as? pid_t) ?? 0
            let rawTitle = (info[kCGWindowName as String] as? String ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)

            collected.append(RawWin(number: wid, pid: pid, owner: owner, title: rawTitle))
        }

        let pidsWithTitles = Set(collected.filter { !$0.title.isEmpty }.map { $0.pid })
        var seenKeys = Set<String>()
        var result: [WindowItem] = []

        for (idx, w) in collected.enumerated() {
            if w.title.isEmpty && pidsWithTitles.contains(w.pid) {
                continue
            }
            let displayTitle = (w.title == w.owner) ? "" : w.title
            let dedupKey = "\(w.pid)|\(displayTitle.lowercased())"
            if seenKeys.contains(dedupKey) { continue }
            seenKeys.insert(dedupKey)

            let icon = resolveIcon(for: w.pid)
            let isFocused: Bool
            if let fpid = frontPID {
                isFocused = (w.pid == fpid) && !result.contains(where: { $0.isFocused })
            } else {
                isFocused = (idx == 0)
            }

            result.append(WindowItem(
                id: "\(w.pid)-\(w.number)",
                pid: w.pid,
                appName: w.owner,
                title: displayTitle,
                isFocused: isFocused,
                icon: icon
            ))

            // Sanity cap only. The HUD shows what fits and folds the rest into '+N개', and the header counts
            // them all (the old cap of 12 made '열린 창 N개' and '+N개' too small with many windows).
            if result.count >= Self.maxWindowsPerSpace { break }
        }

        if let fIdx = result.firstIndex(where: { $0.isFocused }), fIdx > 0 {
            let item = result.remove(at: fIdx)
            result.insert(item, at: 0)
        }

        return result
    }

    /// Called when an app quits so a reused pid never shows the old app's icon.
    func forgetIcon(pid: pid_t) {
        cacheLock.lock()
        iconCache.removeValue(forKey: pid)
        cacheLock.unlock()
    }

    private func resolveIcon(for pid: pid_t) -> NSImage? {
        cacheLock.lock()
        let cached = iconCache[pid]
        cacheLock.unlock()
        if let cached = cached { return cached }

        if let app = NSRunningApplication(processIdentifier: pid), let icon = app.icon {
            cacheLock.lock()
            if iconCache.count > 80 { iconCache.removeAll() }
            iconCache[pid] = icon
            cacheLock.unlock()
            return icon
        }
        return nil
    }
}

private final class SpaceMonitorCallbackBridge {
    static let shared = SpaceMonitorCallbackBridge()
    var spaceHandler: ((UInt32) -> Void)?
    var mcHandler: ((UInt32) -> Void)?
}
