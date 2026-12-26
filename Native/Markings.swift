import Foundation
import simd

// Local coordinates on an ellipsoid. The visible boundary is a great
// circle in unit-sphere space, even for rolled or flattened poses.
private struct Patch {
  let center: Joint
  let axes: simd_double3x3
  let view, right, up: Joint
  let camera: Camera

  init(_ center: Joint, _ x: Joint, _ y: Joint, _ z: Joint, _ camera: Camera) {
    self.center = center
    self.camera = camera
    axes = simd_double3x3(x,y,z)
    func component(_ v: Joint) -> Double { camera.depth(v)/max(1e-9,simd_length_squared(v)) }
    view = simd_normalize(Joint(component(x),component(y),component(z)))
    right = simd_normalize(simd_cross(abs(view.y)<0.9 ? Joint(0,1,0) : Joint(1,0,0),view))
    up = simd_cross(view,right)
  }

  func at(_ p: Joint) -> Point { camera.project(center+axes*p) }
  func rim(_ a: Double) -> Point { at(right*cos(a)+up*sin(a)) }
  func angle(_ p: Joint) -> Double { atan2(simd_dot(p,up),simd_dot(p,right)) }

  func fill(_ local: [Joint], _ painter: Painter, _ color: Int) {
    let n = local.count
    var points = [Point]()
    let first = local.firstIndex { simd_dot(view,$0) > 0 }
    guard let first else { return }
    var exit: Double?
    for k in first..<(first+n) {
      let a = local[k%n], b = local[(k+1)%n]
      let d = simd_dot(a,view), e = simd_dot(b,view)
      if d > 0 { points.append(at(a)) }
      if (d > 0) == (e > 0) { continue }
      let arc = angle(a+(b-a)*(d/(d-e)))
      if let start = exit {
        let delta = (arc-start).remainder(dividingBy:2 * .pi)
        let steps = max(1,Int(ceil(abs(delta)*6)))
        for j in 1..<steps { points.append(rim(start+delta*Double(j)/Double(steps))) }
        exit = nil
      } else { exit = arc }
      points.append(rim(arc))
    }
    guard points.count > 2 else { return }
    painter.color(color)
    painter.ctx.addLines(between:points.map(\.cg))
    painter.ctx.fillPath()
  }

  func spot(_ direction: Joint, _ cutoff: Double, _ brush: Painter, _ color: Int) {
    let n = simd_normalize(direction)
    let a = simd_normalize(simd_cross(abs(n.y)<0.9 ? Joint(0,1,0) : Joint(1,0,0),n))
    let b = simd_cross(n,a)
    let radius = sqrt(max(0,1-cutoff*cutoff))
    let points = (0..<40).map { k -> Joint in
      let t = Double(k)*Double.pi/20
      return n*cutoff + (a*cos(t)+b*sin(t))*radius
    }
    fill(points,brush,color)
  }
}

