import Foundation
import Testing
@testable import CarpeDiemCore

struct CounterTests {
	@Test func truncatesInsteadOfRounding() {
		let counter = Counter(mode: .age, lifeExpectancy: 80, precision: 3)
		#expect(counter.text(for: 25.9999) == "25.999")
		#expect(counter.text(for: 0.0004) == "0.000")
	}

	@Test func percentAndGrouping() {
		#expect(Counter(mode: .percent, lifeExpectancy: 80, precision: 2).text(for: 32.239) == "32.23%")
		#expect(Counter(mode: .days, lifeExpectancy: 80, precision: 1).text(for: 9361.47) == "9,361.4")
		#expect(Counter(mode: .days, lifeExpectancy: 80, precision: 1).text(for: 9361.47, decimalSeparator: ",", groupingSeparator: ".") == "9.361,4")
	}

	@Test func slotsLayout() {
		let counter = Counter(mode: .age, lifeExpectancy: 80, precision: 2)
		#expect(counter.slots(integerDigits: 2, precision: 2) == [
			.digit(place: 3), .digit(place: 2), .decimalSeparator, .digit(place: 1), .digit(place: 0),
		])
	}

	@Test func precisionIsReducedOnlyWhenADoubleCannotHoldIt() {
		let counter = Counter(mode: .days, lifeExpectancy: 80, precision: 10)
		#expect(counter.precision(for: 25) == 10)
		#expect(counter.precision(for: 9_500) == 10)
		#expect(counter.precision(for: 2_000_000) == 9)
	}

	@Test func snappedDigits() {
		// 12.34 with 2 decimals → scaled 1234
		#expect(Counter.offset(place: 0, scaled: 1234.7, roll: 0) == 4)
		#expect(Counter.offset(place: 3, scaled: 1234.7, roll: 0) == 1)
	}

	@Test func odometerCarriesLikeARealOne() {
		// Continuous roll: last digit scrolls with the fractional part.
		#expect(abs(Counter.offset(place: 0, scaled: 1239.25, roll: 1) - 9.25) < 1e-9)
		// The tens digit only moves while the units digit is rolling from 9 to 0.
		#expect(abs(Counter.offset(place: 1, scaled: 1239.25, roll: 1) - 3.25) < 1e-9)
		#expect(Counter.offset(place: 1, scaled: 1238.25, roll: 1) == 3)
		// Hundreds wait for both lower digits to be at 9.
		#expect(Counter.offset(place: 2, scaled: 1239.25, roll: 1) == 2)
		#expect(abs(Counter.offset(place: 2, scaled: 1299.5, roll: 1) - 2.5) < 1e-9)
	}

	@Test func easedRollHoldsStillMostOfTheTick() {
		#expect(Counter.offset(place: 0, scaled: 1234.5, roll: 0.2) == 4)
		#expect(abs(Counter.offset(place: 0, scaled: 1234.9, roll: 0.2) - 4.5) < 1e-9)
		let nearEnd = Counter.offset(place: 0, scaled: 1234.999, roll: 0.2)
		#expect(nearEnd > 4.99 && nearEnd < 5)
	}

	@Test func rollFraction() {
		#expect(Counter.rollFraction(ticksPerSecond: 31.7, duration: 0.2) == 1)
		#expect(abs(Counter.rollFraction(ticksPerSecond: 0.316, duration: 0.2) - 0.0632) < 1e-9)
	}

	@Test func terrifyingTicksAbout32TimesASecond() {
		let counter = Counter(mode: .age, lifeExpectancy: 80, precision: 9)
		#expect(abs(counter.ticksPerSecond(precision: 9) - 31.69) < 0.01)
	}
}

struct PercentRemainingTests {
	@Test func percentRemainingMirrorsPercentLived() {
		var clock = AgeClock(birth: BirthMoment(year: 2006, month: 1, day: 1, timeZoneIdentifier: "UTC"))!
		var calendar = Calendar(identifier: .gregorian)
		calendar.timeZone = TimeZone(identifier: "UTC")!
		let now = calendar.date(from: DateComponents(year: 2026, month: 1, day: 1))! // exactly 20
		let lived = Counter(mode: .percent, lifeExpectancy: 80, precision: 4)
		let remaining = Counter(mode: .percentRemaining, lifeExpectancy: 80, precision: 4)
		#expect(lived.value(clock: &clock, at: now) == 25)
		#expect(remaining.value(clock: &clock, at: now) == 75)
		#expect(remaining.text(for: 75) == "75.0000%")
	}

	@Test func percentRemainingNeverGoesNegative() {
		var clock = AgeClock(birth: BirthMoment(year: 1900, month: 1, day: 1, timeZoneIdentifier: "UTC"))!
		#expect(Counter(mode: .percentRemaining, lifeExpectancy: 80, precision: 2).value(clock: &clock, at: Date()) == 0)
	}

	@Test func listedRightAfterPercentLived() {
		let modes = DisplayMode.allCases
		#expect(modes.firstIndex(of: .percentRemaining) == modes.firstIndex(of: .percent)! + 1)
	}
}
