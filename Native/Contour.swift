import CoreGraphics
import Foundation
import simd

func smooth(_ x: Double, _ a: Double, _ b: Double) -> Double {
  let t = min(1, max(0, (x - a) / (b - a)))
  return t*t*(3-2*t)
}

// Project each 3D ellipsoid onto the screen. Keep the depth terms as well as
// its silhouette: a leg crossing the body needs a rim only on the visible side.
struct ProjectedShape {
  let center: Point
  let depth, height: Double
  let covariance: SIMD3<Double>
  let inverse: SIMD3<Double>
  let slope: Point
  let thickness, radius: Double
  let shadowCenter: Point
  let shadowCovariance: Joint
  let supports: [Double]

  static let axes = (0..<24).map { n in
    let a = Double(n) * Double.pi / 12
    return Point(cos(a), sin(a))
  }

  init(_ center3: Joint, _ diagonal: Joint, _ cross: Joint, camera: Camera) {
    let x = Joint(camera.cosine, 0, camera.sine)
    let z = Joint(-camera.sine, 0, camera.cosine)
    let up = Joint(0,1,0)
    let y = z * Camera.sinElevation - up * Camera.cosElevation
    let d = z * Camera.cosElevation + up * Camera.sinElevation
    let matrix = simd_double3x3(
      Joint(diagonal.x, cross.x, cross.y),
      Joint(cross.x, diagonal.y, cross.z),
      Joint(cross.y, cross.z, diagonal.z))
    let xx = simd_dot(x, matrix * x)
    let xy = simd_dot(x, matrix * y)
    let yy = simd_dot(y, matrix * y)
    let xd = simd_dot(x, matrix * d)
    let yd = simd_dot(y, matrix * d)
    let origin = camera.project(center3)
    center = origin
    depth = camera.depth(center3)
    height = center3.y
    covariance = Joint(xx, xy, yy)
    inverse = Joint(yy, -xy, xx) / max(0.000001, xx * yy - xy * xy)
    slope = Point(inverse.x * xd + inverse.y * yd, inverse.y * xd + inverse.z * yd)
    thickness = max(0, simd_dot(d, matrix * d) - simd_dot(slope, Point(xd,yd)))
    radius = sqrt((xx + yy) / 2)
    supports = Self.axes.map { v in
      let r2 = xx * v.x * v.x + 2 * xy * v.x * v.y + yy * v.y * v.y
      return simd_dot(origin,v) + sqrt(max(0, r2))
    }
    let attenuation = exp(-max(0,center3.y) / 34)
    let light = Point(0.34, 0.13)
    shadowCenter = Point(simd_dot(x,center3), simd_dot(z,center3)) + light * (34 * (1-attenuation))
    let u = x + up * (light.x * attenuation)
    let v = z + up * (light.y * attenuation)
    shadowCovariance = Joint(simd_dot(u,matrix*u), simd_dot(u,matrix*v), simd_dot(v,matrix*v))
  }

  func surface(at point: Point) -> Double {
    let p = point - center
    if simd_length_squared(p) > covariance.x + covariance.z { return -.infinity }
    let h = 1 - (p.x*p.x*inverse.x + 2*p.x*p.y*inverse.y + p.y*p.y*inverse.z)
    return h > 0 ? depth + simd_dot(slope,p) + sqrt(h*thickness) : -.infinity
  }
}

// Cat Cursor's screen-space distance field. The input is a set of chains of
// ellipsoids, not a set of strokes between joints. Each chain has its own
// smoothing and depth, including a separate foot and both overlapping ears.
final class Contour {
  let shapes: [ProjectedShape]
  let rig: Rig
  let tips: [Point]
  let offset: Joint
  let step: Double
  let origin: Point
  let width, height: Int
  var parts: [[Float]]
  var field: [Float]
  private var scratch: [Float]
  private var links: [Int]

