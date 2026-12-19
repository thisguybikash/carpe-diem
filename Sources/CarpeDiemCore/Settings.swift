import Foundation

public enum DisplayMode: String, Codable, CaseIterable, Sendable {
	case age, remaining, percent, percentRemaining, days

	public var title: String {
		switch self {
		case .age: "Age"
		case .remaining: "Time remaining"
		case .percent: "Percent of life lived"
		case .percentRemaining: "Percent of life remaining"
		case .days: "Days alive"
		}
	}

	public var caption: String {
		switch self {
		case .age: "YEARS LIVED"
		case .remaining: "YEARS REMAINING"
		case .percent: "OF LIFE LIVED"
		case .percentRemaining: "OF LIFE REMAINING"
		case .days: "DAYS ALIVE"
		}
	}

	public var usesLifeExpectancy: Bool { self == .remaining || self == .percent || self == .percentRemaining }

	public var showsPercentSign: Bool { self == .percent || self == .percentRemaining }
}

/// Where the caption sits under the counter: lined up with its left edge, centered, or
/// lined up with its right edge.
public enum CaptionAlignment: String, Codable, CaseIterable, Sendable {
	case left, center, right

	public var title: String { rawValue.capitalized }
}

/// Named precision presets, kept from Motivation's "Motivation Level".
public enum Intensity: String, CaseIterable, Sendable {
	case light, moderate, terrifying, custom

	public var title: String { rawValue.capitalized }

	public var precision: Int? {
		switch self {
		case .light: 7
		case .moderate: 8
		case .terrifying: 9
		case .custom: nil
		}
	}

	public init(precision: Int) {
		self = Intensity.allCases.first { $0.precision == precision } ?? .custom
	}
}

public enum FontChoice: String, Codable, CaseIterable, Sendable {
	case sfPro, sfMono, newYork

	public var title: String {
		switch self {
		case .sfPro: "SF Pro"
		case .sfMono: "SF Mono"
		case .newYork: "New York"
		}
	}
}

public enum WeightChoice: String, Codable, CaseIterable, Sendable {
	case ultralight, thin, light, regular, medium, bold

	public var title: String { rawValue.capitalized }
}

public enum BackgroundStyle: String, Codable, CaseIterable, Sendable {
	case black, gradient, solid

	public var title: String {
		switch self {
		case .black: "True black"
		case .gradient: "Dark gradient"
		case .solid: "Solid color"
		}
	}
}

public enum DisplayScope: String, Codable, CaseIterable, Sendable {
	case all, mainOnly

	public var title: String {
		switch self {
		case .all: "All displays"
		case .mainOnly: "Main display only"
		}
	}
}

public struct RGBAColor: Codable, Equatable, Sendable {
	public var red, green, blue, alpha: Double

	public init(red: Double, green: Double, blue: Double, alpha: Double = 1) {
		self.red = red
		self.green = green
		self.blue = blue
		self.alpha = alpha
	}

	public static let white = RGBAColor(red: 1, green: 1, blue: 1)
	public static let midnight = RGBAColor(red: 0.04, green: 0.05, blue: 0.09)
}

/// Everything the user can configure. Stored as one JSON blob, so new fields can be added
/// without breaking older saved settings: missing keys fall back to the defaults below.
public struct Settings: Codable, Equatable, Sendable {
	public static let currentVersion = 1
	public static let precisionRange = 2...10
	public static let lifeExpectancyRange = 30...120
	/// Zoom applied to the counter and caption, as a share of the size that fills the screen.
	public static let zoomRange = 0.5...1.5

	public var version = Settings.currentVersion
	public var birth: BirthMoment?
	public var leapDayPolicy: LeapDayPolicy = .march1
	public var mode: DisplayMode = .age
	public var precision = 9
	public var lifeExpectancy = 80
	public var font: FontChoice = .sfPro
	public var weight: WeightChoice = .thin
	public var textColor: RGBAColor = .white
	public var useAccentColor = false
	public var background: BackgroundStyle = .black
	public var backgroundColor: RGBAColor = .midnight
	public var showCaption = true
	public var captionAlignment: CaptionAlignment = .center
	public var zoom = 1.0
	// Off by default: digits snap to each new value, like Motivation.
	public var odometer = false
	// Off by default, so the number stays fixed in the center like Motivation.
	public var burnInProtection = false
	public var displays: DisplayScope = .all
	public var saveEnergyOnBattery = true

	public init() {}

	public var intensity: Intensity { Intensity(precision: precision) }

