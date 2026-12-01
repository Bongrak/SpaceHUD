import AppKit
import CoreGraphics
import SwiftUI

// Looked up at runtime (see CGSPrivate in SpaceMonitor.swift): a missing symbol falls back to canJoinAllSpaces.
private func CGSMainConnectionID() -> Int32 {
    CGSPrivate.mainConnectionID?() ?? 0
}

final class HUDPanelController {
    private let panel: NSPanel
    private let vm: HUDViewModel
    private let settings: SettingsStore
    private let cid: Int32 = CGSMainConnectionID()
    private var overlaySpaceID: UInt64 = 0
    private var hideWorkItem: DispatchWorkItem?

    /// 예전(한 줄) 패널 높이. 카드(약 175)가 이 안 가운데에 있었다.
    private static let legacyPanelHeight: CGFloat = 184
    /// 예전엔 카드가 184 안 가운데라 위아래로 약 4.5px 떠 있었다. 이제 카드를 위·아래 끝에 붙이므로
    /// 그만큼 패널을 밀어 사용자가 맞춰 둔 위치(X/Y 미세 조정 포함)가 한 줄일 때 그대로 맞게 한다.
    private static let legacyCardInset: CGFloat = 4.5
    /// SpaceHUDCardView의 .padding(34): 카드가 패널 가장자리에서 떨어진 거리.
    private static let cardInsetInPanel: CGFloat = 34
    /// 칩 최대 4줄까지 들어가게 패널을 높게 잡는다(투명, 마우스 통과). 줄 수가 바뀌어도 패널은 그대로.
    private let panelSize = CGSize(
        width: 558,
        height: HUDPanelController.legacyPanelHeight
            + HUDChipMetrics.barHeight(rows: SettingsStore.maxRowsRange.upperBound)
            - HUDChipMetrics.marqueeHeight
    )

    init(viewModel: HUDViewModel, settings: SettingsStore) {
        self.vm = viewModel
        self.settings = settings

        let panel = NSPanel(
            contentRect: NSRect(origin: .zero, size: panelSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.assistiveTechHighWindow)))
        panel.collectionBehavior = [
            .stationary,
            .ignoresCycle,
            .fullScreenAuxiliary
        ]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none

        let hosting = NSHostingView(rootView: SpaceHUDCardView(vm: viewModel, settings: settings))
        hosting.frame = NSRect(origin: .zero, size: panelSize)
        hosting.autoresizingMask = [.width, .height]
        panel.contentView = hosting

        panel.alphaValue = 1.0
        panel.orderFrontRegardless()

