import AppKit
import SwiftUI

final class SettingsPreviewModel: ObservableObject {
    let previewVM = HUDViewModel()
    @Published var selectedSpace: Int = 3

    // 미리보기 예시는 일반 앱·제목만 쓴다(개인 창 제목 금지).
    private static func w(_ id: String, _ pid: pid_t, _ app: String, _ title: String, _ symbol: String, focused: Bool = false) -> WindowItem {
        WindowItem(id: id, pid: pid, appName: app, title: title, isFocused: focused,
                   icon: NSImage(systemSymbolName: symbol, accessibilityDescription: nil))
    }

    // 앱 이름·창 제목은 시스템 언어를 따른다(macOS가 보여 주는 이름과 같게).
    private let sampleSpaces: [Int: (String, [WindowItem])] = [
        1: (HotStrings.desktop(1), [
            SettingsPreviewModel.w("p1-1", 1, "Safari", "Apple", "safari", focused: true),
            SettingsPreviewModel.w("p1-2", 2, L("Notes"), L("Shopping List"), "note.text"),
            SettingsPreviewModel.w("p1-3", 3, "Finder", L("Downloads"), "folder.fill")
        ]),
        // 분할 전체화면: 미션 컨트롤처럼 두 앱 이름
        2: (SpaceNames.joinApps(["Safari", L("Notes")]) ?? "", [
            SettingsPreviewModel.w("p2-1", 4, "Safari", "Apple", "safari", focused: true),
            SettingsPreviewModel.w("p2-2", 5, L("Notes"), L("Meeting Notes"), "note.text")
        ]),
        3: (HotStrings.desktop(3), [
            SettingsPreviewModel.w("p3-1", 6, "Xcode", "MyApp — ContentView.swift", "hammer.fill", focused: true),
            SettingsPreviewModel.w("p3-2", 7, L("Terminal"), "zsh", "terminal.fill"),
            SettingsPreviewModel.w("p3-3", 8, "Safari", L("Swift Documentation"), "safari"),
            SettingsPreviewModel.w("p3-4", 9, L("Preview"), L("Screenshot.png"), "photo")
        ]),
        4: (HotStrings.desktop(4), [
            SettingsPreviewModel.w("p4-1", 10, L("Calendar"), L("December"), "calendar", focused: true),
            SettingsPreviewModel.w("p4-2", 11, L("Mail"), L("Inbox"), "envelope.fill")
        ]),
        5: (HotStrings.desktop(5), []),
        // 창이 많을 때(여러 줄 고정, '+N개') 미리보기
        6: (HotStrings.desktop(6), SettingsPreviewModel.manyWindows)
    ]

    static let previewSpaceCount = 6

    private static var manyWindows: [WindowItem] {
        let rows: [(String, String, String)] = [
            ("Finder", L("Applications"), "folder.fill"),
            ("Finder", L("Documents"), "folder.fill"),
            ("Safari", "Apple", "safari"),
            (L("Notes"), L("Shopping List"), "note.text"),
            ("Xcode", "MyApp", "hammer.fill"),
            (L("Terminal"), "zsh", "terminal.fill"),
            (L("Mail"), L("Inbox"), "envelope.fill"),
            (L("Calendar"), L("December"), "calendar"),
            (L("Music"), "", "music.note"),
            (L("Reminders"), "", "checklist"),
            (L("Photos"), L("Library"), "photo.on.rectangle"),
            (L("Preview"), L("Screenshot.png"), "photo"),
            (L("Messages"), "", "message.fill"),
            ("Numbers", L("Budget"), "tablecells"),
            ("Pages", L("Report"), "doc.richtext")
        ]
        return rows.enumerated().map { i, r in
            w("p6-\(i)", pid_t(100 + i), r.0, r.1, r.2, focused: i == 0)
        }
    }

    init() {
        applySpace(3)
    }

    func applySpace(_ idx: Int) {
        selectedSpace = idx
        let entry = sampleSpaces[idx] ?? (HotStrings.desktop(idx), [])
        previewVM.isVisible = true
        previewVM.spaceIndex = idx
        previewVM.totalSpaces = Self.previewSpaceCount
        previewVM.spaceTitle = entry.0
        previewVM.windows = entry.1
        previewVM.chipsVisible = false
        previewVM.resetFlow()
        DispatchQueue.main.async {
            self.previewVM.chipsVisible = true
            // 흐르기는 한 줄 흐르기 모드에서만(여러 줄 고정에서 남은 폭으로 쓸데없이 움직이지 않게).
            if SettingsStore.shared.nameLayout == .marquee {
                self.previewVM.scheduleFlow()
            }
        }
    }
}

