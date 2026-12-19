import Foundation
import Testing
@testable import CarpeDiemCore

struct AgeClockTests {
	let utc = TimeZone(identifier: "UTC")!

	func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 0, _ min: Int = 0, _ s: Int = 0, tz: String = "UTC") -> Date {
		var calendar = Calendar(identifier: .gregorian)
		calendar.timeZone = TimeZone(identifier: tz)!
		return calendar.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min, second: s))!
	}

	@Test func zeroAtBirthAndWholeOnBirthdays() {
		var clock = AgeClock(birth: BirthMoment(year: 2001, month: 5, day: 3, timeZoneIdentifier: "UTC"))!
		#expect(clock.years(at: date(2001, 5, 3)) == 0)
		#expect(clock.years(at: date(2002, 5, 3)) == 1)
		#expect(clock.years(at: date(2026, 5, 3)) == 25)
	}

	@Test func halfwayThroughAYear() {
		var clock = AgeClock(birth: BirthMoment(year: 2001, month: 1, day: 1, timeZoneIdentifier: "UTC"))!
		// 2026 has 365 days, so noon on day 183 (July 2) is exactly halfway.
		let age = clock.years(at: date(2026, 7, 2, 12))
		#expect(abs(age - 25.5) < 1e-12)
	}

	@Test func birthTimeIsRespected() {
		var clock = AgeClock(birth: BirthMoment(year: 2001, month: 5, day: 3, hour: 18, minute: 30, timeZoneIdentifier: "UTC"))!
		#expect(clock.years(at: date(2026, 5, 3, 18, 29)) < 25)
		#expect(clock.years(at: date(2026, 5, 3, 18, 30)) == 25)
	}

	@Test func birthdaysFollowTheBirthTimeZone() {
		// Born at midnight in Kolkata, which is 18:30 UTC the day before.
		var clock = AgeClock(birth: BirthMoment(year: 2001, month: 5, day: 3, timeZoneIdentifier: "Asia/Kolkata"))!
		#expect(clock.years(at: date(2026, 5, 2, 18, 30)) == 25)
	}

	@Test func leapDayBirthdays() {
		let birth = BirthMoment(year: 2000, month: 2, day: 29, timeZoneIdentifier: "UTC")
		let march = AgeClock(birth: birth, leapDayPolicy: .march1)!
		let feb = AgeClock(birth: birth, leapDayPolicy: .february28)!
		#expect(march.birthday(1) == date(2001, 3, 1))
		#expect(feb.birthday(1) == date(2001, 2, 28))
		#expect(march.birthday(4) == date(2004, 2, 29))
	}

	@Test func increasesSmoothlyAcrossDSTAndBirthdays() {
		var clock = AgeClock(birth: BirthMoment(year: 1990, month: 3, day: 10, hour: 2, minute: 30, timeZoneIdentifier: "America/New_York"))!
		// Step one minute at a time through March 2026, which has both a DST change and a birthday.
		var t = date(2026, 3, 1, tz: "America/New_York")
		var previous = clock.years(at: t)
		let end = date(2026, 3, 20, tz: "America/New_York")
		while t < end {
			t += 60
			let age = clock.years(at: t)
			#expect(age > previous)
			#expect(age - previous < 1e-5) // a minute is ~1.9e-6 years: no jumps
			previous = age
		}
	}

	@Test func beforeBirthIsNegative() {
		var clock = AgeClock(birth: BirthMoment(year: 2030, month: 1, day: 1, timeZoneIdentifier: "UTC"))!
		#expect(clock.years(at: date(2029, 1, 1)) < 0)
	}

	@Test func daysAlive() {
		let clock = AgeClock(birth: BirthMoment(year: 2026, month: 1, day: 1, timeZoneIdentifier: "UTC"))!
		#expect(clock.days(at: date(2026, 1, 11, 12)) == 10.5)
	}
}
