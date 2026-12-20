#!/usr/bin/env swift
//
// Renders the app icon: two AirPods buds, white, on an indigo gradient with a
// faint timer ring behind them. Generated from code rather than checked in as
// an opaque PNG, so it can be tweaked and re-rendered.
//
//   swift scripts/make_app_icon.swift <output.png>
//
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

// Core Graphics puts the origin at the bottom left; flip so the maths below
// reads top-down like every other coordinate system in the project.
ctx.translateBy(x: 0, y: CGFloat(side))
ctx.scaleBy(x: 1, y: -1)

func rgb(_ r: Int, _ g: Int, _ b: Int, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat(r) / 255, green: CGFloat(g) / 255, blue: CGFloat(b) / 255, alpha: a)
}

// --- background: a diagonal indigo gradient, no transparency (iOS masks the
// --- corners itself, so the artwork must be full-bleed and square).
let gradient = CGGradient(colorsSpace: space,
                          colors: [rgb(108, 124, 255), rgb(58, 54, 170), rgb(32, 30, 92)] as CFArray,
                          locations: [0, 0.55, 1])!
ctx.drawLinearGradient(gradient,
                       start: CGPoint(x: 0, y: 0),
                       end: CGPoint(x: CGFloat(side), y: CGFloat(side)),
                       options: [])

// --- a faint timer ring, echoing the battery rings in iOS's own AirPods UI.
// Kept low contrast so it reads as texture, not clutter, at 40 points.
ctx.setLineWidth(34)
ctx.setLineCap(.round)
ctx.setStrokeColor(rgb(255, 255, 255, 0.16))
ctx.addArc(center: CGPoint(x: 512, y: 512), radius: 372,
           startAngle: -.pi / 2, endAngle: .pi * 1.18, clockwise: false)
ctx.strokePath()

// --- the buds. One head (an ellipse) plus one stem (a rounded bar), drawn
// --- twice and mirrored. They overlap, which is what joins them.
// Each bud is one path, not several fills. Filling the head and the stem
// separately made the shadow draw around each piece, leaving a visible seam
// inside the silhouette. Built as a single path, the shadow follows only the
// outline. The tilt is what stops a bud reading as a balloon on a stick.
func budPath(centreX: CGFloat, tilt: CGFloat) -> CGPath {
    let path = CGMutablePath()
    let headW: CGFloat = 222, headH: CGFloat = 232
    let headTop: CGFloat = 292
    let stemW: CGFloat = 92

    let rotate = CGAffineTransform(translationX: centreX, y: 408)
        .rotated(by: tilt * .pi / 180)
        .translatedBy(x: -centreX, y: -408)

    path.addEllipse(in: CGRect(x: centreX - headW / 2, y: headTop,
                               width: headW, height: headH),
                    transform: rotate)
    let stem = CGRect(x: centreX - stemW / 2, y: headTop + headH - 110,
                      width: stemW, height: 310)
    path.addRoundedRect(in: stem, cornerWidth: stemW / 2, cornerHeight: stemW / 2,
                        transform: rotate)
    return path
}

ctx.setShadow(offset: CGSize(width: 0, height: 12), blur: 30, color: rgb(0, 0, 0, 0.30))
ctx.setFillColor(rgb(255, 255, 255))
let buds = CGMutablePath()
buds.addPath(budPath(centreX: 512 - 150, tilt: -11))
buds.addPath(budPath(centreX: 512 + 150, tilt: 11))
ctx.addPath(buds)
ctx.fillPath()

guard let image = ctx.makeImage(),
      let dest = CGImageDestinationCreateWithURL(out as CFURL, UTType.png.identifier as CFString, 1, nil) else {
    fatalError("could not encode the png")
}
CGImageDestinationAddImage(dest, image, nil)
guard CGImageDestinationFinalize(dest) else { fatalError("could not write \(out.path)") }
print("wrote \(out.path)")
