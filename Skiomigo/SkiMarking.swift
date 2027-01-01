import SceneKit
import UIKit

extension Difficulty {
    var pisteInk: UIColor {
        switch self {
        case .novice: UIColor(red: 0,green: 0.61,blue: 0.26,alpha: 1)
        case .easy: UIColor(red: 0.01,green: 0.32,blue: 0.86,alpha: 1)
        case .intermediate: UIColor(red: 0.90,green: 0.025,blue: 0.07,alpha: 1)
        case .advanced: UIColor(white: 0.07,alpha: 1)
        case .other: UIColor(white: 0.42,alpha: 1)
        }
    }
}

enum SkiMarking {
    // Une seule tuile répétée dans le repère longitudinal du damage.
    static let corduroy: UIImage = {
        let n = 512
        var pixels = [UInt8](repeating: 255,count: n*n*4)
        var seed: UInt32 = 123
        for y in 0..<n {
            let v = 2*Double.pi*Double(y)/Double(n)
            for x in 0..<n {
                seed = seed &* 1664525 &+ 1013904223
                let u = 2*Double.pi*Double(x)/Double(n)
                let grain = Double(seed >> 24)/255 - 0.5
                let ridge = sin(64*u+0.22*sin(v*2)+0.13*grain)
                let frost = 3*sin(3*u+sin(2*v))+2*cos(5*v-4*u)
                let value = Int(231 + 10*ridge + 19*grain + frost) - (x < 4 ? 12 : 0)
                let i = (y*n+x)*4
                pixels[i] = UInt8(clamping: value-8)
                pixels[i+1] = UInt8(clamping: value+3)
                pixels[i+2] = UInt8(clamping: value+17)
            }
        }
        let provider = CGDataProvider(data: Data(pixels) as CFData)!
        let image = CGImage(width: n,height: n,bitsPerComponent: 8,bitsPerPixel: 32,bytesPerRow: n*4,
                            space: CGColorSpaceCreateDeviceRGB(),bitmapInfo: .init(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                            provider: provider,decode: nil,shouldInterpolate: true,intent: .defaultIntent)!
        return UIImage(cgImage: image)
    }()

    // Un mètre de filet orange, mailles en losange et ralingues.
    private static let net: UIImage = {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        return UIGraphicsImageRenderer(size: CGSize(width: 128,height: 128),format: format).image { output in
            let ctx = output.cgContext
            ctx.setStrokeColor(UIColor(red: 1,green: 0.2,blue: 0.05,alpha: 0.95).cgColor)
            ctx.setLineWidth(3)
            for i in -8...8 {
                let x = CGFloat(i)*16
                ctx.move(to: CGPoint(x: x,y: 0)); ctx.addLine(to: CGPoint(x: x+128,y: 128))
                ctx.move(to: CGPoint(x: x+128,y: 0)); ctx.addLine(to: CGPoint(x: x,y: 128))
            }
            ctx.strokePath()
            ctx.setFillColor(UIColor(red: 1,green: 0.24,blue: 0.06,alpha: 0.22).cgColor)
            ctx.fill(CGRect(x: 0,y: 0,width: 128,height: 128))
        }
    }()

    static func install(_ world: SkiWorld, on root: SCNNode) {
        let piste = world.groomed.node(.white)
        if world.powder || world.moguls != nil {
            piste.geometry?.firstMaterial?.diffuse.contents = UIColor(red: 0.93,green: 0.965,blue: 1,alpha: 1)
        } else if let texture = piste.geometry?.firstMaterial?.diffuse {
            texture.contents = corduroy
            texture.wrapS = .repeat
            texture.wrapT = .repeat
            texture.mipFilter = .linear
            texture.maxAnisotropy = 4
        }
        piste.geometry?.firstMaterial?.shaderModifiers = [.surface: world.powder ? SkiSky.powderShader : world.moguls != nil ? SkiSky.mogulShader : SkiSky.groomShader]
        root.addChildNode(piste)
        let dye = world.dye.node(UIColor(red: 0.0,green: 0.3,blue: 1,alpha: 0.62))
        dye.castsShadow = false
        dye.geometry?.firstMaterial?.lightingModel = .constant
        root.addChildNode(dye)
        let fence = world.nets.node(.white)
        if let material = fence.geometry?.firstMaterial {
            material.diffuse.contents = net
            material.diffuse.wrapS = .repeat
            material.diffuse.wrapT = .repeat
            material.diffuse.mipFilter = .linear
            material.diffuse.maxAnisotropy = 4
        }
        fence.castsShadow = false
        root.addChildNode(fence)
        let (name,difficulty) = world.marking
        root.addChildNode(world.markers.node(difficulty.pisteInk))
        root.addChildNode(world.orange.node(UIColor(red: 1,green: 0.34,blue: 0,alpha: 1)))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 256,height: 256),format: format)
        for i in 0..<world.markerCount {
            let frame = world.frame(Double(i)*100)
            let face = SCNPlane(width: 1.36,height: 1.36)
            face.cornerRadius = 0.68
            let material = SCNMaterial()
            material.lightingModel = .constant
            material.diffuse.mipFilter = .linear
            material.diffuse.contents = renderer.image { ctx in
                UIColor.white.setFill()
                ctx.fill(CGRect(x:0,y:0,width:256,height:256))
                difficulty.pisteInk.setFill()
                ctx.cgContext.fillEllipse(in: CGRect(x:7,y:7,width:242,height:242))
                func label(_ text: String, _ size: CGFloat, _ y: CGFloat, width: CGFloat) {
                    let font = UIFont.systemFont(ofSize: size,weight: .heavy)
                    let scale = min(1,width/max(1,text.size(withAttributes: [.font:font]).width))
                    let attrs: [NSAttributedString.Key:Any] = [.font:font.withSize(size*scale),.foregroundColor:UIColor.white]
                    let box = text.size(withAttributes: attrs)
                    text.draw(at: CGPoint(x:128-box.width/2,y:y-box.height/2),withAttributes:attrs)
                }
                label(name.uppercased(),32,72,width:196)
                label(String(world.markerCount-i),124,name.isEmpty ? 128 : 153,width:204)
            }
            face.materials = [material]
            let disc = SCNNode(geometry: face)
            disc.simdPosition = frame.lane(1.105)+MountainPoint(0,2.13,0)
            let uphill = simd_cross(frame.right,MountainPoint(0,1,0))
            let normal = simd_normalize(uphill-frame.right*0.49)
            disc.simdPosition += normal*0.12
            disc.eulerAngles.y = atan2(normal.x,normal.z)
            root.addChildNode(disc)
        }
    }
}
