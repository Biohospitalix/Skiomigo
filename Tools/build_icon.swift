// Emblème Skiomigo. Les sommets se prolongent dans la monture du masque.
// swift Tools/build_icon.swift sortie.png [--watch | --mark]
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let mark = CommandLine.arguments.contains("--mark")
let watch = CommandLine.arguments.contains("--watch")
let width = mark ? 864 : 1024
let height = mark ? 656 : 1024
let space = CGColorSpace(name: CGColorSpace.sRGB)!
let alpha: CGImageAlphaInfo = mark ? .premultipliedLast : .noneSkipLast
let c = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                  space: space, bitmapInfo: alpha.rawValue)!
c.translateBy(x: 0, y: CGFloat(height))
c.scaleBy(x: 1, y: -1)

func color(_ hex: Int) -> CGColor {
    CGColor(colorSpace: space, components: [CGFloat(hex >> 16 & 255) / 255, CGFloat(hex >> 8 & 255) / 255,
                                            CGFloat(hex & 255) / 255, 1])!
}
let pine = color(0x00391F)
let lime = color(0xE2FC32)
if mark {
    c.translateBy(x: -80, y: -184)
} else {
    c.setFillColor(pine)
    c.fill(CGRect(x: 0, y: 0, width: 1024, height: 1024))
    if watch {
        c.translateBy(x: 62, y: 62)
        c.scaleBy(x: 0.88, y: 0.88)
    }
}
func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
c.setFillColor(lime)
// Aiguilles d’Arves vues des Sybelles. La Tête de Chat est à gauche.
c.move(to: pt(104, 482))
c.addLines(between: [
    pt(149, 450), pt(188, 434), pt(222, 365), pt(264, 314),
    pt(280, 361), pt(315, 355), pt(350, 302), pt(382, 402),
    pt(414, 423), pt(461, 383), pt(499, 324), pt(556, 190),
    pt(606, 293), pt(632, 378), pt(685, 419),
    pt(719, 370), pt(769, 256), pt(818, 365),
    pt(856, 422), pt(920, 471)
])
c.addQuadCurve(to: pt(932, 519), control: pt(943, 491))
c.addLine(to: pt(866, 712))
c.addQuadCurve(to: pt(787, 790), control: pt(849, 771))
c.addLine(to: pt(670, 824))
c.addQuadCurve(to: pt(602, 798), control: pt(626, 837))
c.addLine(to: pt(543, 704))
c.addQuadCurve(to: pt(481, 704), control: pt(512, 657))
c.addLine(to: pt(422, 798))
c.addQuadCurve(to: pt(354, 824), control: pt(398, 837))
c.addLine(to: pt(237, 790))
c.addQuadCurve(to: pt(158, 712), control: pt(175, 771))
c.addLine(to: pt(92, 529))
c.addQuadCurve(to: pt(104, 482), control: pt(81, 503))
c.closePath()
c.move(to: pt(181, 539))
c.addQuadCurve(to: pt(843, 539), control: pt(512, 475))
c.addLine(to: pt(795, 686))
c.addQuadCurve(to: pt(753, 723), control: pt(786, 715))
c.addLine(to: pt(667, 748))
c.addLine(to: pt(607, 657))
c.addCurve(to: pt(417, 657), control1: pt(561, 585), control2: pt(463, 585))
c.addLine(to: pt(357, 748))
c.addLine(to: pt(271, 723))
c.addQuadCurve(to: pt(229, 686), control: pt(238, 715))
c.closePath()
// Deux facettes taillées en réserve dans les versants.
c.addLines(between: [pt(550,278),pt(522,376),pt(481,430),pt(555,401),pt(582,435)])
c.closePath()
c.addLines(between: [pt(765,340),pt(713,449),pt(766,431)])
c.closePath()
// Reflet dans le verre.
c.addLines(between: [pt(641,634),pt(699,540),pt(749,545),pt(691,639)])
c.closePath()
c.drawPath(using: .eoFill)
let out = URL(fileURLWithPath: CommandLine.arguments[1])
let dest = CGImageDestinationCreateWithURL(out as CFURL, UTType.png.identifier as CFString, 1, nil)!
CGImageDestinationAddImage(dest, c.makeImage()!, nil)
precondition(CGImageDestinationFinalize(dest))
