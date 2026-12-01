// SpaceHUD 앱 아이콘을 그린다(화면에 띄우지 않고 PNG로).
// 아이콘 = HUD 카드 한 장: 왼쪽 위 데스크톱 번호 칸, 오른쪽 위 데스크톱 도트, 아래 창 이름 칩 줄이
// 오른쪽으로 밀려 나가는 모습(왼쪽 속도선 + 오른쪽 끝에서 잘린 칩).
// 시안 3가지: midnight(Midnight Glass), pastel(Lavender Milk), bonglab(Bong Lab). 색은 SettingsStore.swift HUDThemeSpec 값.
//
// 쓰는 법(make.sh가 부른다):
//   AppIcon png <variant> <pixels> <out.png>     한 크기
//   AppIcon iconset <variant> <dir.iconset>      iconutil에 넣을 10장
//   AppIcon sheet <out.png>                      시안 3가지 비교 한 장
//
// 격자: macOS 앱 아이콘 템플릿(1024 캔버스, 가운데 824×824 둥근 사각형, 아래로 떨어지는 그림자).
// 32px 이하(16, 16@2x, 32)는 칩 줄을 하나로 줄이고 번호 칸을 키운 작은 그림을 따로 그린다.
import AppKit

// MARK: - 색과 시안

func hex(_ v: UInt32, _ a: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat((v >> 16) & 0xFF) / 255, green: CGFloat((v >> 8) & 0xFF) / 255, blue: CGFloat(v & 0xFF) / 255, alpha: a)
}

struct IconStyle {
    var bgTop: NSColor
    var bgBottom: NSColor
    var rim: NSColor               // 둥근 사각형 안쪽 테두리
    var badge: [NSColor]           // 번호 칸 그라데이션(왼쪽 위 → 오른쪽 아래)
    var badgeStroke: NSColor?
    var badgeStrokeWidth: CGFloat = 0
    var badgeText: NSColor
    var badgeRadius: CGFloat
    var badgeGlow: NSColor?
    var numberMono: Bool = false
    var dotActive: NSColor
    var dotInactive: NSColor
    var squareDots: Bool = false
    var titleBar: NSColor
    var subBar: NSColor
    var chipFill: NSColor
    var chipBorder: NSColor
    var chipFocusedFill: NSColor
    var chipFocusedBorder: NSColor
    var chipBorderWidth: CGFloat = 4
    var chipRadius: CGFloat
    var chipText: NSColor
    var chipSubText: NSColor
    var appColors: [NSColor]       // 칩 안 앱 아이콘 자리
    var appRadius: CGFloat
    var speed: NSColor             // 왼쪽 속도선
}