        self.panel = panel
        attachToSystemOverlaySpace()
    }

    private func attachToSystemOverlaySpace() {
        guard let create = CGSPrivate.spaceCreate,
              let setLevel = CGSPrivate.spaceSetAbsoluteLevel,
              let showSpaces = CGSPrivate.showSpaces,
              let addWindows = CGSPrivate.addWindowsToSpaces,
              cid != 0 else {
            hudLog("OverlaySpace APIs missing, falling back to canJoinAllSpaces")
            panel.collectionBehavior.insert(.canJoinAllSpaces)
            return
        }
        let sid = create(cid, 1, nil)
        guard sid != 0 else {
            hudLog("OverlaySpace create failed, falling back to canJoinAllSpaces")
            panel.collectionBehavior.insert(.canJoinAllSpaces)
            return
        }
        let err = setLevel(cid, sid, 400)
        guard err == 0, panel.windowNumber > 0 else {
            // A space below the slide animation would hide the HUD exactly when it matters: use the plain
            // all-spaces panel instead.
            hudLog("OverlaySpace level/window failed (err=\(err) win=\(panel.windowNumber)), falling back to canJoinAllSpaces")
            _ = CGSPrivate.spaceDestroy?(cid, sid)
            panel.collectionBehavior.insert(.canJoinAllSpaces)
            return
        }
        showSpaces(cid, [sid] as CFArray)
        addWindows(cid, [panel.windowNumber] as CFArray, [sid] as CFArray)
        overlaySpaceID = sid
        hudLog("OverlaySpace attached sid=\(sid) level=400 err=\(err) win=\(panel.windowNumber)")
    }

    func cleanup() {
        if overlaySpaceID != 0 {
            _ = CGSPrivate.spaceDestroy?(cid, overlaySpaceID)
            overlaySpaceID = 0
        }
    }

    var isVisible: Bool { vm.isVisible }

    func show(snapshot: SpaceSnapshot, title: String, settings: SettingsStore, refreshOnly: Bool = false) {
        // Never resurrect an already-dismissed HUD on a delayed background refresh!
        if refreshOnly && !vm.isVisible {
            return
        }

        vm.spaceIndex = snapshot.spaceIndex
        vm.totalSpaces = snapshot.totalSpaces
        vm.spaceTitle = title

        if !refreshOnly || vm.windows != snapshot.windows {
            vm.windows = snapshot.windows
            if !refreshOnly {
                vm.resetFlow()
            }
        }

        if refreshOnly {
            // Only update content in-place without resetting the user's configured display timer
            CATransaction.flush()
            return
        }

        hideWorkItem?.cancel()

        positionPanel(
            on: snapshot.visibleFrame,
            fullFrame: snapshot.screenFrame,
            position: settings.position,
            offsetX: settings.offsetX,
            offsetY: settings.offsetY
        )

        vm.isVisible = true
        vm.chipsVisible = true
        // Only the one-line marquee scrolls. In rows mode a width left over from an earlier marquee must not
        // start a pointless scroll animation.
        if settings.nameLayout == .marquee {
            vm.scheduleFlow()
        }
        CATransaction.flush()

        hudLog("HUD shown space=\(snapshot.spaceIndex) wins=\(snapshot.windows.count) duration=\(settings.durationSeconds)s")

        let totalDuration = settings.durationSeconds

        let hideItem = DispatchWorkItem { [weak self] in
            guard let self = self else { return }
            self.vm.isVisible = false
            self.vm.resetFlow()
        }
        hideWorkItem = hideItem
        DispatchQueue.main.asyncAfter(deadline: .now() + totalDuration, execute: hideItem)
    }

    func hideImmediately() {
        hideWorkItem?.cancel()
        vm.isVisible = false
        vm.resetFlow()
        CATransaction.flush()
    }

    /// Keeps the card on the screen even if an offset tuned on a big monitor is used on a small one.
    /// The card sits 34pt inside the transparent panel, so the panel may stick out by that much (the normal
    /// top/bottom positions already do by a few points and stay exactly where they were).
    static func clampedOrigin(x: CGFloat, y: CGFloat, panelSize: CGSize, screen: CGRect) -> NSPoint {
        var x = x
        var y = y
        if !screen.isEmpty {
            let inset = cardInsetInPanel
            x = min(max(x, screen.minX - inset), screen.maxX - panelSize.width + inset)
            y = min(max(y, screen.minY - inset), screen.maxY - panelSize.height + inset)
        }
        return NSPoint(x: round(x), y: round(y))
    }

    private func positionPanel(
        on visibleFrame: CGRect,
        fullFrame: CGRect,
        position: HUDPosition,
        offsetX: Double,
        offsetY: Double
    ) {
        let baseX = visibleFrame.midX - (panelSize.width / 2.0)
        let baseY: CGFloat
        switch position {
        case .top:
            // 카드 윗변 기준(카드는 패널 위쪽에 붙음)
            baseY = visibleFrame.maxY - panelSize.height + 16 - Self.legacyCardInset
        case .center:
            // 카드 가운데 기준(카드는 패널 가운데)
            baseY = fullFrame.midY - (panelSize.height / 2.0)
        case .bottom:
            // 카드 아랫변 기준(카드는 패널 아래쪽에 붙음)
            baseY = visibleFrame.minY - 8 + Self.legacyCardInset
        }
        // User-friendly coordinates: +X moves right, +Y moves down (AppKit Y grows up, so subtract offsetY)
        let target = Self.clampedOrigin(
            x: baseX + CGFloat(offsetX),
            y: baseY - CGFloat(offsetY),
            panelSize: panelSize,
            screen: fullFrame
        )
        if panel.frame.origin != target {
            panel.setFrameOrigin(target)
        }
    }
}
