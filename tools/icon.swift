import AppKit

let dir = URL(fileURLWithPath: "private/NearDesk.iconset")
try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
for s in [16, 32, 128, 256, 512] {
  for scale in 1...2 {
    let width = s * scale
    let img = NSBitmapImageRep(
      bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: width, bitsPerSample: 8,
      samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
      bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: img)
    let t = NSAffineTransform()
    t.scale(by: CGFloat(width) / 1024)
    t.concat()
    let bg = NSBezierPath(
      roundedRect: NSRect(x: 94, y: 94, width: 836, height: 836), xRadius: 194, yRadius: 194)
    NSGradient(
      starting: NSColor(red: 0.02, green: 0.33, blue: 0.79, alpha: 1),
      ending: NSColor(red: 0.04, green: 0.84, blue: 0.73, alpha: 1))!.draw(in: bg, angle: 65)
    NSColor.white.setStroke()
    NSColor.white.setFill()
    NSBezierPath(ovalIn: NSRect(x: 436, y: 436, width: 152, height: 152)).fill()
    for r: CGFloat in [179, 303] {
      for a: CGFloat in [0, 180] {
        let ring = NSBezierPath()
        ring.lineWidth = 63
        ring.lineCapStyle = .round
        ring.appendArc(
          withCenter: NSPoint(x: 512, y: 512), radius: r, startAngle: a - 44, endAngle: a + 44)
        ring.stroke()
      }
    }
    NSGraphicsContext.restoreGraphicsState()
    let file = "icon_\(s)x\(s)" + (scale == 2 ? "@2x" : "") + ".png"
    try img.representation(using: .png, properties: [:])!.write(
      to: dir.appendingPathComponent(file))
  }
}
