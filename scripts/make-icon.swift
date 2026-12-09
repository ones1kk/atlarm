// Generates the generic app icon (a white bell on a blue rounded square) as a 1024 px PNG.
//
// Usage: swift scripts/make-icon.swift Support/AppIcon.png
//
// Drawn with Core Graphics paths only: SF Symbols may not be used in app icons, and the
// icon must not contain Atlassian marks.
import AppKit

let output = CommandLine.arguments.dropFirst().first ?? "Support/AppIcon.png"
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

// Background: rounded square on the macOS icon grid (824 pt body, 100 pt margin).
let body = CGRect(x: 100, y: 100, width: 824, height: 824)
let background = CGPath(roundedRect: body, cornerWidth: 185, cornerHeight: 185, transform: nil)
context.saveGState()
context.addPath(background)
context.clip()
let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                          colors: [color(0x5B8CFF), color(0x2F4FD0)] as CFArray, locations: [0, 1])!
context.drawLinearGradient(gradient, start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])
context.restoreGState()

// Soft shadow under the bell. A transparency layer gives the combined shape one shadow.
context.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: color(0x000000, 0.25))
context.beginTransparencyLayer(auxiliaryInfo: nil)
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
context.endTransparencyLayer()

// Notification dot.
context.setShadow(offset: .zero, blur: 0, color: nil)
context.setFillColor(color(0xFF5A4E))
context.fillEllipse(in: CGRect(x: 612, y: 612, width: 150, height: 150))
context.setStrokeColor(color(0xFFFFFF))
context.setLineWidth(18)
context.strokeEllipse(in: CGRect(x: 612, y: 612, width: 150, height: 150))

guard let image = context.makeImage(),
      let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
else { fatalError("Could not encode PNG") }
try data.write(to: URL(fileURLWithPath: output))
print("Wrote \(output) (\(size)x\(size))")
