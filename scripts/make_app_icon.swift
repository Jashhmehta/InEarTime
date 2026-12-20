#!/usr/bin/env swift
//
// Renders the app icon: Apple's own AirPods Pro glyph, shaded, on a navy
// gradient. Generated from code so it can be re-rendered after a tweak.
//
//   swift scripts/make_app_icon.swift <output.png>
//
// Why the system symbol rather than a hand-drawn shape: three attempts at
// hand-tuned Bezier curves produced buds with the ear tip sitting on top like
// a helmet and stems like lollipop sticks. The SF Symbol has the proportions
// right because Apple drew it. Note that Apple's SF Symbols licence does not
// permit using their symbols in app icons for shipped software; this app is
// personal and never goes near the App Store, so it is fine here, but it
// would need replacing with original artwork before any public release.
//
import AppKit
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let side = 1024
let out = CommandLine.arguments.count > 1
    ? URL(fileURLWithPath: CommandLine.arguments[1])
    : URL(fileURLWithPath: "icon-1024.png")

let space = CGColorSpaceCreateDeviceRGB()
guard let ctx = CGContext(data: nil, width: side, height: side,
                          bitsPerComponent: 8, bytesPerRow: 0, space: space,
                          bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else {
    fatalError("could not make the bitmap context")
}

func rgb(_ r: Int, _ g: Int, _ b: Int, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat(r) / 255, green: CGFloat(g) / 255, blue: CGFloat(b) / 255, alpha: a)
}

func gradient(_ colors: [CGColor], _ stops: [CGFloat]) -> CGGradient {
    CGGradient(colorsSpace: space, colors: colors as CFArray, locations: stops)!
}

// ---------------------------------------------------------------- backdrop
// Navy, lit from the top left the way Apple's own icons are.
ctx.drawLinearGradient(
    gradient([rgb(34, 64, 122), rgb(18, 38, 82), rgb(8, 16, 38)], [0, 0.5, 1]),
    start: CGPoint(x: 0, y: CGFloat(side)), end: CGPoint(x: CGFloat(side), y: 0),
    options: [])

// A soft bloom so the buds do not sit on a dead flat field.
ctx.drawRadialGradient(
    gradient([rgb(92, 132, 212, 0.45), rgb(92, 132, 212, 0)], [0, 1]),
    startCenter: CGPoint(x: 460, y: 600), startRadius: 0,
    endCenter: CGPoint(x: 460, y: 600), endRadius: 580,
    options: [])

// ------------------------------------------------------------------ symbol
let config = NSImage.SymbolConfiguration(pointSize: 512, weight: .regular)
guard let base = NSImage(systemSymbolName: "airpods.pro", accessibilityDescription: nil)?
        .withSymbolConfiguration(config) else {
    fatalError("the airpods.pro symbol is not available on this machine")
}

// Tinted white up front: a shadow applies to the image as drawn, so the glyph
// has to already be the colour we want before it goes down.
let white = NSImage(size: base.size, flipped: false) { rect in
    base.draw(in: rect)
    NSColor.white.set()
    rect.fill(using: .sourceAtop)
    return true
}
var proposed = CGRect(origin: .zero, size: white.size)
guard let glyph = white.cgImage(forProposedRect: &proposed, context: nil, hints: nil) else {
    fatalError("could not rasterise the symbol")
}

// Fit it to a generous share of the canvas, sitting a little above centre,
// which is where the eye expects the subject of an icon to be.
let aspect = CGFloat(glyph.width) / CGFloat(glyph.height)
let targetW: CGFloat = 690
let rect = CGRect(x: (CGFloat(side) - targetW) / 2,
                  y: 0, width: targetW, height: targetW / aspect)
    .offsetBy(dx: 0, dy: (CGFloat(side) - targetW / aspect) / 2 - 6)

ctx.setShadow(offset: CGSize(width: 0, height: -20), blur: 40, color: rgb(2, 7, 20, 0.62))
ctx.draw(glyph, in: rect)
ctx.setShadow(offset: .zero, blur: 0, color: nil)

// Shading pass: a cool grey settling toward the bottom gives the flat glyph
// some volume without turning it into a different shape.
ctx.saveGState()
ctx.clip(to: rect, mask: glyph)
ctx.drawLinearGradient(
    gradient([rgb(255, 255, 255, 0), rgb(214, 220, 234, 0.55), rgb(170, 180, 203, 0.85)],
             [0.30, 0.72, 1]),
    start: CGPoint(x: rect.midX, y: rect.maxY),
    end: CGPoint(x: rect.midX, y: rect.minY),
    options: [])
// and a highlight along the top left edge, matching the backdrop's light
ctx.drawRadialGradient(
    gradient([rgb(255, 255, 255, 0.75), rgb(255, 255, 255, 0)], [0, 1]),
    startCenter: CGPoint(x: rect.minX + rect.width * 0.3, y: rect.maxY - rect.height * 0.18),
    startRadius: 10,
    endCenter: CGPoint(x: rect.minX + rect.width * 0.3, y: rect.maxY - rect.height * 0.18),
    endRadius: rect.width * 0.46,
    options: [])
ctx.restoreGState()

guard let image = ctx.makeImage(),
      let dest = CGImageDestinationCreateWithURL(out as CFURL, UTType.png.identifier as CFString, 1, nil) else {
    fatalError("could not encode the png")
}
CGImageDestinationAddImage(dest, image, nil)
guard CGImageDestinationFinalize(dest) else { fatalError("could not write \(out.path)") }
print("wrote \(out.path)")
