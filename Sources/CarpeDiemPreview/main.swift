import AppKit
import ScreenSaver

// Carpe Diem Preview: loads a built Carpe Diem.saver the same way macOS does and runs it in a window.
//
// swift run CarpeDiemPreview [path/to/Carpe Diem.saver] [options]
//   --birthday YYYY-MM-DD   save a birthday first (also --time HH:MM, --mode age|remaining|percent|days, --precision N)
//   --full-rate             ignore battery and Low Power Mode (with --birthday)
//   --no-odometer           snap digits instead of rolling (with --birthday)
//   --zoom 0.5…1.5, --caption-align left|center|right, --life YEARS (with --birthday)
//   --options-snapshot FILE.png   save a picture of the Options sheet, then quit
//   --hud                   show fps, render time and CPU on screen
//   --size WIDTHxHEIGHT     window size in points (default 1280x800)
//   --fullscreen            start in full screen
//   --measure SECONDS       print stats every second, then quit
//   --snapshot FILE.png     save a picture of the screen saver, then quit (--after SECONDS, default 2)

let arguments = Array(CommandLine.arguments.dropFirst())

@MainActor func option(_ name: String) -> String? {
	guard let i = arguments.firstIndex(of: name), i + 1 < arguments.count else { return nil }
	return arguments[i + 1]
}

@MainActor func flag(_ name: String) -> Bool { arguments.contains(name) }

let valueOptions: Set = ["--birthday", "--time", "--mode", "--precision", "--size", "--measure", "--snapshot", "--after", "--zoom", "--caption-align", "--life", "--options-snapshot"]
var positional: [String] = []
var index = 0
while index < arguments.count {
	if valueOptions.contains(arguments[index]) { index += 2; continue }
	if !arguments[index].hasPrefix("--") { positional.append(arguments[index]) }
	index += 1
}

let saverPath = positional.first ?? "build/Carpe Diem.saver"
if flag("--hud") { setenv("CARPE_DIEM_HUD", "1", 1) }
if option("--measure") != nil { setenv("CARPE_DIEM_STATS", "1", 1) }

guard let bundle = Bundle(path: saverPath), bundle.load() else {
	FileHandle.standardError.write(Data("Couldn't load \(saverPath). Run scripts/build.sh first.\n".utf8))
	exit(1)
}
guard let saverClass = bundle.principalClass as? ScreenSaverView.Type else {
	FileHandle.standardError.write(Data("\(saverPath) has no ScreenSaverView principal class.\n".utf8))
	exit(1)
}

// Optionally seed settings, in the same JSON format the saver stores.
if let birthday = option("--birthday") {
	let parts = birthday.split(separator: "-").compactMap { Int($0) }
	guard parts.count == 3 else { fatalError("--birthday must be YYYY-MM-DD") }
	var birth: [String: Any] = ["year": parts[0], "month": parts[1], "day": parts[2], "timeZoneIdentifier": TimeZone.current.identifier]
	if let time = option("--time") {
		let hm = time.split(separator: ":").compactMap { Int($0) }
		if hm.count == 2 { birth["hour"] = hm[0]; birth["minute"] = hm[1] }
	}
	var settings: [String: Any] = ["version": 1, "birth": birth]
	if let mode = option("--mode") { settings["mode"] = mode }
	if let precision = option("--precision").flatMap(Int.init) { settings["precision"] = precision }
	if flag("--full-rate") { settings["saveEnergyOnBattery"] = false }
	if let zoom = option("--zoom").flatMap(Double.init) { settings["zoom"] = zoom }
	if let align = option("--caption-align") { settings["captionAlignment"] = align }
	if let life = option("--life").flatMap(Int.init) { settings["lifeExpectancy"] = life }
	if flag("--no-odometer") { settings["odometer"] = false }
	let identifier = bundle.bundleIdentifier ?? "io.github.thisguybikash.carpediem"
	let defaults = ScreenSaverDefaults(forModuleWithName: identifier)
	defaults?.set(try! JSONSerialization.data(withJSONObject: settings), forKey: "Settings")
	defaults?.synchronize()
}

