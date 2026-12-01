import AppKit
import SwiftUI

final class HUDViewModel: ObservableObject {
    @Published var isVisible: Bool = false
    @Published var chipsVisible: Bool = false
    @Published var spaceIndex: Int = 1
    @Published var totalSpaces: Int = 1
    @Published var spaceTitle: String = HotStrings.desktop(1)
    @Published var windows: [WindowItem] = []

    // Flow marquee state managed directly on main thread
    @Published var containerWidth: CGFloat = 454
    @Published var contentWidth: CGFloat = 0
    @Published var scrollOffset: CGFloat = 0

    private var scrollTask: DispatchWorkItem?

    func resetFlow() {
        scrollTask?.cancel()
        scrollOffset = 0
    }

    func updateWidths(container: CGFloat? = nil, content: CGFloat? = nil) {
        if let c = container, abs(c - containerWidth) > 0.5 {
            containerWidth = c
        }
        if let w = content, abs(w - contentWidth) > 0.5 {
            contentWidth = w
        }
        scheduleFlow()
    }

    func scheduleFlow() {
        scrollTask?.cancel()
        scrollOffset = 0

        let overflow = contentWidth - containerWidth
        guard overflow > 8 else { return }

        let task = DispatchWorkItem { [weak self] in
            guard let self = self, self.isVisible else { return }
            let currentOverflow = self.contentWidth - self.containerWidth
            guard currentOverflow > 8 else { return }
            let duration = max(1.5, min(5.5, Double(currentOverflow) / 76.0))
            withAnimation(.linear(duration: duration)) {
                self.scrollOffset = -(currentOverflow + 14)
            }
        }
        scrollTask = task
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.22, execute: task)
    }
}

struct VisualEffectGlass: NSViewRepresentable {
    let isLight: Bool

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = isLight ? .popover : .hudWindow
        view.blendingMode = .behindWindow
        view.state = .active
        view.appearance = NSAppearance(named: isLight ? .aqua : .darkAqua)
        view.wantsLayer = true
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = isLight ? .popover : .hudWindow
        nsView.appearance = NSAppearance(named: isLight ? .aqua : .darkAqua)
        nsView.state = .active
    }
}

private struct WidthPreferenceKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

struct WindowChipView: View {
    let item: WindowItem
    let index: Int
    let visible: Bool
    let theme: HUDTheme
    /// 여러 줄 모드에서 칩 하나가 한 줄보다 넓을 때만 준다(제목 끝을 …로 줄임).
    var clampWidth: CGFloat? = nil
    /// 여러 줄 모드: 26자 고정 컷 대신 칩 폭(clampWidth)에 맞춰 픽셀 단위로 말줄임한다.
    var fullTitle: Bool = false

    private var shortTitle: String { fullTitle ? item.title : HUDChipMetrics.shortTitle(item.title) }

    var body: some View {
        HStack(spacing: 6) {
            if let icon = item.icon {
                Image(nsImage: icon)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 16, height: 16)
                    .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
            } else {
                RoundedRectangle(cornerRadius: min(4, theme.chipRadius), style: .continuous)
                    .fill(theme.isLight ? Color.black.opacity(0.12) : Color.white.opacity(0.2))
                    .frame(width: 16, height: 16)
            }

            Text(item.appName)
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(theme.chipAppText)
                .lineLimit(1)
                .layoutPriority(1)

            if !shortTitle.isEmpty {
                Text(shortTitle)
                    .font(.system(size: 11.5, weight: .regular))
                    .foregroundColor(theme.chipTitleText)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        }
        .frame(width: clampWidth.map { max(0, $0 - 20) }, alignment: .leading)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: theme.chipRadius, style: .continuous)
                .fill(item.isFocused ? theme.chipFocusedFill : theme.chipFill)
        )
        .overlay(
            RoundedRectangle(cornerRadius: theme.chipRadius, style: .continuous)
                .strokeBorder(
                    item.isFocused ? theme.chipFocusedBorder : theme.chipBorder,
                    lineWidth: 1
                )
        )
        .fixedSize(horizontal: clampWidth == nil, vertical: true)
        .opacity(visible ? 1 : 0)
        .offset(x: visible ? 0 : 6)
        .animation(
            visible
                ? .spring(response: 0.16, dampingFraction: 0.88).delay(Double(min(index, 6)) * 0.010)
                : .none,
            value: visible
        )
    }
}

