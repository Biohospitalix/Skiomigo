import SwiftUI

/// Projection en perspective d’un ruban de neige. Le décor est illustratif.
/// La caméra redresse les lacets pour garder les portes visibles sur petit écran.
struct SkiSlope: View {
    let course: SkiCourse
    let round: SkiRound
    let difficulty: Difficulty
    let title: String

    var body: some View {
        Canvas { context, size in
            let painter = SlopePainter(context: context, w: size.width, h: size.height)
            painter.draw(course, round, difficulty, title)
        }.accessibilityHidden(true)
    }
}

private struct SlopePainter {
    let context: GraphicsContext
    let w, h: Double
    private let pine = Color(red: 0.02, green: 0.26, blue: 0.25)
    private let shade = Color(red: 0.59, green: 0.79, blue: 0.89)
    private let coral = Color(red: 1, green: 0.27, blue: 0.12)

    func polygon(_ points: [CGPoint], _ color: Color) {
        var path = Path()
        path.addLines(points)
        path.closeSubpath()
        context.fill(path, with: .color(color))
    }

    func line(_ a: CGPoint, _ b: CGPoint, _ color: Color, _ width: Double) {
        var path = Path()
        path.move(to: a)
        path.addLine(to: b)
        context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round))
    }

    func oval(_ x: Double, _ y: Double, _ rx: Double, _ ry: Double, _ color: Color) {
        context.fill(Path(ellipseIn: CGRect(x: x-rx, y: y-ry, width: rx*2, height: ry*2)), with: .color(color))
    }

    func draw(_ course: SkiCourse, _ round: SkiRound, _ difficulty: Difficulty, _ title: String) {
        let sky = Path(CGRect(x: 0, y: 0, width: w, height: h))
        context.fill(sky, with: .linearGradient(Gradient(colors: [.cyan, .white, shade]),
            startPoint: .zero, endPoint: CGPoint(x: 0, y: h*0.57)))
        let near = course.point(at: round.distance-10)
        let origin = course.point(at: round.distance)
        let far = course.point(at: round.distance+18)
        let angle = atan2(far.north-near.north, far.east-near.east)
        let slope = (far.altitude-near.altitude)/max(1, far.distance-near.distance)
        let horizon = h*0.29
        let half = min(w*0.47, h*0.48)
        oval(w*0.73, h*0.17, half*0.14, half*0.14, .yellow.opacity(0.85))
        for i in -2...6 {
            let x = w*(Double(i)*0.25 + 0.09*sin(angle))
            let y = h*(0.175 + 0.065*sin(Double(i)*4.5))
            let peak = CGPoint(x: x, y: y)
            let left = CGPoint(x: x-w*0.38, y: h*0.36)
            let right = CGPoint(x: x+w*0.4, y: h*0.36)
            polygon([left, peak, right], .white)
            polygon([peak, CGPoint(x: x-w*0.09, y: h*0.28), left], shade)
            polygon([peak, right, CGPoint(x: x+w*0.08, y: h*0.31)], shade.opacity(0.45))
        }

        // Les distances sont exprimées en intervalles de portes pour assurer
        // la même lisibilité sur les pistes courtes et longues.
        func project(_ depth: Double, _ side: Double) -> CGPoint {
            let meters = depth*course.spacing
            let p = course.point(at: round.distance+meters)
            let lateral = (p.east-origin.east)*sin(angle) - (p.north-origin.north)*cos(angle)
            let curvature = tanh(lateral/course.spacing)*min(1.7, max(0,depth))
            let rise = p.altitude-origin.altitude-slope*(p.distance-origin.distance)
            let scale = 1/(1+depth*1.35)
            let bend = depth > 0 ? curvature : 0
            let x = w/2 + half*(side+bend)*scale
            let y = horizon + h*(0.47 - 0.045*tanh(rise/8))*scale
            return CGPoint(x: x, y: y)
        }

        let ground = Color(red: 0.79, green: 0.9, blue: 0.95)
        polygon([.init(x: 0,y: horizon), .init(x:w,y:horizon), .init(x:w,y:h), .init(x:0,y:h)], ground)
        let offset = round.distance/course.spacing
        let base = Int(floor(offset*12))
        for i in stride(from: base+66, through: base-5, by: -1) {
            let z = Double(i)/12-offset
            let next = z+1.0/12
            polygon([project(z,-1),project(next,-1),project(next,1),project(z,1)],
                    i.isMultiple(of: 2) ? .white : Color(red: 0.961, green: 0.986, blue: 1))
            for side in [-1.0,1.0] {
                line(project(z,side), project(next,side), shade, 2)
                if i.isMultiple(of: 4) {
                    let variation = sin(Double(i)*7+side)
                    let base = project(z, side*(1.55+0.28*variation))
                    let height = half*(0.71+0.21*variation)/(1+1.35*z)
                    tree(base, height: height)
                }
            }
        }
        let ink = Color(uiColor: difficulty.pisteInk)
        let end = min(course.length,round.distance+5.5*course.spacing)
        for n in stride(from: Int(end/20),through: Int(ceil(round.distance/20)),by: -1) {
            let z = (Double(n)*20-round.distance)/course.spacing
            for side in [-1.0,1.0] {
                let foot = project(z,side*0.97)
                let pole = half*0.25/(1+1.35*z)
                let top = CGPoint(x:foot.x,y:foot.y-pole)
                line(foot,top,ink,max(1,pole*0.07))
                if side > 0 {
                    line(top,CGPoint(x:top.x,y:top.y-pole*0.18),.orange,max(1,pole*0.08))
                    if n.isMultiple(of:5), n/5 < course.markerCount {
                        let r = pole*0.47
                        oval(top.x,top.y,r,r,.white)
                        oval(top.x,top.y,r*0.93,r*0.93,ink)
                        let number = Text(verbatim:String(course.markerCount-n/5)).font(.system(size:r,weight:.heavy)).foregroundStyle(.white)
                        context.draw(number,at:CGPoint(x:top.x,y:top.y+r*0.16))
                        let name = Text(verbatim:title.uppercased()).font(.system(size:min(r*0.36,2.4*r/Double(max(1,title.count))),weight:.bold)).foregroundStyle(.white)
                        context.draw(name,at:CGPoint(x:top.x,y:top.y-r*0.46))
                    }
                }
            }
        }
        for i in course.gates.indices.reversed() {
            let gate = course.gates[i]
            guard !gate.open, gate.distance >= round.distance, gate.distance <= end else { continue }
            let z = (gate.distance-round.distance)/course.spacing
            let color: Color = i.isMultiple(of: 2) ? .red : .blue
            for sign in [-1.0,1.0] {
                let foot = project(z,gate.offset+sign*gate.half)
                let height = half*0.29/(1+1.35*z)
                let x = foot.x+sign*height*0.45
                for a in [foot.x,x] {
                    line(CGPoint(x:a,y:foot.y),CGPoint(x:a,y:foot.y-height),color,max(1,height/20))
                }
                let y = foot.y-height*0.89
                polygon([.init(x:foot.x,y:y),.init(x:x,y:y),.init(x:x,y:y+height*0.34),.init(x:foot.x,y:y+height*0.34)],color)
            }
        }
        let skier = project(0,round.lane)
        let unit = min(1.25,half/175)
        let lean = round.heading/SkiRound.widest
        func pt(_ x: Double,_ y: Double) -> CGPoint {
            .init(x: skier.x+(x-lean*y*0.29)*unit, y: skier.y+y*unit)
        }
        oval(skier.x,skier.y+3,28*unit,7*unit,shade.opacity(0.65))
        for s in [-1.0,1.0] {
            line(pt(s*10,12),pt(s*8,-14),pine,5*unit)
            line(pt(s*10,0),pt(s*5,-23),Alpine.ink,8*unit)
            line(pt(s*19,-25),pt(s*28,5),pine,1.6*unit)
            line(pt(s*6,-37),pt(s*20,-25),coral,8*unit)
        }
        line(pt(0,-22),pt(0,-39),coral,23*unit)
        line(pt(-9,-32),pt(9,-32),.white,4*unit)
        let head = pt(0,-52)
        oval(head.x,head.y,12*unit,12*unit,Alpine.ink)
        line(pt(-10,-52),pt(10,-52),Alpine.lime,3*unit)
    }

    private func tree(_ foot: CGPoint, height: Double) {
        for tier in 0...2 {
            let y = foot.y - height*Double(tier)*0.23
            let r = height*(0.23-Double(tier)*0.04)
            let top = CGPoint(x: foot.x, y: y-height*0.54)
            polygon([.init(x:foot.x-r,y:y),top,.init(x:foot.x+r,y:y)],pine)
            polygon([.init(x:foot.x-r,y:y),top,.init(x:foot.x,y:y)],.mint.opacity(0.36))
            if tier == 2 {
                polygon([.init(x:foot.x-r*0.55,y:y-height*0.27),top,
                         .init(x:foot.x+r*0.55,y:y-height*0.27)],.white)
            }
        }
    }
}

