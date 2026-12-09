// Generates the app icon as a 1024 px PNG.
//
// Usage: swift scripts/make-icon.swift [design] [output]
//
//   design   classic (default), monogram, alarm, pulse, letter or wordmark
//   output   default: Support/AppIcon.png
//
// Drawn with Core Graphics paths only: SF Symbols may not be used in app icons, and the
// icon must not contain Atlassian marks or resemble them (no blue gradient).
import AppKit

let designs = ["classic", "monogram", "alarm", "pulse", "letter", "wordmark"]
let arguments = Array(CommandLine.arguments.dropFirst())
let design = arguments.first ?? "classic"
let output = arguments.dropFirst().first ?? "Support/AppIcon.png"
guard designs.contains(design) else {
    FileHandle.standardError.write("unknown design '\(design)'. Choose one of: \(designs.joined(separator: ", "))\n".data(using: .utf8)!)
    exit(2)
}

let size = 1024

guard let context = CGContext(
    data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
    space: CGColorSpace(name: CGColorSpace.sRGB)!,
    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
else { fatalError("Could not create a bitmap context") }

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}

func radians(_ degrees: CGFloat) -> CGFloat { degrees * .pi / 180 }

// Background: rounded square on the macOS icon grid (824 pt body, 100 pt margin).
let body = CGRect(x: 100, y: 100, width: 824, height: 824)
let bodyPath = CGPath(roundedRect: body, cornerWidth: 185, cornerHeight: 185, transform: nil)

/// Fills the icon body with a vertical gradient from `top` to `bottom`.
func drawBackground(top: UInt32, bottom: UInt32) {
    context.saveGState()
    context.addPath(bodyPath)
    context.clip()
    let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                              colors: [color(top), color(bottom)] as CFArray, locations: [0, 1])!
    context.drawLinearGradient(gradient, start: CGPoint(x: 512, y: body.maxY), end: CGPoint(x: 512, y: body.minY), options: [])
    context.restoreGState()
}

/// Draws `shapes` as one group with a single soft shadow (overlapping parts do not double it).
func withShadow(blur: CGFloat = 28, offsetY: CGFloat = -12, alpha: CGFloat = 0.25, shadowColor: UInt32 = 0x000000,
                _ shapes: () -> Void) {
    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: offsetY), blur: blur, color: color(shadowColor, alpha))
    context.beginTransparencyLayer(auxiliaryInfo: nil)
    shapes()
    context.endTransparencyLayer()
    context.restoreGState()
}

/// The generic white bell with a red dot on a blue rounded square (the current icon).
func drawClassic() {
    drawBackground(top: 0x5B8CFF, bottom: 0x2F4FD0)
    withShadow {
        context.setFillColor(color(0xFFFFFF))
        // Bell body.
        let bell = CGMutablePath()
        bell.move(to: CGPoint(x: 290, y: 372))
        bell.addCurve(to: CGPoint(x: 362, y: 560), control1: CGPoint(x: 334, y: 410), control2: CGPoint(x: 362, y: 470))
        bell.addLine(to: CGPoint(x: 362, y: 600))
        bell.addCurve(to: CGPoint(x: 512, y: 742), control1: CGPoint(x: 362, y: 690), control2: CGPoint(x: 428, y: 742))
        bell.addCurve(to: CGPoint(x: 662, y: 600), control1: CGPoint(x: 596, y: 742), control2: CGPoint(x: 662, y: 690))
        bell.addLine(to: CGPoint(x: 662, y: 560))
        bell.addCurve(to: CGPoint(x: 734, y: 372), control1: CGPoint(x: 662, y: 470), control2: CGPoint(x: 690, y: 410))
        bell.closeSubpath()
        // Each part is filled on its own so overlapping parts do not cancel out.
        context.addPath(bell)
        context.fillPath()
        // Rim.
        context.addPath(CGPath(roundedRect: CGRect(x: 262, y: 328, width: 500, height: 60), cornerWidth: 30, cornerHeight: 30, transform: nil))
        context.fillPath()
        // Knob on top.
        context.fillEllipse(in: CGRect(x: 484, y: 730, width: 56, height: 56))
        // Clapper.
        context.fillEllipse(in: CGRect(x: 456, y: 238, width: 112, height: 112))
    }
    // Notification dot.
    context.setFillColor(color(0xFF5A4E))
    context.fillEllipse(in: CGRect(x: 612, y: 612, width: 150, height: 150))
    context.setStrokeColor(color(0xFFFFFF))
    context.setLineWidth(18)
    context.strokeEllipse(in: CGRect(x: 612, y: 612, width: 150, height: 150))
}

