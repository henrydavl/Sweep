import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

// Draws the Sweep app icon at 1024pt and renders every size macOS asks for.
// Vector drawing rather than a scaled bitmap, so the 16pt menu-bar render stays
// as crisp as the 1024pt one in Finder.

let canvas: CGFloat = 1024

// macOS icon grid: the artwork sits in an 824pt rounded square centred in a
// 1024pt canvas, leaving the 100pt margin the system expects for shadows.
let inset: CGFloat = 100
let plateRect = CGRect(x: inset, y: inset, width: canvas - inset * 2, height: canvas - inset * 2)
let plateRadius: CGFloat = 185

func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
    CGColor(colorSpace: CGColorSpaceCreateDeviceRGB(), components: [r, g, b, a])!
}

let gradientTop    = rgb(0.31, 0.85, 0.72)   // mint
let gradientBottom = rgb(0.08, 0.40, 0.85)   // deep blue
let handleLight    = rgb(0.94, 0.77, 0.55)
let handleShade    = rgb(0.82, 0.60, 0.36)
let ferruleColor   = rgb(0.72, 0.48, 0.25)
let bristleColor   = rgb(0.98, 0.93, 0.82)
let bristleLine    = rgb(0.86, 0.77, 0.60)

func draw(into ctx: CGContext) {
    ctx.setAllowsAntialiasing(true)
    ctx.interpolationQuality = .high

    // Rounded plate, clipped once so everything below stays inside it.
    let plate = CGPath(roundedRect: plateRect, cornerWidth: plateRadius,
                       cornerHeight: plateRadius, transform: nil)
    ctx.saveGState()
    ctx.addPath(plate)
    ctx.clip()

    let space = CGColorSpaceCreateDeviceRGB()
    if let gradient = CGGradient(colorsSpace: space,
                                 colors: [gradientTop, gradientBottom] as CFArray,
                                 locations: [0, 1]) {
        ctx.drawLinearGradient(gradient,
                               start: CGPoint(x: 0, y: plateRect.maxY),
                               end: CGPoint(x: 0, y: plateRect.minY),
                               options: [])
    }

    // Soft highlight across the top, the way physical glass catches light.
    if let gloss = CGGradient(colorsSpace: space,
                              colors: [rgb(1, 1, 1, 0.22), rgb(1, 1, 1, 0)] as CFArray,
                              locations: [0, 1]) {
        ctx.drawLinearGradient(gloss,
                               start: CGPoint(x: 0, y: plateRect.maxY),
                               end: CGPoint(x: 0, y: plateRect.midY),
                               options: [])
    }

    drawDust(ctx)
    drawBroom(ctx)
    ctx.restoreGState()
}