/// Plan du domaine autour de la piste : relief ombré, forêts, lacs, autres pistes
/// et remontées. Dessiné une seule fois par descente, nord en haut.
struct InsetMap: Sendable {
    static let size = CGSize(width: 104,height: 132)
    let image: UIImage
    private let east, north, scale: Double

    /// Point du plan pour une position en mètres depuis le départ.
    func spot(_ e: Double, _ n: Double) -> CGPoint {
        CGPoint(x: Self.size.width/2+(e-east)*scale,y: Self.size.height/2-(n-north)*scale)
    }

    init(_ course: SkiCourse, map: ResortMap?, difficulty: Difficulty) {
        let size = Self.size
        let x = course.vertices.map(\.east), y = course.vertices.map(\.north)
        let left = x.min() ?? 0, bottom = y.min() ?? 0
        let width = (x.max() ?? 0)-left, height = (y.max() ?? 0)-bottom
        // Un tiers de domaine autour du tracé, et au moins 900 m de large.
        let factor = min(size.width*0.68/max(1,width),size.height*0.68/max(1,height),size.width/900)
        let middle = (east: left+width/2,north: bottom+height/2)
        east = middle.east; north = middle.north; scale = factor
        func place(_ e: Double, _ n: Double) -> CGPoint {
            CGPoint(x: size.width/2+(e-middle.east)*factor,y: size.height/2-(n-middle.north)*factor)
        }
        let start = course.track[0], meter = 111320*cos(start.lat * .pi/180)
        func line(_ piste: Piste) -> UIBezierPath? {
            let points = piste.coordinates.map { place(($0.longitude-start.lon)*meter,($0.latitude-start.lat)*110540) }
            guard points.count > 1 else { return nil }
            let path = UIBezierPath()
            path.move(to: points[0])
            for p in points.dropFirst() { path.addLine(to: p) }
            path.lineJoinStyle = .round; path.lineCapStyle = .round
            return path.bounds.insetBy(dx: -2,dy: -2).intersects(CGRect(origin: .zero,size: size)) ? path : nil
        }
        let relief = Self.relief(start,east: middle.east,north: middle.north,scale: factor)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 3
        image = UIGraphicsImageRenderer(size: size,format: format).image { output in
            UIColor(red: 0.9,green: 0.94,blue: 0.98,alpha: 1).setFill()
            output.fill(CGRect(origin: .zero,size: size))
            if let relief {
                output.cgContext.interpolationQuality = .high
                UIImage(cgImage: relief).draw(in: CGRect(origin: .zero,size: size))
            }
            for lift in map?.lifts ?? [] {
                guard let path = line(lift) else { continue }
                path.lineWidth = 0.9
                UIColor(red: 0.13,green: 0.16,blue: 0.25,alpha: 0.85).setStroke()
                path.stroke()
            }
            for run in map?.runs ?? [] {
                guard let path = line(run) else { continue }
                path.lineWidth = 1.5
                Difficulty(run.d).pisteInk.withAlphaComponent(0.72).setStroke()
                path.stroke()
            }
            // La piste choisie, liserée de blanc.
            let route = UIBezierPath()
            for (i,v) in course.vertices.enumerated() {
                if i == 0 { route.move(to: place(v.east,v.north)) } else { route.addLine(to: place(v.east,v.north)) }
            }
            route.lineJoinStyle = .round; route.lineCapStyle = .round
            for (width,color) in [(7.2,UIColor.black.withAlphaComponent(0.25)),(5.8,.white),(3.4,difficulty.pisteInk)] {
                route.lineWidth = width; color.setStroke(); route.stroke()
            }
        }
    }