  init(_ rig: Rig, _ pose: Skeleton, _ camera: Camera, pixelsPerUnit: Double) {
    self.rig = rig
    let p = pose.points
    // Root motion is already in world space. The rabbit also offsets its
    // hind-foot pads along a world-space direction after transforming the foot.
    func unrotate(_ p: Joint) -> Joint {
      Joint(p.x * camera.cosine - p.z * camera.sine, p.y,
            p.x * camera.sine + p.z * camera.cosine)
    }
    let shift = unrotate(pose.root) - pose.root
    offset = shift
    var volumes = [ProjectedShape]()
    let pads = rig.sections.filter { $0.part == 0 && $0.start > 46 }
    for i in stride(from: Skeleton.shapeOffset, to: p.count, by: 3) {
      var center = p[i]
      for (side,pad) in pads.enumerated() where pad.indices.contains(volumes.count) {
        let foot = pose.leg(side+2).dropFirst(3).first!
        center = foot + unrotate(center - foot)
      }
      volumes.append(ProjectedShape(center + shift, p[i+1], p[i+2], camera: camera))
    }
    shapes = volumes
    tips = rig.sections.filter { $0.rim == 3 }.map { volumes[$0.start].center }
    var low = Point(repeating: 1e9), high = -low
    for shape in volumes {
      let r = Point(sqrt(shape.covariance.x), sqrt(shape.covariance.z))
      low = simd_min(low, shape.center - r)
      high = simd_max(high, shape.center + r)
    }
    step = min(1.25, max(1, 3.2 / pixelsPerUnit))
    origin = ((low - 7) / step).rounded(.down) * step
    let size = ((high + 7 - origin) / step).rounded(.up)
    width = Int(size.x) + 1
    height = Int(size.y) + 1
    let n = width * height
    field = [Float](repeating: 30, count: n)
    parts = Array(repeating: field, count: 9)
    scratch = field
    links = [Int](repeating: -1, count: 2*n)
    build(pose)
  }

  // Support of the convex hull of two successive projected ellipsoids.
  // Search around the best octant, then interpolate the peak between normals.
  private func segment(_ part: Int, _ i: Int, _ j: Int, blend: Double = 0, inset: Double = 0) {
    let a = shapes[i], b = shapes[j]
    let axes = ProjectedShape.axes
    let h = zip(a.supports,b.supports).map { max($0,$1) - inset }
    let left = max(0, Int(floor((-h[12]-7-origin.x)/step)))
    let right = min(width-1, Int(ceil((h[0]+7-origin.x)/step)))
    let top = max(0, Int(floor((-h[18]-7-origin.y)/step)))
    let bottom = min(height-1, Int(ceil((h[6]+7-origin.y)/step)))
    guard left <= right, top <= bottom else { return }
    let mid = (a.center+b.center)*0.5
    func radius(_ s: ProjectedShape) -> Double {
      sqrt(max(s.covariance.x,s.covariance.z) + abs(s.covariance.y))
    }
    let r = max(radius(a),radius(b)) + (a.center-b.center).length*0.5 - inset
    parts[part].withUnsafeMutableBufferPointer { values in
      for row in top...bottom {
        let y = origin.y + Double(row)*step
        let dy = y-mid.y
        for col in left...right {
          let index = row * width + col
          let old = Double(values[index])
          if old < -7 { continue }
          let x = origin.x + Double(col)*step
          let dx = x-mid.x, limit = r + min(7, old+blend)
          if limit < 0 || dx*dx+dy*dy > limit*limit { continue }
          let point = Point(x,y)
          func distance(_ n: Int) -> Double { simd_dot(point, axes[n]) - h[n] }
          var peak = 0, best = x-h[0]
          // Use the exact cardinal/diagonal values for the coarse search.
          // sin(pi) roundoff can otherwise flip ties at a paw or the 7-unit cutoff.
          let diagonal = (x+y)*sqrt(0.5), other = (y-x)*sqrt(0.5)
          func consider(_ n: Int, _ value: Double) {
            let v = value-h[n]
            if v > best { best = v; peak = n }
          }
          consider(3,diagonal)
          consider(6,y)
          consider(9,other)
          consider(12,-x)
          consider(15,-diagonal)
          consider(18,-y)
          consider(21,-other)
          if best > min(7, old + blend) { continue }
          var next = distance((peak+1)%24), prev = distance((peak+23)%24)
          if next > best {
            repeat {
              prev = best; best = next; peak = (peak+1)%24
              next = distance((peak+1)%24)
            } while next > best
          } else {
            while prev > best {
              next = best; best = prev; peak = (peak+23)%24
              prev = distance((peak+23)%24)
            }
          }
          let curvature = 2*best - prev - next
          if curvature > 1e-6 { best += (next-prev)*(next-prev)/(8*curvature) }
          if blend == 0 { values[index] = Float(min(best,old)) }
          else { values[index] = Float(Self.merge(best,old,blend)) }
        }
      }
    }
  }

