import AppKit
import CarpeDiemCore
import SwiftUI

/// The Options… sheet shown from System Settings → Screen Saver.
@MainActor
final class OptionsWindowController: NSWindowController {
	private let model = OptionsModel()
	private let onSave: (CarpeDiemCore.Settings) -> Void

	init(onSave: @escaping (CarpeDiemCore.Settings) -> Void) {
		self.onSave = onSave
		let window = NSWindow(
			contentRect: NSRect(x: 0, y: 0, width: 480, height: 640),
			styleMask: [.titled],
			backing: .buffered,
			defer: true
		)
		window.title = "Carpe Diem"
		super.init(window: window)
		let view = OptionsView(model: model, save: { [weak self] in self?.finish(save: true) }, cancel: { [weak self] in self?.finish(save: false) })
		window.contentViewController = NSHostingController(rootView: view)
		window.setContentSize(NSSize(width: 480, height: 640))
	}

	required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

	func load(_ settings: CarpeDiemCore.Settings) {
		model.settings = settings
	}

	private func finish(save: Bool) {
		if save { onSave(model.settings.clamped()) }
		guard let window else { return }
		// System Settings hosts the sheet in another process, where sheetParent is often nil.
		// Just hiding the window would leave macOS thinking the sheet is still open, and the
		// Options button would do nothing the next time. End the sheet session either way.
		if let parent = window.sheetParent {
			parent.endSheet(window)
		} else {
			endSheetThroughApp(window)
		}
		window.orderOut(nil)
	}
}

/// NSApplication.endSheet is deprecated in favor of NSWindow.endSheet, but it's the only call
/// that closes the sheet when System Settings gives us no parent window. It's called by name
/// so the deprecation warning doesn't show up in every build.
@MainActor
private func endSheetThroughApp(_ window: NSWindow) {
	_ = NSApplication.shared.perform(NSSelectorFromString("endSheet:"), with: window)
}

@MainActor
@Observable
final class OptionsModel {
	var settings = CarpeDiemCore.Settings()

	/// Every known zone, plus the selected one if macOS reports it under an older alias
	/// (for example Asia/Calcutta), so the picker never shows up blank.
	var timeZones: [String] {
		let known = TimeZone.knownTimeZoneIdentifiers
		let selected = timeZoneIdentifier
		return (known.contains(selected) ? known : known + [selected]).sorted()
	}

	var timeZone: TimeZone { settings.birth?.timeZone ?? .current }

	var hasBirthday: Bool { settings.birth != nil }

	/// The birth instant, edited in the birth time zone.
	var birthDate: Date {
		get {
			settings.birth?.date ?? BirthMoment(year: 2000, month: 1, day: 1).date ?? Date()
		}
		set {
			settings.birth = BirthMoment(date: newValue, timeZone: timeZone, includeTime: knowsTime)
		}
	}

	var knowsTime: Bool {
		get { settings.birth?.knowsTime ?? false }
		set {
			guard var birth = settings.birth else {
				settings.birth = BirthMoment(date: birthDate, timeZone: timeZone, includeTime: newValue)
				return
			}
			birth.hour = newValue ? (birth.hour ?? 12) : nil
			birth.minute = newValue ? (birth.minute ?? 0) : nil
			settings.birth = birth
		}
	}

	var timeZoneIdentifier: String {
		get { timeZone.identifier }
		set {
			// Keep the same wall-clock date and time, just in a different zone.
			var birth = settings.birth ?? BirthMoment(year: 2000, month: 1, day: 1)
			birth.timeZoneIdentifier = newValue
			settings.birth = birth
		}
	}

	var intensity: Intensity {
		get { settings.intensity }
		set { if let p = newValue.precision { settings.precision = p } else if settings.intensity != .custom { settings.precision = 6 } }
	}

	var precision: Double {
		get { Double(settings.precision) }
		set { settings.precision = Int(newValue.rounded()) }
	}

	var textColor: CGColor {
		get { settings.textColor.cgColor }
		set { settings.textColor = RGBAColor(cgColor: newValue) }
	}

	var backgroundColor: CGColor {
		get { settings.backgroundColor.cgColor }
		set { settings.backgroundColor = RGBAColor(cgColor: newValue) }
	}

	var isBornOnLeapDay: Bool { settings.birth?.month == 2 && settings.birth?.day == 29 }
}

struct OptionsView: View {
	@Bindable var model: OptionsModel
	let save: () -> Void
	let cancel: () -> Void

	var body: some View {
		VStack(spacing: 0) {
			header
			Form {
				birthSection
				displaySection
				appearanceSection
				behaviorSection
			}
			.formStyle(.grouped)
			footer
		}
		.frame(width: 480)
		.frame(minHeight: 640, maxHeight: .infinity)
	}

	private var header: some View {
		VStack(spacing: 2) {
			Text("CARPE DIEM")
				.font(.system(size: 22, weight: .thin))
				.kerning(8)
			Text("Seize the day.")
				.font(.callout)
				.foregroundStyle(.secondary)
		}
		.padding(.top, 18)
		.padding(.bottom, 6)
	}