let styles: [String: IconStyle] = [
    // Midnight Glass: 어두운 유리 바탕, 파랑→보라 번호 칸, 흰 도트
    "midnight": IconStyle(
        bgTop: hex(0x26304F), bgBottom: hex(0x0B0F1A),
        rim: NSColor.white.withAlphaComponent(0.14),
        badge: [hex(0x60A5FA), hex(0x818CF8)], badgeStroke: NSColor.white.withAlphaComponent(0.30), badgeStrokeWidth: 3,
        badgeText: .white, badgeRadius: 76, badgeGlow: hex(0x61A6FA, 0.45),
        dotActive: .white, dotInactive: NSColor.white.withAlphaComponent(0.30),
        titleBar: NSColor.white.withAlphaComponent(0.92), subBar: NSColor.white.withAlphaComponent(0.42),
        chipFill: NSColor.white.withAlphaComponent(0.09), chipBorder: NSColor.white.withAlphaComponent(0.16),
        chipFocusedFill: hex(0x60A5FA, 0.24), chipFocusedBorder: hex(0x94C4FC, 0.75),
        chipRadius: 34, chipText: NSColor.white.withAlphaComponent(0.92), chipSubText: NSColor.white.withAlphaComponent(0.45),
        appColors: [hex(0xA78BFA), hex(0x60A5FA), hex(0x5865F2), hex(0x34D399)], appRadius: 14,
        speed: hex(0x94C4FC)
    ),
    // Lavender Milk(파스텔): 연보라 우유 바탕, 연보라→분홍 번호 칸, 진보라 숫자
    "pastel": IconStyle(
        bgTop: hex(0xFBF8FF), bgBottom: hex(0xE6DAFF),
        rim: NSColor.white.withAlphaComponent(0.9),
        badge: [hex(0xB9A2F5), hex(0xF2A9CF)], badgeStroke: NSColor.white.withAlphaComponent(0.85), badgeStrokeWidth: 5,
        badgeText: hex(0x2B2342), badgeRadius: 84, badgeGlow: hex(0xA48FE8, 0.40),
        dotActive: hex(0x8E78DA), dotInactive: hex(0x2B2342, 0.16),
        titleBar: hex(0x2B2342, 0.88), subBar: hex(0x4C4366, 0.40),
        chipFill: hex(0xC9B8F7, 0.26), chipBorder: hex(0x8E78DA, 0.22),
        chipFocusedFill: hex(0xC9B8F7, 0.55), chipFocusedBorder: hex(0x8E78DA, 0.70),
        chipRadius: 40, chipText: hex(0x2B2342, 0.85), chipSubText: hex(0x4C4366, 0.45),
        appColors: [hex(0x8E78DA), hex(0x7FC8EE), hex(0xF29BC4), hex(0x5CC4A0)], appRadius: 16,
        speed: hex(0x8E78DA)
    ),
    // Bong Lab: 바탕 #171826, 카드 #1e2030, 패널 #14151f, 선 #383840, 금 #dbc66f, 모서리 0, 빛 번짐 없음, 고정폭 숫자
    "bonglab": IconStyle(
        bgTop: hex(0x1E2030), bgBottom: hex(0x171826),
        rim: hex(0x383840),
        badge: [hex(0xDBC66F, 0.22), hex(0xDBC66F, 0.12)], badgeStroke: hex(0xDBC66F, 0.85), badgeStrokeWidth: 8,
        badgeText: hex(0xDBC66F), badgeRadius: 0, badgeGlow: nil, numberMono: true,
        dotActive: hex(0xDBC66F), dotInactive: hex(0x686873), squareDots: true,
        titleBar: hex(0xE7E7ED), subBar: hex(0xA4A4B0, 0.75),
        chipFill: hex(0x14151F), chipBorder: hex(0x383840),
        chipFocusedFill: hex(0xDBC66F, 0.12), chipFocusedBorder: hex(0xDBC66F, 0.80),
        chipBorderWidth: 5,
        chipRadius: 0, chipText: hex(0xE7E7ED), chipSubText: hex(0xB4B4C0, 0.55),
        appColors: [hex(0xDBC66F), hex(0x7AA2C8), hex(0x8F86C9), hex(0x7FB89A)], appRadius: 0,
        speed: hex(0xDBC66F)
    ),
]
let variantOrder = ["midnight", "pastel", "bonglab"]
let variantNames = ["midnight": "A. Midnight Glass", "pastel": "B. Pastel (Lavender Milk)", "bonglab": "C. Bong Lab"]

// MARK: - 도형

/// 애플 앱 아이콘 모양(연속 곡률 둥근 사각형)에 가까운 초타원(n=5).
func squirclePath(_ r: CGRect) -> CGPath {
    let p = CGMutablePath()
    let n: CGFloat = 5, a = r.width / 2, b = r.height / 2, cx = r.midX, cy = r.midY
    let steps = 720
    for i in 0...steps {
        let t = CGFloat(i) / CGFloat(steps) * 2 * .pi
        let c = cos(t), s = sin(t)
        let x = cx + a * (c >= 0 ? 1 : -1) * pow(abs(c), 2 / n)
        let y = cy + b * (s >= 0 ? 1 : -1) * pow(abs(s), 2 / n)
        if i == 0 { p.move(to: CGPoint(x: x, y: y)) } else { p.addLine(to: CGPoint(x: x, y: y)) }
    }
    p.closeSubpath()
    return p
}

func rr(_ r: CGRect, _ radius: CGFloat) -> CGPath {
    let rad = min(radius, min(r.width, r.height) / 2)
    return rad <= 0 ? CGPath(rect: r, transform: nil) : CGPath(roundedRect: r, cornerWidth: rad, cornerHeight: rad, transform: nil)
}