  private static func merge(_ a: Double, _ b: Double, _ amount: Double) -> Double {
    let s = max(0, amount - abs(a-b))
    return min(a,b) - s*s/(4*amount)
  }

  private func blur(_ data: inout [Float], passes: Int, region: Rig.Section? = nil) {
    var x0 = 0, y0 = 0, x1 = width-1, y1 = height-1
    if let section = region {
      var low = Point(repeating: 1e9), high = -low
      for i in section.indices {
        let shape = shapes[i]
        let padding = shape.radius * 1.5 + 4
        low = simd_min(low, shape.center - padding)
        high = simd_max(high, shape.center + padding)
      }
      let a = ((low-origin)/step).rounded(.down), b = ((high-origin)/step).rounded(.up)
      x0 = max(0, Int(a.x)); y0 = max(0, Int(a.y))
      x1 = min(width-1, Int(b.x)); y1 = min(height-1, Int(b.y))
    }
    for _ in 0..<passes {
      for row in y0...y1 {
        let first = row*width+x0, last = row*width+x1
        scratch[first] = data[first]
        scratch[last] = data[last]
        for i in (first+1)..<last {
          scratch[i] = Float((Double(data[i-1]) + 2*Double(data[i]) + Double(data[i+1])) * 0.25)
        }
      }
      for row in (y0+1)..<y1 {
        for i in (row*width+x0)...(row*width+x1) {
          data[i] = Float((Double(scratch[i-width]) + 2*Double(scratch[i]) + Double(scratch[i+width])) * 0.25)
        }
      }
    }
  }

  private func build(_ pose: Skeleton) {
    for section in rig.sections {
      let end = max(section.end, section.start+1)
      for i in section.start..<end {
        let foot = section.rim == 1 && section.part != 5 && i == end-1
        segment(section.part, i, min(i+1,section.end), blend: foot ? 2.5 : 0)
      }
    }
    let squat = (1-smooth(pose.pelvis.y-pose.root.y,17,24)) * (1-smooth(abs(pose.roll),0.2,0.6))
    if squat > 0.02 {
      let feet = rig.sections.filter { (1...4).contains($0.part) }.map(\.end)
      let lifts = feet.map { max(0, shapes[$0].height - pose.root.y - 5) }
      for i in 0..<4 {
        for j in (i+1)..<4 {
          segment(0, feet[i], feet[j], inset: 14*(1-squat) + 1.2*max(lifts[i],lifts[j]))
        }
        if i < 2 && pose.upright > 0.05 {
          segment(0, 5, feet[i], inset: 14*(1-squat*pose.upright) + 1.2*lifts[i])
        }
      }
    }
    for section in rig.sections where (1...4).contains(section.part) {
      blur(&parts[section.part], passes: Int((2*1.1*1.1/(step*step)).rounded()), region: section)
    }
    for i in field.indices {
      let body = Double(parts[0][i]), skull = Double(parts[6][i])
      var value = Self.merge(body, skull, 4)
      for limb in 1...4 {
        value = min(value, Self.merge(body, Double(parts[limb][i]), 0.5 + 4.5*(1-squat)))
      }
      let ears = Double(min(parts[7][i],parts[8][i]))
      field[i] = Float(min(value, Self.merge(skull, ears, rig.earMelt)))
    }
    let sharp = field
    blur(&field, passes: Int((2*1.7*1.7/(step*step)).rounded()))
    for i in field.indices {
      let point = origin + Point(Double(i%width), Double(i/width))*step
      let distance = min(simd_length_squared(point-tips[0]), simd_length_squared(point-tips[1]))
      var v = Double(field[i])
      if distance < 144 {
        v = Double(Float(Double(sharp[i]) + (v-Double(sharp[i]))*smooth(sqrt(distance),4,12)))
      }
      field[i] = Float(Self.merge(v,Double(parts[5][i]),5))
    }
    blur(&field, passes: 1)
  }