/// 창 이름 칩의 크기 값과 여러 줄 배치 계산. 칩 모양(WindowChipView)과 같은 숫자를 쓴다.
enum HUDChipMetrics {
    static let cardWidth: CGFloat = 490
    static let cardHPadding: CGFloat = 18
    /// 칩 줄이 쓸 수 있는 폭(카드 폭 - 좌우 여백)
    static var barWidth: CGFloat { cardWidth - cardHPadding * 2 }
    static let chipSpacing: CGFloat = 8
    static let rowSpacing: CGFloat = 6
    /// 도트는 최대 16개. 스페이스가 16개를 넘으면(전체화면 앱 포함) 현재 번호가 들어가는 16칸을 보인다.
    static let maxDots = 16
    static func dotRange(index: Int, total: Int) -> ClosedRange<Int> {
        let count = max(total, 1)
        guard count > maxDots else { return 1...count }
        let first = min(max(1, index - maxDots + 1), count - maxDots + 1)
        return first...(first + maxDots - 1)
    }

    /// 칩 높이: 위아래 여백 6+6 + 아이콘 16
    static let rowHeight: CGFloat = 28
    /// 한 줄 흐르기 칸 높이(기존 값)
    static let marqueeHeight: CGFloat = 32

    static func shortTitle(_ title: String) -> String {
        guard !title.isEmpty else { return "" }
        if title.count > 26 { return String(title.prefix(25)) + "…" }
        return title
    }

    private static let appFont = NSFont.systemFont(ofSize: 12, weight: .semibold)
    private static let titleFont = NSFont.systemFont(ofSize: 11.5, weight: .regular)

    /// Measured widths, so the rows layout does not re-measure every title each time the HUD shows or hides.
    private static var widthCache: [String: CGFloat] = [:]
    private static let widthLock = NSLock()

    private static func textWidth(_ s: String, _ font: NSFont) -> CGFloat {
        guard !s.isEmpty else { return 0 }
        let key = "\(font.pointSize)|\(font === appFont ? "a" : "t")|\(s)"
        widthLock.lock()
        defer { widthLock.unlock() }
        if let w = widthCache[key] { return w }
        let w = ceil((s as NSString).size(withAttributes: [.font: font]).width)
        if widthCache.count > 1000 { widthCache.removeAll() }
        widthCache[key] = w
        return w
    }

    /// 칩 하나의 폭 어림값: 좌우 여백 10+10, 아이콘 16, 간격 6, 앱 이름, (간격 6 + 제목)
    static func chipWidth(_ item: WindowItem, fullTitle: Bool = false) -> CGFloat {
        var w: CGFloat = 20 + 16 + 6 + textWidth(item.appName, appFont)
        let t = fullTitle ? item.title : shortTitle(item.title)
        if !t.isEmpty { w += 6 + textWidth(t, titleFont) }
        return w + 1
    }

    /// 여러 줄 모드 칩 하나의 최대 폭. 창이 1개면 한 줄 전체, 아니면 한 줄의 절반(두 칩이 나란히 들어가게).
    /// pack()이 쓰는 폭(available - 2)과 같은 기준으로 잰다.
    static func maxChipWidth(count: Int, available: CGFloat) -> CGFloat {
        let avail = available - 2
        return count <= 1 ? avail : floor((avail - chipSpacing) / 2)
    }

    static func moreLabel(_ hidden: Int) -> String { HotStrings.more(hidden) }

    static func moreChipWidth(_ hidden: Int) -> CGFloat {
        20 + textWidth(moreLabel(hidden), appFont) + 1
    }

