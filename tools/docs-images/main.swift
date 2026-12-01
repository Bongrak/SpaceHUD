import AppKit
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

// README images, drawn off screen (no window is shown, no desktop is switched).
// Usage: docs-images <output folder>   → themes.png, rows.png, switch.gif
// Strings follow SPACEHUD_LPROJ (make.sh renders English). Sample apps and titles are generic macOS ones.
let outDir = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : ".")

func sym(_ n: String, _ c: NSColor) -> NSImage? {
    NSImage(systemSymbolName: n, accessibilityDescription: nil)?
        .withSymbolConfiguration(NSImage.SymbolConfiguration(paletteColors: [c]))
}

func item(_ i: Int, _ app: String, _ title: String, _ symbol: String, _ c: NSColor) -> WindowItem {
    WindowItem(id: "w\(i)", pid: pid_t(i + 1), appName: app, title: title, isFocused: i == 0, icon: sym(symbol, c))
}

/// Desktops of the switch demo: (windows on the fake desktop, HUD chips)
let desktops: [[WindowItem]] = [
    [item(0, "Safari", L("Swift Documentation"), "safari", .systemBlue),
     item(1, L("Notes"), L("Shopping List"), "note.text", .systemYellow),
     item(2, "Finder", L("Downloads"), "folder.fill", .systemBlue)],
    [item(0, "Xcode", "MyApp — ContentView.swift", "hammer.fill", .systemBlue),
     item(1, L("Terminal"), "zsh", "terminal.fill", .systemGray)],
    [item(0, L("Mail"), L("Inbox"), "envelope.fill", .systemBlue),
     item(1, L("Calendar"), L("December"), "calendar", .systemRed),
     item(2, L("Messages"), "", "message.fill", .systemGreen),
     item(3, L("Music"), "", "music.note", .systemPink)],
]

let many: [WindowItem] = [
    item(0, "Finder", L("Downloads"), "folder.fill", .systemBlue),
    item(1, "Safari", L("Swift Documentation"), "safari", .systemBlue),
    item(2, "Xcode", "MyApp — ContentView.swift", "hammer.fill", .systemBlue),
    item(3, L("Terminal"), "zsh", "terminal.fill", .systemGray),
    item(4, L("Notes"), L("Meeting Notes"), "note.text", .systemYellow),
    item(5, L("Mail"), L("Inbox"), "envelope.fill", .systemBlue),
    item(6, L("Calendar"), L("December"), "calendar", .systemRed),
    item(7, L("Music"), "", "music.note", .systemPink),
    item(8, L("Reminders"), "", "checklist", .systemOrange),
    item(9, L("Photos"), L("Library"), "photo.on.rectangle", .systemTeal),
    item(10, L("Preview"), L("Screenshot.png"), "photo", .systemCyan),
    item(11, L("Messages"), "", "message.fill", .systemGreen),
    item(12, "Numbers", L("Budget"), "tablecells", .systemGreen),
    item(13, "Pages", L("Report"), "doc.richtext", .systemOrange),
    item(14, "Keynote", L("Report"), "play.rectangle.fill", .systemBlue),
]

func vm(index: Int, total: Int, windows: [WindowItem]) -> HUDViewModel {
    let v = HUDViewModel()
    v.isVisible = true
    v.chipsVisible = true
    v.spaceIndex = index
    v.totalSpaces = total
    v.spaceTitle = HotStrings.desktop(index)
    v.windows = windows
    return v
}

