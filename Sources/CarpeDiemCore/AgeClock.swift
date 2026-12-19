import Foundation

/// Computes a fractional age cheaply enough to call on every display frame.
///
/// An age of `n.f` means `n` full birthdays have passed and `f` is the share of the time
/// from the latest birthday to the next one that has elapsed. The two birthday instants are
/// computed in the birth time zone about once a year. In between, each call is a comparison,
/// two subtractions and a division.
public struct AgeClock: Sendable {
	public let birth: BirthMoment
	public let leapDayPolicy: LeapDayPolicy
	public let birthDate: Date

	private let calendar: Calendar
	private var windowStart: Date
	private var windowEnd: Date
	private var windowYears: Int
	private var windowSpan: TimeInterval

	/// Average Gregorian year, used only before birth (a date in the future).
	static let averageYear: TimeInterval = 365.2425 * 86_400

	public init?(birth: BirthMoment, leapDayPolicy: LeapDayPolicy = .march1) {
		guard let birthDate = birth.date else { return nil }
		self.birth = birth
		self.leapDayPolicy = leapDayPolicy
		self.birthDate = birthDate
		self.calendar = birth.calendar
		self.windowStart = .distantFuture
		self.windowEnd = .distantPast
		self.windowYears = 0
		self.windowSpan = 1
	}

	/// The instant of the `n`th birthday (n = 0 is birth itself).
	public func birthday(_ n: Int) -> Date {
		let year = birth.year + n
		var day = birth.day
		var month = birth.month
		if month == 2 && day == 29 && !Self.isLeapYear(year) {
			switch leapDayPolicy {
			case .february28: day = 28
			case .march1: month = 3; day = 1
			}
		}
		let components = DateComponents(year: year, month: month, day: day, hour: birth.hour ?? 0, minute: birth.minute ?? 0)
		return calendar.date(from: components) ?? birthDate.addingTimeInterval(Double(n) * Self.averageYear)
	}

	/// Age in years at `now`.
	public mutating func years(at now: Date) -> Double {
		if now < windowStart || now >= windowEnd {
			guard now >= birthDate else {
				return now.timeIntervalSince(birthDate) / Self.averageYear
			}
			recomputeWindow(around: now)
		}
		return Double(windowYears) + now.timeIntervalSince(windowStart) / windowSpan
	}

	/// Whole and fractional days since birth.
	public func days(at now: Date) -> Double {
		now.timeIntervalSince(birthDate) / 86_400
	}

	private mutating func recomputeWindow(around now: Date) {
		var n = max(0, calendar.dateComponents([.year], from: birthDate, to: now).year ?? 0)
		while birthday(n + 1) <= now { n += 1 }
		while n > 0 && birthday(n) > now { n -= 1 }
		windowYears = n
		windowStart = birthday(n)
		windowEnd = birthday(n + 1)
		windowSpan = windowEnd.timeIntervalSince(windowStart)
	}

	static func isLeapYear(_ year: Int) -> Bool {
		(year % 4 == 0 && year % 100 != 0) || year % 400 == 0
	}
}
