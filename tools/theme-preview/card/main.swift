import AppKit
import SwiftUI

// 화면에 아무것도 띄우지 않고 HUD 카드를 PNG로 그린다.
let outDir = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "."
let hudOpacity = CommandLine.arguments.count > 2 ? Double(CommandLine.arguments[2])! : 0.94

// 실제 앱 아이콘은 색이 있으므로 견본 아이콘에도 색을 준다.
func sym(_ n: String, _ c: NSColor) -> NSImage? {
    NSImage(systemSymbolName: n, accessibilityDescription: nil)?
        .withSymbolConfiguration(NSImage.SymbolConfiguration(paletteColors: [c]))
}

func makeVM() -> HUDViewModel {
    let vm = HUDViewModel()
    vm.isVisible = true
    vm.chipsVisible = true
    vm.spaceIndex = 3
    vm.totalSpaces = 5
    vm.spaceTitle = HotStrings.desktop(3)
    vm.windows = [
        WindowItem(id: "a", pid: 1, appName: "Xcode", title: "MyApp — ContentView.swift", isFocused: true, icon: sym("hammer.fill", .systemBlue)),
        WindowItem(id: "b", pid: 2, appName: "Safari", title: L("Swift Documentation"), isFocused: false, icon: sym("safari", .systemBlue)),
        WindowItem(id: "c", pid: 3, appName: L("Notes"), title: L("Meeting Notes"), isFocused: false, icon: sym("note.text", .systemYellow)),
    ]
    return vm
}

struct Wallpaper: View {
    let light: Bool
    var body: some View {
        ZStack {
            if light {
                LinearGradient(colors: [Color(red: 0.96, green: 0.97, blue: 1.0), Color(red: 0.80, green: 0.88, blue: 0.97), Color(red: 0.98, green: 0.93, blue: 0.86)], startPoint: .topLeading, endPoint: .bottomTrailing)
                Circle().fill(Color.white).frame(width: 260).blur(radius: 30).offset(x: -150, y: -20)
            } else {
                LinearGradient(colors: [Color(red: 0.05, green: 0.06, blue: 0.12), Color(red: 0.14, green: 0.08, blue: 0.22), Color(red: 0.02, green: 0.10, blue: 0.14)], startPoint: .topLeading, endPoint: .bottomTrailing)
                Circle().fill(Color(red: 0.25, green: 0.30, blue: 0.65).opacity(0.5)).frame(width: 240).blur(radius: 40).offset(x: 170, y: 20)
            }
        }
    }
}

/// 실제 앱은 뒤 바탕을 흐리게 비추는 유리(NSVisualEffectView)다. ImageRenderer는 그걸 못 그리므로
/// 같은 자리에 바탕화면을 크게 흐린 사본 + 유리 기본색을 깔아 비슷하게 만든다.
struct GlassStandIn: View {
    let light: Bool
    let theme: HUDTheme
    let opacity: Double
    var body: some View {
        ZStack {
            Wallpaper(light: light).blur(radius: 30)
            (theme.isLight ? Color(white: 0.96) : Color(white: 0.12)).opacity(0.72 * max(0.15, opacity))
        }
        .clipShape(RoundedRectangle(cornerRadius: theme.cardRadius, style: .continuous))
    }
}

struct Tile: View {
    let theme: HUDTheme
    let light: Bool
    let vm: HUDViewModel
    var body: some View {
        ZStack {
            Wallpaper(light: light)
            SpaceHUDCardBody(vm: vm, theme: theme, cardOpacity: hudOpacity, useLiveGlass: false)
                .background(GlassStandIn(light: light, theme: theme, opacity: hudOpacity).padding(0))
        }
        .frame(width: 580, height: 190)
        .clipped()
    }
}

struct Labeled: View {
    let theme: HUDTheme
    let vm: HUDViewModel
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(theme.name + (HUDTheme.allCases.firstIndex(of: theme)! >= 5 ? "  · 새 테마" : ""))
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(Color(white: 0.15))
            HStack(spacing: 10) {
                Tile(theme: theme, light: true, vm: vm)
                Tile(theme: theme, light: false, vm: vm)
            }
        }
    }
}

@MainActor
func save<V: View>(_ view: V, _ name: String) {
    let r = ImageRenderer(content: view)
    r.scale = 2
    guard let img = r.nsImage, let tiff = img.tiffRepresentation,
          let rep = NSBitmapImageRep(data: tiff),
          let png = rep.representation(using: .png, properties: [:]) else {
        print("FAILED", name); return
    }
    try! png.write(to: URL(fileURLWithPath: outDir).appendingPathComponent(name))
    print("wrote", name)
}

@MainActor
func run() {
    let vm = makeVM()
    let pct = Int((hudOpacity * 100).rounded())
    for (i, t) in HUDTheme.allCases.enumerated() {
        let n = String(format: "%02d", i + 1)
        save(Tile(theme: t, light: true, vm: vm), "\(n) \(t.name) 밝은 바탕 \(pct).png")
        save(Tile(theme: t, light: false, vm: vm), "\(n) \(t.name) 어두운 바탕 \(pct).png")
    }
    let sheet = VStack(alignment: .leading, spacing: 18) {
        Text("SpaceHUD 테마 비교 · 배경 투명도 \(pct)% · 왼쪽 밝은 바탕화면, 오른쪽 어두운 바탕화면")
            .font(.system(size: 20, weight: .bold)).foregroundColor(Color(white: 0.1))
        ForEach(HUDTheme.allCases) { t in Labeled(theme: t, vm: vm) }
    }
    .padding(28)
    .background(Color(white: 0.97))
    save(sheet, "00 비교 전체 \(pct).png")
}

_ = NSApplication.shared
MainActor.assumeIsolated { run() }