  // Directed marching squares; preserve separate loops and holes between legs.
  func loops(_ data: [Float], level: Double = 0, passes: Int) -> [[Point]] {
    for row in 0..<(height-1) {
      for i in (row*width)..<((row+1)*width-1) {
        let mask = (Double(data[i]) < level ? 1 : 0) | (Double(data[i+1]) < level ? 2 : 0)
          | (Double(data[i+width+1]) < level ? 4 : 0) | (Double(data[i+width]) < level ? 8 : 0)
        let top = 2*i, right = top+3, bottom = top+2*width, left = top+1
        switch mask {
        case 1: links[left] = top
        case 2: links[top] = right
        case 3: links[left] = right
        case 4: links[right] = bottom
        case 5: links[left] = top; links[right] = bottom
        case 6: links[top] = bottom
        case 7: links[left] = bottom
        case 8: links[bottom] = left
        case 9: links[bottom] = top
        case 10: links[top] = right; links[bottom] = left
        case 11: links[bottom] = right
        case 12: links[right] = left
        case 13: links[right] = top
        case 14: links[top] = left
        default: break
        }
      }
    }
    var result = [[Point]]()
    for start in links.indices where links[start] >= 0 {
      var points = [Point]()
      var edge = start
      while edge >= 0 && links[edge] >= 0 {
        let i = edge/2, vertical = edge%2 == 1
        let a = Double(data[i]), b = Double(data[i + (vertical ? width : 1)])
        let t = min(1, max(0, (level-a)/(b-a)))
        let cell = Point(Double(i%width),Double(i/width))
        points.append(origin + (cell + (vertical ? Point(0,t) : Point(t,0))) * step)
        let next = links[edge]
        links[edge] = -1
        edge = next
      }
      guard points.count >= 6 else { continue }
      for _ in 0..<passes {
        let n = points.count
        var previous = points[n-1]
        let first = points[0]
        for i in 0..<n {
          let here = points[i]
          let next = i+1 == n ? first : points[i+1]
          points[i] = (previous + 2 * here + next) * 0.25
          previous = here
        }
      }
      result.append(points)
    }
    return result
  }

  func path(_ data: [Float], level: Double = 0, passes: Int = 1) -> CGPath {
    let path = CGMutablePath()
    for loop in loops(data, level: level, passes: passes) {
      path.move(to: ((loop.last! + loop[0]) * 0.5).cg)
      for (i,p) in loop.enumerated() {
        let next = loop[(i+1)%loop.count]
        path.addQuadCurve(to: ((p+next)*0.5).cg, control: p.cg)
      }
      path.closeSubpath()
    }
    return path
  }

  func depth(at p: Point, ignoring mask: Int = 0) -> Double {
    var z = -Double.infinity
    for section in rig.sections where (mask & (1 << section.part)) == 0 {
      for index in section.indices { z = max(z, shapes[index].surface(at: p)) }
    }
    return z
  }
}

extension Contour {
  // Sample intervals of visible interior seams. Use the actual front surface
  // of every other chain, rather than sorting whole limbs by hip depth.
  func rims(pixelsPerUnit: Double) -> CGPath {
    let path = CGMutablePath()
    for section in rig.sections where section.rim != 0 {
      let ear = section.rim == 3
      let head = section.rim == 2
      let mask = 1 << section.part | (ear ? 1 << 6 : head ? 3 << 7 : 0)
      for p in loops(parts[section.part], passes: 3) {
        let count = p.count
        var strength = [Double](repeating: 0, count: count)
        var normal = [Point](repeating: .zero, count: count)
        var visible = false
        for i in p.indices {
          let tangent = p[(i+2)%count] - p[(i+count-2)%count]
          normal[i] = Point(tangent.y,-tangent.x) / max(tangent.length,1e-9)
          var z = 0.0, total = 0.0
          for index in section.indices {
            let ellipsoid = shapes[index]
            let delta = p[i] - ellipsoid.center
            let d = delta.length - ellipsoid.radius
            if d > 12 { continue }
            let w = exp(-max(0,d)/1.5)
            z += w * (ellipsoid.depth + simd_dot(ellipsoid.slope,delta))
            total += w
          }
          if total < 1e-9 { continue }
          z /= total
          let behind = depth(at: p[i] + normal[i]*0.6, ignoring: mask)
          if !behind.isFinite || behind >= z+0.4 { continue }
          let cell = ((p[i]-origin)/step).rounded(.toNearestOrAwayFromZero)
          let interior = -Double(field[Int(cell.y)*width+Int(cell.x)])
          var amount = smooth(z-behind, ear ? 5 : head ? 0.8 : 0.6, ear ? 14 : head ? 5 : 3.6)
          amount *= smooth(interior,0.8,2.6)
          if ear { amount *= 1-smooth((p[i]-tips[section.part-7]).length,7,15) }
          strength[i] = amount
          visible = visible || amount > 0
        }
        if !visible { continue }
        let radius = max(1,Int((2.6/step).rounded()))
        for pass in 0..<6 {
          var filtered = strength
          for i in p.indices {
            var x = pass >= 4 ? 0 : strength[i]
            for j in -radius...radius {
              let v = strength[(i+count+j)%count]
              if pass >= 4 { x += v }
              else if pass == 0 || pass == 3 { x = max(x,v) }
              else { x = min(x,v) }
            }
            filtered[i] = pass >= 4 ? x/Double(2*radius+1) : x
          }
          strength = filtered
        }
        let start = strength.firstIndex(where: { $0 <= 0.04 }) ?? 0
        var cursor = start
        while cursor < start + count {
          if strength[cursor%count] <= 0.04 { cursor += 1; continue }
          let first = cursor
          var length = 0.0, peak = 0.0
          while cursor < start + count && strength[cursor%count] > 0.04 {
            let i = cursor%count
            length += (p[(i+1)%count]-p[i]).length
            peak = max(peak,strength[i])
            cursor += 1
          }
          guard length > 9 && peak > 0.45 else { continue }
          path.move(to: p[first%count].cg)
          for j in (first+1)..<cursor { path.addLine(to: p[j%count].cg) }
          for j in (first..<cursor).reversed() {
            let i = j%count
            path.addLine(to: (p[i] - normal[i]*strength[i]*max(0.85,1/pixelsPerUnit)).cg)
          }
          path.closeSubpath()
        }
      }
    }
    return path
  }

