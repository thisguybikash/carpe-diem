import Foundation

/// One position in the rendered number.
public enum Slot: Equatable, Sendable {
	/// A digit. `place` is its power of ten counted from the last shown digit (0 = rightmost).
	case digit(place: Int)
	case decimalSeparator
	case groupingSeparator
	case percent
}

/// What a slot should show this frame.
public struct SlotState: Equatable, Sendable {
	/// Digit position on a 0…10 strip (10 is the second zero, used while rolling 9 → 0).
	/// Whole numbers mean the digit sits still. Unused for separators.
	public var offset: Double
}

/// Turns a value into slots and per-frame digit positions, without strings or allocations
/// on the hot path. All numbers are truncated, never rounded, so the counter never shows a
/// moment that hasn't happened yet.
public struct Counter: Sendable {
	public let mode: DisplayMode
	public let lifeExpectancy: Int
	public let requestedPrecision: Int
	public let grouping: Bool

	public init(mode: DisplayMode, lifeExpectancy: Int, precision: Int, grouping: Bool? = nil) {
		self.mode = mode
		self.lifeExpectancy = lifeExpectancy
		self.requestedPrecision = precision
		self.grouping = grouping ?? (mode == .days)
	}

	public init(settings: Settings) {
		self.init(mode: settings.mode, lifeExpectancy: settings.lifeExpectancy, precision: settings.precision)
	}

	// MARK: - Values

	/// The number to display at `now`.
	public func value(clock: inout AgeClock, at now: Date) -> Double {
		switch mode {
		case .age:
			return max(0, clock.years(at: now))
		case .remaining:
			return max(0, Double(lifeExpectancy) - clock.years(at: now))
		case .percent:
			return min(100, max(0, clock.years(at: now) / Double(lifeExpectancy) * 100))
		case .percentRemaining:
			return min(100, max(0, 100 - clock.years(at: now) / Double(lifeExpectancy) * 100))
		case .days:
			return max(0, clock.days(at: now))
		}
	}

	/// How fast the value changes, in units per second.
	public var unitsPerSecond: Double {
		switch mode {
		case .age, .remaining: 1 / AgeClock.averageYear
		case .percent, .percentRemaining: 100 / (Double(lifeExpectancy) * AgeClock.averageYear)
		case .days: 1 / 86_400
		}
	}

	/// The precision actually used: the requested one, reduced if needed so `value × 10^p`
	/// stays exactly representable in a Double.
	public func precision(for value: Double) -> Int {
		let limit = 9.0e15
		var p = requestedPrecision
		while p > 0 && max(value, 1) * pow(10, Double(p)) >= limit { p -= 1 }
		return p
	}

	/// How often the last digit changes, per second.
	public func ticksPerSecond(precision: Int) -> Double {
		unitsPerSecond * pow(10, Double(precision))
	}

	// MARK: - Layout

	public static func integerDigitCount(_ value: Double) -> Int {
		var n = 1
		var v = floor(max(0, value))
		while v >= 10 { v = floor(v / 10); n += 1 }
		return n
	}

	/// Slots for a number with this many integer digits and decimals.
	public func slots(integerDigits: Int, precision: Int) -> [Slot] {
		var slots: [Slot] = []
		for i in stride(from: integerDigits - 1, through: 0, by: -1) {
			slots.append(.digit(place: precision + i))
			if grouping && i > 0 && i % 3 == 0 { slots.append(.groupingSeparator) }
		}
		if precision > 0 {
			slots.append(.decimalSeparator)
			for place in stride(from: precision - 1, through: 0, by: -1) {
				slots.append(.digit(place: place))
			}
		}
		if mode.showsPercentSign { slots.append(.percent) }
		return slots
	}

	// MARK: - Digit positions

	/// Position on the 0…10 strip for the digit at `place`.
	///
	/// - Parameters:
	///   - scaled: value × 10^precision.
	///   - roll: share of the last digit's tick used for the rolling animation, 0…1.
	///     0 snaps digits. 1 scrolls continuously (used when ticks are faster than a roll).
	public static func offset(place: Int, scaled: Double, roll: Double) -> Double {
		let unit = pow(10, Double(place))
		let above = floor(scaled / unit)
		let digit = above.truncatingRemainder(dividingBy: 10)
		guard roll > 0 else { return digit }
		// A digit rolls while every digit to its right is on its last step toward rolling over:
		// that's when the part below it lies in [unit − 1, unit).
		let below = scaled - above * unit
		let progress = max(0, below - (unit - 1))
		return digit + eased(progress, roll: roll)
	}

	static func eased(_ progress: Double, roll: Double) -> Double {
		if roll >= 1 { return progress }
		let start = 1 - roll
		guard progress > start else { return 0 }
		let t = (progress - start) / roll
		return t * t * (3 - 2 * t)
	}

	/// Share of each tick spent rolling, for a roll lasting `duration` seconds.
	public static func rollFraction(ticksPerSecond: Double, duration: Double) -> Double {
		min(1, max(0, duration * ticksPerSecond))
	}

	/// Plain text of a value, for accessibility and tests. Not used per frame.
	public func text(for value: Double, decimalSeparator: String = ".", groupingSeparator: String = ",") -> String {
		let p = precision(for: value)
		let scaled = floor(max(0, value) * pow(10, Double(p)))
		var out = ""
		for slot in slots(integerDigits: Self.integerDigitCount(value), precision: p) {
			switch slot {
			case .digit(let place): out += String(Int(Self.offset(place: place, scaled: scaled, roll: 0)))
			case .decimalSeparator: out += decimalSeparator
			case .groupingSeparator: out += groupingSeparator
			case .percent: out += "%"
			}
		}
		return out
	}
}
