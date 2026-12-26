import Foundation
import simd

typealias Joint = SIMD3<Double>
typealias Point = SIMD2<Double>

extension Point {
  var cg: CGPoint { CGPoint(x: x, y: y) }
  var length: Double { simd_length(self) }
}

struct Skeleton {
  var points: [Joint]
  var pelvis: Joint { points[0] }
  var spine: Joint { points[1] }
  var chest: Joint { points[2] }
  var neck: Joint { points[3] }
  var head: Joint { points[4] }
  func face(_ x: Double, _ y: Double, _ z: Double) -> Joint {
    head + points[5] * x + points[6] * y + points[7] * z
  }
  func ear(_ side: Int) -> (Joint, Joint) {
    let start = 8 + side * 2
    return (points[start], points[start + 1])
  }
  func leg(_ index: Int) -> ArraySlice<Joint> {
    let start = 12 + index * 5
    return points[start..<(start + 5)]
  }
  var tail: ArraySlice<Joint> { points[32..<45] }
  var eyes: Joint { points[45] }
  var expression: Joint { points[46] }
  var effects: Joint { points[47] }
  var shadow: Joint { points[48] }

  var root: Joint { points[49] }
  var upright: Double { points[50].x }
  var roll: Double { points[50].y }
  var gaze: Joint { points[51] }
  static let shapeOffset = 59

  func blended(with other: Skeleton, weight: Double) -> Skeleton {
    var result = self
    for i in points.indices { result.points[i] += (other.points[i] - points[i]) * weight }
    return result
  }
}

struct Rig: Decodable {
  let scale: Double
  let skull: Joint
  struct Section: Decodable {
    let part, start, end, rim: Int
    var indices: ClosedRange<Int> { start...end }
  }
  let sections: [Section]
  let cheeks: [Joint]?
  let earMelt: Double
  let eye: Joint
  let headScale: Double
  let tail: Point
  private let clips: [String: Clip]

  private struct Clip: Decodable {
    let duration: Double
    let loop: Bool
    let frames: [[Joint]]
  }

  static func load(_ name: String, from directory: URL) throws -> Rig {
    let file = directory.appendingPathComponent(name + ".json")
    let rig = try JSONDecoder().decode(Rig.self, from: Data(contentsOf: file))
    let hasMuzzle = ["dog", "dachshund", "pug"].contains(name)
    guard let last = rig.sections.last, last.end >= (hasMuzzle ? 59 : 46), last.end < 150,
          rig.sections.filter({ $0.part == 0 && $0.start > 46 }).count <= 2,
          Set(rig.sections.map(\.part)) == Set(0...8),
          rig.sections.filter({ $0.rim == 3 }).map(\.part) == [7,8],
          rig.sections.filter({ (1...4).contains($0.part) }).count == 4,
          rig.sections.allSatisfy({ $0.start >= 0 && $0.start <= $0.end && $0.end <= last.end }),
          rig.scale > 0, Motion.allCases.allSatisfy({ motion in
      guard let clip = rig.clips[motion.rawValue] else { return false }
      return clip.duration > 0 && clip.frames.count > 1 && clip.frames.allSatisfy { $0.count == Skeleton.shapeOffset + 3 * (last.end + 1) }
    }) else { throw CocoaError(.fileReadCorruptFile) }
    return rig
  }

  func duration(_ motion: Motion) -> Double { clips[motion.rawValue]!.duration }

  func pose(_ motion: Motion, at time: Double) -> Skeleton {
    let clip = clips[motion.rawValue]!
    let frames = clip.frames
    let t = max(time, 0) / clip.duration
    let phase = clip.loop ? t - floor(t) : min(1, t)
    let index = phase * Double(clip.loop ? frames.count : frames.count - 1)
    let base = Int(index) % frames.count
    let a = Skeleton(points: frames[base])
    let b = Skeleton(points: frames[(base + 1) % frames.count])
    return a.blended(with: b, weight: index - floor(index))
  }
}

enum Motion: String, CaseIterable {
  case idle, walk, run, sit, lieDown, sleep, wake, pawLeft, pawRight, pawBoth
  case spinFall, purr360, stretch, roll
}

// Coordinates are in display points, measured from the top left of the active screen.
struct Animator {
  let rig: Rig
  private(set) var position: Point
  private(set) var yaw = -Double.pi / 4
  private(set) var motion = Motion.idle
  private(set) var pose: Skeleton
  private var previous: Point
  private var lastMove: Double
  private var lastFrame: Double
  private var phase = 0.0
  private var hindStep = 0.0
  private var transition: Skeleton?
  private var blendStart = 0.0
  private var action: Motion?
  private var actionEnd = 0.0
  private var direction = 0.0
  private var strokeStart: Point
  private var lastTurn = -Double.infinity
  private var turns = 0
  private var cooldown = 0.0

  init(rig: Rig, point: Point, now: Double, scale: Double) {
    self.rig = rig
    position = point + Point(27, -10) * scale
    previous = point
    strokeStart = point
    lastMove = now
    lastFrame = now
    pose = rig.pose(.idle, at: 0)
  }

  mutating func play(_ next: Motion, now: Double) {
    if next == .roll && action == .roll && now < actionEnd { return }
    action = next
    actionEnd = now + (next == .wake ? 0.3 : rig.duration(next))
    lastMove = now
    if motion == next { phase = 0 }
  }