	/// Returns a copy with out-of-range values pulled back into range.
	public func clamped() -> Settings {
		var s = self
		s.precision = min(max(s.precision, Self.precisionRange.lowerBound), Self.precisionRange.upperBound)
		s.lifeExpectancy = min(max(s.lifeExpectancy, Self.lifeExpectancyRange.lowerBound), Self.lifeExpectancyRange.upperBound)
		s.zoom = s.zoom.isFinite ? min(max(s.zoom, Self.zoomRange.lowerBound), Self.zoomRange.upperBound) : 1
		return s
	}

	private enum CodingKeys: String, CodingKey {
		case version, birth, leapDayPolicy, mode, precision, lifeExpectancy, font, weight, textColor,
			useAccentColor, background, backgroundColor, showCaption, captionAlignment, zoom, odometer, burnInProtection,
			displays, saveEnergyOnBattery
	}

	public init(from decoder: Decoder) throws {
		let c = try decoder.container(keyedBy: CodingKeys.self)
		let d = Settings()
		func value<T: Decodable>(_ key: CodingKeys, _ fallback: T) -> T {
			(try? c.decodeIfPresent(T.self, forKey: key)) ?? fallback
		}
		version = value(.version, d.version)
		birth = try? c.decodeIfPresent(BirthMoment.self, forKey: .birth)
		leapDayPolicy = value(.leapDayPolicy, d.leapDayPolicy)
		mode = value(.mode, d.mode)
		precision = value(.precision, d.precision)
		lifeExpectancy = value(.lifeExpectancy, d.lifeExpectancy)
		font = value(.font, d.font)
		weight = value(.weight, d.weight)
		textColor = value(.textColor, d.textColor)
		useAccentColor = value(.useAccentColor, d.useAccentColor)
		background = value(.background, d.background)
		backgroundColor = value(.backgroundColor, d.backgroundColor)
		showCaption = value(.showCaption, d.showCaption)
		captionAlignment = value(.captionAlignment, d.captionAlignment)
		zoom = value(.zoom, d.zoom)
		odometer = value(.odometer, d.odometer)
		burnInProtection = value(.burnInProtection, d.burnInProtection)
		displays = value(.displays, d.displays)
		saveEnergyOnBattery = value(.saveEnergyOnBattery, d.saveEnergyOnBattery)
	}
}

/// Minimal key-value storage, so settings can be tested without ScreenSaverDefaults.
public protocol KeyValueStore: AnyObject {
	func object(forKey key: String) -> Any?
	func set(_ value: Any?, forKey key: String)
	@discardableResult func synchronize() -> Bool
}

extension UserDefaults: KeyValueStore {}

public final class SettingsStore {
	public static let key = "Settings"

	private let store: KeyValueStore
	private let previous: KeyValueStore?
	private let legacy: KeyValueStore?

	/// - Parameters:
	///   - store: Carpe Diem's own defaults.
	///   - previous: defaults saved by pre-release builds named Carpe, copied over once.
	///   - legacy: Motivation's old defaults, read once to migrate.
	public init(store: KeyValueStore, previous: KeyValueStore? = nil, legacy: KeyValueStore? = nil) {
		self.store = store
		self.previous = previous
		self.legacy = legacy
	}

	public func load() -> Settings {
		if let data = store.object(forKey: Self.key) as? Data,
		   let settings = try? JSONDecoder().decode(Settings.self, from: data) {
			return settings.clamped()
		}
		if let data = previous?.object(forKey: Self.key) as? Data,
		   let settings = try? JSONDecoder().decode(Settings.self, from: data) {
			save(settings)
			return settings.clamped()
		}
		if let legacy, let migrated = LegacyMigration.settings(from: legacy) {
			save(migrated)
			return migrated
		}
		return Settings()
	}

	public func save(_ settings: Settings) {
		guard let data = try? JSONEncoder().encode(settings.clamped()) else { return }
		store.set(data, forKey: Self.key)
		store.synchronize()
	}
}

/// Reads settings saved by Motivation 0.2.x.
public enum LegacyMigration {
	/// Motivation's module name, including its original typo.
	public static let moduleName = "com.samsoffes.motiviation"

	/// Motivation stored the birthday as seconds since 1970 for local midnight, and a level of
	/// 0, 1 or 2 for 7, 8 or 9 decimals. Returns nil when there's nothing to migrate.
	public static func settings(from legacy: KeyValueStore, timeZone: TimeZone = .current) -> Settings? {
		guard let timestamp = (legacy.object(forKey: "Birthday") as? NSNumber)?.doubleValue else { return nil }
		var settings = Settings()
		settings.birth = BirthMoment(date: Date(timeIntervalSince1970: timestamp), timeZone: timeZone, includeTime: false)
		if let level = (legacy.object(forKey: "MotivationLevel") as? NSNumber)?.intValue, (0...2).contains(level) {
			settings.precision = 7 + level
		}
		return settings
	}
}