    /// 칩 순서를 그대로 두고 줄마다 채운다. maxRows를 넘으면 마지막 줄 끝에 '+N개' 칩 자리를 만든다.
    /// 반환: 줄마다 칩 번호, 숨긴 칩 수(0이면 '+N개' 없음)
    static func pack(widths: [CGFloat], available: CGFloat, maxRows: Int) -> (rows: [[Int]], hidden: Int) {
        let maxRows = max(1, maxRows)
        let avail = available - 2   // 글꼴 어림 오차 여유
        var rows: [[Int]] = []
        var cur: [Int] = []
        var curW: CGFloat = 0
        for (i, raw) in widths.enumerated() {
            let w = min(raw, avail)
            let need = cur.isEmpty ? w : curW + chipSpacing + w
            if !cur.isEmpty && need > avail {
                rows.append(cur)
                cur = [i]; curW = w
            } else {
                cur.append(i); curW = need
            }
        }
        if !cur.isEmpty { rows.append(cur) }
        guard rows.count > maxRows else { return (rows, 0) }

        var kept = Array(rows.prefix(maxRows))
        var hidden = widths.count - kept.flatMap { $0 }.count
        var last = kept[maxRows - 1]
        func lastWidth(_ r: [Int]) -> CGFloat {
            r.enumerated().reduce(0) { acc, e in acc + (e.offset == 0 ? 0 : chipSpacing) + min(widths[e.element], avail) }
        }
        while !last.isEmpty && lastWidth(last) + chipSpacing + moreChipWidth(hidden) > avail {
            last.removeLast()
            hidden += 1
        }
        kept[maxRows - 1] = last
        return (kept, hidden)
    }

    /// 칩 칸 높이(줄 수에 따라)
    static func barHeight(rows: Int) -> CGFloat {
        let n = max(1, rows)
        return CGFloat(n) * rowHeight + CGFloat(n - 1) * rowSpacing
    }
}

private struct EmptyWindowsChip: View {
    let theme: HUDTheme
    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "sparkles")
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(theme.secondaryText)
            Text(HotStrings.noWindows)
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(theme.secondaryText)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: theme.chipRadius, style: .continuous)
                .fill(theme.chipFill)
        )
    }
}

/// '+N개' 칩: 다 못 보인 창 수. 일반 칩과 같은 테두리·모서리, 글자는 보조색.
private struct MoreChipView: View {
    let hidden: Int
    let index: Int
    let visible: Bool
    let theme: HUDTheme

    var body: some View {
        Text(HUDChipMetrics.moreLabel(hidden))
            .font(.system(size: 12, weight: .semibold))
            .foregroundColor(theme.secondaryText)
            .lineLimit(1)
            .frame(height: 16)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: theme.chipRadius, style: .continuous)
                    .fill(theme.chipFill)
            )
            .overlay(
                RoundedRectangle(cornerRadius: theme.chipRadius, style: .continuous)
                    .strokeBorder(theme.chipBorder, style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
            )
            .fixedSize()
            .opacity(visible ? 1 : 0)
            .offset(x: visible ? 0 : 6)
            .animation(
                visible
                    ? .spring(response: 0.16, dampingFraction: 0.88).delay(Double(min(index, 6)) * 0.010)
                    : .none,
                value: visible
            )
    }
}

/// 창 이름 여러 줄 고정: 흐르지 않고 최대 maxRows 줄로 감싼다. 넘치면 마지막에 '+N개'.
struct WindowRowsBar: View {
    @ObservedObject var vm: HUDViewModel
    let theme: HUDTheme
    let maxRows: Int

