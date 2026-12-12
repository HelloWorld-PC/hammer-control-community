import AppKit

let output = CommandLine.arguments.dropFirst().first ?? "AppIcon-1024.png"
let size: CGFloat = 1024

guard let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil,
    pixelsWide: Int(size),
    pixelsHigh: Int(size),
    bitsPerSample: 8,
    samplesPerPixel: 4,
    hasAlpha: true,
    isPlanar: false,
    colorSpaceName: .deviceRGB,
    bytesPerRow: 0,
    bitsPerPixel: 0
), let context = NSGraphicsContext(bitmapImageRep: rep) else {
    fatalError("Could not create the bitmap context")
}

NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = context

let canvas = NSRect(x: 0, y: 0, width: size, height: size)
NSColor.clear.setFill()
canvas.fill()

let tile = NSRect(x: 100, y: 100, width: 824, height: 824)
let tilePath = NSBezierPath(roundedRect: tile, xRadius: 184, yRadius: 184)

NSGraphicsContext.current?.saveGraphicsState()
let shadow = NSShadow()
shadow.shadowBlurRadius = 26
shadow.shadowOffset = NSSize(width: 0, height: -12)
shadow.shadowColor = NSColor.black.withAlphaComponent(0.18)
shadow.set()

let gradient = NSGradient(colors: [
    NSColor(calibratedRed: 1.000, green: 0.996, blue: 0.984, alpha: 1),
    NSColor(calibratedRed: 0.957, green: 0.941, blue: 0.910, alpha: 1),
])!
gradient.draw(in: tilePath, angle: -90)
NSGraphicsContext.current?.restoreGraphicsState()

NSColor.white.withAlphaComponent(0.38).setStroke()
let border = NSBezierPath(roundedRect: tile.insetBy(dx: 1.5, dy: 1.5), xRadius: 182, yRadius: 182)
border.lineWidth = 3
border.stroke()

let forge = NSColor(calibratedRed: 0.918, green: 0.345, blue: 0.047, alpha: 1)
forge.setFill()

let scale: CGFloat = 440 / 32
let originX = (size - 440) / 2
let originY = (size - 440) / 2

func point(_ x: CGFloat, _ y: CGFloat) -> NSPoint {
    NSPoint(x: originX + x * scale, y: originY + (32 - y) * scale)
}

let mark = NSBezierPath()
mark.move(to: point(4.4, 7.2))
mark.line(to: point(27.6, 7.2))
mark.line(to: point(23.6, 14.2))
mark.line(to: point(18.5, 14.2))
mark.line(to: point(18.5, 18.4))
mark.line(to: point(22.8, 18.4))
mark.line(to: point(22.8, 21.7))
mark.line(to: point(9.2, 21.7))
mark.line(to: point(9.2, 18.4))
mark.line(to: point(13.5, 18.4))
mark.line(to: point(13.5, 14.2))
mark.line(to: point(8.5, 14.2))
mark.close()
mark.fill()

let base = NSRect(
    x: originX + 7.6 * scale,
    y: originY + (32 - 23.8 - 3.4) * scale,
    width: 16.8 * scale,
    height: 3.4 * scale
)
NSBezierPath(rect: base).fill()

NSGraphicsContext.restoreGraphicsState()

guard let png = rep.representation(using: .png, properties: [:]) else {
    fatalError("Could not encode the icon")
}

try! png.write(to: URL(fileURLWithPath: output))
