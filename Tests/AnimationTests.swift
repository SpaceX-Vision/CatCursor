import Foundation

@main
struct AnimationTests {
  static func main() throws {
    let dir = URL(fileURLWithPath: "Assets/Poses")
    for name in ["cat", "dog", "pug", "dachshund", "hamster", "rabbit"] {
      let rig = try Rig.load(name, from: dir)
      for motion in Motion.allCases {
        for step in 0...120 {
          let s = rig.pose(motion, at: Double(step) * rig.duration(motion) / 120)
          precondition(s.points.allSatisfy { $0.x.isFinite && $0.y.isFinite && $0.z.isFinite })
        }
      }
      for fps in [60, 120] {
        var now = 0.0
        var point = Point(150, 300)
        var pet = Animator(rig: rig, point: point, now: now, scale: rig.scale)
        var seen = Set<Motion>()
        func step(_ seconds: Double, dragging: Bool = false) {
          for _ in 0..<Int(seconds * Double(fps)) {
            now += 1 / Double(fps)
            pet.advance(to: point, now: now, bounds: Point(1200, 900), scale: rig.scale, dragging: dragging)
            seen.insert(pet.motion)
          }
        }
        step(0.2)
        point.x += 660
        step(0.35)
        precondition((point - pet.position).length < 60)
        step(5)
        precondition(pet.motion == .sleep)
        point.y += 100
        step(0.45)
        for paw in [Motion.pawLeft, .pawRight, .pawBoth, .roll] {
          pet.play(paw, now: now)
          step(0.2)
          precondition(pet.motion == paw)
        }
        for _ in 0..<fps {
          point.x += 100 / Double(fps)
          step(1.0 / Double(fps), dragging: true)
        }
        precondition(pet.motion == .stretch)
        precondition(sin(pet.yaw) > 0.99, "pet must face a horizontal drag")
        let ground = point + Point(0, 28 * rig.scale)
        precondition(abs(ground.y - pet.position.y) < 1)
        step(1)
        for distance in [100.0, 20.0] {
          for i in 0..<6 {
            point.x += i.isMultiple(of: 2) ? distance : -distance
            step(0.12)
          }
          step(4.5)
        }
        precondition(seen == Set(Motion.allCases), "missing \(Set(Motion.allCases).subtracting(seen))")
      }
      print(name, "all clips, 60 and 120 Hz passed")
    }
  }
}
