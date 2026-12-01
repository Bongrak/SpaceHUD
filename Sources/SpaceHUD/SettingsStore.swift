import Combine
import Foundation
import SwiftUI

enum HUDPosition: String, CaseIterable, Identifiable {
    case top = "top"
    case center = "center"
    case bottom = "bottom"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .top: return L("Top")
        case .center: return L("Center")
        case .bottom: return L("Bottom")
        }
    }
}

/// 창 이름 칩을 어떻게 보일지. 여러 줄 고정이 기본(창이 많으면 흐르는 줄은 너무 빨리 지나간다).
enum HUDNameLayout: String, CaseIterable, Identifiable {
    case rows = "rows"
    case marquee = "marquee"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .rows: return L("Fixed rows")
        case .marquee: return L("Scrolling line")
        }
    }
}

extension Color {
    /// 0xRRGGBB 정수로 색을 만든다(테마 표의 값을 그대로 옮기기 위해).
    init(hex: UInt32, alpha: Double = 1.0) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255.0,
            green: Double((hex >> 8) & 0xFF) / 255.0,
            blue: Double(hex & 0xFF) / 255.0,
            opacity: alpha
        )
    }
}

/// 테마 하나가 정하는 값 전부. HUDView와 설정 창은 이 값만 읽는다.
struct HUDThemeSpec {
    var isLight: Bool
    var badgeGradient: [Color]
    var badgeTextColor: Color
    var badgeStroke: Color
    var badgeGlow: Color
    var cardTint: Color
    var borderColors: [Color]
    var primaryText: Color
    var secondaryText: Color
    var dotActive: Color
    var dotInactive: Color
    var dotGlow: Bool = true
    var chipFill: Color
    var chipFocusedFill: Color
    var chipBorder: Color
    var chipFocusedBorder: Color
    var chipAppText: Color
    var chipTitleText: Color
    var swatchPreviewBg: Color
    /// 카드, 창 이름 칸, 번호 칸의 모서리(Bong Lab처럼 각진 테마는 0).
    var cardRadius: CGFloat = 22
    var chipRadius: CGFloat = 10
    var badgeRadius: CGFloat = 11
    /// 큰 번호와 데스크톱 이름 줄 글꼴. 이름 줄에 .monospaced를 쓰면 SF Mono에 한글이 없어
    /// 글자 사이가 벌어지므로 쓰지 않는다(번호에만 쓴다).
    var numberDesign: Font.Design = .rounded
    var titleDesign: Font.Design = .default
    /// 카드 그림자 세기 배수(1 = 기존).
    var shadowScale: Double = 1.0
}

enum HUDTheme: String, CaseIterable, Identifiable {
    case midnight = "midnight"
    case frostedLight = "frostedLight"
    case obsidianNeon = "obsidianNeon"
    case warmAmber = "warmAmber"
    case pureMinimal = "pureMinimal"
    // 2026-12 추가: Bong Lab, 파스텔 넷(Night Pastel과 밝은 셋), Editorial Paper, Terminal
    case bongLab = "bongLab"
    case nightPastel = "nightPastel"
    case lavenderMilk = "lavenderMilk"
    case mintSoda = "mintSoda"
    case peachCream = "peachCream"
    case editorialPaper = "editorialPaper"
    case terminalPhosphor = "terminalPhosphor"

    var id: String { rawValue }

    var name: String {
        switch self {
        case .midnight: return "Midnight Glass"
        case .frostedLight: return "Frosted Light"
        case .obsidianNeon: return "Obsidian Neon"
        case .warmAmber: return "Warm Amber"
        case .pureMinimal: return "Pure Minimal"
        case .bongLab: return "Bong Lab"
        case .nightPastel: return "Night Pastel"
        case .lavenderMilk: return "Lavender Milk"
        case .mintSoda: return "Mint Soda"
        case .peachCream: return "Peach Cream"
        case .editorialPaper: return "Editorial Paper"
        case .terminalPhosphor: return "Terminal"
        }
    }

    // MARK: - 기존 값을 쓰는 다크 테마의 공통 칩/글자 값

