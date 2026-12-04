// Draws the app icon: the main-and-stack layout TilingMac arranges, on a vermilion tile.
// Usage: swift scripts/make-icon.swift Resources/AppIcon.icns
import AppKit

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat(hex >> 16 & 0xff) / 255, green: CGFloat(hex >> 8 & 0xff) / 255,
            blue: CGFloat(hex & 0xff) / 255, alpha: alpha)
}

func render(_ pixels: Int) -> Data {
    let s = CGFloat(pixels) / 1024
    let ctx = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.scaleBy(x: s, y: s)

    // macOS icon grid: an 824 pt body centred on the 1024 pt canvas, with a soft shadow below.
    let body = CGRect(x: 100, y: 100, width: 824, height: 824)
    let shape = CGPath(roundedRect: body, cornerWidth: 185, cornerHeight: 185, transform: nil)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 28, color: color(0x000000, 0.28))
    ctx.addPath(shape)
    ctx.setFillColor(color(0xe8432a))
    ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(shape)
    ctx.clip()
    let ground = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                            colors: [color(0xff6b3d), color(0xe23a24)] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(ground, start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])
    ctx.restoreGState()

    // Main window 60 %, two stacked windows, one gap between them all.
    let area = body.insetBy(dx: 132, dy: 132)
    let gap: CGFloat = 38
    let mainWidth = ((area.width - gap) * 0.6).rounded()
    let stackWidth = area.width - gap - mainWidth
    let stackHeight = (area.height - gap) / 2
    let tiles: [(CGRect, CGColor)] = [
        (CGRect(x: area.minX, y: area.minY, width: mainWidth, height: area.height), color(0xffffff)),
        (CGRect(x: area.maxX - stackWidth, y: area.maxY - stackHeight, width: stackWidth, height: stackHeight),
         color(0xffffff, 0.72)),
        (CGRect(x: area.maxX - stackWidth, y: area.minY, width: stackWidth, height: stackHeight),
         color(0xffffff, 0.48)),
    ]
    for (rect, fill) in tiles {
        ctx.addPath(CGPath(roundedRect: rect, cornerWidth: 40, cornerHeight: 40, transform: nil))
        ctx.setFillColor(fill)
        ctx.fillPath()
    }
    let image = NSBitmapImageRep(cgImage: ctx.makeImage()!)
    return image.representation(using: .png, properties: [:])!
}

let output = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? "Resources/AppIcon.icns")
let iconset = FileManager.default.temporaryDirectory.appendingPathComponent("AppIcon.iconset")
try? FileManager.default.removeItem(at: iconset)
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
    try render(size).write(to: iconset.appendingPathComponent("icon_\(size)x\(size).png"))
    try render(size * 2).write(to: iconset.appendingPathComponent("icon_\(size)x\(size)@2x.png"))
}
try render(1024).write(to: output.deletingPathExtension().appendingPathExtension("png"))
let task = Process()
task.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
task.arguments = ["-c", "icns", iconset.path, "-o", output.path]
try task.run()
task.waitUntilExit()
exit(task.terminationStatus)