/// Particles being swept, trailing away from the broom head.
func drawDust(_ ctx: CGContext) {
    // Placed along the sweep direction, trailing from the head's leading
    // corner at roughly (540, 170), so they read as debris being pushed rather
    // than as decoration floating nearby.
    let motes: [(CGFloat, CGFloat, CGFloat, CGFloat)] = [
        (432, 214, 24, 0.88),
        (346, 262, 16, 0.64),
        (300, 176, 12, 0.46),
    ]
    for (x, y, r, alpha) in motes {
        ctx.setFillColor(rgb(1, 1, 1, alpha))
        ctx.fillEllipse(in: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
    }
}

func drawBroom(_ ctx: CGContext) {
    ctx.saveGState()
    // Build the broom upright around a local origin at the joint, then tilt the
    // whole thing — far easier to reason about than rotated coordinates.
    ctx.translateBy(x: 560, y: 540)
    ctx.rotate(by: 24 * .pi / 180)

    ctx.setShadow(offset: CGSize(width: 0, height: -18), blur: 34, color: rgb(0, 0, 0, 0.28))

    // Handle
    let handle = CGPath(roundedRect: CGRect(x: -32, y: -20, width: 64, height: 350),
                        cornerWidth: 32, cornerHeight: 32, transform: nil)
    ctx.addPath(handle)
    ctx.setFillColor(handleLight)
    ctx.fillPath()

    ctx.setShadow(offset: .zero, blur: 0, color: nil)

    // Shaded right edge gives the handle roundness without a gradient.
    ctx.saveGState()
    ctx.addPath(handle)
    ctx.clip()
    ctx.setFillColor(handleShade)
    ctx.fill(CGRect(x: 10, y: -20, width: 22, height: 350))
    ctx.restoreGState()

    // Ferrule — the band clamping bristles to the handle.
    ctx.addPath(CGPath(roundedRect: CGRect(x: -80, y: -96, width: 160, height: 92),
                       cornerWidth: 26, cornerHeight: 26, transform: nil))
    ctx.setFillColor(ferruleColor)
    ctx.fillPath()

    // Bristle head: a trapezoid flaring out, with the bottom corners rounded.
    let head = CGMutablePath()
    let a = CGPoint(x: -88, y: -86), b = CGPoint(x: 88, y: -86)
    let c = CGPoint(x: 168, y: -330), d = CGPoint(x: -168, y: -330)
    head.move(to: a)
    head.addLine(to: b)
    head.addArc(tangent1End: c, tangent2End: d, radius: 34)
    head.addArc(tangent1End: d, tangent2End: a, radius: 34)
    head.closeSubpath()

    ctx.addPath(head)
    ctx.setFillColor(bristleColor)
    ctx.fillPath()

    // Suggest individual bristles. Clipped to the head so nothing spills, and
    // kept low-contrast so they read as texture, not clutter, at small sizes.
    ctx.saveGState()
    ctx.addPath(head)
    ctx.clip()
    ctx.setStrokeColor(bristleLine)
    ctx.setLineWidth(11)
    ctx.setLineCap(.round)
    for t in [-0.55, -0.18, 0.18, 0.55] as [CGFloat] {
        ctx.move(to: CGPoint(x: t * 176, y: -96))
        ctx.addLine(to: CGPoint(x: t * 336, y: -318))
    }
    ctx.strokePath()
    ctx.restoreGState()

    ctx.restoreGState()
}

// MARK: - Rendering

func render(size: CGFloat) -> CGImage? {
    guard let ctx = CGContext(data: nil, width: Int(size), height: Int(size),
                              bitsPerComponent: 8, bytesPerRow: 0,
                              space: CGColorSpaceCreateDeviceRGB(),
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { return nil }
    ctx.scaleBy(x: size / canvas, y: size / canvas)
    draw(into: ctx)
    return ctx.makeImage()
}

func write(_ image: CGImage, to url: URL) {
    guard let dest = CGImageDestinationCreateWithURL(
        url as CFURL, UTType.png.identifier as CFString, 1, nil) else { return }
    CGImageDestinationAddImage(dest, image, nil)
    CGImageDestinationFinalize(dest)
}

let outputDir = URL(fileURLWithPath: CommandLine.arguments.count > 1
                    ? CommandLine.arguments[1] : "build/Sweep.iconset")
try? FileManager.default.createDirectory(at: outputDir, withIntermediateDirectories: true)

// The exact set `iconutil` expects.
let variants: [(name: String, pixels: CGFloat)] = [
    ("icon_16x16", 16),      ("icon_16x16@2x", 32),
    ("icon_32x32", 32),      ("icon_32x32@2x", 64),
    ("icon_128x128", 128),   ("icon_128x128@2x", 256),
    ("icon_256x256", 256),   ("icon_256x256@2x", 512),
    ("icon_512x512", 512),   ("icon_512x512@2x", 1024),
]

for variant in variants {
    guard let image = render(size: variant.pixels) else {
        FileHandle.standardError.write(Data("failed to render \(variant.name)\n".utf8))
        exit(1)
    }
    write(image, to: outputDir.appending(path: "\(variant.name).png"))
}
print("wrote \(variants.count) sizes to \(outputDir.path)")
