// Center an arbitrary logo on a transparent 256px canvas.
//
// App bundles already have their own icon shape; use appicon.swift for those.
// This helper is for vendor logo files that may be wide or tall.
//
// Usage: swift scripts/normalize_logo.swift <input> <output.png>

import AppKit
import Foundation

let arguments = CommandLine.arguments
guard arguments.count == 3 else {
    fputs("usage: normalize_logo.swift <input> <output.png>\n", stderr)
    exit(2)
}

guard let image = NSImage(contentsOfFile: arguments[1]) else {
    fputs("could not read \(arguments[1])\n", stderr)
    exit(1)
}

let canvasSize: CGFloat = 256
let contentSize: CGFloat = 204
let canvas = NSImage(size: NSSize(width: canvasSize, height: canvasSize))

canvas.lockFocus()
NSColor.clear.setFill()
NSRect(x: 0, y: 0, width: canvasSize, height: canvasSize).fill()

let scale = min(contentSize / image.size.width, contentSize / image.size.height)
let width = image.size.width * scale
let height = image.size.height * scale
let rect = NSRect(
    x: (canvasSize - width) / 2,
    y: (canvasSize - height) / 2,
    width: width,
    height: height
)
// Vendor badges are square artwork; clip them to the macOS icon silhouette so
// the catalog never shows a hard-edged square next to real app icons.
if abs(width - height) <= 2 {
    let radius = width * 0.2237
    let shape = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
    shape.addClip()
}

image.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1)
canvas.unlockFocus()

guard
    let tiff = canvas.tiffRepresentation,
    let representation = NSBitmapImageRep(data: tiff),
    let png = representation.representation(using: .png, properties: [:])
else {
    fputs("could not render \(arguments[1])\n", stderr)
    exit(1)
}

try png.write(to: URL(fileURLWithPath: arguments[2]))
