import Foundation

extension DeskDay {
  var arrival: Date? { spans.first(where: { $0.seated })?.start }
  var breaks: [Span] {
    guard let arrival else { return [] }
    return spans.filter { !$0.seated && $0.start >= arrival }
  }
  var departures: Int { breaks.count }
  var sessions: [Span] { spans.filter(\.seated) }
  var longest: Span? { sessions.max { $0.duration < $1.duration } }
  var awayTime: TimeInterval { breaks.reduce(0) { $0 + $1.duration } }
}

extension DeskDay.Span {
  var duration: TimeInterval { end.timeIntervalSince(start) }
}

enum ReportMode: Int, CaseIterable {
  case day, week, month

  var title: String {
    switch self {
    case .day: return "日报"
    case .week: return "周报"
    case .month: return "月报"
    }
  }
}

struct ReportPeriod {
  static let calendar: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "Asia/Shanghai")!
    return c
  }()
  static func week(_ date: Date) -> [Date] {
    let offset = (calendar.component(.weekday, from: date) + 5) % 7
    return (0..<7).map {
      calendar.date(byAdding: .day, value: $0 - offset, to: calendar.startOfDay(for: date))!
    }
  }
  static func month(_ date: Date) -> [Date] {
    let start = calendar.dateInterval(of: .month, for: date)!.start
    let count = calendar.range(of: .day, in: .month, for: start)!.count
    return (0..<count).map { calendar.date(byAdding: .day, value: $0, to: start)! }
  }
  struct Day: Identifiable {
    let id: Date
    let data: DeskDay
    let locks: Int
    let events: Bool
  }
  let days: [Day]
  let focus: Date
  let mode: ReportMode
  var weekly: Bool { mode == .week }
  let cutoff: Date
  var today: Day { days.first { $0.id == focus }! }
  var recorded: [Day] { days.filter { $0.data.total > 0 } }
  var total: TimeInterval { days.reduce(0) { $0 + $1.data.total } }
  var departures: Int { days.reduce(0) { $0 + $1.data.departures } }
  var longest: Day? { recorded.max { $0.data.total < $1.data.total } }
  var longestSession: DeskDay.Span? {
    // DeskDay splits sessions at midnight. Join adjacent slices only within this period.
    var best: DeskDay.Span?
    var last: DeskDay.Span?
    for day in days {
      for span in day.data.sessions {
        let start = last?.end == span.start && span.start == day.id ? last?.start : nil
        let session = DeskDay.Span(start: start ?? span.start, end: span.end, seated: true)
        if session.duration > (best?.duration ?? 0) { best = session }
        last = session
      }
    }
    return best
  }
  var average: TimeInterval { total / Double(max(1, recorded.count)) }
  var end: Date { min(cutoff, Self.calendar.date(byAdding: .day, value: 1, to: days.last!.id)!) }
  init(_ desk: Desk, date: Date, weekly: Bool, now: Date = Date()) {
    self.init(desk, date: date, mode: weekly ? .week : .day, now: now)
  }

  init(_ desk: Desk, date: Date, mode: ReportMode, now: Date = Date()) {
    self.mode = mode
    let start = Self.calendar.startOfDay(for: date)
    focus = start
    let until = min(desk.stamp, now)
    cutoff = until
    let events = Dictionary(grouping: desk.events.filter { $0.date <= until }) {
      Self.calendar.startOfDay(for: $0.date)
    }
    let dates: [Date]
    switch mode {
    case .day: dates = [start]
    case .week: dates = Self.week(start)
    case .month: dates = Self.month(start)
    }
    days = dates.map { day in
      let rows = events[day] ?? []
      // Count confirmed state changes, not command receipts.
      return Day(
        id: day, data: DeskDay(desk, on: day, now: now),
        locks: rows.filter { $0.title == "Mac 已锁定" }.count, events: !rows.isEmpty)
    }
  }
}
