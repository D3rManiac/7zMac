// Draws the 7zMac app icon (an original design – a cardboard box with a "7z" label)
// and writes a 1024×1024 PNG. Usage: swift scripts/make-icon.swift out.png
import AppKit

let size: CGFloat = 1024
let outPath = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon_1024.png"

let image = NSImage(size: NSSize(width: size, height: size))
image.lockFocus()
let ctx = NSGraphicsContext.current!.cgContext

// Background: macOS-style rounded square with a deep blue gradient.
let inset: CGFloat = 100
let bgRect = CGRect(x: inset, y: inset, width: size - 2 * inset, height: size - 2 * inset)
let bgPath = CGPath(roundedRect: bgRect, cornerWidth: 185, cornerHeight: 185, transform: nil)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: NSColor.black.withAlphaComponent(0.35).cgColor)
ctx.addPath(bgPath)
ctx.setFillColor(NSColor(calibratedRed: 0.10, green: 0.22, blue: 0.48, alpha: 1).cgColor)
ctx.fillPath()
ctx.restoreGState()
ctx.saveGState()
ctx.addPath(bgPath)
ctx.clip()
let bg = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [
    NSColor(calibratedRed: 0.20, green: 0.45, blue: 0.85, alpha: 1).cgColor,
    NSColor(calibratedRed: 0.07, green: 0.18, blue: 0.45, alpha: 1).cgColor,
] as CFArray, locations: [0, 1])!
ctx.drawLinearGradient(bg, start: CGPoint(x: 0, y: size - inset), end: CGPoint(x: 0, y: inset), options: [])
ctx.restoreGState()

// Box body
let boxColor = NSColor(calibratedRed: 0.86, green: 0.66, blue: 0.40, alpha: 1)
let boxDark = NSColor(calibratedRed: 0.72, green: 0.52, blue: 0.29, alpha: 1)
let body = CGRect(x: 250, y: 230, width: 524, height: 380)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 20, color: NSColor.black.withAlphaComponent(0.4).cgColor)
ctx.setFillColor(boxColor.cgColor)
ctx.fill(body)
ctx.restoreGState()
// Shading on the right half
ctx.setFillColor(boxDark.withAlphaComponent(0.35).cgColor)
ctx.fill(CGRect(x: body.midX, y: body.minY, width: body.width / 2, height: body.height))

// Open flaps
func flap(_ pts: [CGPoint], _ color: NSColor) {
    ctx.beginPath()
    ctx.move(to: pts[0])
    for p in pts.dropFirst() { ctx.addLine(to: p) }
    ctx.closePath()
    ctx.setFillColor(color.cgColor)
    ctx.fillPath()
}
flap([CGPoint(x: 250, y: 610), CGPoint(x: 512, y: 610), CGPoint(x: 440, y: 740), CGPoint(x: 190, y: 720)], boxDark)
flap([CGPoint(x: 512, y: 610), CGPoint(x: 774, y: 610), CGPoint(x: 834, y: 720), CGPoint(x: 584, y: 740)], boxColor)

// Zipper / tape down the middle
ctx.setFillColor(NSColor(calibratedWhite: 0.15, alpha: 0.9).cgColor)
ctx.fill(CGRect(x: 497, y: 230, width: 30, height: 380))
ctx.setFillColor(NSColor(calibratedWhite: 0.85, alpha: 1).cgColor)
var y: CGFloat = 240
while y < 600 {
    ctx.fill(CGRect(x: 489, y: y, width: 18, height: 10))
    ctx.fill(CGRect(x: 517, y: y + 12, width: 18, height: 10))
    y += 24
}

// "7z" label
let label = CGRect(x: 300, y: 300, width: 170, height: 120)
let labelPath = CGPath(roundedRect: label, cornerWidth: 18, cornerHeight: 18, transform: nil)
ctx.addPath(labelPath)
ctx.setFillColor(NSColor.white.cgColor)
ctx.fillPath()
let text = NSAttributedString(string: "7z", attributes: [
    .font: NSFont.systemFont(ofSize: 96, weight: .black),
    .foregroundColor: NSColor(calibratedRed: 0.10, green: 0.22, blue: 0.48, alpha: 1),
])
let ts = text.size()
text.draw(at: NSPoint(x: label.midX - ts.width / 2, y: label.midY - ts.height / 2 + 4))

image.unlockFocus()

let rep = NSBitmapImageRep(data: image.tiffRepresentation!)!
let png = rep.representation(using: .png, properties: [:])!
try! png.write(to: URL(fileURLWithPath: outPath))
print("wrote \(outPath)")