@MainActor
final class PreviewController: NSObject, NSApplicationDelegate, NSWindowDelegate {
	let saverClass: ScreenSaverView.Type
	var window: NSWindow!
	var saver: ScreenSaverView!

	init(saverClass: ScreenSaverView.Type) {
		self.saverClass = saverClass
	}

	func applicationDidFinishLaunching(_ notification: Notification) {
		let size = option("--size").map { $0.split(separator: "x").compactMap { Double($0) } } ?? []
		let frame = NSRect(x: 0, y: 0, width: size.first ?? 1280, height: size.count > 1 ? size[1] : 800)
		window = NSWindow(contentRect: frame, styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
		window.title = "Carpe Diem Preview"
		window.delegate = self
		window.backgroundColor = .black
		saver = saverClass.init(frame: frame, isPreview: false)
		saver.autoresizingMask = [.width, .height]
		window.contentView = saver
		window.center()
		window.makeKeyAndOrderFront(nil)
		NSApp.activate()
		saver.startAnimation()

		buildMenu()
		if flag("--fullscreen") { window.toggleFullScreen(nil) }

		if let seconds = option("--measure").flatMap(Double.init) {
			DispatchQueue.main.asyncAfter(deadline: .now() + seconds + 0.1) { NSApp.terminate(nil) }
		}
		if let path = option("--options-snapshot") {
			showOptions(nil)
			// Tall enough to show every section without scrolling.
			window.setContentSize(NSSize(width: max(window.frame.width, 600), height: 1400))
			window.attachedSheet?.setContentSize(NSSize(width: 480, height: 1320))
			DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [self] in
				if let sheet = window.attachedSheet, let view = sheet.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
					view.cacheDisplay(in: view.bounds, to: rep)
					try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
					print("Saved \(path)")
				}
				fflush(stdout)
				exit(0) // terminate() can stall while a sheet is open
			}
		}
		if let path = option("--snapshot") {
			let delay = option("--after").flatMap(Double.init) ?? 2
			DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [self] in
				snapshot(to: path)
				NSApp.terminate(nil)
			}
		}
	}

	func windowWillClose(_ notification: Notification) {
		saver.stopAnimation()
		NSApp.terminate(nil)
	}

	@objc func showOptions(_ sender: Any?) {
		guard let sheet = saver.configureSheet else { return }
		window.beginSheet(sheet)
	}

	private func buildMenu() {
		let main = NSMenu()
		let appItem = NSMenuItem()
		let appMenu = NSMenu()
		appMenu.addItem(withTitle: "Options…", action: #selector(showOptions(_:)), keyEquivalent: ",").target = self
		appMenu.addItem(.separator())
		appMenu.addItem(withTitle: "Quit Carpe Diem Preview", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
		appItem.submenu = appMenu
		main.addItem(appItem)
		let viewItem = NSMenuItem()
		let viewMenu = NSMenu(title: "View")
		viewMenu.addItem(withTitle: "Enter Full Screen", action: #selector(NSWindow.toggleFullScreen(_:)), keyEquivalent: "f").keyEquivalentModifierMask = [.command, .control]
		viewItem.submenu = viewMenu
		main.addItem(viewItem)
		NSApp.mainMenu = main
	}

	static func findScrollView(in view: NSView) -> NSScrollView? {
		if let scroll = view as? NSScrollView { return scroll }
		for subview in view.subviews { if let found = findScrollView(in: subview) { return found } }
		return nil
	}

	private func snapshot(to path: String) {
		guard let layer = saver.layer else { return }
		let scale = window.backingScaleFactor
		let size = saver.bounds.size
		guard let context = CGContext(
			data: nil, width: Int(size.width * scale), height: Int(size.height * scale), bitsPerComponent: 8, bytesPerRow: 0,
			space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
		) else { return }
		context.scaleBy(x: scale, y: scale)
		layer.render(in: context)
		guard let image = context.makeImage() else { return }
		let rep = NSBitmapImageRep(cgImage: image)
		try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
		print("Saved \(path)")
	}
}

let app = NSApplication.shared
app.setActivationPolicy(.regular)
let controller = PreviewController(saverClass: saverClass)
app.delegate = controller
app.run()