func fill(_ ctx: CGContext, _ path: CGPath, _ c: NSColor) {
    ctx.addPath(path); ctx.setFillColor(c.cgColor); ctx.fillPath()
}

func strokeInside(_ ctx: CGContext, _ r: CGRect, _ radius: CGFloat, _ c: NSColor, _ w: CGFloat) {
    guard w > 0 else { return }
    let inset = r.insetBy(dx: w / 2, dy: w / 2)
    ctx.addPath(rr(inset, max(0, radius - w / 2)))
    ctx.setStrokeColor(c.cgColor); ctx.setLineWidth(w); ctx.strokePath()
}

func linearFill(_ ctx: CGContext, _ path: CGPath, _ colors: [NSColor], from: CGPoint, to: CGPoint) {
    ctx.saveGState()
    ctx.addPath(path); ctx.clip()
    let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors.map { $0.cgColor } as CFArray, locations: nil)!
    ctx.drawLinearGradient(g, start: from, end: to, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    ctx.restoreGState()
}

func drawNumber(_ text: String, in r: CGRect, size: CGFloat, color: NSColor, mono: Bool) {
    var font = NSFont.systemFont(ofSize: size, weight: .heavy)
    if mono {
        font = NSFont.monospacedSystemFont(ofSize: size, weight: .bold)
    } else if let d = font.fontDescriptor.withDesign(.rounded) {
        font = NSFont(descriptor: d, size: size) ?? font
    }
    let attr: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
    let s = NSAttributedString(string: text, attributes: attr)
    // 숫자 모양 높이(capHeight) 기준으로 가운데 맞춤
    let w = s.size().width
    let x = r.midX - w / 2
    // 뒤집힌 좌표(위가 0): 줄 윗변 = 기준선 - ascender
    let baselineY = r.midY + font.capHeight / 2
    s.draw(with: CGRect(x: x, y: baselineY - font.ascender, width: w + 4, height: font.ascender - font.descender), options: [.usesLineFragmentOrigin])
}

// MARK: - 그리기(1024 단위, 위가 0)

struct Chip { var x: CGFloat; var w: CGFloat; var focused: Bool; var app: Int; var alpha: CGFloat = 1 }

func drawChip(_ ctx: CGContext, _ st: IconStyle, _ c: Chip, y: CGFloat, h: CGFloat, small: Bool) {
    ctx.saveGState()
    ctx.setAlpha(c.alpha)
    let r = CGRect(x: c.x, y: y, width: c.w, height: h)
    fill(ctx, rr(r, st.chipRadius), c.focused ? st.chipFocusedFill : st.chipFill)
    strokeInside(ctx, r, st.chipRadius, c.focused ? st.chipFocusedBorder : st.chipBorder, small ? st.chipBorderWidth * 2 : st.chipBorderWidth)
    // 앱 아이콘 자리 + 이름 막대(앱 이름 굵게, 창 제목 옅게)
    let icon = h * (small ? 0.46 : 0.42)
    let pad = h * 0.30
    let iconRect = CGRect(x: c.x + pad, y: y + (h - icon) / 2, width: icon, height: icon)
    fill(ctx, rr(iconRect, st.appRadius * icon / 56), st.appColors[c.app % st.appColors.count])
    let barH = h * (small ? 0.22 : 0.17)
    let bx = iconRect.maxX + h * 0.22
    let avail = c.x + c.w - pad - bx
    if avail > 10 {
        let appW = min(avail, small ? avail : max(40, avail * 0.38))
        fill(ctx, rr(CGRect(x: bx, y: y + (h - barH) / 2, width: appW, height: barH), barH / 2 * (st.chipRadius > 0 ? 1 : 0)), st.chipText)
        if !small, avail - appW > 30 {
            let sx = bx + appW + barH * 0.9
            fill(ctx, rr(CGRect(x: sx, y: y + (h - barH) / 2, width: avail - (sx - bx), height: barH), barH / 2 * (st.chipRadius > 0 ? 1 : 0)), st.chipSubText)
        }
    }
    ctx.restoreGState()
}

