import SwiftUI
import AppKit
import ImageIO
import UniformTypeIdentifiers

// App Store "Header and Search Results" creative assets for מספר רכב.
// Header: 3840x1646 (21:9), safe area 1646x661 at (1097,493).
// Search results: 3840x2560 (3:2), safe area 2168x1030 at (836,765).

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255, opacity: 1)
    }
}

let navyTop = Color(hex: 0x1C2E55)
let navyBottom = Color(hex: 0x0A1330)
let yellow = Color(hex: 0xFFCC00)
let strip = Color(hex: 0x1B4AA0)
let ink = Color(hex: 0x101010)

struct Plate: View {
    let number: String
    let height: CGFloat
    var ghost = false
    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: height * 0.02) {
                Spacer(minLength: 0)
                Text("IL").font(.system(size: height * 0.22, weight: .heavy, design: .rounded))
                Text("ישראל").font(.system(size: height * 0.075, weight: .bold))
            }
            .foregroundStyle(ghost ? Color.white.opacity(0.5) : .white)
            .padding(.bottom, height * 0.1)
            .frame(width: height * 0.36)
            .frame(maxHeight: .infinity)
            .background(ghost ? Color.white.opacity(0.06) : strip)
            Text(number)
                .font(.system(size: height * 0.62, weight: .heavy, design: .rounded).monospacedDigit())
                .foregroundStyle(ghost ? Color.white.opacity(0.5) : ink)
                .padding(.horizontal, height * 0.18)
                .frame(maxHeight: .infinity)
        }
        .frame(height: height)
        .background(ghost ? Color.white.opacity(0.03) : yellow)
        .clipShape(RoundedRectangle(cornerRadius: height * 0.12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: height * 0.12, style: .continuous)
            .strokeBorder(ghost ? Color.white.opacity(0.5) : ink, lineWidth: height * (ghost ? 0.02 : 0.035)))
        .environment(\.layoutDirection, .leftToRight)
        .fixedSize()
        .compositingGroup()
    }
}

/// Faint plates scattered in the outer (atmospheric) area.
struct Backdrop: View {
    let size: CGSize
    let plates: [(x: CGFloat, y: CGFloat, h: CGFloat, n: String, a: Double)]
    var body: some View {
        ZStack {
            LinearGradient(colors: [navyTop, navyBottom], startPoint: .top, endPoint: .bottom)
            RadialGradient(colors: [Color(hex: 0x2F5BB0).opacity(0.55), .clear],
                           center: .center, startRadius: 0, endRadius: size.width * 0.42)
            ForEach(Array(plates.enumerated()), id: \.offset) { _, p in
                Plate(number: p.n, height: p.h, ghost: true)
                    .opacity(p.a)
                    .blur(radius: p.h * 0.015)
                    .position(x: p.x * size.width, y: p.y * size.height)
            }
        }
        .frame(width: size.width, height: size.height)
    }
}

struct Chip: View {
    let text: String
    let dot: Color
    let scale: CGFloat
    var body: some View {
        HStack(spacing: 18 * scale) {
            Text(text).font(.system(size: 46 * scale, weight: .semibold))
            Circle().fill(dot).frame(width: 22 * scale, height: 22 * scale)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 40 * scale)
        .padding(.vertical, 22 * scale)
        .background(Capsule().fill(Color.white.opacity(0.12)))
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.18), lineWidth: 2 * scale))
        .environment(\.layoutDirection, .rightToLeft)
    }
}

let tagline = "כל רכב. כל הסיפור."

struct Header: View {
    var body: some View {
        let size = CGSize(width: 3840, height: 1646)
        ZStack {
            Backdrop(size: size, plates: [
                (0.10, 0.22, 230, "58-412-39", 0.16),
                (0.13, 0.80, 190, "71-905-62", 0.12),
                (0.90, 0.20, 210, "34-118-07", 0.14),
                (0.88, 0.80, 240, "26-770-81", 0.16),
            ])
            // Safe area 1646x661, centred at (1920, 823.5).
            VStack(spacing: 56) {
                Plate(number: "12-345-67", height: 330)
                    .shadow(color: .black.opacity(0.45), radius: 40, y: 18)
                Text(tagline)
                    .font(.system(size: 120, weight: .heavy))
                    .foregroundStyle(.white)
            }
            .frame(width: 1646, height: 661)
            .position(x: 1097 + 1646 / 2, y: 493 + 661 / 2)
        }
        .frame(width: size.width, height: size.height)
        .environment(\.layoutDirection, .rightToLeft)
    }
}

struct SearchResults: View {
    var body: some View {
        let size = CGSize(width: 3840, height: 2560)
        ZStack {
            Backdrop(size: size, plates: [
                (0.11, 0.17, 260, "58-412-39", 0.15),
                (0.09, 0.62, 220, "71-905-62", 0.12),
                (0.17, 0.90, 200, "403-12-905", 0.10),
                (0.90, 0.15, 240, "34-118-07", 0.14),
                (0.91, 0.58, 260, "26-770-81", 0.15),
                (0.82, 0.90, 210, "88-201-44", 0.10),
            ])
            // Safe area 2168x1030, centred at (1920, 1280).
            VStack(spacing: 70) {
                Plate(number: "12-345-67", height: 400)
                    .shadow(color: .black.opacity(0.45), radius: 48, y: 22)
                Text(tagline)
                    .font(.system(size: 150, weight: .heavy))
                    .foregroundStyle(.white)
                HStack(spacing: 28) {
                    Chip(text: "טסט ורישוי", dot: Color(hex: 0x4FD16A), scale: 1.25)
                    Chip(text: "ריקולים", dot: Color(hex: 0xFFC54A), scale: 1.25)
                    Chip(text: "בעלויות", dot: Color(hex: 0x5A8AD6), scale: 1.25)
                    Chip(text: "מחירון", dot: Color(hex: 0xFFCC00), scale: 1.25)
                }
            }
            .frame(width: 2168, height: 1030)
            .position(x: 836 + 2168 / 2, y: 765 + 1030 / 2)
        }
        .frame(width: size.width, height: size.height)
        .environment(\.layoutDirection, .rightToLeft)
    }
}

/// Renders opaque (no alpha channel) sRGB PNG.
@MainActor func write<V: View>(_ view: V, _ size: CGSize, _ path: String, guides: Bool) {
    let r = ImageRenderer(content: view)
    r.scale = 1
    guard let cg = r.cgImage else { fatalError("render failed") }
    let w = Int(size.width), h = Int(size.height)
    let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
    let out = ctx.makeImage()!
    let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: path) as CFURL,
                                               UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(dest, out, nil)
    CGImageDestinationFinalize(dest)
    print("wrote", path, w, "x", h)
}

let dir = CommandLine.arguments[1]
MainActor.assumeIsolated {
    write(Header(), CGSize(width: 3840, height: 1646), dir + "/header-3840x1646.png", guides: false)
    write(SearchResults(), CGSize(width: 3840, height: 2560), dir + "/search-results-3840x2560.png", guides: false)
}