    private static let darkPrimary = Color.white
    private static let darkSecondary = Color.white.opacity(0.58)
    private static let darkDotInactive = Color.white.opacity(0.24)
    private static let darkChipFill = Color.white.opacity(0.085)
    private static let darkChipFocusedFill = Color.white.opacity(0.17)
    private static let darkChipBorder = Color.white.opacity(0.13)
    private static let darkChipApp = Color.white.opacity(0.95)
    private static let darkChipTitle = Color.white.opacity(0.64)

    /// Built once per theme. The accessors below used to rebuild the whole spec (dozens of Colors) on every
    /// read, and the HUD body reads them many times per frame.
    private static let specCache: [HUDTheme: HUDThemeSpec] =
        Dictionary(uniqueKeysWithValues: allCases.map { ($0, $0.builtSpec) })

    var spec: HUDThemeSpec { Self.specCache[self] ?? builtSpec }

    private var builtSpec: HUDThemeSpec {
        switch self {
        case .midnight:
            return HUDThemeSpec(
                isLight: false,
                badgeGradient: [Color(red: 0.376, green: 0.647, blue: 0.980), Color(red: 0.506, green: 0.549, blue: 0.973)],
                badgeTextColor: .white,
                badgeStroke: Color.white.opacity(0.30),
                badgeGlow: Color(red: 0.38, green: 0.65, blue: 0.98).opacity(0.45),
                cardTint: Color(red: 0.06, green: 0.08, blue: 0.13).opacity(0.58),
                borderColors: [Color.white.opacity(0.28), Color.white.opacity(0.09)],
                primaryText: Self.darkPrimary,
                // 0.58 → 0.62: 배경 투명도 50%로 밝은 바탕화면 위에서도 4.5:1(4.4였음)
                secondaryText: Color.white.opacity(0.62),
                dotActive: .white,
                dotInactive: Self.darkDotInactive,
                chipFill: Self.darkChipFill,
                chipFocusedFill: Self.darkChipFocusedFill,
                chipBorder: Self.darkChipBorder,
                chipFocusedBorder: Color(red: 0.58, green: 0.77, blue: 0.99).opacity(0.58),
                chipAppText: Self.darkChipApp,
                chipTitleText: Self.darkChipTitle,
                swatchPreviewBg: Color(red: 0.10, green: 0.13, blue: 0.22)
            )
        case .frostedLight:
            return HUDThemeSpec(
                isLight: true,
                badgeGradient: [Color(red: 0.15, green: 0.19, blue: 0.28), Color(red: 0.27, green: 0.33, blue: 0.46)],
                badgeTextColor: .white,
                badgeStroke: Color.white.opacity(0.25),
                badgeGlow: Color.black.opacity(0.18),
                cardTint: Color.white.opacity(0.68),
                borderColors: [Color.white.opacity(0.85), Color.black.opacity(0.12)],
                primaryText: Color(red: 0.08, green: 0.10, blue: 0.14),
                // 0.72 → 0.92: 보조 글자 대비 3.9 → 4.5 이상(색은 그대로, 진하기만 올림)
                secondaryText: Color(red: 0.22, green: 0.26, blue: 0.34).opacity(0.92),
                dotActive: Color(red: 0.12, green: 0.16, blue: 0.24),
                dotInactive: Color.black.opacity(0.18),
                chipFill: Color.black.opacity(0.06),
                chipFocusedFill: Color.black.opacity(0.11),
                chipBorder: Color.black.opacity(0.10),
                chipFocusedBorder: Color(red: 0.22, green: 0.42, blue: 0.82).opacity(0.45),
                chipAppText: Color(red: 0.10, green: 0.12, blue: 0.16),
                chipTitleText: Color(red: 0.22, green: 0.26, blue: 0.34).opacity(0.92),
                swatchPreviewBg: Color(red: 0.92, green: 0.94, blue: 0.97)
            )
        case .obsidianNeon:
            return HUDThemeSpec(
                isLight: false,
                badgeGradient: [Color(red: 0.06, green: 0.82, blue: 0.72), Color(red: 0.12, green: 0.58, blue: 0.96)],
                badgeTextColor: .white,
                badgeStroke: Color.white.opacity(0.30),
                badgeGlow: Color(red: 0.06, green: 0.82, blue: 0.72).opacity(0.55),
                cardTint: Color(red: 0.03, green: 0.05, blue: 0.07).opacity(0.74),
                borderColors: [Color(red: 0.20, green: 0.90, blue: 0.80).opacity(0.42), Color.white.opacity(0.08)],
                primaryText: Self.darkPrimary,
                secondaryText: Self.darkSecondary,
                dotActive: Color(red: 0.28, green: 0.95, blue: 0.84),
                dotInactive: Self.darkDotInactive,
                chipFill: Self.darkChipFill,
                chipFocusedFill: Self.darkChipFocusedFill,
                chipBorder: Self.darkChipBorder,
                chipFocusedBorder: Color(red: 0.18, green: 0.90, blue: 0.80).opacity(0.62),
                chipAppText: Self.darkChipApp,
                chipTitleText: Self.darkChipTitle,
                swatchPreviewBg: Color(red: 0.05, green: 0.10, blue: 0.12)
            )
        case .warmAmber:
            return HUDThemeSpec(
                isLight: false,
                badgeGradient: [Color(red: 0.96, green: 0.62, blue: 0.18), Color(red: 0.92, green: 0.38, blue: 0.24)],
                badgeTextColor: .white,
                badgeStroke: Color.white.opacity(0.30),
                badgeGlow: Color(red: 0.96, green: 0.55, blue: 0.20).opacity(0.48),
                cardTint: Color(red: 0.11, green: 0.08, blue: 0.06).opacity(0.66),
                borderColors: [Color(red: 0.98, green: 0.74, blue: 0.42).opacity(0.34), Color.white.opacity(0.08)],
                primaryText: Self.darkPrimary,
                secondaryText: Self.darkSecondary,
                dotActive: Color(red: 0.99, green: 0.74, blue: 0.36),
                dotInactive: Self.darkDotInactive,
                chipFill: Self.darkChipFill,
                chipFocusedFill: Self.darkChipFocusedFill,
                chipBorder: Self.darkChipBorder,
                chipFocusedBorder: Color(red: 0.98, green: 0.68, blue: 0.30).opacity(0.58),
                chipAppText: Self.darkChipApp,
                chipTitleText: Self.darkChipTitle,
                swatchPreviewBg: Color(red: 0.18, green: 0.12, blue: 0.08)
            )
        case .pureMinimal:
            return HUDThemeSpec(
                isLight: false,
                badgeGradient: [Color.white, Color(white: 0.88)],
                badgeTextColor: Color(white: 0.08),
                badgeStroke: Color.white.opacity(0.30),
                badgeGlow: Color.white.opacity(0.28),
                cardTint: Color(white: 0.07).opacity(0.76),
                borderColors: [Color.white.opacity(0.22), Color.white.opacity(0.07)],
                primaryText: Self.darkPrimary,
                secondaryText: Self.darkSecondary,
                dotActive: .white,
                dotInactive: Self.darkDotInactive,
                chipFill: Self.darkChipFill,
                chipFocusedFill: Self.darkChipFocusedFill,
                chipBorder: Self.darkChipBorder,
                chipFocusedBorder: Color.white.opacity(0.48),
                chipAppText: Self.darkChipApp,
                chipTitleText: Self.darkChipTitle,
                swatchPreviewBg: Color(white: 0.12)
            )

        // Bong Lab: 배경 #171826, 카드 #1e2030, 패널 #14151f, 선 #383840,
        // 글자 #e7e7ed, 작은 글자 #a4a4b0, 금 #dbc66f(지금·선택). 모서리 0, 빛 번짐 없음, 숫자는 고정폭.
        case .bongLab:
            return HUDThemeSpec(
                isLight: false,
                badgeGradient: [Color(hex: 0xDBC66F, alpha: 0.20), Color(hex: 0xDBC66F, alpha: 0.12)],
                badgeTextColor: Color(hex: 0xDBC66F),
                badgeStroke: Color(hex: 0xDBC66F, alpha: 0.70),
                badgeGlow: .clear,
                cardTint: Color(hex: 0x1E2030, alpha: 0.90),
                borderColors: [Color(hex: 0x383840), Color(hex: 0x383840)],
                primaryText: Color(hex: 0xE7E7ED),
                // 작은 글자(#a4a4b0)보다 한 단계 밝힘: 배경 투명도 50%로 밝은 바탕화면 위에 떠도 4.5:1을 넘기려고.
                secondaryText: Color(hex: 0xB4B4C0),
                dotActive: Color(hex: 0xDBC66F),
                dotInactive: Color(hex: 0x686873),
                dotGlow: false,
                chipFill: Color(hex: 0x14151F, alpha: 0.85),
                chipFocusedFill: Color(hex: 0xDBC66F, alpha: 0.12),
                chipBorder: Color(hex: 0x383840),
                chipFocusedBorder: Color(hex: 0xDBC66F, alpha: 0.70),
                chipAppText: Color(hex: 0xE7E7ED),
                chipTitleText: Color(hex: 0xB4B4C0),
                swatchPreviewBg: Color(hex: 0x171826),
                cardRadius: 0,
                chipRadius: 0,
                badgeRadius: 0,
                numberDesign: .monospaced,
                shadowScale: 0.6
            )

        // Night Pastel: 바탕 #1b1b20, 카드 #24242c, 글자 #f1f0f7/#cfcde0,
        // 민트 #9fe6c8, 라벤더 #c9b8f7, 하늘 #a9d6f5.
        case .nightPastel:
            return HUDThemeSpec(
                isLight: false,
                badgeGradient: [Color(hex: 0x9FE6C8), Color(hex: 0xA9D6F5)],
                badgeTextColor: Color(hex: 0x1B1B20),
                badgeStroke: Color.white.opacity(0.35),
                badgeGlow: Color(hex: 0x9FE6C8, alpha: 0.30),
                cardTint: Color(hex: 0x24242C, alpha: 0.80),
                borderColors: [Color.white.opacity(0.16), Color(hex: 0xC9B8F7, alpha: 0.10)],
                primaryText: Color(hex: 0xF1F0F7),
                secondaryText: Color(hex: 0xCFCDE0, alpha: 0.82),
                dotActive: Color(hex: 0x9FE6C8),
                dotInactive: Color(hex: 0xC9B8F7, alpha: 0.28),
                chipFill: Color.white.opacity(0.06),
                chipFocusedFill: Color(hex: 0xC9B8F7, alpha: 0.16),
                chipBorder: Color.white.opacity(0.10),
                chipFocusedBorder: Color(hex: 0xC9B8F7, alpha: 0.62),
                chipAppText: Color(hex: 0xF1F0F7),
                chipTitleText: Color(hex: 0xCFCDE0, alpha: 0.85),
                swatchPreviewBg: Color(hex: 0x1B1B20)
            )

        // 밝은 파스텔 셋: 나이트 파스텔의 라벤더·민트·피치를 밝은 바탕으로 뒤집었다.
        // 글자는 같은 색 계열의 아주 어두운 색으로 써서 밝은/어두운 바탕화면 모두에서 4.5:1 이상을 지킨다.
        case .lavenderMilk:
            return HUDThemeSpec(
                isLight: true,
                badgeGradient: [Color(hex: 0xC9B8F7), Color(hex: 0xF4B8D6)],
                badgeTextColor: Color(hex: 0x2B2342),
                badgeStroke: Color.white.opacity(0.70),
                badgeGlow: Color(hex: 0xA48FE8, alpha: 0.35),
                cardTint: Color(hex: 0xF6F1FF, alpha: 0.86),
                borderColors: [Color.white.opacity(0.95), Color(hex: 0xB9A5F0, alpha: 0.55)],
                primaryText: Color(hex: 0x2B2342),
                secondaryText: Color(hex: 0x4C4366),
                dotActive: Color(hex: 0x8E78DA),
                dotInactive: Color(hex: 0x2B2342, alpha: 0.16),
                chipFill: Color(hex: 0xC9B8F7, alpha: 0.20),
                chipFocusedFill: Color(hex: 0xC9B8F7, alpha: 0.42),
                chipBorder: Color(hex: 0x8E78DA, alpha: 0.18),
                chipFocusedBorder: Color(hex: 0x8E78DA, alpha: 0.60),
                chipAppText: Color(hex: 0x2B2342),
                chipTitleText: Color(hex: 0x4C4366),
                swatchPreviewBg: Color(hex: 0xEFE7FF),
                shadowScale: 0.8
            )
        case .mintSoda:
            return HUDThemeSpec(
                isLight: true,
                badgeGradient: [Color(hex: 0x9FE6C8), Color(hex: 0xA9D6F5)],
                badgeTextColor: Color(hex: 0x12352D),
                badgeStroke: Color.white.opacity(0.70),
                badgeGlow: Color(hex: 0x5CC4A0, alpha: 0.35),
                cardTint: Color(hex: 0xEFFAF5, alpha: 0.86),
                borderColors: [Color.white.opacity(0.95), Color(hex: 0x7FD3B2, alpha: 0.55)],
                primaryText: Color(hex: 0x12302A),
                secondaryText: Color(hex: 0x34524A),
                dotActive: Color(hex: 0x2E9E7C),
                dotInactive: Color(hex: 0x12302A, alpha: 0.16),
                chipFill: Color(hex: 0x9FE6C8, alpha: 0.24),
                chipFocusedFill: Color(hex: 0x9FE6C8, alpha: 0.50),
                chipBorder: Color(hex: 0x2E9E7C, alpha: 0.18),
                chipFocusedBorder: Color(hex: 0x2E9E7C, alpha: 0.60),
                chipAppText: Color(hex: 0x12302A),
                chipTitleText: Color(hex: 0x34524A),
                swatchPreviewBg: Color(hex: 0xE3F6EE),
                shadowScale: 0.8
            )
        case .peachCream:
            return HUDThemeSpec(
                isLight: true,
                badgeGradient: [Color(hex: 0xFFC9A8), Color(hex: 0xF6E7A1)],
                badgeTextColor: Color(hex: 0x3A2418),
                badgeStroke: Color.white.opacity(0.70),
                badgeGlow: Color(hex: 0xF0A27A, alpha: 0.35),
                cardTint: Color(hex: 0xFFF5EE, alpha: 0.86),
                borderColors: [Color.white.opacity(0.95), Color(hex: 0xF3B48E, alpha: 0.55)],
                primaryText: Color(hex: 0x3A2418),
                secondaryText: Color(hex: 0x5C4033),
                dotActive: Color(hex: 0xD9784A),
                dotInactive: Color(hex: 0x3A2418, alpha: 0.16),
                chipFill: Color(hex: 0xFFC9A8, alpha: 0.26),
                chipFocusedFill: Color(hex: 0xFFC9A8, alpha: 0.52),
                chipBorder: Color(hex: 0xD9784A, alpha: 0.18),
                chipFocusedBorder: Color(hex: 0xD9784A, alpha: 0.60),
                chipAppText: Color(hex: 0x3A2418),
                chipTitleText: Color(hex: 0x5C4033),
                swatchPreviewBg: Color(hex: 0xFFEFE3),
                shadowScale: 0.8
            )

        // Editorial Paper: paper(0.97,0.93,0.84), ink(0.12,0.09,0.07), accent(0.58,0.20,0.12).
        // 종이 바탕, 먹 글자, 벽돌색 강조. 제목·숫자는 세리프, 모서리는 작게.
        case .editorialPaper:
            return HUDThemeSpec(
                isLight: true,
                badgeGradient: [Color(red: 0.58, green: 0.20, blue: 0.12), Color(red: 0.58, green: 0.20, blue: 0.12)],
                badgeTextColor: Color(red: 0.97, green: 0.93, blue: 0.84),
                badgeStroke: .clear,
                badgeGlow: .clear,
                cardTint: Color(red: 0.97, green: 0.93, blue: 0.84).opacity(0.92),
                borderColors: [Color(red: 0.12, green: 0.09, blue: 0.07).opacity(0.28), Color(red: 0.12, green: 0.09, blue: 0.07).opacity(0.28)],
                primaryText: Color(red: 0.12, green: 0.09, blue: 0.07),
                secondaryText: Color(hex: 0x5A4A3E),
                dotActive: Color(red: 0.58, green: 0.20, blue: 0.12),
                dotInactive: Color(red: 0.12, green: 0.09, blue: 0.07).opacity(0.20),
                dotGlow: false,
                chipFill: Color(red: 0.12, green: 0.09, blue: 0.07).opacity(0.05),
                chipFocusedFill: Color(red: 0.58, green: 0.20, blue: 0.12).opacity(0.10),
                chipBorder: Color(red: 0.12, green: 0.09, blue: 0.07).opacity(0.16),
                chipFocusedBorder: Color(red: 0.58, green: 0.20, blue: 0.12).opacity(0.65),
                chipAppText: Color(red: 0.12, green: 0.09, blue: 0.07),
                chipTitleText: Color(hex: 0x5A4A3E),
                swatchPreviewBg: Color(red: 0.97, green: 0.93, blue: 0.84),
                cardRadius: 6,
                chipRadius: 3,
                badgeRadius: 3,
                numberDesign: .serif,
                titleDesign: .serif,
                shadowScale: 0.7
            )

        // Terminal: screen(0.02,0.05,0.04), ink(0.76,0.95,0.83), accent(0.25,0.92,0.55).
        // 검은 화면에 형광 초록. 번호만 고정폭(한글 이름 줄은 기본 글꼴), 모서리는 거의 없음.
        case .terminalPhosphor:
            return HUDThemeSpec(
                isLight: false,
                badgeGradient: [Color(red: 0.25, green: 0.92, blue: 0.55).opacity(0.20), Color(red: 0.25, green: 0.92, blue: 0.55).opacity(0.10)],
                badgeTextColor: Color(red: 0.25, green: 0.92, blue: 0.55),
                badgeStroke: Color(red: 0.25, green: 0.92, blue: 0.55).opacity(0.75),
                badgeGlow: Color(red: 0.25, green: 0.92, blue: 0.55).opacity(0.30),
                cardTint: Color(red: 0.02, green: 0.05, blue: 0.04).opacity(0.90),
                borderColors: [Color(red: 0.25, green: 0.92, blue: 0.55).opacity(0.50), Color(red: 0.25, green: 0.92, blue: 0.55).opacity(0.18)],
                primaryText: Color(red: 0.76, green: 0.95, blue: 0.83),
                secondaryText: Color(red: 0.76, green: 0.95, blue: 0.83).opacity(0.68),
                dotActive: Color(red: 0.25, green: 0.92, blue: 0.55),
                dotInactive: Color(red: 0.25, green: 0.92, blue: 0.55).opacity(0.24),
                chipFill: Color(red: 0.25, green: 0.92, blue: 0.55).opacity(0.06),
                chipFocusedFill: Color(red: 0.25, green: 0.92, blue: 0.55).opacity(0.14),
                chipBorder: Color(red: 0.25, green: 0.92, blue: 0.55).opacity(0.20),
                chipFocusedBorder: Color(red: 0.25, green: 0.92, blue: 0.55).opacity(0.70),
                chipAppText: Color(red: 0.76, green: 0.95, blue: 0.83),
                chipTitleText: Color(red: 0.76, green: 0.95, blue: 0.83).opacity(0.70),
                swatchPreviewBg: Color(red: 0.02, green: 0.05, blue: 0.04),
                cardRadius: 4,
                chipRadius: 2,
                badgeRadius: 2,
                numberDesign: .monospaced,
                shadowScale: 0.8
            )
        }
    }

