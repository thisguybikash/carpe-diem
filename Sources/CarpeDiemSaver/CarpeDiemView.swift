import AppKit
import CarpeDiemCore
import QuartzCore
import ScreenSaver

/// The screen saver. Registered as `CarpeDiemSaver.CarpeDiemView` in Info.plist.
public final class CarpeDiemView: ScreenSaverView {

	// MARK: - State

	private let store = CarpeDiem.makeSettingsStore()
	private var settings = Settings()
	private var clock: AgeClock?
	private var counter = Counter(settings: Settings())

	private let renderer = CounterRenderer()
	private let messageLayer = CATextLayer()
	private let gradientLayer = CAGradientLayer()
	private lazy var stats = StatsMeter(scale: backingScale)

	private var displayLink: CADisplayLink?
	private var isRendering = false
	private var lastPowerCheck: CFTimeInterval = 0
	private var powerConstrained = false
	private var shapeKey: (digits: Int, precision: Int) = (-1, -1)
	private var layoutSize: CGSize = .zero
	private var lastScaled: Double = 0

	/// Kept alive while its sheet is open. A fresh one is made for every Options click.
	private var optionsController: OptionsWindowController?

	/// Length of the rolling animation for a digit, in seconds.
	private static let rollDuration = 0.22

	// MARK: - Init

	public override init?(frame: NSRect, isPreview: Bool) {
		super.init(frame: frame, isPreview: isPreview)
		setUp()
	}

	public required init?(coder: NSCoder) {
		super.init(coder: coder)
		setUp()
	}

	private func setUp() {
		wantsLayer = true
		layerContentsRedrawPolicy = .never
		// Frames come from the display link. This timer only runs if it can't be created.
		animationTimeInterval = 1

		let root = layer ?? CALayer()
		root.isOpaque = true
		root.backgroundColor = .black
		root.addSublayer(gradientLayer)
		root.addSublayer(renderer.container)
		root.addSublayer(messageLayer)
		root.addSublayer(stats.layer)
		gradientLayer.type = .radial
		gradientLayer.startPoint = CGPoint(x: 0.5, y: 0.5)
		gradientLayer.endPoint = CGPoint(x: 1.1, y: 1.1)
		messageLayer.alignmentMode = .center
		messageLayer.isWrapped = true

		DistributedNotificationCenter.default().addObserver(
			self, selector: #selector(settingsDidChange), name: CarpeDiem.settingsChanged, object: nil
		)
		reloadSettings()
	}

	deinit {
		DistributedNotificationCenter.default().removeObserver(self)
	}

	// MARK: - NSView

	public override var isOpaque: Bool { true }
	public override var wantsUpdateLayer: Bool { true }
	public override func updateLayer() {}
	public override func draw(_ rect: NSRect) {}

	public override func layout() {
		super.layout()
		relayout()
	}

	public override func viewDidMoveToWindow() {
		super.viewDidMoveToWindow()
		relayout(force: true)
		updateDisplayScope()
		updateFrameRate()
	}

	public override func viewDidChangeBackingProperties() {
		super.viewDidChangeBackingProperties()
		relayout(force: true)
	}

	// MARK: - ScreenSaverView

	public override func startAnimation() {
		super.startAnimation()
		Lifecycle.didStart(self)
		startRendering()
	}

	public override func stopAnimation() {
		super.stopAnimation()
		stopRendering()
		Lifecycle.didStop(self)
	}

	public override func animateOneFrame() {
		// Fallback path, used only without a display link.
		if displayLink == nil && isRendering { render(at: Date()) }
	}

	public override var hasConfigureSheet: Bool { true }

	public override var configureSheet: NSWindow? {
		// A new window each time: macOS can refuse to show a sheet window it showed before.
		let controller = OptionsWindowController(onSave: { [weak self] settings in
			self?.store.save(settings)
			DistributedNotificationCenter.default().postNotificationName(CarpeDiem.settingsChanged, object: nil, userInfo: nil, deliverImmediately: true)
			self?.reloadSettings()
		})
		controller.load(settings)
		optionsController = controller
		return controller.window
	}

	// MARK: - Rendering lifecycle

