import AppKit
import CarpeDiemCore
import IOKit.ps
import ScreenSaver

enum CarpeDiem {
	static let fallbackBundleIdentifier = "io.github.thisguybikash.carpediem"
	/// The ID used while the screen saver was called Carpe, before 1.0.
	static let previousBundleIdentifier = "io.github.thisguybikash.carpe"
	static var bundleIdentifier: String {
		Bundle(for: CarpeDiemView.self).bundleIdentifier ?? fallbackBundleIdentifier
	}
	static var settingsChanged: Notification.Name { .init(bundleIdentifier + ".settingsChanged") }

	static func makeSettingsStore() -> SettingsStore {
		let own: KeyValueStore = ScreenSaverDefaults(forModuleWithName: bundleIdentifier) ?? UserDefaults.standard
		let previous = ScreenSaverDefaults(forModuleWithName: previousBundleIdentifier)
		let legacy = ScreenSaverDefaults(forModuleWithName: LegacyMigration.moduleName)
		return SettingsStore(store: own, previous: previous, legacy: legacy)
	}
}

enum Power {
	/// True in Low Power Mode or when running on battery.
	static var isConstrained: Bool {
		ProcessInfo.processInfo.isLowPowerModeEnabled || isOnBattery
	}

	static var isOnBattery: Bool {
		guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
		      let type = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue()
		else { return false }
		return (type as String) == kIOPSBatteryPowerValue
	}
}

/// Works around `legacyScreenSaver` behavior on macOS 14 and later.
///
/// macOS often keeps the host process alive after the screen saver is dismissed and creates
/// new views on the next run without tearing down the old ones, which keep animating. We
/// stop every view when the system says the screen saver is stopping, stop orphaned views
/// when a new one starts and, as a last resort, quit the host once nothing is left to show.
@MainActor
enum Lifecycle {
	private final class WeakView {
		weak var view: CarpeDiemView?
		init(_ view: CarpeDiemView) { self.view = view }
	}

	private static var views: [WeakView] = []
	private static var observing = false
	private static var generation = 0

	static func didStart(_ view: CarpeDiemView) {
		installObserver()
		generation += 1
		views.removeAll { $0.view == nil || $0.view === view }
		for other in views.compactMap(\.view) where !other.isPreview && other.window == nil {
			other.stopRendering()
		}
		views.append(WeakView(view))
	}

	static func didStop(_ view: CarpeDiemView) {
		views.removeAll { $0.view == nil || $0.view === view }
	}

	private static func installObserver() {
		guard !observing else { return }
		observing = true
		DistributedNotificationCenter.default().addObserver(
			forName: .init("com.apple.screensaver.willstop"), object: nil, queue: .main
		) { _ in
			MainActor.assumeIsolated { screenSaverWillStop() }
		}
	}

	private static func screenSaverWillStop() {
		let live = views.compactMap(\.view)
		for view in live where !view.isPreview { view.stopRendering() }

		let isHost = Bundle.main.bundleIdentifier?.hasPrefix("com.apple.ScreenSaver.Engine.legacyScreenSaver") ?? false
		guard isHost, !live.contains(where: \.isPreview) else { return }
		let stoppedGeneration = generation
		DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
			MainActor.assumeIsolated {
				// Only quit if the screen saver didn't start again meanwhile.
				let stillIdle = generation == stoppedGeneration && !views.contains { $0.view?.isPreview == true }
				if stillIdle { exit(0) }
			}
		}
	}
}

/// Optional on-screen stats, enabled with the CARPE_DIEM_HUD=1 environment variable. CARPE_DIEM_STATS=1
/// prints the same numbers once a second, for the Preview app's --measure mode.
@MainActor
final class StatsMeter {
	let layer = CATextLayer()
	let showsHUD: Bool
	let printsStats: Bool

	private var frames = 0
	private var renderTime: CFTimeInterval = 0
	private var windowStart = CACurrentMediaTime()
	private var cpuStart = StatsMeter.cpuTime()

	init(scale: CGFloat) {
		let env = ProcessInfo.processInfo.environment
		showsHUD = env["CARPE_DIEM_HUD"] == "1"
		printsStats = env["CARPE_DIEM_STATS"] == "1"
		layer.fontSize = 12
		layer.font = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
		layer.foregroundColor = CGColor(gray: 1, alpha: 0.6)
		layer.contentsScale = scale
		layer.isHidden = !showsHUD
	}

	var isEnabled: Bool { showsHUD || printsStats }

	func record(renderDuration: CFTimeInterval) {
		frames += 1
		renderTime += renderDuration
		let now = CACurrentMediaTime()
		let elapsed = now - windowStart
		guard elapsed >= 1 else { return }
		let cpu = Self.cpuTime()
		let fps = Double(frames) / elapsed
		let ms = renderTime / Double(max(frames, 1)) * 1000
		let cpuPercent = (cpu - cpuStart) / elapsed * 100
		let text = String(format: "fps %.0f  render %.3f ms  cpu %.1f%%", fps, ms, cpuPercent)
		if showsHUD { layer.string = text }
		if printsStats { print("CARPE_DIEM_STATS fps=\(String(format: "%.1f", fps)) render_ms=\(String(format: "%.4f", ms)) cpu=\(String(format: "%.2f", cpuPercent))"); fflush(stdout) }
		frames = 0
		renderTime = 0
		windowStart = now
		cpuStart = cpu
	}

	/// User + system CPU seconds used by this process.
	static func cpuTime() -> Double {
		var usage = rusage()
		getrusage(RUSAGE_SELF, &usage)
		func seconds(_ t: timeval) -> Double { Double(t.tv_sec) + Double(t.tv_usec) / 1_000_000 }
		return seconds(usage.ru_utime) + seconds(usage.ru_stime)
	}
}
