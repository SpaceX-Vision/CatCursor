import AppKit

let source = NSImage(contentsOfFile: CommandLine.arguments[1])!
let output = URL(fileURLWithPath: CommandLine.arguments[2])
for size in [16, 32, 128, 256, 512] {
  for scale in [1, 2] {
    let pixels = size * scale
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
      bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
      colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current?.imageInterpolation = .high
    let rect = NSRect(x: 0, y: 0, width: pixels, height: pixels)
    // Allow for the existing transparent margin to fit an 824 px square on a 1024 px canvas.
    let inset = CGFloat(pixels) * 0.088
    source.draw(in: rect.insetBy(dx: inset, dy: inset))
    NSGraphicsContext.restoreGraphicsState()
    let file = "icon_\(size)x\(size)\(scale == 1 ? "" : "@2x").png"
    try rep.representation(using: .png, properties: [:])!.write(to: output.appendingPathComponent(file))
  }
}
