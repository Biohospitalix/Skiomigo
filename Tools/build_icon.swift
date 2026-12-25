// Dessine l'icône : swift Tools/build_icon.swift sortie.png
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let side = 1024
let space = CGColorSpace(name: CGColorSpace.sRGB)!
let c = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
                  space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
c.translateBy(x: 0, y: CGFloat(side)); c.scaleBy(x: 1, y: -1)

func color(_ hex: Int, _ a: CGFloat = 1) -> CGColor {
    CGColor(colorSpace: space, components: [CGFloat(hex >> 16 & 255) / 255, CGFloat(hex >> 8 & 255) / 255,
                                            CGFloat(hex & 255) / 255, a])!
}

let pine = color(0x00391F)
let lime = color(0xE2FC32)
c.setFillColor(pine)
c.fill(CGRect(x: 0, y: 0, width: side, height: side))
if CommandLine.arguments.contains("--watch") {
    c.translateBy(x: 62, y: 62)
    c.scaleBy(x: 0.88, y: 0.88)
}
c.setFillColor(lime)
c.move(to: CGPoint(x: 280, y: 250))
c.addLine(to: CGPoint(x: 744, y: 250))
c.addCurve(to: CGPoint(x: 960, y: 470), control1: CGPoint(x: 880, y: 250), control2: CGPoint(x: 960, y: 340))
c.addCurve(to: CGPoint(x: 622, y: 620), control1: CGPoint(x: 960, y: 710), control2: CGPoint(x: 720, y: 754))
c.addLine(to: CGPoint(x: 552, y: 532))
c.addQuadCurve(to: CGPoint(x: 472, y: 532), control: CGPoint(x: 512, y: 480))
c.addLine(to: CGPoint(x: 402, y: 620))
c.addCurve(to: CGPoint(x: 64, y: 470), control1: CGPoint(x: 304, y: 754), control2: CGPoint(x: 64, y: 710))
c.addCurve(to: CGPoint(x: 280, y: 250), control1: CGPoint(x: 64, y: 340), control2: CGPoint(x: 144, y: 250))
c.fillPath()
c.setFillColor(pine)
for x in [628, 702] {
    c.addLines(between: [CGPoint(x: x, y: 451), CGPoint(x: x + 84, y: 326), CGPoint(x: x + 130, y: 326), CGPoint(x: x + 46, y: 451)])
    c.fillPath()
}
c.setStrokeColor(lime)
c.setLineWidth(55)
c.setLineCap(.round)
c.move(to: CGPoint(x: 378, y: 768))
c.addQuadCurve(to: CGPoint(x: 646, y: 768), control: CGPoint(x: 512, y: 858))
c.strokePath()
let out = URL(fileURLWithPath: CommandLine.arguments[1])
let dest = CGImageDestinationCreateWithURL(out as CFURL, UTType.png.identifier as CFString, 1, nil)!
CGImageDestinationAddImage(dest, c.makeImage()!, nil)
CGImageDestinationFinalize(dest)