    /// Ombrage du relief, éclairé du nord-ouest comme sur les cartes.
    private static func relief(_ start: TrackPoint, east: Double, north: Double, scale: Double) -> CGImage? {
        let dem = SkiTerrain(start), w = Int(size.width)*2, h = Int(size.height)*2, step = 0.5/scale
        var heights = [Double](repeating: .nan,count: (w+2)*(h+2))
        for j in 0..<h+2 { for i in 0..<w+2 {
            let e = east+(Double(i)-0.5-Double(w)/2)*step, n = north-(Double(j)-0.5-Double(h)/2)*step
            if let y = dem.height(e,-n) { heights[j*(w+2)+i] = y }
        } }
        var pixels = [UInt8](repeating: 255,count: w*h*4)
        for j in 0..<h { for i in 0..<w {
            let k = (j+1)*(w+2)+i+1
            let dx = (heights[k+1]-heights[k-1])/(2*step), dz = (heights[k+w+2]-heights[k-w-2])/(2*step)
            guard dx.isFinite, dz.isFinite else { continue }
            // Normale (-dx, 1, -dz), lumière du nord-ouest à 45°.
            let light = max(0,(dx*0.5+dz*0.5+0.7071)/(1+dx*dx+dz*dz).squareRoot())
            let shade = Float(0.52+0.48*min(1,light/0.78))
            let land = dem.land(east+(Double(i)+0.5-Double(w)/2)*step,-(north-(Double(j)+0.5-Double(h)/2)*step)) ?? .zero
            var color = SIMD3<Float>(0.95,0.975,1)
            color += (SIMD3<Float>(0.40,0.58,0.52)-color)*land[0]
            color += (SIMD3<Float>(0.42,0.62,0.85)-color)*land[1]
            color *= SIMD3<Float>(shade*0.97,shade*0.985,min(1,shade*1.05))
            for c in 0..<3 { pixels[(j*w+i)*4+c] = UInt8(max(0,min(255,color[c]*255))) }
        } }
        guard let data = CGDataProvider(data: Data(pixels) as CFData) else { return nil }
        return CGImage(width: w,height: h,bitsPerComponent: 8,bitsPerPixel: 32,bytesPerRow: w*4,space: CGColorSpaceCreateDeviceRGB(),
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),provider: data,decode: nil,
                       shouldInterpolate: true,intent: .defaultIntent)
    }
}

struct CourseInset: View {
    let map: InsetMap
    let course: SkiCourse
    let distance: Double

    var body: some View {
        let v = course.point(at: distance)
        Image(uiImage: map.image)
            .clipShape(.rect(cornerRadius: 16))
            .overlay { RoundedRectangle(cornerRadius: 16).stroke(.white.opacity(0.75),lineWidth: 1.5) }
            .overlay {
                Circle().fill(Alpine.lime).stroke(Alpine.ink,lineWidth: 2).frame(width: 12,height: 12)
                    .position(map.spot(v.east,v.north))
            }
    }
}
