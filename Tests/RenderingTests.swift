import CoreGraphics
import Foundation

@main
struct RenderingTests {
  static func main() throws {
    let size = 320
    let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8,
                        bytesPerRow: size, space: CGColorSpaceCreateDeviceGray(),
                        bitmapInfo: CGImageAlphaInfo.none.rawValue)!
    ctx.translateBy(x: 160, y: 160)
    ctx.scaleBy(x: 1, y: -1)
    let pixels = ctx.data!.assumingMemoryBound(to: UInt8.self)
    func checkFrame(_ label: String, draw: () -> Void) {
      ctx.saveGState()
      ctx.clear(CGRect(x: -160, y: -160, width: size, height: size))
      draw()
      ctx.restoreGState()
      var visible = false
      for i in 0..<size {
        if pixels[160 * size + i] > 0 || pixels[160 + i * size] > 0 { visible = true }
        precondition(pixels[i] == 0 && pixels[(size-1)*size+i] == 0 &&
          pixels[i*size] == 0 && pixels[(i+1)*size-1] == 0, "clipped \(label)")
      }
      precondition(visible, "blank \(label)")
    }
    for pet in Pet.allCases {
      let rig = try Rig.load(pet.rigName, from: URL(fileURLWithPath: "Assets/Poses"))
      for motion in Motion.allCases {
        for i in 0..<24 {
          let t = Double(i) / 24
          let pose = rig.pose(motion, at: t * rig.duration(motion))
          checkFrame("\(pet) \(motion) \(i)") {
            ctx.scaleBy(x: rig.scale * 1.16, y: rig.scale * 1.16)
            PetDrawing(pet: pet, rig: rig, pose: pose, camera: Camera(2 * .pi * t),
                       time: t, brush: Painter(ctx: ctx)).draw()
          }
        }
      }
      print(pet, "drawing passed")
    }
    var yarn = Yarn(point: Point(300, 200), scale: 1.16, now: 0)
    for i in 1...180 {
      let grip = i <= 60 ? Point(300 + Double(i)*5, 200) : nil
      yarn.advance(grip: grip, now: Double(i)/120, bounds: Point(640, 480))
      precondition(yarn.center.x <= 640 && yarn.center.x >= 0)
      if i == 80 { precondition(yarn.center.x < 610) }
      checkFrame("yarn") { yarn.draw(Painter(ctx: ctx)) }
    }
    precondition(yarn.opacity == 0)
    print("yarn draw, bounce and fade passed")
  }
}