    // 기존 호출부(HUDView, 설정 창)가 그대로 쓰도록 spec 값을 넘겨준다.
    var isLight: Bool { spec.isLight }
    var badgeGradient: [Color] { spec.badgeGradient }
    var badgeTextColor: Color { spec.badgeTextColor }
    var badgeStroke: Color { spec.badgeStroke }
    var badgeGlow: Color { spec.badgeGlow }
    var cardTint: Color { spec.cardTint }
    var borderColors: [Color] { spec.borderColors }
    var primaryText: Color { spec.primaryText }
    var secondaryText: Color { spec.secondaryText }
    var dotActive: Color { spec.dotActive }
    var dotInactive: Color { spec.dotInactive }
    var dotGlow: Bool { spec.dotGlow }
    var chipFill: Color { spec.chipFill }
    var chipFocusedFill: Color { spec.chipFocusedFill }
    var chipBorder: Color { spec.chipBorder }
    var chipFocusedBorder: Color { spec.chipFocusedBorder }
    var chipAppText: Color { spec.chipAppText }
    var chipTitleText: Color { spec.chipTitleText }
    var swatchPreviewBg: Color { spec.swatchPreviewBg }
    var cardRadius: CGFloat { spec.cardRadius }
    var chipRadius: CGFloat { spec.chipRadius }
    var badgeRadius: CGFloat { spec.badgeRadius }
    var numberDesign: Font.Design { spec.numberDesign }
    var titleDesign: Font.Design { spec.titleDesign }
    var shadowScale: Double { spec.shadowScale }
}

