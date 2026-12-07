import AppKit

let output = URL(fileURLWithPath: CommandLine.arguments[1])
let iconset = output.appendingPathComponent("AppIcon.iconset")
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = size * scale
        let image = NSImage(size: NSSize(width: pixels, height: pixels))
        image.lockFocus()
        let context = NSGraphicsContext.current!.cgContext
        context.scaleBy(x: CGFloat(pixels) / 1024, y: CGFloat(pixels) / 1024)
        NSColor(calibratedWhite: 0.08, alpha: 1).setFill()
        NSBezierPath(roundedRect: NSRect(x: 32, y: 32, width: 960, height: 960), xRadius: 224, yRadius: 224).fill()
        NSColor(calibratedWhite: 0.16, alpha: 1).setFill()
        NSBezierPath(roundedRect: NSRect(x: 152, y: 344, width: 720, height: 336), xRadius: 168, yRadius: 168).fill()
        NSColor.black.setFill()
        NSBezierPath(roundedRect: NSRect(x: 164, y: 356, width: 696, height: 312), xRadius: 156, yRadius: 156).fill()
        NSColor.systemOrange.setFill()
        NSBezierPath(ovalIn: NSRect(x: 238, y: 468, width: 88, height: 88)).fill()
        NSColor.systemMint.setFill()
        for (index, height) in [44.0, 100.0, 68.0].enumerated() {
            NSBezierPath(roundedRect: NSRect(x: 682 + Double(index) * 30, y: 512 - height / 2, width: 16, height: height), xRadius: 8, yRadius: 8).fill()
        }
        image.unlockFocus()
        let bitmap = NSBitmapImageRep(data: image.tiffRepresentation!)!
        let suffix = scale == 2 ? "@2x" : ""
        try bitmap.representation(using: .png, properties: [:])!.write(to: iconset.appendingPathComponent("icon_\(size)x\(size)\(suffix).png"))
    }
}
let process = Process()
process.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
process.arguments = ["--convert", "icns", iconset.path, "--output", output.appendingPathComponent("AppIcon.icns").path]
try process.run()
process.waitUntilExit()
if process.terminationStatus != 0 { exit(process.terminationStatus) }
