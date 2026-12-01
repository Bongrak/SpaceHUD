import AppKit
import SwiftUI

// 창 이름 여러 줄 고정을 화면에 띄우지 않고 PNG로 그린다.
// 테마 12종 × 창 1·4·9·15개 비교 한 장 + 한 줄 흐르기(예전 방식) 9개 대조.
// 사용: rows <출력 폴더> [최대 줄 수=3]
let outDir = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "."
let maxRows = CommandLine.arguments.count > 2 ? Int(CommandLine.arguments[2])! : 3
let counts = [1, 4, 9, 15]

func sym(_ n: String, _ c: NSColor) -> NSImage? {
    NSImage(systemSymbolName: n, accessibilityDescription: nil)?
        .withSymbolConfiguration(NSImage.SymbolConfiguration(paletteColors: [c]))
}

// 흔한 앱과 제목(긴 제목 섞음). 순서 그대로 앞에서부터 n개. 앱·제목은 SPACEHUD_LPROJ 언어를 따른다.
let sample: [(String, String, String, NSColor)] = [
    ("Finder", L("Downloads"), "folder.fill", .systemBlue),
    ("Finder", L("Applications"), "folder.fill", .systemBlue),
    ("Safari", L("Swift Documentation"), "safari", .systemBlue),
    ("Xcode", "MyApp — ContentView.swift", "hammer.fill", .systemBlue),
    (L("Terminal"), "zsh", "terminal.fill", .systemGray),
    (L("Notes"), L("Meeting Notes"), "note.text", .systemYellow),
    (L("Mail"), L("Inbox"), "envelope.fill", .systemBlue),
    (L("Calendar"), L("December"), "calendar", .systemRed),
    (L("Music"), "", "music.note", .systemPink),
    (L("Reminders"), "", "checklist", .systemOrange),
    (L("Photos"), L("Library"), "photo.on.rectangle", .systemTeal),
    (L("Preview"), L("Screenshot.png"), "photo", .systemCyan),
    (L("Messages"), "", "message.fill", .systemGreen),
    ("Numbers", L("Budget"), "tablecells", .systemGreen),
    ("Pages", L("Report"), "doc.richtext", .systemOrange),
]

func makeVM(_ n: Int) -> HUDViewModel {
    let vm = HUDViewModel()
    vm.isVisible = true
    vm.chipsVisible = true
    vm.spaceIndex = 1
    vm.totalSpaces = 6
    vm.spaceTitle = HotStrings.desktop(1)
    vm.windows = sample.prefix(n).enumerated().map { i, s in
        WindowItem(id: "w\(i)", pid: pid_t(i + 1), appName: s.0, title: s.1, isFocused: i == 0, icon: sym(s.2, s.3))
    }
    return vm
}

struct Wallpaper: View {
    let light: Bool
    var body: some View {
        if light {
            LinearGradient(colors: [Color(red: 0.96, green: 0.97, blue: 1.0), Color(red: 0.80, green: 0.88, blue: 0.97)], startPoint: .topLeading, endPoint: .bottomTrailing)
        } else {
            LinearGradient(colors: [Color(red: 0.05, green: 0.06, blue: 0.12), Color(red: 0.14, green: 0.08, blue: 0.22)], startPoint: .topLeading, endPoint: .bottomTrailing)
        }
    }
}

struct Card: View {
    let theme: HUDTheme
    let vm: HUDViewModel
    var layout: HUDNameLayout = .rows
    var body: some View {
        let light = !theme.isLight   // 카드와 반대 밝기 바탕에 올려 테두리가 잘 보이게
        ZStack(alignment: .top) {
            Wallpaper(light: light)
            SpaceHUDCardBody(vm: vm, theme: theme, cardOpacity: 0.94, useLiveGlass: false,
                             nameLayout: layout, maxRows: maxRows)
                .background(
                    ZStack {
                        Wallpaper(light: light).blur(radius: 30)
                        (theme.isLight ? Color(white: 0.96) : Color(white: 0.12)).opacity(0.72 * 0.94)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: theme.cardRadius, style: .continuous))
                )
                .padding(.top, 12)
        }
        .frame(width: 514, height: 12 + 107 + HUDChipMetrics.barHeight(rows: maxRows) - HUDChipMetrics.rowHeight + 14)
        .clipped()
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
    let vms = counts.map(makeVM)
    let sheet = VStack(alignment: .leading, spacing: 14) {
        Text("창 이름 여러 줄 고정 · 최대 \(maxRows)줄 · 창 1·4·9·15개 · 테마 12종")
            .font(.system(size: 22, weight: .bold)).foregroundColor(Color(white: 0.1))
        HStack(spacing: 10) {
            Text("").frame(width: 120)
            ForEach(counts, id: \.self) { c in
                Text("창 \(c)개").font(.system(size: 15, weight: .semibold)).frame(width: 514)
            }
        }
        ForEach(HUDTheme.allCases) { t in
            HStack(alignment: .top, spacing: 10) {
                Text(t.name).font(.system(size: 14, weight: .semibold)).frame(width: 120, alignment: .leading)
                ForEach(Array(vms.enumerated()), id: \.offset) { _, vm in Card(theme: t, vm: vm) }
            }
        }
    }
    .padding(24)
    .background(Color(white: 0.97))
    save(sheet, "10 여러 줄 비교 최대\(maxRows)줄.png")

    // Bong Lab, 창 9개: 예전 한 줄 흐르기 vs 여러 줄 고정
    let lab = HUDTheme.bongLab
    let before = VStack(alignment: .leading, spacing: 10) {
        Text("Bong Lab · 창 9개 · 위: 예전 한 줄 흐르기, 아래: 여러 줄 고정(최대 \(maxRows)줄)")
            .font(.system(size: 16, weight: .bold)).foregroundColor(Color(white: 0.1))
        Card(theme: lab, vm: vms[2], layout: .marquee)
        Card(theme: lab, vm: vms[2], layout: .rows)
    }
    .padding(20)
    .background(Color(white: 0.97))
    save(before, "11 Bong Lab 9개 전후 최대\(maxRows)줄.png")
}

_ = NSApplication.shared
MainActor.assumeIsolated { run() }
