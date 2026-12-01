import AppKit
import CoreGraphics
import Foundation
import ServiceManagement

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let monitor = SpaceMonitor()
    private let settings = SettingsStore.shared
    private let viewModel = HUDViewModel()
    private lazy var hudController = HUDPanelController(viewModel: viewModel, settings: settings)
    /// 설정 창 '데스크톱 이름' 절의 목록(칸 배치가 바뀔 때만 SpaceMonitor가 알려 준다)
    private let spaceNamesModel = SpaceNamesModel()
    private lazy var settingsWindow = SettingsWindowController(
        settings: settings,
        spaceNames: spaceNamesModel,
        onShow: { [weak self] in
            guard let self = self else { return }
            self.spaceNamesModel.update(displays: self.monitor.currentLayout(), screenNames: self.monitor.screenNamesByUUID())
        },
        onTestLiveHUD: { [weak self] in self?.previewHUD() }
    )

    private let udpTrigger = LocalUDPTrigger(port: 49271)
    private var statusItem: NSStatusItem?
    private let statusMenu = NSMenu()
    private var menuSnapshot: SpaceSnapshot?
    private var badgeNumber: Int = -1
    private var badgeTotal: Int = -1
    private var clickMonitor: Any?
    private var didStart = false
    private var udpListening = true

    private var lastShownSpaceID: UInt64 = 0
    private var lastShownAt: Date = .distantPast
    private var lastConfirmedAt: Date = .distantPast
    private var lastConfirmedSpaceID: UInt64 = 0
    private var hudGeneration: UInt64 = 0
    private var cacheTimer: Timer?
    private var wakeWorkItems: [DispatchWorkItem] = []
    private var verifyWorkItem: DispatchWorkItem?

    // Mission Control suppression state
    private var isMissionControlActive: Bool = false
    private var missionControlEnteredAt: Date = .distantPast
    private var missionControlExitedAt: Date = .distantPast
    private var spaceIDAtMissionControlEnter: UInt64 = 0

    /// Old login-launch mechanism (before SMAppService). Migrated and removed on launch, see migrateLegacyLaunchAgent().
    private var legacyLaunchAgentURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/com.bong.spacehud.plist")
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // One SpaceHUD at a time: a second copy (login item + manual launch, an old build still running) would
        // draw a second menu bar icon and HUD, and could not open the keyboard UDP port anyway.
        guard Self.acquireSingleInstanceLock() else {
            hudLog("another SpaceHUD is already running: quitting this copy")
            NSApp.terminate(nil)
            return
        }
        didStart = true

        // Login launch shows no HUD: --silent (old LaunchAgent) or the login-item open event (SMAppService).
        let silent = CommandLine.arguments.contains("--silent") || Self.launchedAsLoginItem()

        NSApp.setActivationPolicy(.accessory)
        setupMenuBar()
        migrateLegacyLaunchAgent()

        let initial = monitor.captureSnapshotSync()
        // 예전 번호 이름 키("1", "2")를 메인 모니터 칸 키로 옮긴다(첫 HUD보다 먼저). 칸이 모자라 못 옮긴 것은
        // 칸 배치가 바뀔 때 다시 해 본다(spaceLayoutChanged).
        let moved = settings.migrateLegacyNames(mainKeys: monitor.lastSyncMainKeys)
        if moved > 0 { hudLog("names: moved \(moved) legacy name(s) to main display keys") }
        monitor.onLayoutChange = { [weak self] layout in self?.spaceLayoutChanged(layout) }
        updateMenuBarBadge(index: initial.spaceIndex, total: initial.totalSpaces)
        rebuildMenu(snapshot: initial)
        monitor.refreshCacheAsync()

        if !silent {
            lastShownSpaceID = initial.spaceID
            lastShownAt = Date()
            let title = settings.displayName(for: initial)
            hudController.show(snapshot: initial, title: title, settings: settings)
        }

        // 1) 0ms Keyboard trigger via Karabiner-Elements -> Local UDP
        udpListening = udpTrigger.start { [weak self] cmd in
            self?.handleInstantCommand(cmd)
        }

        // 2) 0ms Magic Trackpad 3/4-finger swipe trigger (horizontal = switch, vertical = Mission Control)
        TrackpadSwipeTrigger.shared.start(
            onSwipe: { [weak self] delta in
                guard let self = self else { return }
                if self.missionControlBlocksInstantTrigger(source: "MT swipe") { return }
                self.triggerInstantPrediction(delta: delta, targetIndex: nil, dropWindow: SpacePredictor.trackpadDropWindow)
            },
            onVerticalGesture: { [weak self] isUp in
                guard let self = self else { return }
                self.hudController.hideImmediately()
                if isUp {
                    self.markMissionControlEntered()
                    hudLog("Mission Control ENTER (vertical swipe up)")
                } else {
                    self.isMissionControlActive = false
                    self.missionControlExitedAt = Date()
                    hudLog("Mission Control EXIT (vertical swipe down)")
                }
            }
        )

        // 3) Mouse click monitor (works without Accessibility permission) to detect exiting Mission Control by clicking
        clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown) { [weak self] _ in
            guard let self = self, self.isMissionControlActive else { return }
            if Date().timeIntervalSince(self.missionControlEnteredAt) > 0.35 {
                self.isMissionControlActive = false
                self.missionControlExitedAt = Date()
                hudLog("Mission Control EXIT (mouse click)")
            }
        }

        // 4) WindowServer CGS notifications
        monitor.registerCGSNotifications(
            onSpaceEvent: { [weak self] event in
                hudLog("CGS space event=\(event)")
                self?.handleConfirmedSpaceChange(source: "cgs-\(event)")
            },
            onMissionControlEvent: { [weak self] event in
                guard let self = self else { return }
                hudLog("CGS missionControl event=\(event)")
                if event == 1207 {
                    self.isMissionControlActive = false
                    self.missionControlExitedAt = Date()
                } else {
                    self.markMissionControlEntered()
                    self.hudController.hideImmediately()
                }
            }
        )

        // 5) Standard NSWorkspace notifications
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(handleWorkspaceSpaceChange),
            name: NSWorkspace.activeSpaceDidChangeNotification,
            object: nil
        )
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(handleAppActivated),
            name: NSWorkspace.didActivateApplicationNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleScreenChange),
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil
        )
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(handleDidWake),
            name: NSWorkspace.didWakeNotification,
            object: nil
        )
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(handleDidWake),
            name: NSWorkspace.screensDidWakeNotification,
            object: nil
        )

        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(handleScreensDidSleep),
            name: NSWorkspace.screensDidSleepNotification,
            object: nil
        )
        // System sleep without the displays sleeping first (e.g. lid closed on an external-display setup).
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(handleScreensDidSleep),
            name: NSWorkspace.willSleepNotification,
            object: nil
        )
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(handleAppTerminated(_:)),
            name: NSWorkspace.didTerminateApplicationNotification,
            object: nil
        )

        // 6) Background RAM cache refresh every 2s (paused while the displays sleep)
        startCacheTimer()

        // 7) --debug only: log Mission Control signal changes so a real open/close can be verified from the log
        if hudDebugEnabled {
            startMissionControlWatch()
        }
    }

    private var mcWatchTimer: Timer?
    private var lastMCWatchLine = ""

    private func startMissionControlWatch() {
        let timer = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            let line = self.monitor.missionControlDiagnostics()
            if line != self.lastMCWatchLine {
                self.lastMCWatchLine = line
                hudLog("MC-watch \(line) flag=\(self.isMissionControlActive)")
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        mcWatchTimer = timer
    }

    private func startCacheTimer() {
        cacheTimer?.invalidate()
        let timer = Timer(timeInterval: 2.0, repeats: true) { [weak self] _ in
            self?.monitor.refreshCacheAsync()
        }
        timer.tolerance = 0.5
        RunLoop.main.add(timer, forMode: .common)
        cacheTimer = timer
    }

    @objc private func handleScreensDidSleep() {
        hudLog("screens/system sleep: pausing cache timer")
        cacheTimer?.invalidate()
        cacheTimer = nil
        mcWatchTimer?.invalidate()
        mcWatchTimer = nil
        verifyWorkItem?.cancel()
        verifyWorkItem = nil
        wakeWorkItems.forEach { $0.cancel() }
        wakeWorkItems = []
        hudController.hideImmediately()
    }

    /// A quit app's pid can be reused later: drop its cached icon.
    @objc private func handleAppTerminated(_ note: Notification) {
        if let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication {
            monitor.forgetIcon(pid: app.processIdentifier)
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        guard didStart else { return }  // duplicate copy that quit at launch: nothing was set up
        cacheTimer?.invalidate()
        mcWatchTimer?.invalidate()
        verifyWorkItem?.cancel()
        wakeWorkItems.forEach { $0.cancel() }
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        NotificationCenter.default.removeObserver(self)
        if let m = clickMonitor {
            NSEvent.removeMonitor(m)
        }
        udpTrigger.stop()
        TrackpadSwipeTrigger.shared.shutdown()
        hudController.cleanup()
    }

    // MARK: - Instant 0ms Trigger Path

    /// Same Mission Control guard for every 0ms trigger (trackpad swipe and Karabiner UDP ping):
    /// ignore while MC is opening (0.85s) or closing (0.75s); while the MC flag is set, recover only after
    /// 1.5s and only if the overlay is really gone.
    private func missionControlBlocksInstantTrigger(source: String) -> Bool {
        let now = Date()
        if now.timeIntervalSince(missionControlEnteredAt) < 0.85 {
            hudLog("\(source) ignored (just entered Mission Control)")
            return true
        }
        if now.timeIntervalSince(missionControlExitedAt) < 0.75 {
            hudLog("\(source) ignored (Mission Control closing animation)")
            return true
        }
        if isMissionControlActive {
            // Auto-recover if Mission Control was dismissed via Esc/other shortcut > 1.5s ago
            if now.timeIntervalSince(missionControlEnteredAt) > 1.5 &&
               !monitor.isMissionControlOverlayPresent() {
                isMissionControlActive = false
                hudLog("Mission Control auto-recovered on \(source)")
            } else {
                hudLog("\(source) ignored (Mission Control still active)")
                return true
            }
        }
        return false
    }

    private func handleInstantCommand(_ cmd: String) {
        if missionControlBlocksInstantTrigger(source: "UDP \(cmd)") { return }
        switch cmd {
        case "L":
            triggerInstantPrediction(delta: -1, targetIndex: nil, dropWindow: SpacePredictor.keyboardDropWindow)
        case "R":
            triggerInstantPrediction(delta: 1, targetIndex: nil, dropWindow: SpacePredictor.keyboardDropWindow)
        default:
            if let num = Int(cmd), num >= 1, num <= 16 {
                triggerInstantPrediction(delta: 0, targetIndex: num, dropWindow: SpacePredictor.keyboardDropWindow)
            }
        }
    }

    private func triggerInstantPrediction(delta: Int, targetIndex: Int?, dropWindow: TimeInterval) {
        // Swipes / Ctrl+arrows inside Mission Control must not advance the predicted index (that produced wrong
        // desktop numbers right after Mission Control closed). Check before predicting.
        if isMissionControlActive || monitor.isMissionControlOverlayPresent() {
            hudLog("instant trigger ignored (Mission Control on screen)")
            monitor.clearPrediction()
            hudController.hideImmediately()
            return
        }

        // Returns nil when at boundary (first space going left, last space going right, or single-space display)
        guard let predicted = monitor.instantPredictedSnapshot(delta: delta, targetIndex: targetIndex, dropWindow: dropWindow) else {
            return
        }

        hudGeneration &+= 1
        let gen = hudGeneration
        presentSnapshot(predicted, forceRefreshOnly: false, missionControlChecked: true)

        // Verify against the display the prediction was made on: with several monitors the global active space
        // can belong to another display, and the HUD must not be "corrected" to that display's desktop.
        let predictedDisplay = predicted.displayUUID.isEmpty ? nil : predicted.displayUUID
        verifyWorkItem?.cancel()
        let verify = DispatchWorkItem { [weak self] in
            guard let self = self, self.hudGeneration == gen else { return }
            self.monitor.refreshCacheAsync(resetPrediction: true, display: predictedDisplay) { [weak self] actual in
                guard let self = self, self.hudGeneration == gen else { return }
                self.updateMenuBarBadge(index: actual.spaceIndex, total: actual.totalSpaces)
                self.rebuildMenu(snapshot: actual)
                // No confirmed event came (macOS ignored the key): if a wrong number is still on screen,
                // fix it in place. refreshOnly never brings back a HUD that already closed.
                if actual.spaceID != self.lastShownSpaceID && self.hudController.isVisible
                    && !self.isMissionControlActive && !self.monitor.isMissionControlOverlayPresent() {
                    hudLog("verify: correcting visible HUD to space=\(actual.spaceIndex)")
                    self.lastShownSpaceID = actual.spaceID
                    let title = self.settings.displayName(for: actual)
                    self.hudController.show(snapshot: actual, title: title, settings: self.settings, refreshOnly: true)
                }
            }
        }
        verifyWorkItem = verify
        // Shorter than the slowest confirmed event (~1.05s after the last input, see README) is pointless; 1.3s
        // still lands inside a HUD shown for 1.5s or more.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.3, execute: verify)
    }

    // MARK: - Confirmed System Events

    @objc private func handleAppActivated() {
        if isMissionControlActive && Date().timeIntervalSince(missionControlEnteredAt) > 0.6 {
            isMissionControlActive = false
            missionControlExitedAt = Date()
            hudLog("Mission Control EXIT (app activated)")
        }
    }

    @objc private func handleWorkspaceSpaceChange() {
        hudLog("NSWorkspace activeSpaceDidChangeNotification")
        handleConfirmedSpaceChange(source: "workspace")
    }

    private func handleConfirmedSpaceChange(source: String) {
        // Coalesce back-to-back workspace + CGS-1401 events for the SAME space arriving within 80ms.
        // (Keyed by space so a real second switch inside the window is never dropped.)
        let now = Date()
        let activeID = monitor.activeSpaceID()
        if activeID == lastConfirmedSpaceID && now.timeIntervalSince(lastConfirmedAt) < 0.08 {
            hudLog("\(source) coalesced duplicate event")
            return
        }
        lastConfirmedAt = now
        lastConfirmedSpaceID = activeID

        // Case A: macOS fires a delayed activeSpaceDidChange ~0.8s after swiping UP into Mission Control
        if isMissionControlActive {
            let sinceEnter = now.timeIntervalSince(missionControlEnteredAt)
            if sinceEnter < 1.6 || monitor.isMissionControlOverlayPresent() {
                hudLog("\(source) suppressed during Mission Control (sinceEnter=\(String(format: "%.2f", sinceEnter))s)")
                hudController.hideImmediately()
                monitor.refreshCacheAsync(resetPrediction: true)
                return
            }
            isMissionControlActive = false
            if activeID == spaceIDAtMissionControlEnter {
                // Mission Control dismissed without changing desktop (Esc / gesture we did not see): bounce-back event.
                missionControlExitedAt = now
                hudLog("\(source) Mission Control exited without switching desktop")
                monitor.refreshCacheAsync(resetPrediction: true) { [weak self] snap in
                    guard let self = self else { return }
                    self.updateMenuBarBadge(index: snap.spaceIndex, total: snap.totalSpaces)
                    self.rebuildMenu(snapshot: snap)
                }
                return
            }
            // The flag was stale (e.g. a 3-finger vertical scroll misread as Mission Control) and this is a
            // real desktop switch: fall through and show the HUD instead of silently swallowing it.
            hudLog("\(source) stale Mission Control flag cleared, showing switch")
        }

        // Case B: Just exited Mission Control -> suppress the bounce-back space notification
        if now.timeIntervalSince(missionControlExitedAt) < 0.70 {
            hudLog("\(source) suppressed right after Mission Control exit")
            monitor.refreshCacheAsync(resetPrediction: true) { [weak self] snap in
                guard let self = self else { return }
                self.updateMenuBarBadge(index: snap.spaceIndex, total: snap.totalSpaces)
                self.rebuildMenu(snapshot: snap)
            }
            return
        }

        verifyWorkItem?.cancel()
        // New generation per real switch: a slower background refresh started by an earlier switch must not
        // repaint this HUD with the previous desktop (back-to-back switches without a 0ms trigger).
        hudGeneration &+= 1
        let reqGen = hudGeneration

        if let cached = monitor.syncConfirmedActiveSpace(activeID: activeID) {
            let elapsed = now.timeIntervalSince(self.lastShownAt)
            if cached.spaceID == self.lastShownSpaceID && elapsed < 2.2 {
                hudLog("\(source) dedup hit space=\(cached.spaceIndex) elapsed=\(String(format: "%.2f", elapsed))s")
            } else {
                hudLog("\(source) instant-cache show space=\(cached.spaceIndex)")
                self.presentSnapshot(cached, forceRefreshOnly: false)
            }
        }

        monitor.refreshCacheAsync(resetPrediction: true) { [weak self] snap in
            guard let self = self else { return }
            guard self.hudGeneration == reqGen else {
                hudLog("\(source) dropped stale bg-refresh (gen \(reqGen) != \(self.hudGeneration))")
                return
            }
            if self.isMissionControlActive || self.monitor.isMissionControlOverlayPresent() {
                self.hudController.hideImmediately()
                return
            }
            let elapsed = Date().timeIntervalSince(self.lastShownAt)
            if snap.spaceID == self.lastShownSpaceID && elapsed < 2.4 {
                self.updateMenuBarBadge(index: snap.spaceIndex, total: snap.totalSpaces)
                self.rebuildMenu(snapshot: snap)
                let title = self.settings.displayName(for: snap)
                // refreshOnly never resurrects an already-dismissed HUD
                self.hudController.show(snapshot: snap, title: title, settings: self.settings, refreshOnly: true)
                return
            }
            hudLog("\(source) bg-refresh show space=\(snap.spaceIndex)")
            // Mission Control was checked a few lines above in this same closure.
            self.presentSnapshot(snap, forceRefreshOnly: false, missionControlChecked: true)
        }
    }

    private func presentSnapshot(_ snap: SpaceSnapshot, forceRefreshOnly: Bool, missionControlChecked: Bool = false) {
        if !missionControlChecked && (isMissionControlActive || monitor.isMissionControlOverlayPresent()) {
            hudLog("HUD suppressed (Mission Control active)")
            hudController.hideImmediately()
            updateMenuBarBadge(index: snap.spaceIndex, total: snap.totalSpaces)
            rebuildMenu(snapshot: snap)
            return
        }

        // Only remember what was really put on screen; a suppressed show must not make the
        // confirmed-event path dedup (and drop) the real switch afterwards.
        lastShownSpaceID = snap.spaceID
        lastShownAt = Date()

        let title = settings.displayName(for: snap)
        hudController.show(snapshot: snap, title: title, settings: settings, refreshOnly: forceRefreshOnly)
        updateMenuBarBadge(index: snap.spaceIndex, total: snap.totalSpaces)
        rebuildMenu(snapshot: snap)
    }

    private func markMissionControlEntered() {
        isMissionControlActive = true
        missionControlEnteredAt = Date()
        spaceIDAtMissionControlEnter = monitor.activeSpaceID()
    }

    /// didWake and screensDidWake usually arrive back to back: debounce them into one recovery, then
    /// re-attach the trackpad once more 1.5s later for Bluetooth trackpads that reconnect late.
    @objc private func handleDidWake() {
        wakeWorkItems.forEach { $0.cancel() }
        let recover = DispatchWorkItem { [weak self] in self?.recoverAfterWake() }
        let lateTrackpad = DispatchWorkItem {
            TrackpadSwipeTrigger.shared.restart()
        }
        wakeWorkItems = [recover, lateTrackpad]
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: recover)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8, execute: lateTrackpad)
    }

    private func recoverAfterWake() {
        hudLog("wake: resetting prediction / Mission Control state")
        if cacheTimer == nil { startCacheTimer() }
        if hudDebugEnabled && mcWatchTimer == nil { startMissionControlWatch() }
        TrackpadSwipeTrigger.shared.restart()
        isMissionControlActive = false
        monitor.clearPrediction()
        monitor.invalidateScreens()
        monitor.refreshCacheAsync(resetPrediction: true) { [weak self] snap in
            guard let self = self else { return }
            self.updateMenuBarBadge(index: snap.spaceIndex, total: snap.totalSpaces)
            self.rebuildMenu(snapshot: snap)
        }
    }

    @objc private func handleScreenChange() {
        monitor.invalidateScreens()
        monitor.refreshCacheAsync { [weak self] snap in
            guard let self = self else { return }
            self.updateMenuBarBadge(index: snap.spaceIndex, total: snap.totalSpaces)
            self.rebuildMenu(snapshot: snap)
        }
    }

    // MARK: - Launch at Login (SMAppService)

    /// The login item follows the app wherever it is installed and shows in System Settings > Login Items
    /// (the old LaunchAgent plist stored an absolute executable path that broke silently when the app moved).
    private enum LoginState { case on, needsApproval, off }

    private func loginState() -> LoginState {
        switch SMAppService.mainApp.status {
        case .enabled: return .on
        case .requiresApproval: return .needsApproval
        default: return legacyAgentLaunchesThisApp() ? .on : .off
        }
    }

    /// True when the old plist exists and points at this very app (so it really launches us at login).
    private func legacyAgentLaunchesThisApp() -> Bool {
        guard let data = try? Data(contentsOf: legacyLaunchAgentURL),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let args = plist["ProgramArguments"] as? [String],
              let exe = args.first else { return false }
        return URL(fileURLWithPath: exe).standardizedFileURL.path
            == URL(fileURLWithPath: Bundle.main.executablePath ?? "").standardizedFileURL.path
    }

    /// Older builds wrote ~/Library/LaunchAgents/com.bong.spacehud.plist from the old menu item.
    /// If it launches this app, register the SMAppService login item instead and remove the plist only once
    /// the new one is enabled, so login launch never stops in between. A plist that points at another copy
    /// (a dev build) is left alone.
    private func migrateLegacyLaunchAgent() {
        guard FileManager.default.fileExists(atPath: legacyLaunchAgentURL.path), legacyAgentLaunchesThisApp() else { return }
        do {
            if SMAppService.mainApp.status != .enabled {
                try SMAppService.mainApp.register()
            }
        } catch {
            hudLog("login item: SMAppService register failed (\(error)), keeping LaunchAgent plist")
            return
        }
        guard SMAppService.mainApp.status == .enabled else {
            hudLog("login item: SMAppService status=\(SMAppService.mainApp.status.rawValue), keeping LaunchAgent plist")
            return
        }
        do {
            try FileManager.default.removeItem(at: legacyLaunchAgentURL)
            hudLog("login item: migrated LaunchAgent plist to SMAppService")
        } catch {
            hudLog("login item: could not remove old LaunchAgent plist: \(error)")
        }
    }

    @objc private func toggleLaunchAtLogin() {
        switch loginState() {
        case .on:
            do { try SMAppService.mainApp.unregister() } catch { hudLog("login item: unregister failed: \(error)") }
            if legacyAgentLaunchesThisApp() { try? FileManager.default.removeItem(at: legacyLaunchAgentURL) }
        case .needsApproval:
            SMAppService.openSystemSettingsLoginItems()
        case .off:
            do {
                try SMAppService.mainApp.register()
            } catch {
                hudLog("login item: register failed: \(error)")
                showLoginItemFailure(error)
                return
            }
            switch SMAppService.mainApp.status {
            case .enabled:
                break
            case .requiresApproval:
                SMAppService.openSystemSettingsLoginItems()
            default:
                hudLog("login item: register returned but status=\(SMAppService.mainApp.status.rawValue)")
                showLoginItemFailure(nil)
            }
        }
        // Menu (and its checkmark) is rebuilt from the real state the next time it opens.
    }

    /// Kept open for the whole process life; the kernel drops the lock when the process ends (even on a crash).
    private static var instanceLockFD: Int32 = -1

    /// Exclusive non-blocking flock on a per-user lock file. Atomic, so two copies started at the same instant
    /// cannot both see each other and both quit (the old running-apps check could): exactly one gets the lock.
    private static func acquireSingleInstanceLock() -> Bool {
        let path = (NSTemporaryDirectory() as NSString).appendingPathComponent("com.bong.spacehud.lock")
        let fd = open(path, O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
        guard fd >= 0 else {
            hudLog("single-instance lock: open failed errno=\(errno), continuing")
            return true  // never refuse to start just because the temp folder is odd
        }
        if flock(fd, LOCK_EX | LOCK_NB) != 0 {
            close(fd)
            return false
        }
        instanceLockFD = fd
        return true
    }

    /// register() failed or the item did not turn on: say why and how to turn it on by hand.
    /// Public users hit this with an ad-hoc signed build or an app run from outside /Applications.
    private func showLoginItemFailure(_ error: Error?) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = L("Could not turn on Launch at Login")
        var lines: [String] = []
        if let error = error {
            lines.append(LF("macOS said: %@", error.localizedDescription))
        } else {
            lines.append(LF("macOS did not turn the login item on (status: %d).", SMAppService.mainApp.status.rawValue))
        }
        if !Bundle.main.bundlePath.hasPrefix("/Applications/") {
            lines.append(LF("SpaceHUD is running outside /Applications (%@). Move it to /Applications and try again.", Bundle.main.bundlePath))
        }
        lines.append(L("macOS may refuse an ad-hoc signed build."))
        lines.append(L("To turn it on by hand: System Settings → General → Login Items → click + under Open at Login and add SpaceHUD."))
        alert.informativeText = lines.joined(separator: "\n\n")
        alert.addButton(withTitle: L("Open Login Items Settings"))
        alert.addButton(withTitle: L("Close"))
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn {
            SMAppService.openSystemSettingsLoginItems()
        }
    }

    /// The open event of a login-item launch carries keyAELaunchedAsLogInItem.
    private static func launchedAsLoginItem() -> Bool {
        guard let event = NSAppleEventManager.shared().currentAppleEvent,
              event.eventID == AEEventID(kAEOpenApplication) else { return false }
        return event.paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?.enumCodeValue == OSType(keyAELaunchedAsLogInItem)
    }

    // MARK: - Menu Bar

    private func setupMenuBar() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem = item
        statusMenu.delegate = self
        item.menu = statusMenu
        updateMenuBarBadge(index: 1, total: 1)
    }

    private func updateMenuBarBadge(index: Int, total: Int) {
        guard let button = statusItem?.button else { return }
        guard index != badgeNumber || total != badgeTotal else { return }
        badgeNumber = index
        badgeTotal = total
        button.image = makeBadgeImage(number: index)
        button.imagePosition = .imageOnly
        button.toolTip = "SpaceHUD · " + HotStrings.desktop(index) + " / \(total)"
    }

    private func makeBadgeImage(number: Int) -> NSImage {
        let text = "\(number)"
        let size = NSSize(width: text.count > 1 ? 24 : 20, height: 18)
        let img = NSImage(size: size, flipped: false) { rect in
            let boxRect = rect.insetBy(dx: 1.5, dy: 1.5)
            let path = NSBezierPath(roundedRect: boxRect, xRadius: 4.5, yRadius: 4.5)
            NSColor.labelColor.setStroke()
            path.lineWidth = 1.4
            path.stroke()

            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .bold),
                .foregroundColor: NSColor.labelColor
            ]
            let attrStr = NSAttributedString(string: text, attributes: attrs)
            let strSize = attrStr.size()
            let pt = NSPoint(
                x: (rect.width - strSize.width) / 2.0,
                y: (rect.height - strSize.height) / 2.0 - 0.5
            )
            attrStr.draw(at: pt)
            return true
        }
        img.isTemplate = true
        return img
    }

    /// Cheap: only remembers the snapshot. The menu itself is built when it is opened (menuNeedsUpdate),
    /// so the HUD hot path never pays for NSMenu construction or the ~4ms screen-capture permission check.
    private func rebuildMenu(snapshot: SpaceSnapshot) {
        menuSnapshot = snapshot
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        guard menu === statusMenu else { return }
        let snapshot = menuSnapshot ?? monitor.captureSnapshotSync()
        menuSnapshot = snapshot
        populateMenu(menu, snapshot: snapshot)
    }

    private func populateMenu(_ menu: NSMenu, snapshot: SpaceSnapshot) {
        menu.removeAllItems()

        let currentTitle = settings.displayName(for: snapshot)
        let header = NSMenuItem(title: "\(currentTitle)  (\(snapshot.spaceIndex) / \(snapshot.totalSpaces))", action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)

        menu.addItem(.separator())

        let settingsItem = NSMenuItem(title: L("Settings & Themes…"), action: #selector(openSettings), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)

        let previewItem = NSMenuItem(title: L("Preview HUD Now"), action: #selector(previewHUD), keyEquivalent: "p")
        previewItem.target = self
        menu.addItem(previewItem)

        let renameItem = NSMenuItem(title: L("Name This Desktop…"), action: #selector(renameCurrentSpace), keyEquivalent: "r")
        renameItem.target = self
        menu.addItem(renameItem)

        menu.addItem(.separator())

        let login = loginState()
        let loginTitle = login == .needsApproval ? L("Launch at Login (allow it in System Settings)") : L("Launch at Login")
        let loginItem = NSMenuItem(title: loginTitle, action: #selector(toggleLaunchAtLogin), keyEquivalent: "")
        loginItem.target = self
        loginItem.state = login == .on ? .on : (login == .needsApproval ? .mixed : .off)
        menu.addItem(loginItem)

        if !udpListening {
            let udpItem = NSMenuItem(title: L("Keyboard 0 ms signal unavailable (port 49271 in use)"), action: nil, keyEquivalent: "")
            udpItem.isEnabled = false
            menu.addItem(udpItem)
        }

        let hasScreenPerm = CGPreflightScreenCaptureAccess()
        let permTitle = hasScreenPerm ? L("Window Title Access: Allowed ✓") : L("Allow Window Title Access…")
        let permItem = NSMenuItem(title: permTitle, action: #selector(requestScreenPermission), keyEquivalent: "")
        permItem.target = self
        permItem.isEnabled = !hasScreenPerm
        menu.addItem(permItem)

        menu.addItem(.separator())

        // Version from Info.plist (CFBundleShortVersionString), shown greyed out so people can tell which build they run.
        if let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String {
            let versionItem = NSMenuItem(title: LF("Version %@", version), action: nil, keyEquivalent: "")
            versionItem.isEnabled = false
            menu.addItem(versionItem)
        }

        let quitItem = NSMenuItem(title: L("Quit SpaceHUD"), action: #selector(quitApp), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)
    }

    @objc private func openSettings() {
        settingsWindow.show()
    }

    @objc private func previewHUD() {
        isMissionControlActive = false
        let snap = monitor.captureSnapshotSync()
        presentSnapshot(snap, forceRefreshOnly: false)
    }

    /// 칸 배치(데스크톱 수·순서·전체화면 앱·열린 앱 힌트)가 바뀌었을 때. 2초 캐시마다가 아니라 바뀔 때만 온다.
    private func spaceLayoutChanged(_ layout: [SpaceLayoutDisplay]) {
        if settings.hasLegacyNames, let main = layout.first(where: { $0.isMain }) {
            let moved = settings.migrateLegacyNames(mainKeys: main.spaces.map { $0.nameKey })
            if moved > 0 { hudLog("names: moved \(moved) legacy name(s) to main display keys") }
        }
        if settingsWindow.isVisible {
            spaceNamesModel.update(displays: layout, screenNames: monitor.screenNamesByUUID())
        }
    }

    /// 메뉴바 빠른 바꾸기: 지금 데스크톱 하나만. 모든 데스크톱은 설정 창 '데스크톱 이름' 절에서 한 번에 정한다.
    @objc private func renameCurrentSpace() {
        let snap = monitor.captureSnapshotSync()
        let alert = NSAlert()
        alert.messageText = snap.isFullScreen
            ? LF("Name Full Screen “%@”", snap.defaultTitle)
            : LF("Name Desktop %d", snap.spaceIndex)
        alert.informativeText = snap.isFullScreen
            ? LF("The name stays with this set of apps, even if you make the full screen again. Leave it empty to go back to the default (“%@”).", snap.defaultTitle)
            : LF("Leave it empty to go back to the default (“%@”). You can name every desktop at once in Settings.", snap.defaultTitle)
        alert.addButton(withTitle: L("Save"))
        alert.addButton(withTitle: L("Cancel"))

        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        field.stringValue = settings.customNames[snap.nameKey] ?? ""
        field.placeholderString = snap.defaultTitle
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        alert.layout()

        NSApp.activate(ignoringOtherApps: true)
        // NSAlert는 처음 포커스를 버튼에 줄 때가 있다. 모달이 시작된 뒤(.modalPanel 모드) 입력칸에 포커스를 주고 글자를 고른다.
        RunLoop.main.perform(inModes: [.modalPanel, .default]) {
            alert.window.makeFirstResponder(field)
            field.currentEditor()?.selectAll(nil)
        }
        let response = alert.runModal()
        if response == .alertFirstButtonReturn {
            settings.setCustomName(field.stringValue, forKey: snap.nameKey)
            spaceNamesModel.drafts.removeValue(forKey: snap.nameKey)
            rebuildMenu(snapshot: snap)
            previewHUD()
        }
    }

    @objc private func requestScreenPermission() {
        CGRequestScreenCaptureAccess()
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func quitApp() {
        NSApp.terminate(nil)
    }
}
