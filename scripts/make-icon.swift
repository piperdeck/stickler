// Draws the Stickler app icon and writes an .iconset folder.
// Usage: swift scripts/make-icon.swift <output.iconset>
import AppKit

func drawIcon(pixels: Int) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = NSSize(width: pixels, height: pixels)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let scale = CGFloat(pixels) / 1024
    let transform = NSAffineTransform()
    transform.scale(by: scale)
    transform.concat()

    // The note: a rounded square on the standard macOS icon grid.
    let body = NSRect(x: 100, y: 100, width: 824, height: 824)
    let shape = NSBezierPath(roundedRect: body, xRadius: 186, yRadius: 186)
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.28)
    shadow.shadowBlurRadius = 28 * scale
    shadow.shadowOffset = NSSize(width: 0, height: -12 * scale)
    shadow.set()
    NSColor(srgbRed: 1.0, green: 0.90, blue: 0.52, alpha: 1).setFill()
    shape.fill()
    NSGraphicsContext.restoreGraphicsState()
    NSGradient(starting: NSColor(srgbRed: 1.0, green: 0.965, blue: 0.74, alpha: 1),
               ending: NSColor(srgbRed: 1.0, green: 0.86, blue: 0.42, alpha: 1))!.draw(in: shape, angle: -90)

    // Three rows: a checked item and two open ones.
    let ink = NSColor(srgbRed: 0.24, green: 0.20, blue: 0.10, alpha: 1)
    let rows: [(y: CGFloat, checked: Bool, width: CGFloat)] = [(672, true, 330), (512, false, 400), (352, false, 260)]
    let diameter: CGFloat = 108
    for row in rows {
        let circle = NSRect(x: 236, y: row.y - diameter / 2, width: diameter, height: diameter)
        if row.checked {
            ink.setFill()
            NSBezierPath(ovalIn: circle).fill()
            let check = NSBezierPath()
            check.move(to: NSPoint(x: circle.minX + diameter * 0.28, y: circle.minY + diameter * 0.50))
            check.line(to: NSPoint(x: circle.minX + diameter * 0.44, y: circle.minY + diameter * 0.34))
            check.line(to: NSPoint(x: circle.minX + diameter * 0.73, y: circle.minY + diameter * 0.66))
            check.lineWidth = 16
            check.lineCapStyle = .round
            check.lineJoinStyle = .round
            NSColor(srgbRed: 1.0, green: 0.93, blue: 0.62, alpha: 1).setStroke()
            check.stroke()
        } else {
            let ring = NSBezierPath(ovalIn: circle.insetBy(dx: 9, dy: 9))
            ring.lineWidth = 18
            ink.setStroke()
            ring.stroke()
        }
        let line = NSRect(x: 396, y: row.y - 23, width: row.width, height: 46)
        ink.withAlphaComponent(row.checked ? 0.38 : 0.9).setFill()
        NSBezierPath(roundedRect: line, xRadius: 23, yRadius: 23).fill()
    }
    NSGraphicsContext.restoreGraphicsState()
    return rep
}

let output = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon.iconset")
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
for (points, scale) in [(16, 1), (16, 2), (32, 1), (32, 2), (128, 1), (128, 2), (256, 1), (256, 2), (512, 1), (512, 2)] {
    let name = scale == 1 ? "icon_\(points)x\(points).png" : "icon_\(points)x\(points)@2x.png"
    let png = drawIcon(pixels: points * scale).representation(using: .png, properties: [:])!
    try png.write(to: output.appendingPathComponent(name))
}
print("Wrote \(output.path)")