/// 설정 창 '데스크톱 이름' 절의 목록과 입력 중인 글자.
final class SpaceNamesModel: ObservableObject {
    @Published var displays: [SpaceLayoutDisplay] = []
    @Published var screenNames: [String: String] = [:]
    /// 입력칸에 보이는 그대로의 글자(저장은 앞뒤 공백을 지워서 한다. "AI " 치는 중에 공백이 사라지지 않게)
    @Published var drafts: [String: String] = [:]

    func update(displays: [SpaceLayoutDisplay], screenNames: [String: String]) {
        if self.displays != displays { self.displays = displays }
        if self.screenNames != screenNames { self.screenNames = screenNames }
    }

    func resetDrafts() { drafts = [:] }
}

/// 모니터별 데스크톱 목록: 번호, 이름 입력칸(비우면 기본 이름), 지금 열린 앱 힌트.
struct DesktopNamesSection: View {
    @ObservedObject var settings: SettingsStore
    @ObservedObject var model: SpaceNamesModel

    private func binding(_ key: String) -> Binding<String> {
        Binding(
            get: { model.drafts[key] ?? settings.customNames[key] ?? "" },
            set: { v in
                model.drafts[key] = v
                settings.setCustomName(v, forKey: key)
            }
        )
    }

    private func displayTitle(_ d: SpaceLayoutDisplay, number: Int) -> String {
        if d.uuid == "Main" && model.displays.count == 1 && model.screenNames["Main"] == nil {
            return L("All displays (shared desktops)")
        }
        var t = model.displays.count > 1 ? LF("Display %d", number) : L("Display")
        if let name = model.screenNames[d.uuid], !name.isEmpty { t += " · \(name)" }
        if d.isMain { t += L(" (main)") }
        return t
    }