/// A bold geometric "A" that stands on a bell rim with a clapper, ringing, on a sunset orange square.
func drawMonogram() {
    drawBackground(top: 0xFFB547, bottom: 0xF2542D)
    let ink = color(0x2A1A3A)

    // Ringing arcs beside the apex.
    context.saveGState()
    context.setStrokeColor(color(0xFFFFFF, 0.85))
    context.setLineCap(.round)
    context.setLineWidth(30)
    let apex = CGPoint(x: 512, y: 742)
    for (radius, alpha) in [(150.0, 0.9), (225.0, 0.55)] as [(CGFloat, CGFloat)] {
        context.setStrokeColor(color(0xFFFFFF, alpha))
        context.addArc(center: apex, radius: radius, startAngle: radians(-5), endAngle: radians(35), clockwise: false)
        context.strokePath()
        context.addArc(center: apex, radius: radius, startAngle: radians(145), endAngle: radians(185), clockwise: false)
        context.strokePath()
    }
    context.restoreGState()

    withShadow(blur: 24, offsetY: -10, alpha: 0.3, shadowColor: 0x5A1A00) {
        context.setStrokeColor(ink)
        context.setFillColor(ink)
        context.setLineJoin(.round)
        context.setLineCap(.round)
        // Legs of the A meeting at a rounded apex.
        context.setLineWidth(128)
        context.move(to: CGPoint(x: 330, y: 380))
        context.addLine(to: apex)
        context.addLine(to: CGPoint(x: 694, y: 380))
        context.strokePath()
        // Crossbar.
        context.setLineWidth(76)
        context.move(to: CGPoint(x: 420, y: 520))
        context.addLine(to: CGPoint(x: 604, y: 520))
        context.strokePath()
        // Bell rim the A stands on.
        context.addPath(CGPath(roundedRect: CGRect(x: 238, y: 300, width: 548, height: 88), cornerWidth: 44, cornerHeight: 44, transform: nil))
        context.fillPath()
        // Clapper.
        context.fillEllipse(in: CGRect(x: 457, y: 176, width: 110, height: 110))
    }
}

/// A red twin-bell alarm clock on a warm cream square.
func drawAlarm() {
    drawBackground(top: 0xFFF3DC, bottom: 0xF3D9AE)
    let red = color(0xE5402B)
    let darkRed = color(0xB82A1A)
    let ink = color(0x2B2B33)
    let center = CGPoint(x: 512, y: 470)

    withShadow(blur: 30, offsetY: -14, alpha: 0.28, shadowColor: 0x6B3A00) {
        // Legs.
        context.setStrokeColor(darkRed)
        context.setLineCap(.round)
        context.setLineWidth(46)
        for direction in [-1.0, 1.0] as [CGFloat] {
            context.move(to: CGPoint(x: center.x + direction * 170, y: center.y - 200))
            context.addLine(to: CGPoint(x: center.x + direction * 230, y: center.y - 290))
            context.strokePath()
        }
        // Hammer between the bells.
        context.setLineWidth(34)
        context.move(to: CGPoint(x: center.x, y: center.y + 250))
        context.addLine(to: CGPoint(x: center.x, y: center.y + 318))
        context.strokePath()
        context.setFillColor(darkRed)
        context.addPath(CGPath(roundedRect: CGRect(x: center.x - 52, y: center.y + 300, width: 104, height: 40), cornerWidth: 20, cornerHeight: 20, transform: nil))
        context.fillPath()
        // Twin bells: domes tilted outwards above the body.
        context.setFillColor(red)
        for direction in [-1.0, 1.0] as [CGFloat] {
            context.saveGState()
            context.translateBy(x: center.x + direction * 205, y: center.y + 215)
            context.rotate(by: radians(-direction * 38))
            context.move(to: CGPoint(x: -118, y: 0))
            context.addArc(center: .zero, radius: 118, startAngle: .pi, endAngle: 0, clockwise: true)
            context.closePath()
            context.fillPath()
            context.restoreGState()
        }
        // Body.
        context.setFillColor(red)
        context.fillEllipse(in: CGRect(x: center.x - 270, y: center.y - 270, width: 540, height: 540))
    }

    // Face.
    context.setFillColor(color(0xFFFBF2))
    context.fillEllipse(in: CGRect(x: center.x - 205, y: center.y - 205, width: 410, height: 410))
    // Hour ticks at 12, 3, 6 and 9.
    context.setStrokeColor(ink)
    context.setLineCap(.round)
    context.setLineWidth(22)
    for step in 0..<4 {
        let angle = radians(CGFloat(step) * 90)
        context.move(to: CGPoint(x: center.x + cos(angle) * 160, y: center.y + sin(angle) * 160))
        context.addLine(to: CGPoint(x: center.x + cos(angle) * 180, y: center.y + sin(angle) * 180))
        context.strokePath()
    }
    // Hands at 10:10.
    context.setLineWidth(30)
    context.move(to: center)
    context.addLine(to: CGPoint(x: center.x + cos(radians(150)) * 110, y: center.y + sin(radians(150)) * 110))
    context.strokePath()
    context.setLineWidth(22)
    context.move(to: center)
    context.addLine(to: CGPoint(x: center.x + cos(radians(30)) * 150, y: center.y + sin(radians(30)) * 150))
    context.strokePath()
    context.setFillColor(red)
    context.fillEllipse(in: CGRect(x: center.x - 26, y: center.y - 26, width: 52, height: 52))
}