	func startRendering() {
		guard !isRendering else { return }
		isRendering = true
		addDriftAnimation()
		guard clock != nil else { return } // just the "set your birthday" message
		let link = displayLink(target: self, selector: #selector(step(_:)))
		link.add(to: .main, forMode: .common)
		displayLink = link
		updateFrameRate()
		render(at: Date())
	}

	func stopRendering() {
		isRendering = false
		displayLink?.invalidate()
		displayLink = nil
		renderer.container.removeAllAnimations()
	}

	/// True while the view is in a window that's shown.
	var isOnScreen: Bool {
		guard let window else { return false }
		return window.isVisible
	}

	@objc private func step(_ link: CADisplayLink) {
		// An orphaned view (macOS dropped its window without stopping it) stops itself.
		guard window != nil else {
			stopRendering()
			return
		}
		let start = CACurrentMediaTime()
		// Show the value for the moment this frame reaches the screen.
		let now = Date(timeIntervalSinceNow: link.targetTimestamp - start)
		render(at: now)
		if start - lastPowerCheck > 10 { updateFrameRate() }
		if stats.isEnabled { stats.record(renderDuration: CACurrentMediaTime() - start) }
	}

	private func render(at now: Date) {
		guard var clock else { return }
		let value = counter.value(clock: &clock, at: now)
		self.clock = clock
		let precision = counter.precision(for: value)
		let digits = Counter.integerDigitCount(value)
		if digits != shapeKey.digits || precision != shapeKey.precision {
			shapeKey = (digits, precision)
			relayout(force: true)
			updateFrameRate()
		}
		let scaled = value * pow(10, Double(precision))
		lastScaled = scaled
		renderer.update(scaled: scaled, roll: currentRoll(precision: precision))
	}

	private var odometerActive: Bool {
		settings.odometer && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
	}

	private func currentRoll(precision: Int) -> Double {
		guard odometerActive else { return 0 }
		return Counter.rollFraction(ticksPerSecond: counter.ticksPerSecond(precision: precision), duration: Self.rollDuration)
	}

	/// Picks a frame rate: the display's full rate normally, less in the System Settings
	/// thumbnail and when saving energy, and only as fast as digits change when not rolling.
	private func updateFrameRate() {
		lastPowerCheck = CACurrentMediaTime()
		powerConstrained = settings.saveEnergyOnBattery && Power.isConstrained
		guard let link = displayLink else { return }
		let screenMax = Float(window?.screen?.maximumFramesPerSecond ?? 60)
		var target = screenMax
		if isPreview {
			target = 15
		} else if powerConstrained {
			target = min(30, screenMax)
		}
		if !odometerActive {
			let ticks = Float(counter.ticksPerSecond(precision: max(shapeKey.precision, 0)))
			target = min(target, max(2, ticks * 2))
		}
		link.preferredFrameRateRange = CAFrameRateRange(minimum: min(target, 10), maximum: target, preferred: target)
	}

	// MARK: - Settings

	@objc private func settingsDidChange() {
		reloadSettings()
	}

	private func reloadSettings() {
		settings = store.load()
		counter = Counter(settings: settings)
		clock = settings.birth.flatMap { AgeClock(birth: $0, leapDayPolicy: settings.leapDayPolicy) }
		shapeKey = (-1, -1)

		let root = layer
		switch settings.background {
		case .black:
			root?.backgroundColor = .black
			gradientLayer.isHidden = true
		case .solid:
			root?.backgroundColor = settings.backgroundColor.cgColor
			gradientLayer.isHidden = true
		case .gradient:
			root?.backgroundColor = .black
			gradientLayer.isHidden = false
			gradientLayer.colors = [settings.backgroundColor.cgColor, CGColor.black]
		}

		renderer.container.isHidden = clock == nil
		messageLayer.isHidden = clock != nil

		if isRendering {
			stopRendering()
			relayout(force: true)
			startRendering()
		} else {
			relayout(force: true)
		}
		updateDisplayScope()
	}

	private var textColor: CGColor {
		settings.useAccentColor ? NSColor.controlAccentColor.usingColorSpace(.sRGB)?.cgColor ?? .white : settings.textColor.cgColor
	}

	private var backingScale: CGFloat {
		window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
	}

	// MARK: - Layout

	private func relayout(force: Bool = false) {
		guard let root = layer else { return }
		let size = bounds.size
		guard size.width > 0, size.height > 0 else { return }
		guard force || size != layoutSize else { return }
		layoutSize = size

		CATransaction.begin()
		CATransaction.setDisableActions(true)
		defer { CATransaction.commit() }

		gradientLayer.frame = root.bounds
		renderer.container.frame = root.bounds
		stats.layer.frame = CGRect(x: 12, y: size.height - 28, width: size.width - 24, height: 18)
		stats.layer.contentsScale = backingScale

		guard var clock else {
			layoutMessage()
			return
		}

		// Size the number to fill most of the width, at whatever shape it has right now.
		let now = Date()
		let value = counter.value(clock: &clock, at: now)
		self.clock = clock
		let precision = counter.precision(for: value)
		let digits = Counter.integerDigitCount(value)
		shapeKey = (digits, precision)
		let slots = counter.slots(integerDigits: digits, precision: precision)

		let probe = CounterRenderer.makeFont(settings.font, weight: settings.weight, size: 100)
		let measured = CounterRenderer.measure(slots: slots, font: probe)
		let byWidth = size.width * 0.84 / max(measured.width, 1) * 100
		let byHeight = size.height * 0.30 / max(measured.height, 1) * 100
		// Zoom scales that size, but never so far that the number runs off the screen.
		let largest = min(size.width * 0.98 / max(measured.width, 1), size.height * 0.8 / max(measured.height, 1)) * 100
		let fontSize = max(8, floor(min(min(byWidth, byHeight) * settings.zoom, largest)))
		let font = CounterRenderer.makeFont(settings.font, weight: settings.weight, size: fontSize)

		renderer.configure(font: font, color: textColor, scale: backingScale)
		renderer.setCaption(settings.showCaption ? settings.mode.caption : nil, color: textColor, alignment: settings.captionAlignment)
		renderer.setSlots(slots)
		renderer.layout()
		renderer.update(scaled: value * pow(10, Double(precision)), roll: currentRoll(precision: precision))
		updateFrameRate()
	}

	private func layoutMessage() {
		let size = bounds.size
		let fontSize = max(11, size.width / 36)
		messageLayer.contentsScale = backingScale
		messageLayer.string = NSAttributedString(string: "Open Screen Saver Options to set your birthday.", attributes: [
			.font: NSFont.systemFont(ofSize: fontSize, weight: .light),
			.foregroundColor: NSColor.white.withAlphaComponent(0.8),
		])
		let height = ceil(fontSize * 2.6)
		messageLayer.frame = CGRect(x: size.width * 0.1, y: (size.height - height) / 2, width: size.width * 0.8, height: height)
	}

	private func updateDisplayScope() {
		guard !isPreview, settings.displays == .mainOnly, let screen = window?.screen else {
			renderer.container.opacity = 1
			return
		}
		renderer.container.opacity = screen == NSScreen.screens.first ? 1 : 0
	}

	/// Slowly drifts the number to protect OLED and mini-LED screens from burn-in. Runs in
	/// the render server, so it costs no CPU.
	private func addDriftAnimation() {
		renderer.container.removeAllAnimations()
		guard settings.burnInProtection, !isPreview, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
		let amplitude = min(bounds.width, bounds.height) * 0.03
		for (key, duration) in [("position.x", 71.0), ("position.y", 97.0)] {
			let drift = CABasicAnimation(keyPath: key)
			drift.fromValue = -amplitude
			drift.toValue = amplitude
			drift.isAdditive = true
			drift.duration = duration
			drift.autoreverses = true
			drift.repeatCount = .infinity
			drift.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
			renderer.container.add(drift, forKey: key)
		}
	}
}

extension RGBAColor {
	var cgColor: CGColor {
		CGColor(srgbRed: red, green: green, blue: blue, alpha: alpha)
	}

	init(cgColor: CGColor) {
		let c = cgColor.converted(to: CGColorSpace(name: CGColorSpace.sRGB)!, intent: .defaultIntent, options: nil)?.components ?? [1, 1, 1, 1]
		self.init(red: Double(c[0]), green: Double(c.count > 2 ? c[1] : c[0]), blue: Double(c.count > 2 ? c[2] : c[0]), alpha: Double(c.last ?? 1))
	}
}