func drawDots(_ ctx: CGContext, _ st: IconStyle, x: CGFloat, y: CGFloat, d: CGFloat, pill: CGFloat, gap: CGFloat, count: Int, active: Int, glow: Bool) {
    var cx = x
    for i in 0..<count {
        let isActive = i == active
        let r = CGRect(x: cx, y: y, width: isActive ? pill : d, height: d)
        ctx.saveGState()
        if isActive, glow, st.badgeGlow != nil { ctx.setShadow(offset: .zero, blur: d * 0.8, color: st.dotActive.withAlphaComponent(0.5).cgColor) }
        fill(ctx, rr(r, st.squareDots ? 0 : d / 2), isActive ? st.dotActive : st.dotInactive)
        ctx.restoreGState()
        cx += r.width + gap
    }
}

func drawSpeedLines(_ ctx: CGContext, _ st: IconStyle, rightX: CGFloat, y: CGFloat, h: CGFloat, thick: CGFloat, lengths: [CGFloat]) {
    // 칩 줄 왼쪽에 오른쪽으로 짙어지는 가로 선: "옆으로 밀려 간다"
    let n = lengths.count
    for (i, len) in lengths.enumerated() {
        let ly = y + h * CGFloat(i + 1) / CGFloat(n + 1) - thick / 2
        let r = CGRect(x: rightX - len, y: ly, width: len, height: thick)
        linearFill(ctx, rr(r, st.chipRadius > 0 ? thick / 2 : 0), [st.speed.withAlphaComponent(0), st.speed.withAlphaComponent(0.95)],
                   from: CGPoint(x: r.minX, y: 0), to: CGPoint(x: r.maxX, y: 0))
    }
}

func drawIcon(_ ctx: CGContext, _ st: IconStyle, small: Bool) {
    let box = CGRect(x: 100, y: 100, width: 824, height: 824)
    let shape = squirclePath(box)

    // 그림자(템플릿: 아래로 약간, 부드럽게)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: small ? 6 : 12), blur: small ? 12 : 28, color: NSColor.black.withAlphaComponent(0.32).cgColor)
    fill(ctx, shape, st.bgBottom)
    ctx.restoreGState()

    linearFill(ctx, shape, [st.bgTop, st.bgBottom], from: CGPoint(x: 0, y: 100), to: CGPoint(x: 0, y: 924))

    ctx.saveGState()
    ctx.addPath(shape); ctx.clip()

    if small {
        // 16·32px용: 큰 번호 칸 + 도트 + 오른쪽으로 밀려 나가는 칩 하나
        let badge = CGRect(x: 150, y: 150, width: 480, height: 480)
        drawBadge(ctx, st, badge, radius: st.badgeRadius * 1.5, fontSize: 440, small: true)
        // 도트: 번호 칸 오른쪽에 지금 도트(긴 막대) 하나 + 다른 데스크톱 둘
        fill(ctx, rr(CGRect(x: 676, y: 196, width: 196, height: 88), st.squareDots ? 0 : 44), st.dotActive)
        fill(ctx, rr(CGRect(x: 676, y: 330, width: 84, height: 84), st.squareDots ? 0 : 42), st.dotInactive)
        fill(ctx, rr(CGRect(x: 788, y: 330, width: 84, height: 84), st.squareDots ? 0 : 42), st.dotInactive)
        // 칩 줄: 오른쪽 끝에서 잘리며 밀려 나감
        let y: CGFloat = 676, h: CGFloat = 184
        drawSpeedLines(ctx, st, rightX: 270, y: y, h: h, thick: 40, lengths: [130, 170])
        drawChip(ctx, st, Chip(x: 300, w: 700, focused: true, app: 0), y: y, h: h, small: true)
    } else {
        let badge = CGRect(x: 172, y: 176, width: 300, height: 300)
        drawBadge(ctx, st, badge, radius: st.badgeRadius, fontSize: 232, small: false)
        // 오른쪽 위: 데스크톱 도트(3번째가 지금)
        drawDots(ctx, st, x: 520, y: 210, d: 38, pill: 112, gap: 22, count: 5, active: 2, glow: true)
        // 데스크톱 이름 줄 + 열린 창 수 줄(글자 대신 막대)
        let barR: (CGFloat) -> CGFloat = { st.chipRadius > 0 ? $0 / 2 : 0 }
        fill(ctx, rr(CGRect(x: 520, y: 318, width: 300, height: 46), barR(46)), st.titleBar)
        fill(ctx, rr(CGRect(x: 520, y: 396, width: 196, height: 32), barR(32)), st.subBar)

        // 창 이름 칩 두 줄. 윗줄은 오른쪽으로 밀려 나가는 중(왼쪽 속도선, 오른쪽 끝에서 잘림)
        let h: CGFloat = 128
        let y1: CGFloat = 556, y2: CGFloat = 712
        drawSpeedLines(ctx, st, rightX: 252, y: y1, h: h, thick: 14, lengths: [96, 132, 84])
        drawChip(ctx, st, Chip(x: 276, w: 330, focused: true, app: 0), y: y1, h: h, small: false)
        drawChip(ctx, st, Chip(x: 632, w: 360, focused: false, app: 1), y: y1, h: h, small: false)
        drawChip(ctx, st, Chip(x: 172, w: 300, focused: false, app: 2, alpha: 0.85), y: y2, h: h, small: false)
        drawChip(ctx, st, Chip(x: 498, w: 300, focused: false, app: 3, alpha: 0.85), y: y2, h: h, small: false)
    }

    ctx.restoreGState()

    // 안쪽 테두리(유리 가장자리)
    ctx.saveGState()
    ctx.addPath(shape); ctx.clip()
    ctx.addPath(shape)
    ctx.setStrokeColor(st.rim.cgColor); ctx.setLineWidth(small ? 12 : 6); ctx.strokePath()
    ctx.restoreGState()
}

