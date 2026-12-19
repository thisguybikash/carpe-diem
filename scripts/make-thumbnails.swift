// Renders the screen saver picker thumbnails: CARPE DIEM in wide-tracked thin type on black.
// swift scripts/make-thumbnails.swift Resources
import AppKit
import CoreText

let outputDirectory = CommandLine.arguments.dropFirst().first ?? "Resources"

func render(width: Int, height: Int, to name: String) {
	let space = CGColorSpace(name: CGColorSpace.sRGB)!
	guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
	context.setFillColor(CGColor(gray: 0, alpha: 1))
	context.fill(CGRect(x: 0, y: 0, width: width, height: height))

	// Start at 22% of the height, then shrink until the text fits 84% of the width.
	var size = CGFloat(height) * 0.22
	func makeLine(_ size: CGFloat) -> CTLine {
		let font = NSFont.systemFont(ofSize: size, weight: .light)
		let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.white, .kern: size * 0.32]
		return CTLineCreateWithAttributedString(NSAttributedString(string: "CARPE DIEM", attributes: attributes))
	}
	while CTLineGetImageBounds(makeLine(size), context).width > CGFloat(width) * 0.84 { size -= 0.25 }
	let line = makeLine(size)
	let bounds = CTLineGetImageBounds(line, context)
	context.textPosition = CGPoint(x: (CGFloat(width) - bounds.width) / 2 - bounds.minX, y: (CGFloat(height) - bounds.height) / 2 - bounds.minY)
	CTLineDraw(line, context)

	let image = context.makeImage()!
	let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!
	try! data.write(to: URL(fileURLWithPath: outputDirectory).appendingPathComponent(name))
	print("Wrote \(name)")
}

render(width: 90, height: 58, to: "thumbnail.png")
render(width: 180, height: 116, to: "thumbnail@2x.png")