    private func hint(_ e: SpaceLayoutEntry) -> String {
        if e.isFullScreen {
            let same = model.displays.reduce(0) { $0 + $1.spaces.filter { $0.nameKey == e.nameKey }.count }
            return same > 1 ? L("Full screen · shares the name with the same apps") : L("Full screen · the name follows these apps")
        }
        guard e.windowCount > 0 else { return HotStrings.noWindows }
        let shown = e.appNames.prefix(3).joined(separator: ", ")
        let more = e.appNames.count > 3 ? LF(" +%d", e.appNames.count - 3) : ""
        return shown + more + " · " + LF("%d windows", e.windowCount)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(L("Desktop Names"))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(.secondary)
                Spacer()
                Text(L("Leave empty for the default name"))
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
            }
            if model.displays.isEmpty {
                Text(L("Reading desktops…"))
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)
            }
            ForEach(Array(model.displays.enumerated()), id: \.element.id) { n, d in
                VStack(alignment: .leading, spacing: 6) {
                    Label(displayTitle(d, number: n + 1), systemImage: "display")
                        .font(.system(size: 12, weight: .semibold))
                    ForEach(d.spaces) { e in
                        HStack(spacing: 8) {
                            Text("\(e.index)")
                                .font(.system(size: 11.5, weight: .bold, design: .rounded))
                                .frame(width: 22, height: 20)
                                .background(RoundedRectangle(cornerRadius: 5).fill(Color.primary.opacity(0.08)))
                            Image(systemName: e.isFullScreen ? "arrow.up.left.and.arrow.down.right" : "rectangle.on.rectangle")
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundColor(.secondary)
                                .frame(width: 14)
                            TextField(e.defaultTitle, text: binding(e.nameKey))
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 12.5))
                                .frame(width: 230)
                            Text(hint(e))
                                .font(.system(size: 11))
                                .foregroundColor(.secondary)
                                .lineLimit(1)
                                .truncationMode(.tail)
                            Spacer(minLength: 0)
                        }
                    }
                }
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.035)))
            }
            let unplaced = settings.unplacedLegacyNames
            if !unplaced.isEmpty {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "info.circle")
                        .foregroundColor(.secondary)
                    Text(LF("Names you set by number before were not moved where that number is now a full-screen space: %@. Type them again in the row you want.",
                            unplaced.map { LF("#%d “%@”", $0.0, $0.1) }.joined(separator: ", ")))
                        .font(.system(size: 11))
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Button(L("Dismiss")) { settings.clearUnplacedLegacyNames() }
                        .controlSize(.small)
                }
                .padding(8)
                .background(RoundedRectangle(cornerRadius: 7).fill(Color.orange.opacity(0.12)))
            }
            Text(L("A normal desktop keeps its name by its place on the display (counting only normal desktops). A full screen or Split View space keeps its name by the apps in it, so the name comes back when you make the same full screen again."))
                .font(.system(size: 11))
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct SettingsView: View {
    @ObservedObject var settings: SettingsStore
    @ObservedObject var preview: SettingsPreviewModel
    @ObservedObject var spaceNames: SpaceNamesModel
    let onTestLiveHUD: () -> Void
    /// 창 높이. 화면이 낮으면(13인치 맥북의 일부 해상도) 줄인다. 위 설정 칸만 스크롤되고 아래 미리보기는 그대로.
    var height: CGFloat = SettingsView.preferredHeight

    static let preferredHeight: CGFloat = 820
    static let minHeight: CGFloat = 560

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    // 1. Theme Picker
                    VStack(alignment: .leading, spacing: 10) {
                        Text(L("Theme"))
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(.secondary)

                        // 테마가 12개라 한 줄(HStack)에 다 안 들어간다. 6칸씩 두 줄로 놓는다.
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 6), spacing: 12) {
                            ForEach(HUDTheme.allCases) { theme in
                                let selected = (settings.theme == theme)
                                Button(action: { settings.theme = theme }) {
                                    VStack(spacing: 7) {
                                        ZStack {
                                            // 테마의 모서리(Bong Lab 0, Terminal 4 등)를 칸에도 보인다.
                                            RoundedRectangle(cornerRadius: min(10, theme.cardRadius), style: .continuous)
                                                .fill(theme.swatchPreviewBg)
                                                .frame(height: 40)
                                                .overlay(
                                                    HStack(spacing: 6) {
                                                        RoundedRectangle(cornerRadius: min(5, theme.badgeRadius), style: .continuous)
                                                            .fill(LinearGradient(colors: theme.badgeGradient, startPoint: .topLeading, endPoint: .bottomTrailing))
                                                            .frame(width: 18, height: 18)
                                                            .overlay(
                                                                RoundedRectangle(cornerRadius: min(5, theme.badgeRadius), style: .continuous)
                                                                    .strokeBorder(theme.badgeStroke, lineWidth: 0.75)
                                                            )
                                                            .overlay(
                                                                Text("3")
                                                                    .font(.system(size: 10, weight: .heavy, design: theme.numberDesign))
                                                                    .foregroundColor(theme.badgeTextColor)
                                                            )
                                                        VStack(alignment: .leading, spacing: 3) {
                                                            RoundedRectangle(cornerRadius: 2)
                                                                .fill(theme.primaryText.opacity(0.85))
                                                                .frame(width: 34, height: 4)
                                                            RoundedRectangle(cornerRadius: 2)
                                                                .fill(theme.secondaryText.opacity(0.6))
                                                                .frame(width: 22, height: 3)
                                                        }
                                                    }
                                                )
                                                .overlay(
                                                    RoundedRectangle(cornerRadius: min(10, theme.cardRadius), style: .continuous)
                                                        .strokeBorder(selected ? Color.accentColor : Color.primary.opacity(0.14), lineWidth: selected ? 2.2 : 1)
                                                )
                                        }
                                        Text(theme.name)
                                            .font(.system(size: 11, weight: selected ? .bold : .medium))
                                            .foregroundColor(selected ? .accentColor : .primary)
                                            .lineLimit(1)
                                            .minimumScaleFactor(0.85)
                                    }
                                    .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    Divider()

                    // 2. Opacity & Duration (0.1s)
                    HStack(alignment: .top, spacing: 22) {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text(L("Background Opacity"))
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundColor(.secondary)
                                Spacer()
                                Text("\(Int(round(settings.opacity * 100)))%")
                                    .font(.system(size: 12.5, weight: .bold, design: .monospaced))
                            }
                            Slider(value: $settings.opacity, in: 0.30...1.00, step: 0.01)
                        }
                        .frame(maxWidth: .infinity)

                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text(L("Display Time"))
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundColor(.secondary)
                                Spacer()
                                Text(LF("%.1f s", settings.durationSeconds))
                                    .font(.system(size: 12.5, weight: .bold, design: .monospaced))
                            }
                            HStack(spacing: 6) {
                                Slider(value: $settings.durationSeconds, in: 0.5...5.0, step: 0.1)
                                Button("-0.1") {
                                    settings.durationSeconds = max(0.5, ((settings.durationSeconds - 0.1) * 10).rounded() / 10.0)
                                }
                                .controlSize(.small)
                                Button("+0.1") {
                                    settings.durationSeconds = min(5.0, ((settings.durationSeconds + 0.1) * 10).rounded() / 10.0)
                                }
                                .controlSize(.small)
                            }
                        }
                        .frame(maxWidth: .infinity)
                    }

                    Divider()

                    // 3. Position & X/Y Pixel Fine Tuning
                    VStack(alignment: .leading, spacing: 11) {
                        HStack {
                            Text(L("Position & Pixel Nudge"))
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(.secondary)
                            Spacer()
                            Picker("", selection: $settings.position) {
                                ForEach(HUDPosition.allCases) { pos in
                                    Text(pos.label).tag(pos)
                                }
                            }
                            .pickerStyle(.segmented)
                            .frame(width: 240)
                        }

                        // X offset row
                        HStack(spacing: 8) {
                            Text(L("X (←→)"))
                                .font(.system(size: 12, weight: .medium))
                                .frame(width: 56, alignment: .leading)
                            Slider(value: $settings.offsetX, in: SettingsStore.offsetXRange, step: 1)
                            Text("\(Int(round(settings.offsetX))) px")
                                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                                .frame(width: 60, alignment: .trailing)
                            HStack(spacing: 3) {
                                Button("-10") { settings.nudgeOffsetX(-10) }.controlSize(.small)
                                Button("-1") { settings.nudgeOffsetX(-1) }.controlSize(.small)
                                Button("+1") { settings.nudgeOffsetX(+1) }.controlSize(.small)
                                Button("+10") { settings.nudgeOffsetX(+10) }.controlSize(.small)
                                Button("0") { settings.offsetX = 0 }.controlSize(.small)
                            }
                        }

                        // Y offset row
                        HStack(spacing: 8) {
                            Text(L("Y (↑↓)"))
                                .font(.system(size: 12, weight: .medium))
                                .frame(width: 56, alignment: .leading)
                            Slider(value: $settings.offsetY, in: SettingsStore.offsetYRange, step: 1)
                            Text("\(Int(round(settings.offsetY))) px")
                                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                                .frame(width: 60, alignment: .trailing)
                            HStack(spacing: 3) {
                                Button("-10") { settings.nudgeOffsetY(-10) }.controlSize(.small)
                                Button("-1") { settings.nudgeOffsetY(-1) }.controlSize(.small)
                                Button("+1") { settings.nudgeOffsetY(+1) }.controlSize(.small)
                                Button("+10") { settings.nudgeOffsetY(+10) }.controlSize(.small)
                                Button("0") { settings.offsetY = 0 }.controlSize(.small)
                            }
                        }

                        Text(L("Tip: + moves X to the right and Y down."))
                            .font(.system(size: 11))
                            .foregroundColor(.secondary)
                    }

                    Divider()

                    // 4. 창 이름 표시: 여러 줄 고정 / 한 줄 흐르기
                    VStack(alignment: .leading, spacing: 11) {
                        HStack {
                            Text(L("Window Names"))
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(.secondary)
                            Spacer()
                            Picker("", selection: $settings.nameLayout) {
                                ForEach(HUDNameLayout.allCases) { m in
                                    Text(m.label).tag(m)
                                }
                            }
                            .pickerStyle(.segmented)
                            .frame(width: 240)
                        }
                        HStack(spacing: 8) {
                            Text(L("Max rows"))
                                .font(.system(size: 12, weight: .medium))
                                .frame(width: 70, alignment: .leading)
                            Picker("", selection: $settings.maxChipRows) {
                                ForEach(Array(SettingsStore.maxRowsRange), id: \.self) { n in
                                    Text(LF("%d rows", n)).tag(n)
                                }
                            }
                            .pickerStyle(.segmented)
                            .frame(width: 180)
                            .disabled(settings.nameLayout != .rows)
                            Spacer()
                        }
                        Text(settings.nameLayout == .rows
                             ? L("Many windows wrap onto fixed rows. Past the row limit the rest fold into a “+N more” chip.")
                             : L("Many windows scroll sideways on one line."))
                            .font(.system(size: 11))
                            .foregroundColor(.secondary)
                    }

                    Divider()

                    // 5. 데스크톱 이름(모니터별 목록, 한 번에 정하기)
                    DesktopNamesSection(settings: settings, model: spaceNames)
                }
                .padding(20)
            }

            Divider()

            // 4. Bottom Live Preview Stage
            VStack(spacing: 10) {
                HStack {
                    Text(L("Live Preview"))
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(.secondary)

                    HStack(spacing: 4) {
                        ForEach(1...SettingsPreviewModel.previewSpaceCount, id: \.self) { idx in
                            Button("\(idx)") {
                                preview.applySpace(idx)
                            }
                            .controlSize(.small)
                            .buttonStyle(.bordered)
                            .tint(preview.selectedSpace == idx ? .accentColor : .secondary)
                        }
                    }

                    Spacer()

                    Button(action: onTestLiveHUD) {
                        Label(L("Show on Screen"), systemImage: "macwindow")
                            .font(.system(size: 12, weight: .semibold))
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }

                ZStack {
                    // Rich wallpaper backdrop to showcase glass & opacity clearly
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [
                                    Color(red: 0.08, green: 0.14, blue: 0.30),
                                    Color(red: 0.24, green: 0.15, blue: 0.42),
                                    Color(red: 0.07, green: 0.24, blue: 0.36)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .overlay(
                            Circle()
                                .fill(Color(red: 0.30, green: 0.62, blue: 0.98).opacity(0.35))
                                .frame(width: 220, height: 220)
                                .blur(radius: 36)
                                .offset(x: -160, y: -30)
                        )
                        .overlay(
                            Circle()
                                .fill(Color(red: 0.85, green: 0.35, blue: 0.65).opacity(0.28))
                                .frame(width: 200, height: 200)
                                .blur(radius: 36)
                                .offset(x: 170, y: 30)
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
                        )

                    SpaceHUDCardBody(
                        vm: preview.previewVM,
                        theme: settings.theme,
                        cardOpacity: settings.opacity,
                        useLiveGlass: false,
                        nameLayout: settings.nameLayout,
                        maxRows: settings.maxChipRows
                    )
                    .scaleEffect(0.94)
                }
                // 4줄 카드(약 205 × 0.94)가 들어가는 고정 높이. 줄 수를 바꿔도 위 설정을 가리지 않는다.
                .frame(height: 214)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
            .background(Color(NSColor.windowBackgroundColor))
        }
        .frame(width: 660, height: height)
    }
}

