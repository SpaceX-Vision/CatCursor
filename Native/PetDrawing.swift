import CoreGraphics
import Foundation
import simd

enum Pet: String, CaseIterable {
  case black, orange, dog, pug, dachshund, hamster, rabbit

  var title: String {
    switch self {
    case .black: return "黑猫"
    case .orange: return "橘猫"
    case .dog: return "棕色小狗"
    case .pug: return "巴哥犬"
    case .dachshund: return "腊肠犬"
    case .hamster: return "金色仓鼠"
    case .rabbit: return "灰兔"
    }
  }
  var rigName: String { self == .orange || self == .black ? "cat" : rawValue }
  var canine: Bool { self == .dog || self == .pug || self == .dachshund }
  var fur: Int {
    switch self {
    case .black: return 0x070707
    case .orange: return 0xEE8E35
    case .dog: return 0x93603C
    case .pug: return 0xD8C2A0
    case .dachshund: return 0x2D221E
    case .hamster: return 0xEDBB72
    case .rabbit: return 0x98A2AF
    }
  }
  var earColor: Int {
    switch self {
    case .dog: return 0x56331E
    case .pug: return 0x46362F
    case .dachshund: return 0x584336
    default: return fur
    }
  }
}

struct Painter {
  let ctx: CGContext

  func color(_ rgb: Int, alpha: Double = 1) {
    let r = Double(rgb >> 16) / 255
    let g = Double((rgb >> 8) & 255) / 255
    let b = Double(rgb & 255) / 255
    ctx.setFillColor(red: r, green: g, blue: b, alpha: alpha)
    ctx.setStrokeColor(red: r, green: g, blue: b, alpha: alpha)
  }
  func oval(_ p: Point, _ rx: Double, _ ry: Double, _ angle: Double = 0) {
    ctx.saveGState()
    ctx.translateBy(x: p.x, y: p.y)
    ctx.rotate(by: angle)
    ctx.fillEllipse(in: CGRect(x: -rx, y: -ry, width: rx * 2, height: ry * 2))
    ctx.restoreGState()
  }
  func dot(_ p: Point, _ r: Double) {
    ctx.fillEllipse(in: CGRect(x: p.x-r, y: p.y-r, width: r*2, height: r*2))
  }
  func line(_ a: Point, _ b: Point, _ width: Double) {
    ctx.setLineWidth(width)
    ctx.move(to: a.cg)
    ctx.addLine(to: b.cg)
    ctx.strokePath()
  }
  // A tapered segment with rounded joints, also used for the sticker outline.
  func limb(_ a: Point, _ b: Point, _ r: Double, _ s: Double) {
    let d = b - a
    if d.length > 0.01 {
      let normal = Point(-d.y, d.x) / d.length
      ctx.move(to: (a + normal * r).cg)
      ctx.addLine(to: (b + normal * s).cg)
      ctx.addLine(to: (b - normal * s).cg)
      ctx.addLine(to: (a - normal * r).cg)
      ctx.fillPath()
    }
    dot(a, r)
    dot(b, s)
  }
}

struct PetDrawing {
  let pet: Pet
  let rig: Rig
  let pose: Skeleton
  let camera: Camera
  let time: Double
  let brush: Painter

  func draw() {
    brush.ctx.setLineCap(.round)
    brush.ctx.setLineJoin(.round)
    let anchor = camera.project(Joint(pose.spine.x, 0, pose.spine.z))
    for i in 0..<5 {
      brush.color(0, alpha: 0.035 * pose.shadow.x)
      let width = 24 + abs(camera.sine) * 16 - Double(i)*3
      brush.oval(anchor + Point(11, 1), width * pose.shadow.y, 12 - Double(i),
                 atan2(camera.cosine * camera.sine * Camera.sinElevation, 1))
    }
    // Paint every outline first, so connected body parts share one white border.
    for border in [3.1, 0.0] {
      let front = camera.depth(pose.head - pose.pelvis) >= 0
      if front { drawTail(border) } else { drawHead(border) }
      let order = [0, 1, 2, 3].sorted {
        camera.depth(pose.leg($0).first!) < camera.depth(pose.leg($1).first!)
      }
      for i in order.prefix(2) { drawLeg(i, border) }
      drawBody(border)
      for i in order.suffix(2) { drawLeg(i, border) }
      if front { drawHead(border) } else { drawTail(border) }
    }
    drawEffects()
  }

  func paint(_ rgb: Int, _ border: Double) {
    brush.color(border > 0 ? 0xF6F6F3 : rgb)
  }

