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
    case .black: return 0x050505
    case .orange: return 0xEE8E35
    case .dog: return 0x93603C
    case .pug: return 0xD8C2A0
    case .dachshund: return 0x2D221E
    case .hamster: return 0xEDBB72
    case .rabbit: return 0x98A2AF
    }
  }
  var rim: Int {
    switch self {
    case .black: return 0x414141
    case .orange: return 0xB4520F
    case .hamster: return 0xD99F52
    case .rabbit: return 0x78828F
    default: return earColor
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
    let ctx = brush.ctx
    let pixels = max(0.01,hypot(ctx.ctm.a, ctx.ctm.b))
    let surface = Contour(rig,pose,camera,pixelsPerUnit:pixels)
    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)
    surface.shadow(brush,pose:pose)
    brush.color(0xF6F6F3)
    ctx.addPath(surface.path(surface.field,level:3.1,passes:6))
    ctx.fillPath()
    let body = surface.path(surface.field)
    brush.color(pet.fur)
    ctx.addPath(body)
    ctx.fillPath()
    ctx.saveGState()
    ctx.addPath(body)
    ctx.clip()
    if pet == .orange { drawStripes(surface) }
    if pet.canine { drawDog(surface) }
    if pet == .rabbit || pet == .hamster { drawSmallPet(surface) }
    ctx.restoreGState()
    drawEyes(surface,pixels)
    brush.color(pet.rim)
    ctx.addPath(surface.rims(pixelsPerUnit:pixels))
    ctx.fillPath()
    drawEffects()
  }

  // Project the eyes onto the curved head. Cull individual samples that
  // face away, or are behind a raised paw, an ear or the body.
  func drawEyes(_ surface: Contour, _ pixels: Double) {
    let ctx = brush.ctx
    let axes = simd_double3x3(pose.points[5],pose.points[6],pose.points[7])
    let center = pose.head + surface.offset
    let skull = rig.skull
    let open = min(1.25,max(0,pose.eyes.x)), happy = min(1,max(0,pose.eyes.y))
    let dizzy = min(1,max(0,pose.eyes.z)), lid = max(happy,1-smooth(open,0.3,0.55))
    let iris = pet == .black ? 0xEAB73C : pet == .rabbit ? 0xFFFFFF :
      pet == .orange || pet == .hamster ? 0xFFF6E2 : 0xFFE9C6
    let closed = pet == .black ? iris : pet == .rabbit ? 0x2E343C :
      pet == .orange ? 0x4A1F06 : pet == .hamster ? 0x5A3512 : pet == .dachshund ? 0xF0CB98 : 0x2B1509
    func onHead(_ point: Joint) -> Joint { point / simd_length(point / skull) }
    func normal(_ p: Joint) -> Joint { simd_normalize(p / (skull*skull)) }
    for sign in [1.0,-1.0] {
      let az = sign*rig.eye.x + pose.gaze.x * 0.09
      let el = rig.eye.y + pose.gaze.y * 0.09
      let eye = onHead(Joint(sin(az)*cos(el),sin(el),cos(az)*cos(el)))
      let n = normal(eye)
      let alpha = smooth(camera.depth(axes*n)/rig.headScale,0.08,0.26)
      guard alpha > 0 else { continue }
      let across = simd_normalize(Joint(n.z,0,-n.x))
      let up = simd_cross(n,across)
      var points = [CGPoint?](), sum = 0.0
      func sample(_ x: Double, _ y: Double) {
        let local = onHead(eye + across*x + up*y)
        let facing = camera.depth(axes * normal(local))/rig.headScale
        let world = center + axes*local
        let p = camera.project(world)
        if facing > 0.06 && surface.depth(at:p, ignoring:1<<6) < camera.depth(world)+0.3 {
          points.append(p.cg)
          sum += facing
        } else { points.append(nil) }
      }
      if dizzy > 0.5 {
        for i in 0...30 {
          let t = Double(i)/30
          let a = t*2*Double.pi*2.15 + pose.gaze.z*sign
          let r = (rig.eye.z+0.5)*(0.06+0.94*t)
          sample(cos(a)*r*sign,sin(a)*r)
        }
      } else {
        let r = rig.eye.z*(1-0.5*dizzy), v = min(open,1)
        var upper = v > 0.12 ? 0.3+0.7*(v-0.12)/0.88 : -0.5+0.8*v/0.12
        var lower = -0.5-0.5*min(1,v/0.3)
        let slant = 0.16*smooth(v,0,0.3)*(1-smooth(v,0.45,0.95))*(1-happy)*sign
        if open > 1 { upper = open; lower = -open }
        upper += (0.62-upper)*happy
        lower += (0.62-lower)*happy
        let baseline = 1.2*(1-v)*(1-happy)-2*happy
        for i in 0..<26 {
          let a = Double(i)*Double.pi/13
          let y = sin(a) > 0 ? (upper-slant*cos(a))*sin(a) : -lower*sin(a)
          sample(cos(a)*r*(1+0.04*max(happy,1-v)),baseline+r*y)
        }
      }
      let visible = points.compactMap { $0 }
      guard visible.count >= 2 else { continue }
      if pet != .black && lid <= 0.5 && dizzy <= 0.5 && visible.count > 5 {
        brush.color(pet == .rabbit ? 0x14171B : 0x1D0D04, alpha:alpha)
        ctx.addLines(between:visible)
        ctx.closePath()
        ctx.fillPath()
      }
      brush.color(lid > 0.5 || dizzy > 0.5 ? closed : iris,alpha:alpha)
      let stroke = 1.5*(dizzy > 0.5 ? 0.92 : 1+0.12*happy)
      let weight = 0.45 + 0.55*min(1,sum/Double(visible.count)*1.15)
      ctx.setLineWidth(max(0.95/pixels,stroke*weight))
      let first = dizzy > 0.5 ? 0 : points.firstIndex(where: { $0 == nil }) ?? 0
      var connected = false
      for i in points.indices {
        if let point = points[(first+i)%points.count] {
          if connected { ctx.addLine(to:point) } else { ctx.move(to:point) }
          connected = true
        } else { connected = false }
      }
      if visible.count == points.count && dizzy <= 0.5 { ctx.closePath() }
      ctx.strokePath()
    }
  }

  // Decals share the projected ellipsoids used to build the silhouette.
  func paintChain(_ surface: Contour, _ range: ClosedRange<Int>, _ color: Int, padding: Double = 0) {
    let ctx = brush.ctx
    brush.color(color)
    for i in range.lowerBound..<max(range.lowerBound+1,range.upperBound) {
      let a = surface.shapes[i], b = surface.shapes[min(range.upperBound,i+1)]
      let points = ProjectedShape.axes.enumerated().map { k,axis -> Point in
        let s = a.supports[k] >= b.supports[k] ? a : b
        let m = s.covariance
        let offset = Point(m.x*axis.x+m.y*axis.y, m.y*axis.x+m.z*axis.y)
        return s.center + offset / sqrt(simd_dot(offset,axis)) + axis*padding
      }
      ctx.move(to: ((points[23]+points[0])*0.5).cg)
      for j in points.indices {
        ctx.addQuadCurve(to: ((points[j]+points[(j+1)%24])*0.5).cg, control:points[j].cg)
      }
      ctx.closePath()
    }
    ctx.fillPath()
  }

  func drawDog(_ surface: Contour) {
    let tan = pet == .dog ? 0xEFCB99 : pet == .pug ? 0x46362F : 0xCB8742
    let head = surface.shapes[46]
    let forward = camera.depth(pose.points[7])/rig.headScale
    if pet == .dog {
      let tip = surface.shapes[45]
      if surface.depth(at:tip.center,ignoring:1<<5) < tip.depth+14 {
        paintChain(surface,42...45,tan,padding:1.5)
      }
    }
    func muzzle() {
      if surface.shapes[52].radius > 1.01 {
        paintChain(surface,52...53,tan)
        paintChain(surface,54...57,pet == .pug ? 0xB4384A : 0x701B27)
        if surface.shapes[58].radius > 1.01 { paintChain(surface,58...59,0xF08C91) }
      }
      if pet == .dachshund { paintChain(surface,48...49,pet.fur,padding:2.2) }
      let nose = pet == .pug ? 0x120C0B : 0x17100D
      if forward < -0.1 { paintChain(surface,51...51,nose,padding:0.2) }
      paintChain(surface,48...49,tan,padding:0.7)
      if forward >= -0.1 { paintChain(surface,51...51,nose,padding:0.2) }
      if forward < 0 { paintChain(surface,46...46,pet.fur) }
      for i in 48...51 {
        let muzzle = surface.shapes[i]
        for section in rig.sections where section.part < 6 {
          let z = section.indices.map { surface.shapes[$0].surface(at:muzzle.center) }.max()!
          if z > muzzle.depth + muzzle.radius*0.6 + 1 {
            paintChain(surface,section.indices,pet.fur)
          }
        }
      }
    }

    func ears(near: Bool) {
      let axes = simd_double3x3(pose.points[5],pose.points[6],pose.points[7])
      for section in rig.sections where section.rim == 3 {
        let ear = surface.shapes[section.start]
        let direction = section.indices.prefix(5).reduce(Joint.zero) { v,i in
          let index = Skeleton.shapeOffset + 3*i
          return v + pose.points[index] - pose.head
        }
        let local = axes.inverse * direction / rig.skull
        let facing = camera.depth(axes * simd_normalize(local)) / rig.headScale
        if (facing >= 0.12) != near { continue }
        if surface.depth(at:ear.center, ignoring:448) > ear.depth+4 { continue }
        if pet == .pug && near {
          paintChain(surface,section.indices,pet.fur,padding:2.4)
        }
        paintChain(surface,section.indices,pet.earColor,padding:0.6)
        if !near {
          let shrink = 0.26 * (1-smooth(-facing,-0.12,0.26))
          paintChain(surface,46...46,pet.fur,padding:-shrink*head.radius)
        }
      }
    }
    if forward < 0 { muzzle() }
    ears(near:false)
    if pet == .dachshund {
      let f = camera.depth(simd_normalize(pose.chest-pose.pelvis))
      let side = camera.depth(simd_normalize(pose.leg(0).first!-pose.leg(1).first!))
      for i in 0..<4 {
        let leg = pose.leg(i)
        let foot = camera.project(leg[leg.startIndex+3]+surface.offset)
        let paw = camera.project(leg[leg.startIndex+2]+surface.offset)
        let amount = max(0,i < 2 ? -f : f) + max(0,i%2 == 0 ? -side : side)
        let w = 1-smooth(amount,0.68,0.86)
        guard w > 0.05 && surface.depth(at:paw,ignoring:1<<(i+1)) < camera.depth(leg[leg.startIndex+2])+13 else { continue }
        let knee = camera.project(leg[leg.startIndex+1]+surface.offset)
        brush.color(tan)
        brush.line(paw+(knee-paw)*0.2,foot,14*w)
        brush.dot(paw,7.2*w)
      }
    }
    if pet == .pug { drawCurl(surface) }
    if pet == .dachshund { drawEyebrows(surface,tan) }
    if forward >= 0 { muzzle() }
    ears(near:true)
  }

  func drawEffects() {
    let head = camera.project(pose.head)
    let phase = time.truncatingRemainder(dividingBy: 1)
    if pose.expression.y > 0 {
      for i in 0...2 {
        let t = (time / 3.6 + Double(i) / 3).truncatingRemainder(dividingBy: 1)
        let alpha = smooth(t,0,0.18) * (1-smooth(t,0.72,1)) * pose.expression.y
        if alpha < 0.02 { continue }
        let p = head + Point(17 + 17*t + sin(7*t)*2.2, -20 - 30*t)
        let r = 2.4 + 3*t
        brush.ctx.saveGState()
        brush.ctx.translateBy(x:p.x,y:p.y)
        brush.ctx.rotate(by:-0.14 + 0.1*sin(6*t))
        for border in [true,false] {
          brush.color(border ? 0xF6F6F3 : 0x3A3A3A, alpha:alpha)
          brush.ctx.setLineWidth(1.5+0.7*t+(border ? 2.6 : 0))
          brush.ctx.addLines(between:[Point(-0.8*r,-r),Point(0.8*r,-r),Point(-0.8*r,r),Point(0.8*r,r)].map(\.cg))
          brush.ctx.strokePath()
        }
        brush.ctx.restoreGState()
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

extension PetDrawing {
  // Wrap stripes around the moving spine, leg curves and skull. Split a
  // stripe wherever it rolls out of sight or another body part covers it.
  func drawStripes(_ surface: Contour) {
    let ctx = brush.ctx
    brush.color(0xC55F14)
    typealias Sample = (p: Joint, normal: Joint, tangent: Joint)
    func band(_ width: Double, _ count: Int, _ clearance: Double, taper: Bool = true,
              _ sample: (Double) -> Sample) {
      typealias Vertex = (t: Double, sample: Sample, p: Point, hidden: Int)
      func vertex(_ t: Double) -> Vertex {
        let s = sample(t)
        let p = camera.project(s.p+surface.offset)
        let hidden = camera.depth(s.normal) < -0.12 ? 1 :
          surface.depth(at:p) > camera.depth(s.p+surface.offset)+clearance ? 2 : 0
        return (t,s,p,hidden)
      }
      func boundary(_ a: Vertex, _ b: Vertex) -> (Vertex,Bool) {
        var good = a, bad = b
        for _ in 0..<4 {
          let m = vertex((good.t+bad.t)*0.5)
          if m.hidden == 0 { good = m } else { bad = m }
        }
        return (good,bad.hidden == 2)
      }
      var strip = [Vertex](), startCut = false
      func finish(_ endCut: Bool) {
        defer { strip.removeAll(keepingCapacity:true) }
        if strip.count < 2 { return }
        var distances = [0.0]
        for i in 1..<strip.count {
          distances.append(distances.last!+(strip[i].p-strip[i-1].p).length)
        }
        let length = distances.last!
        let w = width * smooth(length,width*1.4,width*4)
        if w <= width * 0.05 { return }
        var plus = [Point](), minus = [Point]()
        for (i,v) in strip.enumerated() {
          var radius = w
          if taper {
            radius *= pow(max(0,1-v.t*v.t),0.6)
            if startCut { radius *= sqrt(min(1,distances[i]/(width*4))) }
            if endCut { radius *= sqrt(min(1,(length-distances[i])/(width*4))) }
          }
          let offset = camera.project(v.sample.tangent)*radius
          plus.append(v.p+offset)
          minus.append(v.p-offset)
        }
        minus.reverse()
        for (i,points) in [plus,minus].enumerated() {
          if i == 0 { ctx.move(to:points[0].cg) } else { ctx.addLine(to:points[0].cg) }
          for j in 1..<points.count {
            ctx.addQuadCurve(to:((points[j-1]+points[j])*0.5).cg,control:points[j-1].cg)
          }
          ctx.addLine(to:points.last!.cg)
        }
        ctx.closePath()
      }
      var prev: Vertex?
      for i in 0...count {
        let v = vertex(2*Double(i)/Double(count)-1)
        if v.hidden == 0 {
          if let prev, prev.hidden != 0 {
            let (p,cut) = boundary(v,prev)
            startCut = cut
            if p.t != v.t { strip.append(p) }
          }
          strip.append(v)
        } else if let prev, prev.hidden == 0 {
          let (p,cut) = boundary(prev,v)
          if p.t != prev.t { strip.append(p) }
          finish(cut)
        }
        prev = v
      }
      finish(false)
    }
    func ring(_ p: Joint,_ axis: Joint,_ up: Joint,_ radius: Double,_ arc: Double) -> (Double)->Sample {
      let a = simd_normalize(up-axis*simd_dot(up,axis))
      let b = simd_cross(axis,a)
      return { t in
        let n = a*cos(t*arc) + b*sin(t*arc)
        return (p+n*radius,n,axis)
      }
    }
    func curve(_ a: Joint,_ b: Joint,_ c: Joint,_ r: Joint,_ t: Double,_ up: Joint,_ arc: Double) -> (Double)->Sample {
      func at(_ t: Double) -> Joint { a*((1-t)*(1-t)) + b*(2*t*(1-t)) + c*(t*t) }
      let u = min(1,max(0,t))
      let axis = simd_normalize(at(min(1,u+0.05))-at(max(0,u-0.05)))
      let radius = simd_dot(r,Joint((1-t)*(1-t),2*t*(1-t),t*t))
      return ring(at(t),axis,up,radius,arc)
    }
    let up = pose.upright
    let factor = min(1.13,max(0.93,pow(28/max(8,pose.points[50].z),0.25)))
    let radii = (Joint(14.8,14.4,14.6) + Joint(4.2,4.6,1.8)*up)*factor
    let mid = pose.spine*2 - (pose.pelvis+pose.chest)*0.5
    for (t,arc,w) in [(-0.02,1.5,1.9),(0.24,1.95,2.1),(0.49,1.5,2.1),(0.74,1.95,2.1),(0.98,1.45,1.9)] {
      band(w,16,4,curve(pose.pelvis,mid,pose.chest,radii,t,pose.points[52],arc))
    }
    for i in 0..<4 {
      let leg = Array(pose.leg(i))
      let hip = leg[0]*0.78 + (i < 2 ? pose.chest : pose.pelvis)*0.22
      let knee = leg[1]*1.7 - (leg[0]+leg[2])*0.35
      let radii = i < 2 ? Joint(7.4,6.4,5.1) : Joint(8.6+3.4*up,7.2+2.3*up,5.1)
      let side = Joint(i%2 == 0 ? 1 : -1,0,0.35)
      for t in [0.56,0.86] {
        band(1.35,10,2.5,curve(hip,knee,leg[2],radii,t,side,1.35))
      }
    }
    let tail = Array(pose.tail)
    func tailPoint(_ t: Double) -> Joint {
      let i = min(11,Int(t))
      return tail[i]+(tail[i+1]-tail[i])*(t-Double(i))
    }
    func radius(_ t: Double) -> Double { rig.tail.x+(rig.tail.y-rig.tail.x)*pow(t/12,0.9) }
    let view = Joint(-camera.sine*Camera.cosElevation,Camera.sinElevation,camera.cosine*Camera.cosElevation)
    for t in [2.5,4.7,6.9,9.1] {
      let axis = simd_normalize(tail[Int(t)+1]-tail[Int(t)])
      band(1.25,10,2,taper:false,ring(tailPoint(t),axis,view,radius(t),1.75))
    }
    ctx.fillPath()
    if surface.depth(at:camera.project(tail[12]),ignoring:1<<5) < camera.depth(tail[12])+1 {
      for t in [10.9,11.4,12] { brush.dot(camera.project(tailPoint(t)),radius(t)+0.9) }
    }

    func head(_ x: Double,_ y: Double,_ endX: Double,_ endY: Double,_ w: Double,_ n: Int) {
      func sample(_ t: Double) -> (Joint,Joint) {
        let a = x+(endX-x)*t, b = y+(endY-y)*t
        let v = Joint(sin(a),cos(a)*sin(b),cos(a)*cos(b))
        let q = v*rig.skull
        let normal = v/rig.skull
        let axes = simd_double3x3(simd_normalize(pose.points[5]),simd_normalize(pose.points[6]),simd_normalize(pose.points[7]))
        return (pose.face(q.x,q.y,q.z),simd_normalize(axes*normal))
      }
      band(w,n,1.2) { value in
        let t = (value+1)*0.5
        let (p,normal) = sample(t)
        return (p,normal,simd_normalize(simd_cross(sample(t+0.03).0-p,normal)))
      }
    }
    for sign in [-1.0,1.0] {
      head(sign*0.98,0.02,sign*1.5,-0.25,1.25,8)
      head(sign*0.94,-0.42,sign*1.42,-0.95,1.2,8)
      head(sign*0.36,1.85,sign*0.42,2.75,1.5,10)
      head(sign*0.27,0.68,sign*0.3,1.5,1.5,12)
    }
    head(0,1.75,0,2.95,1.7,12)
    head(0,0.62,0,1.6,1.7,12)
    ctx.fillPath()
  }
}
