import Foundation

@main struct HoursTest {
  static func main() {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.timeZone = WorkHours.zone
    f.dateFormat = "yyyy-MM-dd HH:mm:ss"
    var h = WorkHours()
    func check(_ s: String, _ expected: Bool) {
      precondition(h.allows(f.date(from: s)!) == expected, s)
    }
    check("2026-12-23 07:59:59", false)
    check("2026-12-23 08:00:00", true)
    check("2026-12-23 16:59:59", true)
    check("2026-12-23 17:00:00", false)
    check("2026-12-26 11:00:00", false)
    check("2026-10-10 11:00:00", true)
    check("2026-10-01 11:00:00", false)
    check("2027-02-14 14:00:00", true)
    check("2027-02-05 11:00:00", false)
    check("2027-06-09 11:00:00", false)
    check("2028-01-04 09:00:00", false)
    let old = Data(#"{"restricted":true,"start":481,"end":1019}"#.utf8)
    let migrated = try! JSONDecoder().decode(WorkHours.self, from: old)
    precondition(migrated.start == 481 && migrated.end == 1019 && migrated.weekly == nil)
    h.weekly = true
    h.weekdays = [7]
    check("2026-12-26 11:00:00", true)
    check("2026-12-23 11:00:00", false)
    h.exceptions = ["2026-12-26": false, "2026-12-23": true, "2028-01-04": true]
    h = try! JSONDecoder().decode(WorkHours.self, from: JSONEncoder().encode(h))
    check("2026-12-26 11:00:00", false)
    check("2026-12-23 11:00:00", true)
    check("2026-12-23 17:00:00", false)
    check("2028-01-04 09:00:00", false)
    h = WorkHours()
    h.exceptions = ["2026-10-01": true]
    check("2026-10-01 11:00:00", true)
    h.exceptions = nil
    check("2026-10-01 11:00:00", false)
    h.start = 540
    h.end = 960
    check("2026-12-23 08:00:00", false)
    check("2026-12-23 16:00:00", false)
    h.restricted = false
    check("2027-02-05 20:00:00", true)
    check("2028-01-04 09:00:00", false)
    var g = ReturnGate()
    func pass(_ n: Int, _ valid: Bool = true) -> Bool {
      g.accept(
        [2, 1, -50, 100, 1, n], now: Double(n), valid: valid, atDesk: true, near: -68, required: 3)
    }
    g.confirm(initiated: false, locked: true, enabled: true)
    precondition(!pass(1) && !pass(2) && !pass(3))
    g.confirm(initiated: true, locked: true, enabled: true)
    precondition(!pass(1) && !pass(1) && !pass(2) && pass(3) && !pass(4))
    g.confirm(initiated: true, locked: true, enabled: true)
    precondition(!pass(1) && !pass(2) && !pass(3, false) && !pass(4))
    print("工作日、时间边界、手动锁屏排除和单次授权测试通过")
  }
}
