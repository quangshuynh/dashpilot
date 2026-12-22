import Foundation

/// A day as a calendar names it, with no instant attached: era, year, month
/// and day.
///
/// A choice the driver made by browsing, such as "the week of November 2", is a
/// choice of calendar days. Kept as an instant it would move when the device's
/// time zone changes: Monday 00:00 in New York is Sunday evening in Los
/// Angeles, which belongs to the week before. Kept as a day, it is the same
/// dates in any zone, and every period built from it is rebuilt in the
/// calendar the screen has now.
nonisolated struct CalendarDay: Hashable, Comparable, Sendable {
    let era: Int
    let year: Int
    let month: Int
    let day: Int

    init(era: Int = 1, year: Int, month: Int, day: Int) {
        self.era = era
        self.year = year
        self.month = month
        self.day = day
    }

    /// The day `date` falls on in `calendar`'s time zone.
    init(_ date: Date, calendar: Calendar) {
        let components = calendar.dateComponents([.era, .year, .month, .day], from: date)
        self.init(era: components.era ?? 1, year: components.year ?? 0,
                  month: components.month ?? 0, day: components.day ?? 0)
    }

    /// Midday of the day in `calendar`'s time zone, or `nil` where the calendar
    /// has no such day. Midday rather than midnight because a few zones skip
    /// midnight on the day their clocks change, and every hour near noon exists
    /// everywhere; callers only ever ask which day, week or month contains it.
    func midday(in calendar: Calendar) -> Date? {
        calendar.date(from: DateComponents(era: era, year: year, month: month, day: day, hour: 12))
    }

    static func < (lhs: CalendarDay, rhs: CalendarDay) -> Bool {
        (lhs.era, lhs.year, lhs.month, lhs.day) < (rhs.era, rhs.year, rhs.month, rhs.day)
    }
}
