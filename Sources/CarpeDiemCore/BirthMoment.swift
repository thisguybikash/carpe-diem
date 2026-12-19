import Foundation

/// When and where someone was born, stored as wall-clock components plus the birth time zone.
///
/// Storing components (instead of an absolute instant at local midnight, like Motivation did)
/// keeps the age correct when you travel or change your Mac's time zone.
public struct BirthMoment: Codable, Equatable, Sendable {
	public var year: Int
	public var month: Int
	public var day: Int
	/// Hour and minute of birth, if known. Unknown means midnight.
	public var hour: Int?
	public var minute: Int?
	public var timeZoneIdentifier: String

	public init(year: Int, month: Int, day: Int, hour: Int? = nil, minute: Int? = nil, timeZoneIdentifier: String = TimeZone.current.identifier) {
		self.year = year
		self.month = month
		self.day = day
		self.hour = hour
		self.minute = minute
		self.timeZoneIdentifier = timeZoneIdentifier
	}

	public var timeZone: TimeZone {
		TimeZone(identifier: timeZoneIdentifier) ?? .current
	}

	public var knowsTime: Bool { hour != nil }

	/// A Gregorian calendar in the birth time zone.
	public var calendar: Calendar {
		var calendar = Calendar(identifier: .gregorian)
		calendar.timeZone = timeZone
		return calendar
	}

	/// The instant of birth.
	public var date: Date? {
		calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour ?? 0, minute: minute ?? 0))
	}

	/// Builds a moment from an instant, read in the given time zone.
	public init(date: Date, timeZone: TimeZone, includeTime: Bool) {
		var calendar = Calendar(identifier: .gregorian)
		calendar.timeZone = timeZone
		let c = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
		self.init(
			year: c.year ?? 2000,
			month: c.month ?? 1,
			day: c.day ?? 1,
			hour: includeTime ? c.hour : nil,
			minute: includeTime ? c.minute : nil,
			timeZoneIdentifier: timeZone.identifier
		)
	}
}

/// How to count birthdays for someone born on February 29 in years without one.
public enum LeapDayPolicy: String, Codable, CaseIterable, Sendable {
	case february28
	case march1
}