final class SettingsWindowController {
    private var window: NSWindow?
    private let previewModel = SettingsPreviewModel()
    private let settings: SettingsStore
    private let spaceNames: SpaceNamesModel
    private let onShow: () -> Void
    private let onTestLiveHUD: () -> Void

    init(settings: SettingsStore, spaceNames: SpaceNamesModel, onShow: @escaping () -> Void, onTestLiveHUD: @escaping () -> Void) {
        self.settings = settings
        self.spaceNames = spaceNames
        self.onShow = onShow
        self.onTestLiveHUD = onTestLiveHUD
    }

    /// 열려 있을 때만 데스크톱 목록을 새로 채운다.
    var isVisible: Bool { window?.isVisible ?? false }

    private var hosting: NSHostingController<SettingsView>?

    /// 메뉴바·제목줄 몫으로 40pt를 남긴 창 높이.
    private static func fittingHeight() -> CGFloat {
        let visibleHeight = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame.height ?? SettingsView.preferredHeight
        return max(SettingsView.minHeight, min(SettingsView.preferredHeight, visibleHeight - 40))
    }

    private func makeRoot(height: CGFloat) -> SettingsView {
        SettingsView(settings: settings, preview: previewModel, spaceNames: spaceNames, onTestLiveHUD: onTestLiveHUD, height: height)
    }

    func show() {
        spaceNames.resetDrafts()
        onShow()
        if let existing = window, let hosting = hosting {
            // 다른(낮은) 화면에서 다시 열 수도 있으니 높이를 그때 화면에 맞춘다.
            let height = Self.fittingHeight()
            if abs(existing.contentLayoutRect.height - height) > 0.5 {
                hosting.rootView = makeRoot(height: height)
                existing.setContentSize(NSSize(width: 660, height: height))
                existing.center()
            }
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let height = Self.fittingHeight()
        let hosting = NSHostingController(rootView: makeRoot(height: height))
        self.hosting = hosting

        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 660, height: height),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        win.title = L("SpaceHUD Settings")
        win.contentViewController = hosting
        win.isReleasedWhenClosed = false
        win.center()
        win.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)

        self.window = win
    }
}