extension PetDrawing {
  func drawSmallPet(_ surface: Contour) {
    let rabbit = pet == .rabbit
    let light = rabbit ? 0xEDEFF2 : 0xFFF3DC
    let head = surface.shapes[46], offset = surface.offset
    let forward = pose.chest - pose.pelvis
    let along = simd_normalize(forward), back = pose.points[52]
    let radius = rabbit ? 17.5 : 19.5
    let center = pose.pelvis + forward*(rabbit ? 0.55 : 0.5) + offset
    let torso = Patch(center,simd_cross(back,along)*radius,back*radius,
                      along*(simd_length(forward)*0.5+radius),camera)
    let bodyDepth = camera.depth(center)
    let ctx = brush.ctx
    let lift = 1-smooth(pose.points[53].z,0.75,1.15)
    if rabbit {
      let chest = Joint(0,-1,0.35)
      let amount = lift*max(smooth(pose.upright,0.5,0.9),smooth(simd_dot(torso.view,chest),0.3,0.6))
      if amount > 0 { torso.spot(chest,1-amount*0.5,brush,light) }
    } else {
      torso.spot(Joint(0,-1,0.35-0.25*pose.upright),0.56-0.14*pose.upright,brush,light)
    }
    func paws(inFront: Bool) {
      for i in 0..<4 {
        let leg = Array(pose.leg(i))
        let foot = leg[3]+offset, depth = camera.depth(foot)
        let front = i < 2
        let near = smooth(depth-head.depth, rabbit ? 6 : 3,rabbit ? 12 : 9)
        let over = smooth(depth-bodyDepth,rabbit ? -16 : -7,rabbit ? -8 : -1)
        let weight = inFront ? min(over,near) : over
        guard weight > 0 else { continue }
        let upper = front ? leg[0]*0.78 + pose.chest*0.22 : leg[1]
        let paw = camera.project(leg[2]+offset)
        let h = smooth(leg[2].y-pose.root.y,12,rabbit ? 24 : 26)
        let raise = rabbit ? max(h,1-smooth(pose.upright,0.35,0.55)) : h
        let w = weight*(front ? raise : 1)*(rabbit ? lift : 1)
        if w > 0 {
          brush.color(pet.fur)
          brush.limb(camera.project(upper+offset),paw,(front ? 5.2 : rabbit ? 9.5 : 8.2)*w,5*w)
          if rabbit { brush.limb(paw,camera.project(foot),4.8*w,5*w) }
        }
        if !rabbit {
          let dir = pose.points[55+i], side = simd_normalize(simd_cross(Joint(0,1,0),dir))
          let patch = Patch(foot,side*5.4,simd_cross(dir,side)*4.8,dir*7.2,camera)
          let origin = camera.project(foot)
          brush.color(0xF2A79B)
          ctx.addLines(between:(0..<20).map { j in
            (origin+(patch.rim(Double(j)*Double.pi/10)-origin)*weight).cg
          })
          ctx.fillPath()
        }
      }
    }
    paws(inFront:false)
    let headWeight = smooth(head.depth-bodyDepth,-8,0)
    if headWeight > 0, let cheeks = rig.cheeks {
      ctx.saveGState()
      let face = surface.path(surface.parts[6])
      ctx.addPath(face)
      ctx.clip()
      brush.color(pet.fur)
      ctx.addPath(face)
      ctx.fillPath()
      let skull = rig.skull*Joint(rabbit ? 1.08 : 1.14,1.06,1.05)
      let patch = Patch(pose.head+offset,pose.points[5]*skull.x,pose.points[6]*skull.y,
                        pose.points[7]*skull.z,camera)
      patch.fill(cheeks,brush,light)
      ctx.restoreGState()
    }
    if rabbit { drawRabbitEars(surface) } else {
      for side in 0...1 {
        let ear = surface.shapes[rig.sections.first { $0.part == 7+side }!.start]
        let amount = smooth(ear.depth+7.2-surface.depth(at:ear.center,ignoring:448),2,7)
          * smooth(ear.depth-head.depth,-16,-9)
        if amount <= 0 { continue }
        let angles = pose.points[53+side]
        let a = -min(1.7,max(-0.5,angles.x))*0.8
        let sign = side == 0 ? 1.0 : -1.0
        let b = sign*(-0.52-0.5*min(1,max(-0.6,angles.y)))
        let axes = simd_double3x3(pose.points[5],pose.points[6],pose.points[7])
        let x = axes*Joint(cos(b),sin(b),0)
        let y = axes*Joint(-sin(b)*cos(a),cos(b)*cos(a),sin(a))
        let z = axes*Joint(sin(b)*sin(a),-cos(b)*sin(a),cos(a))
        let patch = Patch(pose.ear(side).1+offset,x*7.2,y*7.2,z*7.2,camera)
        patch.spot(Joint(sign*0.6,0.05,1),1-0.28*amount,brush,0xF2A79B)
      }
    }
    paws(inFront:true)
    if rabbit {
      let tail = surface.shapes[45]
      let w = smooth(tail.depth+11-surface.depth(at:tail.center,ignoring:1<<5),0,5)
        * smooth(tail.depth-camera.depth(pose.pelvis+offset),-17.5,-14)
      if w > 0 { brush.color(light); brush.dot(tail.center,5*w) }
    }
    let nose = pose.face(0,rabbit ? -3.6 : -4.2,rig.skull.z*0.98)+offset
    let at = camera.project(nose)
    let facing = camera.depth(pose.points[7]-pose.points[6]*0.2)/rig.headScale
    if facing > 0.05 && surface.depth(at:at,ignoring:1<<6) < camera.depth(nose)+0.4 {
      brush.color(rabbit ? 0xE07C86 : 0xD9695F,alpha:smooth(facing,0.05,0.22))
      brush.oval(at,2.5*min(1,facing*1.5),1.65)
    }
  }