func drawBadge(_ ctx: CGContext, _ st: IconStyle, _ r: CGRect, radius: CGFloat, fontSize: CGFloat, small: Bool) {
    let path = rr(r, radius)
    if let glow = st.badgeGlow {
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: 14), blur: 40, color: glow.cgColor)
        fill(ctx, path, st.badge[0])
        ctx.restoreGState()
    }
    linearFill(ctx, path, st.badge, from: CGPoint(x: r.minX, y: r.minY), to: CGPoint(x: r.maxX, y: r.maxY))
    if let s = st.badgeStroke { strokeInside(ctx, r, radius, s, small ? st.badgeStrokeWidth * 1.6 : st.badgeStrokeWidth) }
    drawNumber("3", in: r, size: fontSize, color: st.badgeText, mono: st.numberMono)
}

// MARK: - 출력

func render(_ variant: String, pixels: Int) -> NSBitmapImageRep {
    let st = styles[variant]!
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = NSSize(width: pixels, height: pixels)
    let g = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: g.cgContext, flipped: true)
    let ctx = g.cgContext
    ctx.setShouldAntialias(true)
    ctx.interpolationQuality = .high
    let s = CGFloat(pixels) / 1024
    ctx.translateBy(x: 0, y: CGFloat(pixels))
    ctx.scaleBy(x: s, y: -s)
    drawIcon(ctx, st, small: pixels <= 40)
    NSGraphicsContext.restoreGraphicsState()
    return rep
}

func savePNG(_ rep: NSBitmapImageRep, _ path: String) {
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
}

