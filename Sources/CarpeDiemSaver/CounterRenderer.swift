import AppKit
import CarpeDiemCore
import CoreText
import QuartzCore

/// Draws the counter with Core Animation.
///
/// Glyphs are rasterized once per font, size and color: one vertical strip with 0–9 and a
/// second 0 for each digit slot, plus one image per separator. Each frame only moves strips
/// whose digit changed, so there's no text layout or CPU drawing while the saver runs.
@MainActor
final class CounterRenderer {
	/// Holds the number and caption. Burn-in drift animates this layer.
	let container = CALayer()

	private let numberLayer = CALayer()
	private let captionLayer = CATextLayer()
	private var captionAlignment: CaptionAlignment = .center
	private var captionWidth: CGFloat = 0

	private var font = NSFont.systemFont(ofSize: 100)
	private var color = CGColor(gray: 1, alpha: 1)
	private var scale: CGFloat = 2

	private var digitWidth: CGFloat = 0
	private var cellHeight: CGFloat = 0
	private var stripImage: CGImage?
	private var separatorImages: [String: (image: CGImage, width: CGFloat)] = [:]
	private let decimalSeparator = Locale.current.decimalSeparator ?? "."
	private let groupingSeparator = Locale.current.groupingSeparator ?? ","

	private struct DigitSlot {
		let place: Int
		let strip: CALayer
		var offset: Double
	}
	private var digitSlots: [DigitSlot] = []
	private(set) var slots: [Slot] = []

	init() {
		container.addSublayer(numberLayer)
		container.addSublayer(captionLayer)
		captionLayer.alignmentMode = .center
		container.actions = ["position": NSNull(), "bounds": NSNull()]
		numberLayer.actions = ["position": NSNull(), "bounds": NSNull(), "sublayers": NSNull()]
	}

	// MARK: - Fonts

	static func makeFont(_ choice: FontChoice, weight: WeightChoice, size: CGFloat) -> NSFont {
		let w: NSFont.Weight = switch weight {
		case .ultralight: .ultraLight
		case .thin: .thin
		case .light: .light
		case .regular: .regular
		case .medium: .medium
		case .bold: .bold
		}
		var base: NSFont
		switch choice {
		case .sfPro:
			base = .systemFont(ofSize: size, weight: w)
		case .sfMono:
			base = .monospacedSystemFont(ofSize: size, weight: w)
		case .newYork:
			base = .systemFont(ofSize: size, weight: w)
			if let serif = base.fontDescriptor.withDesign(.serif), let font = NSFont(descriptor: serif, size: size) {
				base = font
			}
		}
		// Tabular digits, so every digit has the same width and nothing shifts sideways.
		let tabular = base.fontDescriptor.addingAttributes([
			.featureSettings: [[
				NSFontDescriptor.FeatureKey.typeIdentifier: kNumberSpacingType,
				NSFontDescriptor.FeatureKey.selectorIdentifier: kMonospacedNumbersSelector,
			]],
		])
		return NSFont(descriptor: tabular, size: size) ?? base
	}

	/// Width and height of a number with these slots at `font`, for fitting it to the screen.
	static func measure(slots: [Slot], font: NSFont) -> CGSize {
		let digit = advance("0", font: font)
		let width = slots.reduce(CGFloat(0)) { sum, slot in
			switch slot {
			case .digit: sum + digit
			case .decimalSeparator: sum + advance(Locale.current.decimalSeparator ?? ".", font: font)
			case .groupingSeparator: sum + advance(Locale.current.groupingSeparator ?? ",", font: font)
			case .percent: sum + advance("%", font: font)
			}
		}
		return CGSize(width: width, height: ceil(font.ascender - font.descender))
	}

