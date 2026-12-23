import Foundation

struct WorkHours: Codable, Equatable {
  var restricted = true
  var start = 480
  var end = 1020
  // Optional fields preserve schedules saved by 1.4.0.
  var weekly: Bool?
  var weekdays: Set<Int>?
  var exceptions: [String: Bool]?
  var selectedDays: Set<Int> { weekdays ?? Set(2...6) }
  static func key(_ date: Date) -> String {
    let d = calendar.dateComponents([.year, .month, .day], from: date)
    return String(format: "%04d-%02d-%02d", d.year!, d.month!, d.day!)
  }
  func scheduled(_ date: Date) -> Bool {
    let kind = day(date)
    guard kind != .unknown else { return false }
    if let override = exceptions?[Self.key(date)] { return override }
    if weekly == true {
      return selectedDays.contains(Self.calendar.component(.weekday, from: date))
    }
    return kind == .work
  }
  static let zone = TimeZone(identifier: "Asia/Shanghai")!
  static var calendar: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = zone
    return c
  }()
  // State Council notices. Never infer a workday in an unlisted year.
  enum Day { case work, rest, unknown }
  func day(_ date: Date) -> Day {
    let d = Self.calendar.dateComponents([.year, .month, .day, .weekday], from: date)
    guard let year = d.year, let m = d.month, let n = d.day, let wd = d.weekday else {
      return .unknown
    }
    let key = m * 100 + n
    switch year {
    case 2026:
      switch key {
      case 104, 214, 228, 509, 920, 1010: return .work
      case 101...103, 215...223, 404...406, 501...505, 619...621, 925...927, 1001...1007:
        return .rest
      default: break
      }
    case 2027:
      switch key {
      case 131, 214, 508, 926, 1009: return .work
      case 101...103, 205...213, 403...405, 501...505, 609, 915, 1001...1007: return .rest
      default: break
      }
    default: return .unknown
    }
    return (2...6).contains(wd) ? .work : .rest
  }
  func allows(_ date: Date) -> Bool {
    let kind = day(date)
    guard kind != .unknown else { return false }
    if !restricted { return true }
    let c = Self.calendar
    let t = c.component(.hour, from: date) * 60 + c.component(.minute, from: date)
    return scheduled(date) && start >= 0 && end < 1440 && start <= t && t < end
  }
  static func label(_ minute: Int) -> String {
    String(format: "%02d:%02d", minute / 60, minute % 60)
  }
}
struct ReturnGate {
  private(set) var armed = false
  private(set) var samples = [Double]()
  private var lastHit: Int?
  mutating func cancel() { self = ReturnGate() }
  mutating func confirm(initiated: Bool, locked: Bool, enabled: Bool) {
    cancel()
    armed = initiated && locked && enabled
  }
  mutating func accept(_ a: [Int], now: Double, valid: Bool, atDesk: Bool, near: Int, required: Int)
    -> Bool
  {
    guard armed else { return false }
    guard valid, a.count == 6, a[0] == 2, a[1] == 1, a[4] < 12000, a[5] >= (lastHit ?? 0) else {
      cancel()
      return false
    }
    guard lastHit != a[5] else { return false }
    lastHit = a[5]
    samples.removeAll { now - $0 > 6 }
    guard a[3] < 1500, a[2] < 0, a[2] >= max(near, -65) else {
      samples = []
      return false
    }
    samples.append(now)
    guard atDesk, samples.count >= max(3, required) else { return false }
    cancel()
    return true
  }
}