  func drawBody(_ border: Double) {
    paint(pet.fur, border)
    let centers = [pose.pelvis, pose.spine, pose.chest].map(camera.project)
    for i in 0..<3 {
      let r = rig.body[i] + Point(repeating: border)
      brush.oval(centers[i], r.x, r.y)
      if i > 0 {
        let prev = rig.body[i-1] + Point(repeating: border)
        let a = centers[i-1], b = centers[i]
        for direction in [-1.0, 1.0] {
          brush.limb(a + Point(0, direction * (prev.y - prev.x)),
                     b + Point(0, direction * (r.y - r.x)), prev.x, r.x)
        }
      }
    }
    brush.limb(centers[2], camera.project(pose.head), 13 + border, 10 + border)
    if border > 0 { return }
    if pet == .orange {
      brush.color(0xC55F14)
      for i in 0..<3 {
        let p = centers[0] + (centers[2] - centers[0]) * (0.23 + Double(i) * 0.24)
        brush.limb(p - Point(0, 14), p + Point(-camera.sine * 4, -5), 2.1, 0.5)
      }
    }
    if (pet == .hamster || pet == .rabbit) && camera.cosine > -0.2 {
      brush.color(pet == .hamster ? 0xFFF3DC : 0xEDEFF2)
      brush.oval(centers[1] + Point(0, 12), 16, 6)
    }
  }

  func drawLeg(_ index: Int, _ border: Double) {
    let leg = pose.leg(index).map(camera.project)
    let rear = index >= 2
    let thick = rear && pet == .rabbit
    paint(pet.fur, border)
    brush.limb(leg[0], leg[1], (thick ? 11 : rear ? 9 : 7.4) + border, (rear ? 7.5 : 6) + border)
    brush.limb(leg[1], leg[2], 6 + border, 5 + border)
    if pet == .dachshund { paint(0xCB8742, border) }
    if pet == .hamster { paint(0xF2A79B, border) }
    brush.limb(leg[2], leg[4], 4.6 + border, 4.3 + border)
  }

  func drawTail(_ border: Double) {
    if pet == .hamster { return }
    let tail = pose.tail.map(camera.project)
    if pet == .rabbit {
      paint(0xEDEFF2, border)
      brush.dot(tail[5], 7 + border)
      return
    }
    paint(pet.fur, border)
    brush.line(camera.project(pose.pelvis), tail[0], 2*(rig.tail.x + border))
    for i in 1..<tail.count {
      let dr = (rig.tail.y - rig.tail.x) / Double(tail.count - 1)
      let radius = rig.tail.x + dr * Double(i) + border
      paint(pet == .orange && i % 3 == 0 ? 0xC55F14 : pet.fur, border)
      brush.limb(tail[i-1], tail[i], radius - dr, radius)
    }
  }

  func drawEar(_ i: Int, _ border: Double) {
    let (base, tip) = pose.ear(i)
    let a = camera.project(base), b = camera.project(tip)
    paint(pet.earColor, border)
    if pet.canine {
      brush.limb(a, b, 7.2 + border, 6.5 + border)
    } else if pet == .rabbit || pet == .hamster {
      brush.limb(a, b, 5.5 + border, 6.0 + border)
      if border == 0 {
        brush.color(0xF0A9AC)
        brush.line(a, b, 6)
      }
    } else {
      brush.limb(a, b, 8.5 + border, 2 + border)
    }
  }

  func drawHead(_ border: Double) {
    let center = camera.project(pose.head)
    let horizontal = camera.project(pose.points[5])
    let vertical = camera.project(pose.points[6])
    let roll = atan2(vertical.x, -vertical.y)
    let skull = rig.skull
    let radius = hypot(skull.x * horizontal.x, skull.z * camera.project(pose.points[7]).x)
    let height = skull.y * simd_length(pose.points[6])
    let frontEars = (0...1).filter { pet.canine && camera.depth(pose.ear($0).1 - pose.head) > 0 }
    for i in 0...1 where !frontEars.contains(i) { drawEar(i, border) }
    paint(pet.fur, border)
    brush.oval(center, max(height, radius) + border, height + border, roll)
    if border == 0 { drawFace(roll) }
    for i in frontEars { drawEar(i, border) }
  }