	static func advance(_ text: String, font: NSFont) -> CGFloat {
		let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: font]))
		return CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
	}

	// MARK: - Configuration

	/// Re-rasterizes glyphs. Call when the font, size, color or screen scale changes.
	func configure(font: NSFont, color: CGColor, scale: CGFloat) {
		self.font = font
		self.color = color
		self.scale = scale
		digitWidth = ceil(Self.advance("0", font: font))
		cellHeight = ceil(font.ascender - font.descender)
		stripImage = renderStrip()
		separatorImages = [:]
		for text in [decimalSeparator, groupingSeparator, "%"] {
			let width = ceil(Self.advance(text, font: font))
			if let image = render(text: text, width: width) {
				separatorImages[text] = (image, width)
			}
		}
		let slotsToRebuild = slots
		slots = []
		setSlots(slotsToRebuild)
	}

	func setCaption(_ text: String?, color: CGColor, alignment: CaptionAlignment = .center) {
		guard let text, !text.isEmpty else {
			captionLayer.isHidden = true
			return
		}
		captionLayer.isHidden = false
		captionAlignment = alignment
		captionLayer.alignmentMode = switch alignment {
		case .left: .left
		case .center: .center
		case .right: .right
		}
		let size = max(10, font.pointSize * 0.11)
		let caption = NSMutableAttributedString(string: text, attributes: [
			.font: NSFont.systemFont(ofSize: size, weight: .medium),
			.foregroundColor: NSColor(cgColor: color)?.withAlphaComponent(0.45) ?? .gray,
			.kern: size * 0.25,
		])
		// No tracking after the last letter, so right-aligned captions end flush with the number.
		caption.addAttribute(.kern, value: 0, range: NSRange(location: caption.length - 1, length: 1))
		captionLayer.string = caption
		captionWidth = ceil(caption.size().width) + 1
		captionLayer.contentsScale = scale
	}

	/// Rebuilds slot layers. Only needed when the number's shape changes (rarely).
	func setSlots(_ newSlots: [Slot]) {
		guard newSlots != slots else { return }
		slots = newSlots
		numberLayer.sublayers?.forEach { $0.removeFromSuperlayer() }
		digitSlots = []

		var x: CGFloat = 0
		for slot in newSlots {
			let cell = CALayer()
			cell.actions = ["position": NSNull(), "bounds": NSNull()]
			let width: CGFloat
			switch slot {
			case .digit(let place):
				width = digitWidth
				cell.masksToBounds = true
				let strip = CALayer()
				strip.contents = stripImage
				strip.contentsScale = scale
				strip.anchorPoint = .zero
				strip.bounds = CGRect(x: 0, y: 0, width: digitWidth, height: cellHeight * 11)
				strip.actions = ["position": NSNull(), "contents": NSNull()]
				cell.addSublayer(strip)
				digitSlots.append(DigitSlot(place: place, strip: strip, offset: .nan))
			case .decimalSeparator, .groupingSeparator, .percent:
				let key = slot == .decimalSeparator ? decimalSeparator : slot == .groupingSeparator ? groupingSeparator : "%"
				let separator = separatorImages[key]
				width = separator?.width ?? digitWidth / 2
				cell.contents = separator?.image
				cell.contentsScale = scale
			}
			cell.frame = CGRect(x: x, y: 0, width: width, height: cellHeight)
			numberLayer.addSublayer(cell)
			x += width
		}
		numberLayer.bounds = CGRect(x: 0, y: 0, width: x, height: cellHeight)
		layout()
	}

	/// Centers the number (and caption) in `container`.
	func layout() {
		let bounds = container.bounds
		let captionHeight = captionLayer.isHidden ? 0 : ceil(font.pointSize * 0.11 * 1.6)
		let gap = captionLayer.isHidden ? 0 : font.pointSize * 0.12
		let total = numberLayer.bounds.height + gap + captionHeight
		let numberY = bounds.midY + total / 2 - numberLayer.bounds.height
		let numberX = (bounds.width - numberLayer.bounds.width) / 2
		numberLayer.frame.origin = CGPoint(x: numberX, y: numberY)

		// Line the caption up with the number's left edge, center or right edge.
		let numberWidth = numberLayer.bounds.width
		let width = max(numberWidth, captionWidth)
		let captionX: CGFloat = switch captionAlignment {
		case .left: numberX
		case .center: numberX + (numberWidth - width) / 2
		case .right: numberX + numberWidth - width
		}
		captionLayer.frame = CGRect(x: captionX, y: numberY - gap - captionHeight, width: width, height: captionHeight)
	}

	// MARK: - Per frame

	/// Moves digit strips for `scaled` (value × 10^precision). Returns true if anything moved.
	@discardableResult
	func update(scaled: Double, roll: Double) -> Bool {
		var changed = false
		for i in digitSlots.indices {
			let offset = Counter.offset(place: digitSlots[i].place, scaled: scaled, roll: roll)
			// Ignore sub-pixel movement.
			if abs(offset - digitSlots[i].offset) * Double(cellHeight * scale) < 0.25 { continue }
			if !changed {
				CATransaction.begin()
				CATransaction.setDisableActions(true)
				changed = true
			}
			digitSlots[i].offset = offset
			digitSlots[i].strip.position = CGPoint(x: 0, y: -(10 - CGFloat(offset)) * cellHeight)
		}
		if changed { CATransaction.commit() }
		return changed
	}

	// MARK: - Rasterizing

	private func makeContext(width: CGFloat, height: CGFloat) -> CGContext? {
		let w = max(1, Int(ceil(width * scale)))
		let h = max(1, Int(ceil(height * scale)))
		guard let context = CGContext(
			data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
			space: CGColorSpace(name: CGColorSpace.sRGB)!,
			bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
		) else { return nil }
		context.scaleBy(x: scale, y: scale)
		context.setShouldSmoothFonts(false)
		context.setAllowsFontSmoothing(false)
		return context
	}

	private func draw(_ text: String, in context: CGContext, x: CGFloat, baseline: CGFloat) {
		let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor(cgColor: color) ?? .white]
		let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attributes))
		context.textPosition = CGPoint(x: x, y: baseline)
		CTLineDraw(line, context)
	}

	/// 0–9 then 0 again, top to bottom, one per cell.
	private func renderStrip() -> CGImage? {
		guard let context = makeContext(width: digitWidth, height: cellHeight * 11) else { return nil }
		let descent = -font.descender
		for k in 0...10 {
			let text = String(k % 10)
			let x = (digitWidth - Self.advance(text, font: font)) / 2
			draw(text, in: context, x: x, baseline: CGFloat(10 - k) * cellHeight + descent)
		}
		return context.makeImage()
	}

	private func render(text: String, width: CGFloat) -> CGImage? {
		guard let context = makeContext(width: width, height: cellHeight) else { return nil }
		draw(text, in: context, x: 0, baseline: -font.descender)
		return context.makeImage()
	}
}
