// Draws Onward's icon: a path rising forward over a lavender sky. swift scripts/make-icon.swift
import AppKit

let folder = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent()
let set = FileManager.default.temporaryDirectory.appendingPathComponent("Onward.iconset")
try? FileManager.default.removeItem(at: set)
try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor { CGColor(srgbRed: r, green: g, blue: b, alpha: a) }
func blend(_ colors: [CGColor], _ at: [CGFloat]) -> CGGradient { CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors as CFArray, locations: at)! }

func draw(_ px: Int) -> Data {
    let c = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.scaleBy(x: CGFloat(px) / 1024, y: CGFloat(px) / 1024)
    let tile = CGPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824), cornerWidth: 186, cornerHeight: 186, transform: nil)
    c.saveGState(); c.setShadow(offset: CGSize(width: 0, height: -10), blur: 24, color: color(0.05, 0.02, 0.2, 0.35)); c.addPath(tile); c.setFillColor(color(0.1, 0.07, 0.32)); c.fillPath(); c.restoreGState()
    c.addPath(tile); c.clip()
    c.drawLinearGradient(blend([color(0.87, 0.82, 1), color(0.55, 0.47, 0.98), color(0.13, 0.09, 0.5)], [0, 0.45, 1]), start: CGPoint(x: 300, y: 924), end: CGPoint(x: 700, y: 100), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    // The sun the path leads to.
    c.drawRadialGradient(blend([color(1, 0.93, 0.95, 0.95), color(1, 0.8, 0.9, 0)], [0, 1]), startCenter: CGPoint(x: 690, y: 700), startRadius: 0, endCenter: CGPoint(x: 690, y: 700), endRadius: 330, options: [])
    // Two chevrons, one following the other.
    func chevron(_ x: CGFloat, _ alpha: CGFloat) {
        c.move(to: CGPoint(x: x, y: 712)); c.addLine(to: CGPoint(x: x + 200, y: 512)); c.addLine(to: CGPoint(x: x, y: 312))
        c.setLineWidth(104); c.setLineCap(.round); c.setLineJoin(.round); c.setStrokeColor(color(1, 1, 1, alpha)); c.strokePath()
    }
    chevron(306, 0.42)
    c.setShadow(offset: CGSize(width: 0, height: -8), blur: 30, color: color(0.08, 0.04, 0.35, 0.45))
    chevron(514, 1)
    return NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!
}
for size in [16, 32, 128, 256, 512] { try draw(size).write(to: set.appendingPathComponent("icon_\(size)x\(size).png")); try draw(size * 2).write(to: set.appendingPathComponent("icon_\(size)x\(size)@2x.png")) }
let make = Process(); make.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil"); make.arguments = ["-c", "icns", set.path, "-o", folder.appendingPathComponent("Onward.icns").path]
try make.run(); make.waitUntilExit()