func drawRep(_ rep: NSBitmapImageRep, in r: CGRect, nearest: Bool) {
    let ctx = NSGraphicsContext.current!
    ctx.imageInterpolation = nearest ? .none : .high
    rep.draw(in: r, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
}

func label(_ s: String, _ p: CGPoint, size: CGFloat, color: NSColor, bold: Bool = false) {
    NSAttributedString(string: s, attributes: [.font: NSFont.systemFont(ofSize: size, weight: bold ? .bold : .regular), .foregroundColor: color])
        .draw(at: p)
}

/// 시안 3가지 비교 한 장: 시안마다 1024(512로 줄여 보임), 128·32·16 실제 크기(밝은·어두운 바탕), 32·16을 픽셀 그대로 6배 확대.
func sheet(_ out: String) {
    let W = 1640, rowH = 640, top = 90
    let H = top + rowH * variantOrder.count + 20
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: W, pixelsHigh: H, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    let g = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: g.cgContext, flipped: true)
    let ctx = g.cgContext
    ctx.translateBy(x: 0, y: CGFloat(H)); ctx.scaleBy(x: 1, y: -1)
    ctx.setFillColor(NSColor(white: 0.97, alpha: 1).cgColor); ctx.fill(CGRect(x: 0, y: 0, width: W, height: H))
    label("SpaceHUD 앱 아이콘 시안 · 1024px(512로 줄여 보임) · 128·32·16 실제 크기(밝은/어두운 바탕) · 32·16 픽셀 6배 확대", CGPoint(x: 30, y: 30), size: 22, color: .black, bold: true)
    for (i, v) in variantOrder.enumerated() {
        let y0 = CGFloat(top + i * rowH)
        label(variantNames[v]!, CGPoint(x: 30, y: y0 + 6), size: 24, color: .black, bold: true)
        let big = render(v, pixels: 1024)
        drawRep(big, in: CGRect(x: 20, y: y0 + 50, width: 560, height: 560), nearest: false)
        // 실제 크기: 밝은 바탕, 어두운 바탕
        for (j, dark) in [false, true].enumerated() {
            let bx: CGFloat = 610, by = y0 + 60 + CGFloat(j) * 270, bw: CGFloat = 340, bh: CGFloat = 230
            ctx.setFillColor(dark ? NSColor(srgbRed: 0.12, green: 0.12, blue: 0.14, alpha: 1).cgColor : NSColor.white.cgColor)
            ctx.fill(CGRect(x: bx, y: by, width: bw, height: bh))
            var x = bx + 20
            for px in [128, 32, 16] {
                let r = render(v, pixels: px)
                drawRep(r, in: CGRect(x: x, y: by + 20, width: CGFloat(px), height: CGFloat(px)), nearest: true)
                label("\(px)", CGPoint(x: x, y: by + 20 + 132), size: 14, color: dark ? .white : .darkGray)
                x += CGFloat(px) + 30
            }
            // Finder 목록처럼 16px 옆에 이름
            let r16 = render(v, pixels: 16), r32 = render(v, pixels: 32)
            drawRep(r16, in: CGRect(x: bx + 20, y: by + 182, width: 16, height: 16), nearest: true)
            label("SpaceHUD", CGPoint(x: bx + 42, y: by + 181), size: 13, color: dark ? .white : .black)
            drawRep(r32, in: CGRect(x: bx + 150, y: by + 175, width: 32, height: 32), nearest: true)
        }
        // 확대
        let ex: CGFloat = 990
        label("32px ×6", CGPoint(x: ex, y: y0 + 34), size: 14, color: .darkGray)
        drawRep(render(v, pixels: 32), in: CGRect(x: ex, y: y0 + 56, width: 192, height: 192), nearest: true)
        label("16px ×6 (+ 레티나 16@2x=32px)", CGPoint(x: ex + 220, y: y0 + 34), size: 14, color: .darkGray)
        drawRep(render(v, pixels: 16), in: CGRect(x: ex + 220, y: y0 + 56, width: 96, height: 96), nearest: true)
        label("64px ×3", CGPoint(x: ex, y: y0 + 300), size: 14, color: .darkGray)
        drawRep(render(v, pixels: 64), in: CGRect(x: ex, y: y0 + 322, width: 192, height: 192), nearest: true)
        label("128px ×1.5", CGPoint(x: ex + 220, y: y0 + 300), size: 14, color: .darkGray)
        drawRep(render(v, pixels: 128), in: CGRect(x: ex + 220, y: y0 + 322, width: 192, height: 192), nearest: false)
    }
    NSGraphicsContext.restoreGraphicsState()
    savePNG(rep, out)
}

let args = CommandLine.arguments
switch args.count > 1 ? args[1] : "" {
case "png":
    savePNG(render(args[2], pixels: Int(args[3])!), args[4])
case "iconset":
    let dir = args[3]
    try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    for (pt, scale) in [(16, 1), (16, 2), (32, 1), (32, 2), (128, 1), (128, 2), (256, 1), (256, 2), (512, 1), (512, 2)] {
        let name = scale == 1 ? "icon_\(pt)x\(pt).png" : "icon_\(pt)x\(pt)@2x.png"
        savePNG(render(args[2], pixels: pt * scale), dir + "/" + name)
    }
case "sheet":
    sheet(args[2])
default:
    FileHandle.standardError.write("usage: AppIcon png <variant> <px> <out> | iconset <variant> <dir> | sheet <out>\n".data(using: .utf8)!)
    exit(2)
}