struct Wallpaper: View {
    var light = false
    var body: some View {
        if light {
            LinearGradient(colors: [Color(red: 0.93, green: 0.95, blue: 1.0), Color(red: 0.78, green: 0.86, blue: 0.97), Color(red: 0.98, green: 0.92, blue: 0.85)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
        } else {
            LinearGradient(colors: [Color(red: 0.08, green: 0.14, blue: 0.30), Color(red: 0.24, green: 0.15, blue: 0.42), Color(red: 0.07, green: 0.24, blue: 0.36)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
        }
    }
}

/// The real HUD is a blur-behind glass panel. ImageRenderer cannot draw that, so a blurred wallpaper copy stands in.
struct Card: View {
    @ObservedObject var model: HUDViewModel
    let theme: HUDTheme
    var light = false
    var layout: HUDNameLayout = .rows
    var maxRows = 3
    var body: some View {
        SpaceHUDCardBody(vm: model, theme: theme, cardOpacity: 0.94, useLiveGlass: false, nameLayout: layout, maxRows: maxRows)
            .background(
                ZStack {
                    Wallpaper(light: light).blur(radius: 30)
                    (theme.isLight ? Color(white: 0.96) : Color(white: 0.12)).opacity(0.68)
                }
                .clipShape(RoundedRectangle(cornerRadius: theme.cardRadius, style: .continuous))
            )
    }
}

@MainActor
func cgImage<V: View>(_ view: V, scale: CGFloat) -> CGImage {
    let r = ImageRenderer(content: view)
    r.scale = scale
    return r.cgImage!
}

@MainActor
func savePNG<V: View>(_ view: V, _ name: String, scale: CGFloat = 2) {
    let img = cgImage(view, scale: scale)
    let url = outDir.appendingPathComponent(name)
    let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(dest, img, nil)
    CGImageDestinationFinalize(dest)
    print("wrote", url.path)
}

// MARK: - themes.png: all 12 themes, 3 columns

@MainActor
func themes() {
    let sample = vm(index: 3, total: 5, windows: desktops[0])
    let cols = 3
    let all = HUDTheme.allCases
    let sheet = VStack(alignment: .leading, spacing: 18) {
        ForEach(0..<(all.count + cols - 1) / cols, id: \.self) { r in
            HStack(alignment: .top, spacing: 18) {
                ForEach(all[(r * cols)..<min(all.count, r * cols + cols)]) { t in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(t.name).font(.system(size: 15, weight: .semibold)).foregroundColor(.white.opacity(0.92))
                        Card(model: sample, theme: t)
                    }
                }
            }
        }
    }
    .padding(28)
    .background(Wallpaper())
    savePNG(sheet, "themes.png", scale: 1.25)   // 12 cards: keep the file small
}

// MARK: - rows.png: fixed rows with 4, 9 and 15 windows (+N more)

@MainActor
func rows() {
    let sets = [4, 9, 15].map { vm(index: 2, total: 6, windows: Array(many.prefix($0))) }
    let sheet = VStack(alignment: .leading, spacing: 18) {
        ForEach(0..<sets.count, id: \.self) { i in
            Card(model: sets[i], theme: .midnight)
        }
    }
    .padding(28)
    .background(Wallpaper())
    savePNG(sheet, "rows.png")
}

// MARK: - switch.gif: desktop 1 → 2 → 3, the HUD appears as the slide starts

struct FakeWindow: View {
    let w: WindowItem
    let size: CGSize
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                ForEach([Color.red, .yellow, .green], id: \.self) { c in Circle().fill(c.opacity(0.85)).frame(width: 9, height: 9) }
                Spacer()
                Text(w.title.isEmpty ? w.appName : "\(w.appName) — \(w.title)")
                    .font(.system(size: 11, weight: .medium)).foregroundColor(Color(white: 0.3)).lineLimit(1)
                Spacer()
            }
            .padding(.horizontal, 10)
            .frame(height: 24)
            .background(Color(white: 0.92))
            ZStack {
                Color(white: 0.985)
                if let icon = w.icon {
                    Image(nsImage: icon).resizable().scaledToFit().frame(width: 34, height: 34).opacity(0.35)
                }
            }
        }
        .frame(width: size.width, height: size.height)
        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        .shadow(color: .black.opacity(0.35), radius: 10, y: 5)
    }
}

let screen = CGSize(width: 760, height: 420)

/// Window frames per desktop (x, y, w, h), all generic.
let layouts: [[CGRect]] = [
    [CGRect(x: 60, y: 170, width: 330, height: 200), CGRect(x: 420, y: 190, width: 280, height: 190), CGRect(x: 250, y: 230, width: 260, height: 160)],
    [CGRect(x: 50, y: 160, width: 420, height: 230), CGRect(x: 440, y: 200, width: 270, height: 180)],
    [CGRect(x: 40, y: 175, width: 300, height: 190), CGRect(x: 360, y: 165, width: 340, height: 200), CGRect(x: 120, y: 260, width: 220, height: 130), CGRect(x: 520, y: 290, width: 200, height: 110)],
]