  // The same volumes cast a soft shadow onto the floor. Select the outer
  // support point of each connected pair along every sampled normal.
  func shadow(_ brush: Painter, pose: Skeleton) {
    let alpha = min(1,max(0,pose.shadow.x))*0.16
    guard alpha > 0.002 else { return }
    let ctx = brush.ctx
    ctx.saveGState()
    ctx.scaleBy(x: 1, y: Camera.sinElevation)
    brush.color(0, alpha: 1 - pow(1-alpha,1.0/8))
    let root = Point(pose.root.x,pose.root.z)
    let axes = stride(from:0,to:24,by:2).map { ProjectedShape.axes[$0] }
    var corners = [Point](), distances = [Double](), radii = [Double]()
    var cutoffs = [Double]()
    let firstEar = rig.sections.first { $0.part == 7 }!.start
    for (i,s) in shapes.enumerated() {
      let c = root + (s.shadowCenter-root) * pose.shadow.y
      let m = s.shadowCovariance * (pose.shadow.y * pose.shadow.y)
      let r = hypot((m.x-m.z)/2,m.y)
      let ear = i >= firstEar
      cutoffs.append(sqrt(max(0,(m.x+m.z)/2 + (ear ? r : -r))))
      for axis in axes {
        let v = Point(m.x*axis.x + m.y*axis.y, m.y*axis.x + m.z*axis.y)
        let h = sqrt(max(1e-12,simd_dot(v,axis)))
        corners.append(c + v/h)
        distances.append(simd_dot(c,axis) + h)
        radii.append(-0.95*h)
      }
    }
    for layer in 0..<8 {
      let spread = -4.5 + 9*Double(layer)/7
      for section in rig.sections {
        let stride = section.part >= 7 ? max(1,section.end-section.start) : section.part == 5 ? 2 : 1
        for a in Swift.stride(from:section.start,to:max(section.start+1,section.end),by:stride) {
          let b = min(a+stride,section.end)
          let sa = spread * (0.55 + max(0,shapes[a].height)/38)
          let sb = spread * (0.55 + max(0,shapes[b].height)/38)
          if sa < -cutoffs[a] && sb < -cutoffs[b] { continue }
          for k in axes.indices {
            let i = a*12+k, j = b*12+k
            let u = max(sa,radii[i]), v = max(sb,radii[j])
            let pick = distances[i]+u >= distances[j]+v
            let p = corners[pick ? i : j] + axes[k]*(pick ? u : v)
            if k == 0 { ctx.move(to: p.cg) } else { ctx.addLine(to: p.cg) }
          }
          ctx.closePath()
        }
      }
      ctx.fillPath()
    }
    ctx.restoreGState()
  }
}