    var body: some View {
        let avail = HUDChipMetrics.barWidth
        let cap = HUDChipMetrics.maxChipWidth(count: vm.windows.count, available: avail)
        let natural = vm.windows.map { HUDChipMetrics.chipWidth($0, fullTitle: true) }
        let widths = natural.map { min($0, cap) }
        let packed = HUDChipMetrics.pack(widths: widths, available: avail, maxRows: maxRows)

        VStack(alignment: .leading, spacing: HUDChipMetrics.rowSpacing) {
            if vm.windows.isEmpty {
                EmptyWindowsChip(theme: theme)
                    .frame(height: HUDChipMetrics.rowHeight)
            } else {
                ForEach(Array(packed.rows.enumerated()), id: \.offset) { rowIdx, row in
                    HStack(spacing: HUDChipMetrics.chipSpacing) {
                        ForEach(row, id: \.self) { i in
                            WindowChipView(
                                item: vm.windows[i],
                                index: i,
                                visible: vm.chipsVisible,
                                theme: theme,
                                clampWidth: natural[i] > cap ? cap : nil,
                                fullTitle: true
                            )
                        }
                        if rowIdx == packed.rows.count - 1 && packed.hidden > 0 {
                            MoreChipView(hidden: packed.hidden, index: row.count + rowIdx, visible: vm.chipsVisible, theme: theme)
                        }
                    }
                    .frame(height: HUDChipMetrics.rowHeight)
                }
            }
        }
        .frame(width: avail, alignment: .leading)
    }
}

struct WindowFlowBar: View {
    @ObservedObject var vm: HUDViewModel
    let theme: HUDTheme

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                HStack(spacing: 8) {
                    if vm.windows.isEmpty {
                        EmptyWindowsChip(theme: theme)
                    } else {
                        ForEach(Array(vm.windows.enumerated()), id: \.element.id) { idx, win in
                            WindowChipView(item: win, index: idx, visible: vm.chipsVisible, theme: theme)
                        }
                    }
                }
                .background(
                    GeometryReader { contentGeo in
                        Color.clear
                            .preference(key: WidthPreferenceKey.self, value: contentGeo.size.width)
                    }
                )
                .offset(x: vm.scrollOffset)
            }
            .frame(width: geo.size.width, height: HUDChipMetrics.marqueeHeight, alignment: .leading)
            .clipped()
            .mask(
                HStack(spacing: 0) {
                    LinearGradient(
                        colors: [.clear, .black],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                    .frame(width: vm.scrollOffset < -2 ? 16 : 0)

                    Rectangle().fill(.black)

                    LinearGradient(
                        colors: [.black, .clear],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                    .frame(width: vm.contentWidth > vm.containerWidth + 2 ? 26 : 0)
                }
            )
            .onAppear {
                vm.updateWidths(container: geo.size.width)
            }
            .onChange(of: geo.size.width) { _, newW in
                vm.updateWidths(container: newW)
            }
            .onPreferenceChange(WidthPreferenceKey.self) { newW in
                vm.updateWidths(content: newW)
            }
        }
        .frame(height: HUDChipMetrics.marqueeHeight)
    }
}