struct DesktopView: View {
    let index: Int
    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            ForEach(Array(desktops[index].enumerated().reversed()), id: \.offset) { i, w in
                let f = layouts[index][i]
                FakeWindow(w: w, size: f.size).offset(x: f.minX, y: f.minY)
            }
        }
        .frame(width: screen.width, height: screen.height)
    }
}

struct SwitchFrame: View {
    /// position of the strip in desktops (0 = desktop 1, 0.5 = halfway to desktop 2)
    let position: CGFloat
    let hud: HUDViewModel?
    let hudOpacity: Double
    var body: some View {
        ZStack(alignment: .top) {
            Wallpaper()
            HStack(spacing: 0) { ForEach(0..<desktops.count, id: \.self) { DesktopView(index: $0) } }
                .frame(width: screen.width, alignment: .leading)
                .offset(x: -position * screen.width)
            // menu bar
            HStack {
                Image(systemName: "applelogo").font(.system(size: 12, weight: .semibold))
                Spacer()
                Text("\(Int(position.rounded()) + 1)")
                    .font(.system(size: 10.5, weight: .bold).monospacedDigit())
                    .frame(width: 17, height: 14)
                    .overlay(RoundedRectangle(cornerRadius: 3.5).stroke(lineWidth: 1.2))
            }
            .foregroundColor(.white.opacity(0.9))
            .padding(.horizontal, 14)
            .frame(height: 24)
            .background(Color.black.opacity(0.25))
            if let hud = hud {
                Card(model: hud, theme: .midnight).scaleEffect(0.92).padding(.top, 30).opacity(hudOpacity)
            }
        }
        .frame(width: screen.width, height: screen.height)
        .clipped()
    }
}

@MainActor
func switchGIF() {
    let huds = desktops.enumerated().map { vm(index: $0.offset + 1, total: desktops.count, windows: $0.element) }
    var frames: [(CGImage, Double)] = []
    func add(_ pos: CGFloat, _ hud: Int?, _ opacity: Double = 1, _ delay: Double) {
        frames.append((cgImage(SwitchFrame(position: pos, hud: hud.map { huds[$0] }, hudOpacity: opacity), scale: 1), delay))
    }
    let slide = 8   // frames of the 0.35 s slide
    func ease(_ t: CGFloat) -> CGFloat { t < 0.5 ? 2 * t * t : 1 - pow(-2 * t + 2, 2) / 2 }
    add(0, nil, 1, 1.0)
    for step in 0..<2 {
        // the HUD shows the new number on the first slide frame (0 ms), not after the slide
        for f in 1...slide { add(CGFloat(step) + ease(CGFloat(f) / CGFloat(slide)), step + 1, 1, 0.045) }
        add(CGFloat(step + 1), step + 1, 1, 1.4)
        for f in 1...4 { add(CGFloat(step + 1), step + 1, 1 - Double(f) / 4, 0.05) }
        add(CGFloat(step + 1), nil, 1, 0.6)
    }
    // back to desktop 1 so the loop is seamless
    for f in 1...(slide + 2) { add(2 - 2 * ease(CGFloat(f) / CGFloat(slide + 2)), 0, 1, 0.045) }
    add(0, 0, 1, 1.2)
    for f in 1...4 { add(0, 0, 1 - Double(f) / 4, 0.05) }

    let url = outDir.appendingPathComponent("switch.gif")
    let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.gif.identifier as CFString, frames.count, nil)!
    CGImageDestinationSetProperties(dest, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
    for (img, delay) in frames {
        CGImageDestinationAddImage(dest, img, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: delay]] as CFDictionary)
    }
    CGImageDestinationFinalize(dest)
    print("wrote", url.path, "(\(frames.count) frames)")
}

_ = NSApplication.shared
NSApplication.shared.setActivationPolicy(.prohibited)
MainActor.assumeIsolated {
    themes()
    rows()
    switchGIF()
}