  private mutating func detectShake(_ point: Point, now: Double, scale: Double) {
    let delta = point - previous
    guard abs(delta.x) > 1.5, abs(delta.x) > abs(delta.y), now >= cooldown else { return }
    let sign = delta.x.sign == .minus ? -1.0 : 1.0
    if direction == 0 || now - lastTurn > 0.4 {
      strokeStart = previous
      lastTurn = now
      turns = 0
    } else if direction != sign {
      let distance = abs(previous.x - strokeStart.x) / scale
      let elapsed = now - lastTurn
      turns = distance >= 12 && elapsed < 0.38 ? turns + 1 : 0
      if turns >= 4 {
        play(distance > 55 && elapsed < 0.19 ? .spinFall : .purr360, now: now)
        cooldown = actionEnd + 0.5
        turns = 0
      }
      lastTurn = now
      strokeStart = previous
    }
    direction = sign
  }

  mutating func advance(to point: Point, now: Double, bounds: Point, scale: Double, dragging: Bool) {
    let dt = max(0, min(0.1, now - lastFrame))
    lastFrame = now
    if now >= actionEnd || dragging { action = nil }
    if point != previous || dragging || motion == .stretch {
      if motion == .sleep && action == nil && !dragging { play(.wake, now: now) }
      if !dragging { detectShake(point, now: now, scale: scale) }
      lastMove = now
    }
    let movement = point - previous
    previous = point
    let quiet = now - lastMove
    // Measure heading in the ground plane. Raised paws are above the feet,
    // so the cursor's screen position alone would steer a drag straight up.
    let ground = point + Point(0, dragging ? 28 * scale : 0)
    let delta = ground - position
    var targetAngle = yaw
    if dragging && movement.length > 0.1 {
      targetAngle = atan2(movement.x, movement.y / Camera.sinElevation)
    } else if quiet > 0.5 && action == nil {
      targetAngle = -.pi / 4
    } else if delta.length > 5 * scale {
      targetAngle = atan2(delta.x, delta.y / Camera.sinElevation)
    }
    let turn = (targetAngle - yaw).remainder(dividingBy: 2 * .pi)
    yaw += min(dt * 17, max(-dt * 17, turn * (1 - exp(-21 * dt))))
    let gap = dragging ? 56.0 : 36.0
    var target = ground - Point(sin(yaw), cos(yaw) * Camera.sinElevation) * gap * scale
    let padding = Point(34, 82) * scale
    target = simd_clamp(target, padding, simd_max(padding, bounds - Point(34, 16) * scale))
    let offset = target - position
    let rate = dragging ? 30.0 : 15.0
    position += offset * (1 - exp(-rate * dt))
    let speed = offset.length * rate / scale

    let next: Motion
    if dragging { next = .stretch }
    else if let action { next = action }
    else if quiet > 4.3 { next = .sleep }
    else if quiet > 2.2 { next = .lieDown }
    else if quiet > 1 { next = .sit }
    else if speed > (motion == .run ? 130 : 185) { next = .run }
    else if speed > (motion == .walk ? 9 : 20) { next = .walk }
    else { next = .idle }

    if next != motion {
      transition = pose
      blendStart = now
      phase = 0
      motion = next
    }
    switch motion {
    case .run, .walk:
      let stride = motion == .run ? 100.0 : 40.0
      phase += dt * rig.duration(motion) * min(4.6, max(0.8, speed / stride))
    case .wake: phase += dt * rig.duration(.wake) / 0.3
    default: phase += dt
    }
    pose = rig.pose(motion, at: phase)
    if dragging && speed > 1 {
      // Keep the front paws on the ball while the hind legs walk.
      hindStep += dt * min(3.5, speed / 40) * rig.duration(.walk)
      let walk = rig.pose(.walk, at: hindStep)
      let amount = min(1, speed / 90)
      func blend(_ range: Range<Int>) {
        for i in range { pose.points[i] += (walk.points[i] - pose.points[i]) * amount }
      }
      blend(pose.leg(2).startIndex..<pose.leg(3).endIndex)
      for section in rig.sections where section.part == 3 || section.part == 4 {
        let start = Skeleton.shapeOffset + 3 * section.start
        blend(start..<(start + 3 * section.indices.count))
      }
    }
    if let old = transition {
      let t = min(1, (now - blendStart) / 0.105)
      pose = old.blended(with: pose, weight: t * t * (3 - 2 * t))
      if t >= 1 { transition = nil }
    }
  }
}

struct Camera {
  static let sinElevation = sin(22 * Double.pi / 180)
  static let cosElevation = cos(22 * Double.pi / 180)
  let sine: Double
  let cosine: Double
  init(_ yaw: Double) { sine = sin(yaw); cosine = cos(yaw) }
  func project(_ v: Joint) -> Point {
    Point(v.x * cosine + v.z * sine,
          (v.z * cosine - v.x * sine) * Self.sinElevation - v.y * Self.cosElevation)
  }
  func depth(_ v: Joint) -> Double {
    (v.z * cosine - v.x * sine) * Self.cosElevation + v.y * Self.sinElevation
  }
}