/// A glowing dot sending out notification waves on a graphite square.
func drawPulse() {
    drawBackground(top: 0x34363F, bottom: 0x111216)
    let center = CGPoint(x: 512, y: 512)

    // Faint full rings for depth.
    context.setStrokeColor(color(0xFFFFFF, 0.06))
    context.setLineWidth(4)
    for radius in [170.0, 260.0, 350.0] as [CGFloat] {
        context.strokeEllipse(in: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
    }

    // Waves on both sides, warmer and fainter further out.
    context.setLineCap(.round)
    let waves: [(radius: CGFloat, width: CGFloat, hex: UInt32, alpha: CGFloat)] = [
        (170, 44, 0xFF5C7A, 1.0),
        (260, 40, 0xFF8A4C, 0.85),
        (350, 36, 0xFFC046, 0.65),
    ]
    for wave in waves {
        context.saveGState()
        context.setShadow(offset: .zero, blur: 36, color: color(wave.hex, 0.9))
        context.setStrokeColor(color(wave.hex, wave.alpha))
        context.setLineWidth(wave.width)
        context.addArc(center: center, radius: wave.radius, startAngle: radians(-40), endAngle: radians(40), clockwise: false)
        context.strokePath()
        context.addArc(center: center, radius: wave.radius, startAngle: radians(140), endAngle: radians(220), clockwise: false)
        context.strokePath()
        context.restoreGState()
    }

    // Glowing core.
    context.saveGState()
    context.setShadow(offset: .zero, blur: 70, color: color(0xFF5C7A, 1))
    context.setFillColor(color(0xFF5C7A))
    context.fillEllipse(in: CGRect(x: center.x - 82, y: center.y - 82, width: 164, height: 164))
    context.restoreGState()
    context.setFillColor(color(0xFFE3E9))
    context.fillEllipse(in: CGRect(x: center.x - 34, y: center.y - 34, width: 68, height: 68))
}

/// Flat background with centred text in the system font. `letter` = "A", `wordmark` = "Atlarm".
func drawText(_ text: String, pointSize: CGFloat, kern: CGFloat) {
    context.saveGState()
    context.addPath(bodyPath)
    context.clip()
    context.setFillColor(color(0x18181B))
    context.fill(body)
    context.restoreGState()
    let font = NSFont.systemFont(ofSize: pointSize, weight: .bold)
    let attributes: [NSAttributedString.Key: Any] = [
        .font: font, .foregroundColor: NSColor.white, .kern: kern,
    ]
    let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attributes))
    let bounds = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
    context.textPosition = CGPoint(x: 512 - bounds.midX, y: 512 - bounds.midY)
    CTLineDraw(line, context)
}

switch design {
case "letter": drawText("A", pointSize: 560, kern: 0)
case "wordmark": drawText("Atlarm", pointSize: 210, kern: -6)
case "monogram": drawMonogram()
case "alarm": drawAlarm()
case "pulse": drawPulse()
default: drawClassic()
}

guard let image = context.makeImage(),
      let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
else { fatalError("Could not encode PNG") }
try data.write(to: URL(fileURLWithPath: output))
print("Wrote \(output) (\(size)x\(size), \(design))")
