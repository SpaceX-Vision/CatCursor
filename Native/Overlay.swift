import Cocoa

// Small independent windows avoid allocating a transparent full-screen surface.
final class SpriteView: NSView {
  override var isFlipped: Bool { true }
  private var render: ((Painter) -> Void)?
  private(set) var frames = 0
  private(set) var worstInterval = 0.0
  private var lastDraw = 0.0

  func resetStats() {
    lastDraw = 0
    frames = 0
    worstInterval = 0
  }

  override func draw(_ dirtyRect: NSRect) {
    guard let ctx = NSGraphicsContext.current?.cgContext else { return }
    ctx.clear(dirtyRect)
    ctx.translateBy(x: bounds.midX, y: bounds.midY)
    render?(Painter(ctx: ctx))
    let now = CACurrentMediaTime()
    if lastDraw > 0 { worstInterval = max(worstInterval, now - lastDraw) }
    lastDraw = now
    frames += 1
  }

  func show(at point: Point, on screen: CGRect, render: @escaping (Painter) -> Void) {
    guard let window else { return }
    self.render = render
    let origin = CGPoint(x: screen.minX + point.x - bounds.midX,
                         y: screen.maxY - point.y - bounds.midY)
    if window.frame.origin != origin { window.setFrameOrigin(origin) }
    needsDisplay = true
    if !window.isVisible { window.orderFrontRegardless() }
  }
}