	private var birthSection: some View {
		Section("Your birthday") {
			DatePicker("Date", selection: $model.birthDate, displayedComponents: .date)
				.environment(\.timeZone, model.timeZone)
			Toggle("I know my birth time", isOn: $model.knowsTime)
			if model.knowsTime {
				DatePicker("Time", selection: $model.birthDate, displayedComponents: .hourAndMinute)
					.environment(\.timeZone, model.timeZone)
			}
			Picker("Time zone", selection: $model.timeZoneIdentifier) {
				ForEach(model.timeZones, id: \.self) { Text($0.replacingOccurrences(of: "_", with: " ")).tag($0) }
			}
			if model.isBornOnLeapDay {
				Picker("Birthday in non-leap years", selection: $model.settings.leapDayPolicy) {
					Text("February 28").tag(LeapDayPolicy.february28)
					Text("March 1").tag(LeapDayPolicy.march1)
				}
			}
		}
	}

	private var displaySection: some View {
		Section("Show") {
			Picker("Counter", selection: $model.settings.mode) {
				ForEach(DisplayMode.allCases, id: \.self) { Text($0.title).tag($0) }
			}
			if model.settings.mode.usesLifeExpectancy {
				// The value sits right next to the stepper arrows, not against the label.
				LabeledContent("Life expectancy") {
					HStack(spacing: 6) {
						Text("\(model.settings.lifeExpectancy) years").monospacedDigit().foregroundStyle(.primary)
						Stepper("Life expectancy", value: $model.settings.lifeExpectancy, in: CarpeDiemCore.Settings.lifeExpectancyRange)
							.labelsHidden()
					}
				}
			}
			Picker("Intensity", selection: $model.intensity) {
				ForEach(Intensity.allCases, id: \.self) { Text($0.title).tag($0) }
			}
			.pickerStyle(.segmented)
			HStack {
				Text("Decimals")
				Slider(value: $model.precision, in: Double(CarpeDiemCore.Settings.precisionRange.lowerBound)...Double(CarpeDiemCore.Settings.precisionRange.upperBound), step: 1)
				Text("\(model.settings.precision)").monospacedDigit().frame(width: 24, alignment: .trailing)
			}
			Toggle("Show caption", isOn: $model.settings.showCaption)
		}
	}

	private var appearanceSection: some View {
		Section("Appearance") {
			Picker("Font", selection: $model.settings.font) {
				ForEach(FontChoice.allCases, id: \.self) { Text($0.title).tag($0) }
			}
			Picker("Weight", selection: $model.settings.weight) {
				ForEach(WeightChoice.allCases, id: \.self) { Text($0.title).tag($0) }
			}
			LabeledContent("Size") {
				HStack(spacing: 8) {
					Image(systemName: "textformat.size.smaller").foregroundStyle(.secondary)
					Slider(value: $model.settings.zoom, in: CarpeDiemCore.Settings.zoomRange)
						.frame(width: 170)
					Image(systemName: "textformat.size.larger").foregroundStyle(.secondary)
					Text("\(Int((model.settings.zoom * 100).rounded()))%")
						.monospacedDigit()
						.foregroundStyle(.primary)
						.frame(width: 44, alignment: .trailing)
				}
			}
			if model.settings.showCaption {
				Picker("Caption alignment", selection: $model.settings.captionAlignment) {
					ForEach(CaptionAlignment.allCases, id: \.self) { Text($0.title).tag($0) }
				}
				.pickerStyle(.segmented)
			}
			Toggle("Use accent color", isOn: $model.settings.useAccentColor)
			if !model.settings.useAccentColor {
				ColorPicker("Text color", selection: $model.textColor, supportsOpacity: false)
			}
			Picker("Background", selection: $model.settings.background) {
				ForEach(BackgroundStyle.allCases, id: \.self) { Text($0.title).tag($0) }
			}
			if model.settings.background != .black {
				ColorPicker("Background color", selection: $model.backgroundColor, supportsOpacity: false)
			}
		}
	}

	private var behaviorSection: some View {
		Section("Behavior") {
			Toggle("Roll digits like an odometer (instead of ticking)", isOn: $model.settings.odometer)
			Toggle("Drift slowly to prevent burn-in", isOn: $model.settings.burnInProtection)
			Toggle("Save energy on battery", isOn: $model.settings.saveEnergyOnBattery)
			Picker("Displays", selection: $model.settings.displays) {
				ForEach(DisplayScope.allCases, id: \.self) { Text($0.title).tag($0) }
			}
		}
	}

	private var footer: some View {
		HStack {
			Text(versionText).font(.caption).foregroundStyle(.tertiary)
			Spacer()
			Button("Cancel", action: cancel).keyboardShortcut(.cancelAction)
			Button("Save", action: save).keyboardShortcut(.defaultAction)
		}
		.padding(16)
	}

	private var versionText: String {
		let version = Bundle(for: OptionsWindowController.self).infoDictionary?["CFBundleShortVersionString"] as? String ?? "dev"
		return "Version \(version)"
	}
}
