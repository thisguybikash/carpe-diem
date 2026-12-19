import Foundation
import Testing
@testable import CarpeDiemCore

final class MemoryStore: KeyValueStore {
	var values: [String: Any] = [:]
	func object(forKey key: String) -> Any? { values[key] }
	func set(_ value: Any?, forKey key: String) { values[key] = value }
	func synchronize() -> Bool { true }
}

struct SettingsTests {
	@Test func roundTrips() {
		let store = SettingsStore(store: MemoryStore())
		var settings = Settings()
		settings.birth = BirthMoment(year: 2001, month: 5, day: 3, hour: 7, minute: 15, timeZoneIdentifier: "Asia/Kolkata")
		settings.mode = .percent
		settings.precision = 6
		settings.textColor = RGBAColor(red: 1, green: 0.5, blue: 0)
		store.save(settings)
		#expect(store.load() == settings)
	}

	@Test func missingKeysFallBackToDefaults() throws {
		let json = #"{"version":1,"mode":"days","somethingFromTheFuture":true}"#
		let settings = try JSONDecoder().decode(Settings.self, from: Data(json.utf8))
		#expect(settings.mode == .days)
		#expect(settings.precision == 9)
		#expect(settings.birth == nil)
	}

	@Test func clampsOutOfRangeValues() {
		var settings = Settings()
		settings.precision = 42
		settings.lifeExpectancy = 3
		#expect(settings.clamped().precision == 10)
		#expect(settings.clamped().lifeExpectancy == 30)
	}

	@Test func migratesMotivationSettings() {
		let legacy = MemoryStore()
		let kolkata = TimeZone(identifier: "Asia/Kolkata")!
		var calendar = Calendar(identifier: .gregorian)
		calendar.timeZone = kolkata
		let midnight = calendar.date(from: DateComponents(year: 2001, month: 5, day: 3))!
		legacy.values["Birthday"] = midnight.timeIntervalSince1970
		legacy.values["MotivationLevel"] = UInt(1)

		let own = MemoryStore()
		let migrated = SettingsStore(store: own, legacy: legacy).load()
		#expect(migrated.birth != nil)
		#expect(migrated.birth?.timeZoneIdentifier == TimeZone.current.identifier)
		#expect(migrated.birth?.knowsTime == false)
		#expect(migrated.precision == 8)
		#expect(own.values[SettingsStore.key] != nil) // saved, so migration runs once
	}

	@Test func migrationReadsTheDateInTheGivenTimeZone() {
		let legacy = MemoryStore()
		let kolkata = TimeZone(identifier: "Asia/Kolkata")!
		var calendar = Calendar(identifier: .gregorian)
		calendar.timeZone = kolkata
		legacy.values["Birthday"] = calendar.date(from: DateComponents(year: 2001, month: 5, day: 3))!.timeIntervalSince1970
		let settings = LegacyMigration.settings(from: legacy, timeZone: kolkata)
		#expect(settings?.birth == BirthMoment(year: 2001, month: 5, day: 3, timeZoneIdentifier: "Asia/Kolkata"))
		#expect(settings?.precision == 9) // Motivation defaulted to Terrifying
	}

	@Test func nothingToMigrate() {
		#expect(LegacyMigration.settings(from: MemoryStore()) == nil)
		#expect(SettingsStore(store: MemoryStore(), legacy: MemoryStore()).load() == Settings())
	}

	@Test func intensityPresets() {
		#expect(Intensity(precision: 9) == .terrifying)
		#expect(Intensity(precision: 4) == .custom)
	}
}

struct MotivationParityTests {
	@Test func defaultsMatchMotivation() {
		let settings = Settings()
		#expect(settings.odometer == false)          // digits snap, no rolling
		#expect(settings.burnInProtection == false)  // number stays centered
		#expect(settings.precision == 9)             // Terrifying, Motivation's default
		#expect(settings.mode == .age)
	}
}

struct AppearanceSettingsTests {
	@Test func zoomAndAlignmentDefaultsAndClamping() throws {
		var settings = Settings()
		#expect(settings.zoom == 1)
		#expect(settings.captionAlignment == .center)
		settings.zoom = 9
		#expect(settings.clamped().zoom == 1.5)
		settings.zoom = 0.1
		#expect(settings.clamped().zoom == 0.5)
	}

	@Test func olderSettingsWithoutTheNewKeysStillLoad() throws {
		let json = #"{"version":1,"mode":"percent","showCaption":true}"#
		let settings = try JSONDecoder().decode(Settings.self, from: Data(json.utf8))
		#expect(settings.zoom == 1)
		#expect(settings.captionAlignment == .center)
	}
}

struct RenameCarryOverTests {
	@Test func copiesSettingsSavedUnderThePreviousName() {
		var saved = Settings()
		saved.birth = BirthMoment(year: 2001, month: 5, day: 3, timeZoneIdentifier: "Asia/Kolkata")
		saved.mode = .percentRemaining
		saved.zoom = 0.8
		let previous = MemoryStore()
		SettingsStore(store: previous).save(saved)

		let own = MemoryStore()
		let motivation = MemoryStore()
		motivation.values["Birthday"] = 0.0 // would migrate 1970 if consulted first
		let loaded = SettingsStore(store: own, previous: previous, legacy: motivation).load()
		#expect(loaded == saved)
		#expect(own.values[SettingsStore.key] != nil) // copied, so this happens once
	}

	@Test func ownSettingsWinOverThePreviousName() {
		var mine = Settings()
		mine.mode = .days
		let own = MemoryStore()
		SettingsStore(store: own).save(mine)
		let previous = MemoryStore()
		SettingsStore(store: previous).save(Settings())
		#expect(SettingsStore(store: own, previous: previous).load().mode == .days)
	}
}