final class SettingsStore: ObservableObject {
    static let shared = SettingsStore()

    private let defaults = UserDefaults.standard
    private let posKey = "spacehud.position"
    private let durSecKey = "spacehud.durationSeconds"
    private let legacyDurKey = "spacehud.duration"
    private let themeKey = "spacehud.theme"
    private let opacityKey = "spacehud.opacity"
    private let offsetXKey = "spacehud.offsetX"
    private let offsetYKey = "spacehud.offsetY"
    private let namesKey = "spacehud.customNames"
    private let nameLayoutKey = "spacehud.nameLayout"
    private let maxRowsKey = "spacehud.maxChipRows"

    static let maxRowsRange = 2...4
    /// X/Y 미세 조정 범위(설정 창 슬라이더·버튼과 저장값 읽기가 같은 범위를 쓴다).
    static let offsetXRange: ClosedRange<Double> = -600...600
    static let offsetYRange: ClosedRange<Double> = -400...400

    @Published var theme: HUDTheme {
        didSet { defaults.set(theme.rawValue, forKey: themeKey) }
    }

    @Published var opacity: Double {
        didSet { defaults.set(opacity, forKey: opacityKey) }
    }

    @Published var position: HUDPosition {
        didSet { defaults.set(position.rawValue, forKey: posKey) }
    }