  private func drawRabbitEars(_ surface: Contour) {
    let axes = simd_double3x3(pose.points[5],pose.points[6],pose.points[7])
    let tip = pose.points[53].z
    for side in 0...1 {
      let sign = side == 0 ? 1.0 : -1.0
      let ear = pose.points[53+side]
      var local = Joint(sign*8.5,12,-3)
      var left = [Point](), right = [Point]()
      for i in 0..<12 {
        let t = Double(i)/12
        let pitch = -min(2.4,max(-0.6,ear.x))*(0.8+0.26*t)-(0.12+tip)*t*t
        let roll = -(0.2+min(2.2,max(-0.7,ear.y))-0.16*t)*sign
        let u = axes * Joint(cos(roll),sin(roll),0)
        let v = axes * Joint(sin(roll)*sin(pitch),-cos(roll)*sin(pitch),cos(pitch))
        let forward = simd_normalize(v*cos(0.5)+u*sin(0.5*sign))
        let width = 0.62 + 0.38*sin(min(1,t/0.62)*Double.pi/2) - 0.5*pow(max(0,(t-0.62)/0.38),2)
        if i > 1 {
          let w = pow(sin(Double.pi*Double(i-1)/11.4),0.7)*0.56*smooth(camera.depth(forward),0.02,0.4)
          let center = pose.head + surface.offset + axes*local
          let p = center + v*(4*width*cos(0.5)) + u*(6.6*width*sin(0.5*sign)*0.7)
          let d = (u*cos(0.5)-v*sin(0.5*sign))*(6.6*width*w)
          left.append(camera.project(p+d))
          right.append(camera.project(p-d))
        }
        local += Joint(-sin(roll)*cos(pitch),cos(roll)*cos(pitch),sin(pitch))*(35.0/12)
      }
      let points = left + right.reversed()
      brush.color(0xF0A9AC)
      brush.ctx.move(to:((points.last!+points[0])*0.5).cg)
      for i in points.indices {
        brush.ctx.addQuadCurve(to:((points[i]+points[(i+1)%points.count])*0.5).cg,control:points[i].cg)
      }
      brush.ctx.fillPath()
    }
  }
}

extension PetDrawing {
  func drawEyebrows(_ surface: Contour, _ color: Int) {
    let head = pose.head+surface.offset
    let forehead = Patch(head,pose.points[5]*rig.skull.x,pose.points[6]*rig.skull.y,
                         pose.points[7]*rig.skull.z,camera)
    for side in [-1.0,1.0] {
      let direction = Joint(side*sin(0.34)*cos(0.64),sin(0.64),cos(0.34)*cos(0.64))
      let p = head + forehead.axes*direction
      if surface.depth(at:camera.project(p),ignoring:448) < camera.depth(p)+2.5 {
        forehead.spot(direction,cos(0.18),brush,color)
      }
    }
  }

  func drawCurl(_ surface: Contour) {
    let tail = Array(pose.tail)
    let n = simd_normalize(simd_cross(tail[1]-tail[0],tail[4]-tail[3]))
    let width = 1.5*smooth(abs(camera.depth(n)),0.2,0.5)
    guard width > 0.1 else { return }
    var path = [Point]()
    for i in 2..<12 {
      let tangent = (tail[i+1]-tail[i]) - (tail[i]-tail[i-1])
      let t = Double(i)/12
      let radius = (rig.tail.x+(rig.tail.y-rig.tail.x)*pow(t,0.9))*(0.4+0.55*t)
      let p = tail[i] + surface.offset + tangent*(radius/max(0.001,simd_length(tangent)))
      let q = camera.project(p)
      if surface.depth(at:q, ignoring:1<<5) < camera.depth(p)+8 { path.append(q) }
    }
    if path.count < 3 { return }
    brush.color(pet.rim)
    brush.ctx.setLineWidth(width)
    brush.ctx.move(to:path[0].cg)
    for i in 1..<(path.count-1) {
      brush.ctx.addQuadCurve(to:((path[i]+path[i+1])*0.5).cg,control:path[i].cg)
    }
    brush.ctx.strokePath()
  }
}