  func drawFace(_ roll: Double) {
    let skull = rig.skull
    let facing = camera.depth(pose.points[7])
    func face(_ x: Double, _ y: Double, _ z: Double) -> Point {
      camera.project(pose.face(x, y, z))
    }
    if pet == .orange && facing > 0.1 {
      brush.color(0xC55F14)
      for x in [-6.0, 0, 6] {
        brush.limb(face(x, 17, 6), face(x, 12, 15), 1.7, 0.5)
      }
    }
    guard facing > -0.3 else { return }
    if facing > 0.03 {
      if pet.canine {
        let muzzle = pet == .dachshund ? 29.0 : pet == .pug ? 17.0 : 23.0
        brush.color(pet == .dog ? 0xEFCB99 : pet == .pug ? 0x46362F : 0xCB8742)
        brush.limb(face(0,-6,14), face(0,-6,muzzle), 9, 6.6)
        if pose.expression.x > 0.15 {
          brush.color(0xF08C91)
          brush.line(face(0,-10,muzzle), face(0,-11-pose.expression.x*7,muzzle), 5)
        }
        brush.color(0x17100D)
        brush.oval(face(0,-4,muzzle+5), 4.2, 3, roll)
      } else if pet == .hamster || pet == .rabbit {
        brush.color(pet == .hamster ? 0xFFF3DC : 0xEDEFF2)
        brush.oval(face(0,-8,13), 12, 6, roll)
        brush.color(0xE07C86)
        brush.oval(face(0,-5,21), 2.6, 1.9, roll)
      }
    }
    for sign in [-1.0, 1.0] {
      let normal = pose.points[5] * (sign * 0.5) + pose.points[7] * 0.86
      let view = camera.depth(normal)
      guard view > 0.035 else { continue }
      let eye = face(sign * skull.x * 0.46, 1, skull.z * 0.84)
      let rx = min(1, view * 2.1) * (pet == .black ? 4.6 : 4.1)
      let open = pose.eyes.x
      let iris = pet == .black ? 0xEAB73C : 0xFFF6E2
      if open < 0.2 || pose.eyes.y > 0.5 {
        brush.color(pet == .black ? iris : 0x351D11)
        brush.ctx.setLineWidth(1.6)
        brush.ctx.move(to: (eye - Point(rx, 0)).cg)
        brush.ctx.addQuadCurve(to: (eye + Point(rx, 0)).cg,
          control: (eye + Point(0, pose.eyes.y > 0.5 ? -4 : 4)).cg)
        brush.ctx.strokePath()
      } else {
        brush.color(iris)
        brush.oval(eye, rx, 5.3 * open, roll)
        brush.color(0x150D09)
        brush.oval(eye, rx * 0.69, 3.75 * open, roll)
        if pet != .black {
          brush.color(0xFFFFFF)
          brush.dot(eye + Point(-0.75,-1.5), 0.9)
        }
      }
    }
  }

  func drawEffects() {
    let head = camera.project(pose.head)
    let phase = time.truncatingRemainder(dividingBy: 1)
    if pose.expression.y > 0 {
      for i in 0...2 {
        let t = (time * 0.45 + Double(i) / 3).truncatingRemainder(dividingBy: 1)
        let p = head + Point(19 + 17*t, -28 - 34*t)
        let r = 2.5 + 3*t
        brush.color(0x444444, alpha: pose.expression.y * (1-t) * 0.8)
        brush.ctx.setLineWidth(1.7)
        for v in [Point(-r,-r),Point(r,-r),Point(-r,r),Point(r,r)] {
          if brush.ctx.isPathEmpty { brush.ctx.move(to: (p+v).cg) }
          else { brush.ctx.addLine(to: (p+v).cg) }
        }
        brush.ctx.strokePath()
      }
    }
    for i in 0...1 {
      let hit = pose.effects[i+1]
      if hit > 0 {
        let paw = camera.project(pose.leg(i).last!)
        brush.color(0xEEA123, alpha: hit)
        for j in 0..<6 {
          let a = Double(j) * .pi / 3
          let d = Point(cos(a), sin(a))
          brush.line(paw + d*7, paw + d*11, 1.9)
        }
      }
    }
    let hearts = pose.expression.z
    if hearts > 0 || pose.effects.x > 0 {
      for i in 0..<3 {
        let a = 2 * Double.pi * (phase + Double(i)/3)
        let p = head + Point(23 * cos(a), -31 + 7 * sin(a))
        if hearts > 0 {
          brush.color(0xF87293, alpha: hearts)
          for sign in [-1.0, 1.0] { brush.limb(p + Point(2*sign,-2), p + Point(0,3), 3, 0.6) }
        } else {
          brush.color(0xF4B641, alpha: pose.effects.x)
          for j in 0..<5 {
            let angle = Double(j)*2 * .pi / 5
            brush.limb(p, p + Point(sin(angle), -cos(angle)) * 5, 2, 0.65)
          }
        }
      }
    }
  }
}
