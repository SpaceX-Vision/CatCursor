import Foundation
import simd

struct Yarn {
  var center: Point
  var radius: Double
  private var velocity = Point.zero
  private var rotation = simd_quatd(angle: 0.7, axis: simd_normalize(Joint(1, 1, 0)))
  private var lastTime: Double
  private var released: Double?
  private var thread: [Point]
  private(set) var opacity = 1.0

  init(point: Point, scale: Double, now: Double) {
    center = point
    radius = 17 * scale
    lastTime = now
    thread = (0..<15).map { i in
      point + Point(Double(i) * 3, 6 * sin(Double(i) * 0.65) + 14) * scale
    }
  }

  mutating func advance(grip: Point?, now: Double, bounds: Point) {
    let dt = min(0.05, now - lastTime)
    guard dt > 0 else { return }
    lastTime = now
    let old = center
    if let grip {
      center += (grip - center) * (1 - exp(-dt * 55))
      velocity = velocity * 0.6 + (center - old) * (0.4 / dt)
    } else {
      if released == nil {
        released = now
        if velocity.length > 1100 { velocity *= 1100 / velocity.length }
      }
      let age = now - released!
      opacity = min(1, max(0, (0.9 - age) / 0.5))
      velocity *= exp(-dt * 5)
      center += velocity * dt
      for axis in 0..<2 {
        let upper = bounds[axis] - radius
        if center[axis] < radius || center[axis] > upper {
          center[axis] = max(radius, min(center[axis], upper))
          velocity[axis] *= -0.72
        }
      }
    }
    let delta = center - old
    if delta.length > 0.001 {
      let axis = Joint(-delta.y, delta.x, 0) / delta.length
      rotation = simd_normalize(simd_quatd(angle: delta.length / radius, axis: axis) * rotation)
    }
    var anchor = center + Point(0, radius * 0.85)
    for i in thread.indices {
      let offset = thread[i] - anchor
      if offset.length > radius * 0.24 {
        let side = Point(-offset.y, offset.x) * (0.35 * sin(Double(i)*0.75))
        thread[i] = anchor + (offset + side) * (radius * 0.24 / offset.length)
      }
      anchor = thread[i]
    }
  }

  // Three sets of windings on the sphere, rotated by the distance rolled.
  private static let curves: [[Joint]] = {
    var result = [[Joint]]()
    for axis in 0..<3 {
      for sign in [-1.0, 1.0] {
        for row in -2...2 {
          let h = Double(row) * 0.27
          let r = sqrt(1 - h * h)
          var curve = [Joint]()
          for i in -9...9 {
            let angle = Double(i) * 0.086
            var v = Joint.zero
            v[axis] = sign * r * cos(angle)
            v[(axis+1)%3] = h
            v[(axis+2)%3] = r * sin(angle)
            curve.append(v)
          }
          result.append(curve)
        }
      }
    }
    return result
  }()

  func draw(_ brush: Painter) {
    let ctx = brush.ctx
    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)
    brush.color(0, alpha: 0.12)
    brush.oval(Point(radius*0.4, radius), radius, radius*0.34)
    for outline in [true, false] {
      brush.color(outline ? 0xF6F6F3 : 0xE9B53A)
      ctx.setLineWidth(radius*0.135 + (outline ? 5 : 0))
      ctx.move(to: CGPoint(x: 0, y: radius*0.85))
      for p in thread { ctx.addLine(to: (p - center).cg) }
      ctx.strokePath()
      brush.dot(.zero, radius + (outline ? 3 : 0))
    }
    brush.color(0xB98717)
    ctx.setLineWidth(max(1, radius * 0.085))
    for curve in Self.curves {
      var connected = false
      for v in curve {
        let q = rotation.act(v)
        if q.z < 0 { connected = false; continue }
        let p = CGPoint(x: q.x * radius, y: q.y * radius)
        if connected { ctx.addLine(to: p) } else { ctx.move(to: p) }
        connected = true
      }
    }
    ctx.strokePath()
  }
}
