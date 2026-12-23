#!/usr/bin/env swift
// Draws the app icon in every size: a record-shop tag with a pair of notes. Run from the repo root:
//   swift Scripts/generate_icon.swift [output folder]
import AppKit
import SwiftUI

let folder = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "App/Resources/Assets.xcassets/AppIcon.appiconset"
try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
let space = CGColorSpace(name: CGColorSpace.sRGB)!

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(colorSpace: space, components: [CGFloat(hex >> 16 & 0xFF) / 255, CGFloat(hex >> 8 & 0xFF) / 255, CGFloat(hex & 0xFF) / 255, alpha])!
}

/// Drawn on a 1024-unit canvas with the origin at the top left.
func render(_ size: Int) -> Data {
    let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let scale = CGFloat(size) / 1024
    let small = size <= 32
    context.interpolationQuality = .high
    context.translateBy(x: 0, y: CGFloat(size))
    context.scaleBy(x: scale, y: -scale)

    func fill(_ path: CGPath, _ colors: [CGColor], from start: CGPoint, to end: CGPoint) {
        context.saveGState()
        context.addPath(path)
        context.clip(using: .evenOdd)
        let gradient = CGGradient(colorsSpace: space, colors: colors as CFArray, locations: nil)!
        context.drawLinearGradient(gradient, start: start, end: end, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        context.restoreGState()
    }
    // Shadows ignore the transform, so they're scaled here.
    func shadowed(_ alpha: CGFloat, y: CGFloat, blur: CGFloat, _ draw: () -> Void) {
        context.saveGState()
        context.setShadow(offset: CGSize(width: 0, height: -y * scale), blur: blur * scale, color: color(0x03222E, alpha))
        context.beginTransparencyLayer(auxiliaryInfo: nil)
        draw()
        context.endTransparencyLayer()
        context.restoreGState()
    }

    // Plate on the macOS icon grid.
    let plateRect = CGRect(x: 100, y: 100, width: 824, height: 824)
    let plate = RoundedRectangle(cornerRadius: 185, style: .continuous).path(in: plateRect).cgPath
    shadowed(0.35, y: 10, blur: 24) {
        fill(plate, [color(0x2CC3C4), color(0x0A7391)], from: CGPoint(x: 512, y: 100), to: CGPoint(x: 512, y: 924))
    }

    // The tag, hanging from its upper left corner. Its outline is built around the origin and then turned.
    let half: CGFloat = small ? 232 : 214, length: CGFloat = small ? 330 : 312, point: CGFloat = 128
    let outline = CGMutablePath()
    let corners = [
        CGPoint(x: -length, y: -half + point), CGPoint(x: -length + point, y: -half), CGPoint(x: length, y: -half),
        CGPoint(x: length, y: half), CGPoint(x: -length + point, y: half), CGPoint(x: -length, y: half - point),
    ]
    outline.move(to: CGPoint(x: (corners[5].x + corners[0].x) / 2, y: 0))
    for index in 0..<6 { outline.addArc(tangent1End: corners[index], tangent2End: corners[(index + 1) % 6], radius: index == 2 || index == 3 ? 62 : 48) }
    outline.closeSubpath()
    var place = CGAffineTransform(translationX: 512, y: 520).rotated(by: -.pi / 9)
    let holeRadius: CGFloat = small ? 46 : 35
    let holeCenter = CGPoint(x: -length + 92, y: 0)
    let tag = CGMutablePath()
    tag.addPath(outline, transform: place)
    tag.addPath(CGPath(ellipseIn: CGRect(x: holeCenter.x - holeRadius, y: -holeRadius, width: holeRadius * 2, height: holeRadius * 2), transform: nil), transform: place)
    shadowed(0.38, y: 20, blur: 40) {
        fill(tag, [color(0xFFFFFF), color(0xE4F3F4)], from: CGPoint(x: 512, y: 280), to: CGPoint(x: 512, y: 780))
    }
    if !small {
        // A reinforced ring around the hole.
        context.saveGState()
        context.concatenate(place)
        context.setStrokeColor(color(0x8CCBD0))
        context.setLineWidth(13)
        context.strokeEllipse(in: CGRect(x: holeCenter.x - 49, y: -49, width: 98, height: 98))
        context.restoreGState()
    }

    // Beamed notes, upright on the tag.
    place = place.translatedBy(x: small ? 78 : 70, y: 4)
    let notes = CGMutablePath()
    let stem: CGFloat = small ? 44 : 32, head = CGSize(width: small ? 128 : 112, height: small ? 98 : 84)
    let left: CGFloat = -122, right: CGFloat = 122, top: CGFloat = -152, bottom: CGFloat = 118, rise: CGFloat = 34
    for x in [left, right] {
        let lift = x == left ? 0 : rise
        let turn = CGAffineTransform(translationX: x - head.width / 2 + stem / 2 + 2, y: bottom - lift).rotated(by: -0.32)
        notes.addEllipse(in: CGRect(x: -head.width / 2, y: -head.height / 2, width: head.width, height: head.height), transform: turn)
        notes.addRect(CGRect(x: x - stem / 2, y: top - lift + 10, width: stem, height: bottom - top - 10))
    }
    let beam: CGFloat = small ? 82 : 66
    notes.move(to: CGPoint(x: left - stem / 2, y: top))
    notes.addLine(to: CGPoint(x: right + stem / 2, y: top - rise))
    notes.addLine(to: CGPoint(x: right + stem / 2, y: top - rise + beam))
    notes.addLine(to: CGPoint(x: left - stem / 2, y: top + beam))
    notes.closeSubpath()
    let placed = CGMutablePath()
    placed.addPath(notes, transform: place)
    let union = placed.normalized(using: .winding)
    fill(union, [color(0x159AA6), color(0x0A5F7D)], from: CGPoint(x: 512, y: 340), to: CGPoint(x: 512, y: 700))

    let data = NSMutableData()
    let destination = CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil)!
    CGImageDestinationAddImage(destination, context.makeImage()!, nil)
    CGImageDestinationFinalize(destination)
    return data as Data
}

for points in [16, 32, 128, 256, 512] {
    try render(points).write(to: URL(fileURLWithPath: "\(folder)/icon_\(points)x\(points).png"))
    try render(points * 2).write(to: URL(fileURLWithPath: "\(folder)/icon_\(points)x\(points)@2x.png"))
}
print("Icon written to \(folder)")
