// Render an app bundle's icon to a 1024px PNG.
//
// Usage: swift scripts/appicon.swift /Applications/Slack.app /tmp/slack.png

import AppKit
import Foundation

let arguments = CommandLine.arguments
guard arguments.count == 3 else {
    fputs("usage: appicon.swift <app-bundle> <output.png>\n", stderr)
    exit(2)
}

let source = arguments[1]
let output = arguments[2]
let image = NSWorkspace.shared.icon(forFile: source)
image.size = NSSize(width: 1024, height: 1024)

guard
    let tiff = image.tiffRepresentation,
    let representation = NSBitmapImageRep(data: tiff),
    let png = representation.representation(using: .png, properties: [:])
else {
    fputs("could not render \(source)\n", stderr)
    exit(1)
}

try png.write(to: URL(fileURLWithPath: output))