    /// Horizontal pixel offset (+ moves right, - moves left)
    @Published var offsetX: Double {
        didSet { defaults.set(offsetX, forKey: offsetXKey) }
    }

    /// Vertical pixel offset (+ moves down, - moves up)
    @Published var offsetY: Double {
        didSet { defaults.set(offsetY, forKey: offsetYKey) }
    }

    /// Display duration in 0.1s increments (0.5 ... 5.0)
    @Published var durationSeconds: Double {
        didSet {
            let rounded = (durationSeconds * 10).rounded() / 10.0
            defaults.set(rounded, forKey: durSecKey)
        }
    }

    @Published var customNames: [String: String] {
        didSet { defaults.set(customNames, forKey: namesKey) }
    }

    /// 창 이름 표시: 여러 줄 고정(기본) / 한 줄 흐르기
    @Published var nameLayout: HUDNameLayout {
        didSet { defaults.set(nameLayout.rawValue, forKey: nameLayoutKey) }
    }

    /// 여러 줄 고정일 때 최대 줄 수(2~4, 기본 3). 넘치면 마지막에 '+N개' 칩.
    @Published var maxChipRows: Int {
        didSet { defaults.set(maxChipRows, forKey: maxRowsKey) }
    }

    private init() {
        let rawTheme = defaults.string(forKey: themeKey) ?? HUDTheme.midnight.rawValue
        self.theme = HUDTheme(rawValue: rawTheme) ?? .midnight

        let rawOpacity = defaults.object(forKey: opacityKey) as? Double ?? 0.94
        self.opacity = min(1.0, max(0.30, rawOpacity))

        let rawPos = defaults.string(forKey: posKey) ?? HUDPosition.top.rawValue
        self.position = HUDPosition(rawValue: rawPos) ?? .top

        self.offsetX = Self.clamp(defaults.object(forKey: offsetXKey) as? Double ?? 0.0, Self.offsetXRange)
        self.offsetY = Self.clamp(defaults.object(forKey: offsetYKey) as? Double ?? 0.0, Self.offsetYRange)

        let rawDur = defaults.object(forKey: durSecKey) as? Double
            ?? defaults.object(forKey: legacyDurKey) as? Double
            ?? 1.8
        self.durationSeconds = min(5.0, max(0.5, (rawDur * 10).rounded() / 10.0))

        self.customNames = (defaults.dictionary(forKey: namesKey) as? [String: String]) ?? [:]

        let rawLayout = defaults.string(forKey: nameLayoutKey) ?? HUDNameLayout.rows.rawValue
        self.nameLayout = HUDNameLayout(rawValue: rawLayout) ?? .rows

        let rawRows = defaults.object(forKey: maxRowsKey) as? Int ?? 3
        self.maxChipRows = min(Self.maxRowsRange.upperBound, max(Self.maxRowsRange.lowerBound, rawRows))
    }

