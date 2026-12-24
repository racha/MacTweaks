// Usage: swift scripts/make-icon.swift <output.icns>
import AppKit
import SwiftUI

// Everything is drawn on a 1024 canvas and scaled to the wanted size.
let canvas = 1024.0
let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
// Up to this many pixels the stroke gets thicker and the glow goes away.
let largestSimpleSize = 32

func color(_ hex: Int, _ alpha: Double = 1) -> CGColor {
	CGColor(srgbRed: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255, alpha: alpha)
}

func rounded(_ rect: CGRect, _ radius: Double) -> CGPath { Path(roundedRect: rect, cornerRadius: radius, style: .continuous).cgPath }

func fill(_ path: CGPath, _ color: CGColor, in context: CGContext) {
	context.addPath(path)
	context.setFillColor(color)
	context.fillPath()
}

func fill(_ path: CGPath, _ colors: [CGColor], from start: CGPoint, to end: CGPoint, in context: CGContext) {
	let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors as CFArray, locations: nil)!
	context.saveGState()
	context.addPath(path)
	context.clip()
	context.drawLinearGradient(gradient, start: start, end: end, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
	context.restoreGState()
}

func drawTile(_ tile: CGRect, in context: CGContext) {
	let shape = rounded(tile, 185)
	context.saveGState()
	// Shadows ignore the canvas scale.
	let scale = context.ctm.a
	context.setShadow(offset: CGSize(width: 0, height: -12 * scale), blur: 28 * scale, color: CGColor(gray: 0, alpha: 0.35))
	fill(shape, color(0x121318), in: context)
	context.restoreGState()

	fill(shape, [color(0x2b2d36), color(0x121318)], from: CGPoint(x: 0, y: tile.maxY), to: CGPoint(x: 0, y: tile.minY), in: context)
	context.addPath(rounded(tile.insetBy(dx: 3, dy: 3), 182))
	context.setStrokeColor(color(0xffffff, 0.12))
	context.setLineWidth(6)
	context.strokePath()
}

/// One line drawn by a finger: up the left leg, over both arches and down the right leg.
struct Letter {
	/// The x of each leg's centre line.
	let legs: [Double]
	/// Where each leg ends, in the same order.
	let ends: [Double]
	let shoulder: Double
	let lineWidth: Double

	var outline: CGPath {
		let radius = (legs[1] - legs[0]) / 2
		let line = CGMutablePath()
		line.move(to: CGPoint(x: legs[0], y: ends[0]))
		for leg in 1...2 {
			line.addArc(center: CGPoint(x: legs[leg] - radius, y: shoulder), radius: radius, startAngle: .pi, endAngle: 0, clockwise: true)
			line.addLine(to: CGPoint(x: legs[leg], y: ends[leg]))
			if leg == 1 { line.addLine(to: CGPoint(x: legs[leg], y: shoulder)) }
		}
		return line.copy(strokingWithWidth: lineWidth, lineCap: .round, lineJoin: .round, miterLimit: 1)
	}
}

func drawLetter(_ letter: Letter, in context: CGContext) {
	let colors = [color(0x3fb2ff), color(0x7a5cff), color(0xff5f8f), color(0xffa24a)]
	fill(letter.outline, colors, from: CGPoint(x: 212, y: 586), to: CGPoint(x: 782, y: 406), in: context)
}

func dot(_ x: Double, _ y: Double, radius: Double) -> CGPath {
	CGPath(ellipseIn: CGRect(x: x - radius, y: y - radius, width: 2 * radius, height: 2 * radius), transform: nil)
}

func drawIcon(in context: CGContext) {
	drawTile(tile, in: context)
	// Left of and below the middle, because the dot is heavier than the left leg and the arches are heavier than the feet.
	drawLetter(Letter(legs: [250, 494, 738], ends: [298, 456, 326], shoulder: 626, lineWidth: 100), in: context)

	context.saveGState()
	context.setShadow(offset: .zero, blur: 40 * context.ctm.a, color: color(0xffa24a, 0.9))
	fill(dot(738, 304, radius: 92), color(0xffffff), in: context)
	context.restoreGState()
}

/// Leg edges are multiples of 64, which is one pixel at 16 px and two at 32 px.
func drawSimpleIcon(size: Int, in context: CGContext) {
	drawTile(context.convertToUserSpace(context.convertToDeviceSpace(tile).integral), in: context)
	drawLetter(Letter(legs: [256, 512, 768], ends: [256, 448, 256], shoulder: 640, lineWidth: 128), in: context)
	// At 16 px the dot would only be a blunt end of the leg.
	if size > 16 { fill(dot(768, 256, radius: 96), color(0xffffff), in: context) }
}

func png(size: Int) -> Data {
	let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
	let scale = Double(size) / canvas
	context.scaleBy(x: scale, y: scale)
	if size > largestSimpleSize { drawIcon(in: context) } else { drawSimpleIcon(size: size, in: context) }
	return NSBitmapImageRep(cgImage: context.makeImage()!).representation(using: .png, properties: [:])!
}

guard let output = CommandLine.arguments.dropFirst().first else {
	print("Usage: swift scripts/make-icon.swift <output.icns>")
	exit(64)
}

let iconset = FileManager.default.temporaryDirectory.appending(path: "MacTweaks-\(UUID().uuidString).iconset")
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: iconset) }

for points in [16, 32, 128, 256, 512] {
	try png(size: points).write(to: iconset.appending(path: "icon_\(points)x\(points).png"))
	try png(size: 2 * points).write(to: iconset.appending(path: "icon_\(points)x\(points)@2x.png"))
}

let iconutil = try Process.run(URL(filePath: "/usr/bin/iconutil"), arguments: ["--convert", "icns", "--output", output, iconset.path])
iconutil.waitUntilExit()
guard iconutil.terminationStatus == 0 else {
	print("iconutil failed")
	exit(1)
}

print(output)