/// Shared card visual used by both the live Overlay HUD and the Settings live preview!
struct SpaceHUDCardBody: View {
    @ObservedObject var vm: HUDViewModel
    let theme: HUDTheme
    let cardOpacity: Double
    let useLiveGlass: Bool
    var nameLayout: HUDNameLayout = .rows
    var maxRows: Int = 3

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            // Header: Number badge + Title/Count + Space dots
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: theme.badgeRadius, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: theme.badgeGradient,
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: theme.badgeRadius, style: .continuous)
                                .strokeBorder(theme.badgeStroke, lineWidth: 0.75)
                        )
                        .shadow(color: theme.badgeGlow, radius: 8, y: 3)

                    Text("\(vm.spaceIndex)")
                        .font(.system(size: 18, weight: .heavy, design: theme.numberDesign))
                        .foregroundColor(theme.badgeTextColor)
                        .contentTransition(.numericText())
                }
                .frame(width: 36, height: 36)

                VStack(alignment: .leading, spacing: 1.5) {
                    Text(vm.spaceTitle)
                        .font(.system(size: 15.5, weight: .bold, design: theme.titleDesign))
                        .foregroundColor(theme.primaryText)
                        .lineLimit(1)

                    Text(vm.windows.isEmpty ? HotStrings.noWindows : HotStrings.windowCount(vm.windows.count))
                        .font(.system(size: 11.5, weight: .medium, design: theme.titleDesign))
                        .foregroundColor(theme.secondaryText)
                }

                Spacer(minLength: 8)

                // Space Dots Indicator
                HStack(spacing: 5) {
                    ForEach(HUDChipMetrics.dotRange(index: vm.spaceIndex, total: vm.totalSpaces), id: \.self) { idx in
                        let active = (idx == vm.spaceIndex)
                        Capsule(style: .continuous)
                            .fill(active ? theme.dotActive : theme.dotInactive)
                            .frame(width: active ? 22 : 6, height: 6)
                            .shadow(
                                color: (active && theme.dotGlow) ? theme.dotActive.opacity(theme.isLight ? 0.25 : 0.55) : .clear,
                                radius: 5
                            )
                            .animation(.spring(response: 0.30, dampingFraction: 0.78), value: vm.spaceIndex)
                    }
                }
            }

            // Bottom: Window names — 여러 줄 고정(기본) 또는 한 줄 흐르기
            switch nameLayout {
            case .rows:
                WindowRowsBar(vm: vm, theme: theme, maxRows: maxRows)
            case .marquee:
                WindowFlowBar(vm: vm, theme: theme)
            }
        }
        .padding(.horizontal, HUDChipMetrics.cardHPadding)
        .padding(.vertical, 14)
        .frame(width: HUDChipMetrics.cardWidth)
        .background(
            ZStack {
                if useLiveGlass {
                    VisualEffectGlass(isLight: theme.isLight)
                        .opacity(max(0.15, cardOpacity))
                } else {
                    Rectangle().fill(.ultraThinMaterial)
                        .environment(\.colorScheme, theme.isLight ? .light : .dark)
                        .opacity(max(0.20, cardOpacity))
                }
                theme.cardTint.opacity(cardOpacity)
            }
            .clipShape(RoundedRectangle(cornerRadius: theme.cardRadius, style: .continuous))
        )
        .overlay(
            RoundedRectangle(cornerRadius: theme.cardRadius, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: theme.borderColors,
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1
                )
                .opacity(max(0.35, cardOpacity))
        )
        .shadow(
            color: Color.black.opacity((theme.isLight ? 0.20 : 0.46) * max(0.35, cardOpacity) * theme.shadowScale),
            radius: 24, x: 0, y: 12
        )
        .shadow(
            color: Color.black.opacity((theme.isLight ? 0.08 : 0.18) * max(0.35, cardOpacity) * theme.shadowScale),
            radius: 5, x: 0, y: 2
        )
    }
}

struct SpaceHUDCardView: View {
    @ObservedObject var vm: HUDViewModel
    @ObservedObject var settings: SettingsStore

    private var yHiddenOffset: CGFloat {
        switch settings.position {
        case .top: return -14
        case .center: return 8
        case .bottom: return 14
        }
    }

    var body: some View {
        SpaceHUDCardBody(
            vm: vm,
            theme: settings.theme,
            cardOpacity: settings.opacity,
            useLiveGlass: true,
            nameLayout: settings.nameLayout,
            maxRows: settings.maxChipRows
        )
        .scaleEffect(vm.isVisible ? 1.0 : 0.95)
        .offset(y: vm.isVisible ? 0 : yHiddenOffset)
        .opacity(vm.isVisible ? 1.0 : 0.0)
        .animation(
            vm.isVisible
                ? .spring(response: 0.15, dampingFraction: 0.88)
                : .easeOut(duration: 0.18),
            value: vm.isVisible
        )
        .padding(34)
        // 패널은 최대 줄 수만큼 높게 잡혀 있다. 카드를 위치 기준 쪽 끝에 붙여서
        // 줄 수가 바뀌어도 상단 중앙은 윗변, 하단 중앙은 아랫변, 화면 중앙은 가운데가 그대로다.
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: panelAlignment)
    }

    private var panelAlignment: Alignment {
        switch settings.position {
        case .top: return .top
        case .center: return .center
        case .bottom: return .bottom
        }
    }
}
