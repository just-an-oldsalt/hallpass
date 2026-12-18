// Hallpass app icon: a hall pass ticket on a dark tile.
//
//   swift tools/make-icon.swift <out.png>    (make icon runs this)

import AppKit

let S: CGFloat = 1024
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1024, pixelsHigh: 1024, bitsPerSample: 8,
                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                           bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let cg = NSGraphicsContext.current!.cgContext
func c(_ h: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(red: CGFloat(h >> 16 & 255) / 255, green: CGFloat(h >> 8 & 255) / 255, blue: CGFloat(h & 255) / 255, alpha: a)
}
func grad(_ path: CGPath, _ cols: [CGColor], from: CGPoint, to: CGPoint) {
    cg.saveGState(); cg.addPath(path); cg.clip()
    let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: cols as CFArray, locations: nil)!
    cg.drawLinearGradient(g, start: from, end: to, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    cg.restoreGState()
}

let tile = CGPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824), cornerWidth: 185, cornerHeight: 185, transform: nil)
cg.saveGState()
cg.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: c(0x000000, 0.45))
cg.addPath(tile); cg.setFillColor(c(0x12141f)); cg.fillPath()
cg.restoreGState()
grad(tile, [c(0x1e2438), c(0x0e1018)], from: CGPoint(x: 512, y: 924), to: CGPoint(x: 512, y: 100))

cg.saveGState(); cg.addPath(tile); cg.clip()

// Warm spotlight behind the ticket.
let spotlight = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                           colors: [c(0xffa94d, 0.35), c(0xffa94d, 0)] as CFArray, locations: [0, 1])!
cg.drawRadialGradient(spotlight, startCenter: CGPoint(x: 512, y: 520), startRadius: 0,
                      endCenter: CGPoint(x: 512, y: 520), endRadius: 420, options: [])

// Ticket body with side notches.
func ticketPath() -> CGPath {
    let r = CGRect(x: 210, y: 280, width: 604, height: 464)
    let notch: CGFloat = 36
    let p = CGMutablePath()
    p.move(to: CGPoint(x: r.minX, y: r.minY + notch))
    p.addLine(to: CGPoint(x: r.minX + notch, y: r.minY))
    p.addLine(to: CGPoint(x: r.maxX - notch, y: r.minY))
    p.addLine(to: CGPoint(x: r.maxX, y: r.minY + notch))
    p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - notch))
    p.addLine(to: CGPoint(x: r.maxX - notch, y: r.maxY))
    p.addLine(to: CGPoint(x: r.minX + notch, y: r.maxY))
    p.addLine(to: CGPoint(x: r.minX, y: r.maxY - notch))
    p.closeSubpath()
    return p
}
let ticket = ticketPath()
cg.setShadow(offset: CGSize(width: 0, height: 14), blur: 24, color: c(0x000000, 0.35))
grad(ticket, [c(0xfff4e6), c(0xffd9a0)], from: CGPoint(x: 512, y: 744), to: CGPoint(x: 512, y: 280))
cg.setShadow(offset: .zero, blur: 0, color: nil)
cg.addPath(ticket); cg.setStrokeColor(c(0xe8a84a)); cg.setLineWidth(8); cg.strokePath()

// Perforation down the middle.
cg.setStrokeColor(c(0xd4923a, 0.9)); cg.setLineWidth(3)
cg.setLineDash(phase: 0, lengths: [10, 14])
cg.move(to: CGPoint(x: 512, y: 310)); cg.addLine(to: CGPoint(x: 512, y: 714))
cg.strokePath()
cg.setLineDash(phase: 0, lengths: [])

// Shield + network glyph.
cg.saveGState()
cg.translateBy(x: 512, y: 500)
let shield = CGMutablePath()
shield.move(to: CGPoint(x: 0, y: 118))
shield.addQuadCurve(to: CGPoint(x: 100, y: 86), control: CGPoint(x: 52, y: 118))
shield.addQuadCurve(to: CGPoint(x: 0, y: -108), control: CGPoint(x: 108, y: -38))
shield.addQuadCurve(to: CGPoint(x: -100, y: 86), control: CGPoint(x: -108, y: -38))
shield.addQuadCurve(to: CGPoint(x: 0, y: 118), control: CGPoint(x: -52, y: 118))
grad(shield, [c(0x3d7cff), c(0x1a4fd6)], from: CGPoint(x: 0, y: 118), to: CGPoint(x: 0, y: -108))
cg.addPath(shield); cg.setStrokeColor(c(0xffffff)); cg.setLineWidth(10); cg.strokePath()
cg.setStrokeColor(c(0xffffff)); cg.setLineWidth(14); cg.setLineCap(.round)
cg.move(to: CGPoint(x: -42, y: 10)); cg.addLine(to: CGPoint(x: 42, y: 10))
cg.move(to: CGPoint(x: 0, y: -32)); cg.addLine(to: CGPoint(x: 0, y: 52))
cg.strokePath()
cg.setFillColor(c(0xffffff))
for pt in [CGPoint(x: -58, y: -18), CGPoint(x: 0, y: -52), CGPoint(x: 58, y: -18), CGPoint(x: 0, y: 62)] as [CGPoint] {
    cg.fillEllipse(in: CGRect(x: pt.x - 12, y: pt.y - 12, width: 24, height: 24))
}
cg.restoreGState()

let title = NSAttributedString(string: "HALLPASS", attributes: [
    .font: NSFont.systemFont(ofSize: 56, weight: .heavy),
    .foregroundColor: NSColor(red: 0.22, green: 0.26, blue: 0.38, alpha: 1),
    .kern: 4,
])
let subtitle = NSAttributedString(string: "DNS + NETWORK", attributes: [
    .font: NSFont.systemFont(ofSize: 28, weight: .semibold),
    .foregroundColor: NSColor(red: 0.45, green: 0.50, blue: 0.62, alpha: 1),
    .kern: 2,
])
let tSize = title.size()
title.draw(at: CGPoint(x: (S - tSize.width) / 2, y: 650))
let sSize = subtitle.size()
subtitle.draw(at: CGPoint(x: (S - sSize.width) / 2, y: 612))

cg.restoreGState()
cg.addPath(tile); cg.setStrokeColor(c(0xffffff, 0.08)); cg.setLineWidth(3); cg.strokePath()

NSGraphicsContext.current = nil
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))