import AppKit

let folder = URL(fileURLWithPath: ".build/VCALL.iconset")
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let n = size * scale
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        let ctx = NSGraphicsContext(bitmapImageRep: rep)!
        NSGraphicsContext.current = ctx
        ctx.cgContext.scaleBy(x: CGFloat(n)/1024, y: CGFloat(n)/1024)
        let base = NSBezierPath(roundedRect: NSRect(x: 90, y: 90, width: 844, height: 844), xRadius: 191, yRadius: 191)
        NSGradient(starting: NSColor(srgbRed: 0.08, green: 0.23, blue: 0.31, alpha: 1),
                   ending: NSColor(srgbRed: 0.025, green: 0.05, blue: 0.14, alpha: 1))!.draw(in: base, angle: -72)
        for (i,h) in [142,310,488,246,366,196,96].enumerated() {
            NSColor(srgbRed: 0.13 + CGFloat(i)*0.067, green: 0.93, blue: 0.94 - CGFloat(i)*0.03, alpha: 1).setFill()
            NSBezierPath(roundedRect: NSRect(x: 212+i*90, y: 512-h/2, width: 60, height: h), xRadius: 30, yRadius: 30).fill()
        }
        NSGraphicsContext.current = nil
        try rep.representation(using: .png, properties: [:])!.write(to: folder.appendingPathComponent("icon_\(size)x\(size)\(scale == 2 ? "@2x" : "").png"))
    }
}
