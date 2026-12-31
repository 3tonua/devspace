#!/usr/bin/env swift
import AppKit
import Foundation

let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let iconset = root.appendingPathComponent("App/Resources/Assets.xcassets/AppIcon.appiconset")
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)

struct Slot {
    var name: String
    var pixels: Int
}

let slots = [
    Slot(name: "icon_16.png", pixels: 16),
    Slot(name: "icon_16@2x.png", pixels: 32),
    Slot(name: "icon_32.png", pixels: 32),
    Slot(name: "icon_32@2x.png", pixels: 64),
    Slot(name: "icon_128.png", pixels: 128),
    Slot(name: "icon_128@2x.png", pixels: 256),
    Slot(name: "icon_256.png", pixels: 256),
    Slot(name: "icon_256@2x.png", pixels: 512),
    Slot(name: "icon_512.png", pixels: 512),
    Slot(name: "icon_512@2x.png", pixels: 1024),
]

func drawIcon(pixels: Int) -> NSImage {
    let size = NSSize(width: pixels, height: pixels)
    let image = NSImage(size: size)
    image.lockFocus()
    guard let ctx = NSGraphicsContext.current?.cgContext else {
        image.unlockFocus()
        return image
    }

    let rect = CGRect(origin: .zero, size: CGSize(width: pixels, height: pixels))
    ctx.setFillColor(NSColor(calibratedRed: 0.12, green: 0.14, blue: 0.18, alpha: 1).cgColor)
    ctx.fill(rect)

    let inset = CGFloat(pixels) * 0.16
    let disk = rect.insetBy(dx: inset, dy: inset)
    ctx.setStrokeColor(NSColor.white.cgColor)
    ctx.setLineWidth(max(1, CGFloat(pixels) * 0.06))
    ctx.strokeEllipse(in: disk)

    let inner = disk.insetBy(dx: CGFloat(pixels) * 0.08, dy: CGFloat(pixels) * 0.08)
    ctx.setFillColor(NSColor(calibratedWhite: 0.82, alpha: 1).cgColor)
    ctx.fillEllipse(in: inner)

    ctx.setFillColor(NSColor(calibratedRed: 0.20, green: 0.55, blue: 0.95, alpha: 1).cgColor)
    ctx.move(to: CGPoint(x: inner.midX, y: inner.midY))
    ctx.addArc(
        center: CGPoint(x: inner.midX, y: inner.midY),
        radius: inner.width / 2,
        startAngle: -.pi / 2,
        endAngle: .pi / 6,
        clockwise: false
    )
    ctx.closePath()
    ctx.fillPath()

    ctx.setFillColor(NSColor(calibratedWhite: 0.12, alpha: 1).cgColor)
    let hub = CGFloat(pixels) * 0.06
    ctx.fillEllipse(in: CGRect(x: inner.midX - hub / 2, y: inner.midY - hub / 2, width: hub, height: hub))

    image.unlockFocus()
    return image
}

func writePNG(_ image: NSImage, to url: URL) throws {
    guard let tiff = image.tiffRepresentation,
          let rep = NSBitmapImageRep(data: tiff),
          let png = rep.representation(using: .png, properties: [:])
    else {
        throw NSError(domain: "DevSpaceIcon", code: 1)
    }
    try png.write(to: url)
}

for slot in slots {
    try writePNG(drawIcon(pixels: slot.pixels), to: iconset.appendingPathComponent(slot.name))
}

let contents = """
{
  "images" : [
    { "filename" : "icon_16.png", "idiom" : "mac", "scale" : "1x", "size" : "16x16" },
    { "filename" : "icon_16@2x.png", "idiom" : "mac", "scale" : "2x", "size" : "16x16" },
    { "filename" : "icon_32.png", "idiom" : "mac", "scale" : "1x", "size" : "32x32" },
    { "filename" : "icon_32@2x.png", "idiom" : "mac", "scale" : "2x", "size" : "32x32" },
    { "filename" : "icon_128.png", "idiom" : "mac", "scale" : "1x", "size" : "128x128" },
    { "filename" : "icon_128@2x.png", "idiom" : "mac", "scale" : "2x", "size" : "128x128" },
    { "filename" : "icon_256.png", "idiom" : "mac", "scale" : "1x", "size" : "256x256" },
    { "filename" : "icon_256@2x.png", "idiom" : "mac", "scale" : "2x", "size" : "256x256" },
    { "filename" : "icon_512.png", "idiom" : "mac", "scale" : "1x", "size" : "512x512" },
    { "filename" : "icon_512@2x.png", "idiom" : "mac", "scale" : "2x", "size" : "512x512" }
  ],
  "info" : { "author" : "xcode", "version" : 1 }
}
"""
try contents.write(to: iconset.appendingPathComponent("Contents.json"), atomically: true, encoding: .utf8)

let assets = root.appendingPathComponent("App/Resources/Assets.xcassets/Contents.json")
try """
{
  "info" : { "author" : "xcode", "version" : 1 }
}
""".write(to: assets, atomically: true, encoding: .utf8)

print("Wrote app icon to \(iconset.path)")
