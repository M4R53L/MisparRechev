import SwiftUI
import AppKit
import CoreImage
import CoreImage.CIFilterBuiltins
import UniformTypeIdentifiers

// App Store screenshot 02: turns the Unsplash photo FrKX2BwYgFE (Hyundai Motor
// Group, Unsplash License) into scanner-car.jpg: removes the maker badges and
// lays the Israeli plate 11-111-11 over the original plate.
// Usage: swift edit_car.swift <in.jpg> <out.jpg>
// Pixel rects are top-left based, in the 2400x3607 source.
let args = CommandLine.arguments
let input = CIImage(contentsOf: URL(fileURLWithPath: args[1]))!
let H = input.extent.height
func flip(_ r: CGRect) -> CGRect { CGRect(x: r.minX, y: H - r.maxY, width: r.width, height: r.height) }

/// Covers `target` with the paint at `source` (same size), feathered edges.
func clone(_ image: CIImage, target: CGRect, from source: CGRect, feather: CGFloat = 8) -> CIImage {
    let t = flip(target), s = flip(source)
    let patch = image.cropped(to: s).transformed(by: .init(translationX: t.minX - s.minX, y: t.minY - s.minY))
    let mask = CIImage(color: .white).cropped(to: t.insetBy(dx: feather, dy: feather))
        .composited(over: CIImage(color: .black).cropped(to: image.extent))
        .applyingGaussianBlur(sigma: feather / 2).cropped(to: image.extent)
    let blend = CIFilter.blendWithMask()
    blend.inputImage = patch.composited(over: image)
    blend.backgroundImage = image
    blend.maskImage = mask
    return blend.outputImage!.cropped(to: image.extent)
}

/// Fills each rect row by row, blending the paint just left and right of it,
/// plus a little grain so it matches the photo.
func inpaint(_ image: CIImage, rects: [CGRect]) -> CIImage {
    let w = Int(image.extent.width), h = Int(image.extent.height)
    var px = [UInt8](repeating: 0, count: w * h * 4)
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let cg = CIContext().createCGImage(image, from: image.extent)!
    let ctx = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                        space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
    // The bitmap rows run top-down here, matching the top-left rects.
    var rng = SystemRandomNumberGenerator()
    for r in rects {
        let x0 = Int(r.minX), x1 = Int(r.maxX)
        for y in Int(r.minY)..<Int(r.maxY) {
            func avg(_ xs: ClosedRange<Int>, _ c: Int) -> Double {
                Double(xs.reduce(0) { $0 + Int(px[(y * w + $1) * 4 + c]) }) / Double(xs.count)
            }
            for c in 0..<3 {
                let left = avg((x0 - 8)...(x0 - 3), c), right = avg((x1 + 3)...(x1 + 8), c)
                for x in x0..<x1 {
                    let t = Double(x - x0) / Double(x1 - x0)
                    let v = left + (right - left) * t + Double(Int.random(in: -3...3, using: &rng))
                    px[(y * w + x) * 4 + c] = UInt8(max(0, min(255, v)))
                }
            }
        }
    }
    let out = ctx.makeImage()!
    return CIImage(cgImage: out)
}

var img = inpaint(input, rects: [
    CGRect(x: 1088, y: 1834, width: 196, height: 52),   // KIA logo on the spoiler lip
    CGRect(x: 632, y: 2172, width: 206, height: 34),    // SORENTO badge
    CGRect(x: 1648, y: 2176, width: 82, height: 28),    // HEV badge
])
let soft = img.applyingGaussianBlur(sigma: 1.2).cropped(to: img.extent)
for r in [CGRect(x: 1080, y: 1828, width: 212, height: 64), CGRect(x: 624, y: 2166, width: 222, height: 46), CGRect(x: 1640, y: 2170, width: 98, height: 40)] {
    img = soft.cropped(to: flip(r)).composited(over: img)
}

// The Israeli plate, drawn at 2x and laid over the Korean one.
let plateRect = CGRect(x: 945, y: 1955, width: 476, height: 102)
struct IsraeliPlate: View {
    var body: some View {
        let h: CGFloat = 204
        HStack(spacing: 0) {
            VStack(spacing: 2) {
                Spacer(minLength: 0)
                Text("IL").font(.system(size: h * 0.20, weight: .heavy))
                Text("ישראל").font(.system(size: h * 0.10, weight: .bold))
            }
            .foregroundStyle(.white)
            .padding(.bottom, h * 0.08)
            .frame(width: h * 0.34)
            .frame(maxHeight: .infinity)
            .background(Color(red: 0.0, green: 0.22, blue: 0.62))
            Text("11-111-11")
                .font(.system(size: h * 0.70, weight: .bold).width(.condensed).monospacedDigit())
                .foregroundStyle(Color(white: 0.06))
                .frame(maxWidth: .infinity)
        }
        .background(Color(red: 0.98, green: 0.80, blue: 0.0))
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color(white: 0.08), lineWidth: 7))
        .frame(width: 952, height: h)
        .environment(\.layoutDirection, .leftToRight)
    }
}
let cg: CGImage = MainActor.assumeIsolated {
    let renderer = ImageRenderer(content: IsraeliPlate())
    renderer.scale = 1
    return renderer.cgImage!
}
var plate = CIImage(cgImage: cg)
// Match the photo: soft dusk light, darker at the bottom, a little blur.
plate = plate.applyingFilter("CIColorControls", parameters: [kCIInputBrightnessKey: -0.10, kCIInputSaturationKey: 0.85, kCIInputContrastKey: 0.92])
let sx = plateRect.width / plate.extent.width, sy = plateRect.height / plate.extent.height
let t = flip(plateRect)
plate = plate.transformed(by: CGAffineTransform(scaleX: sx, y: sy).concatenating(.init(translationX: t.minX, y: t.minY)))
let shade = CIFilter.linearGradient()
shade.point0 = CGPoint(x: 0, y: t.maxY); shade.color0 = CIColor(red: 1, green: 1, blue: 1)
shade.point1 = CGPoint(x: 0, y: t.minY); shade.color1 = CIColor(red: 0.82, green: 0.82, blue: 0.84)
plate = plate.applyingFilter("CIMultiplyCompositing", parameters: [kCIInputBackgroundImageKey: shade.outputImage!.cropped(to: plate.extent)])
plate = plate.applyingGaussianBlur(sigma: 0.7).cropped(to: plate.extent)
img = plate.composited(over: img)

let ctx = CIContext()
try! ctx.writeJPEGRepresentation(of: img, to: URL(fileURLWithPath: args[2]),
                                 colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!,
                                 options: [kCGImageDestinationLossyCompressionQuality as CIImageRepresentationOption: 0.92])
print("wrote \(args[2])")