    static func clamp(_ v: Double, _ r: ClosedRange<Double>) -> Double {
        v.isFinite ? min(r.upperBound, max(r.lowerBound, v)) : 0
    }

    /// 버튼(-10, -1, +1, +10)용: 슬라이더 범위 안에서만 움직인다.
    func nudgeOffsetX(_ d: Double) { offsetX = Self.clamp(offsetX + d, Self.offsetXRange) }
    func nudgeOffsetY(_ d: Double) { offsetY = Self.clamp(offsetY + d, Self.offsetYRange) }

    /// HUD 제목. 0ms 경로에서 불리므로 사전 한 번 찾기만 한다: 키와 기본 이름은 SpaceMonitor 캐시가 미리 만들어 둔 값이고,
    /// 저장된 이름은 저장할 때 이미 앞뒤 공백을 지웠다.
    func displayName(for snap: SpaceSnapshot) -> String {
        if let custom = customNames[snap.nameKey] { return custom }
        return snap.defaultTitle.isEmpty ? HotStrings.desktop(snap.spaceIndex) : snap.defaultTitle
    }

    /// 비우면 기본 이름으로 돌아간다.
    func setCustomName(_ name: String, forKey key: String) {
        guard !key.isEmpty else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            if customNames[key] != nil { customNames.removeValue(forKey: key) }
        } else if customNames[key] != trimmed {
            customNames[key] = trimmed
        }
    }

    /// 예전 번호 키("1", "2")가 남아 있나(옮기기를 다시 해 볼지 빠르게 보려고)
    var hasLegacyNames: Bool { customNames.keys.contains(where: SpaceNames.isLegacyKey) }

    /// 전체화면 칸에 걸려 옮기지 않은 예전 이름(예전 번호, 이름). 설정 창 안내용.
    var unplacedLegacyNames: [(Int, String)] {
        customNames.compactMap { k, v in
            k.hasPrefix(SpaceNames.unplacedPrefix) ? Int(k.dropFirst(SpaceNames.unplacedPrefix.count)).map { ($0, v) } : nil
        }.sorted { $0.0 < $1.0 }
    }

    func clearUnplacedLegacyNames() {
        let keys = customNames.keys.filter { $0.hasPrefix(SpaceNames.unplacedPrefix) }
        guard !keys.isEmpty else { return }
        var n = customNames
        keys.forEach { n.removeValue(forKey: $0) }
        customNames = n
    }

    /// 예전 번호 키를 메인 모니터 칸 키로 옮긴다(앱 시작 때, 칸 배치가 바뀔 때). 옮긴 개수를 돌려준다.
    @discardableResult
    func migrateLegacyNames(mainKeys: [String]) -> Int {
        guard hasLegacyNames, !mainKeys.isEmpty else { return 0 }
        let r = SpaceNames.migrateLegacy(customNames, mainKeys: mainKeys)
        if r.moved > 0 { customNames = r.names }
        return r.moved
    }
}
