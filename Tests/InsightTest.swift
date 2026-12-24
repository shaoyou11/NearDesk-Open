import Foundation

@main struct InsightTest {
  static func main() throws {
    let start = ISO8601DateFormatter().date(from: "2026-12-23T16:00:00Z")!
    func at(_ offset: Double) -> Date { start.addingTimeInterval(offset) }
    var cycle = DepartureAnalysis()
    cycle.record(-57, near: -68, home: true, action: .none, extra: false, at: start)
    cycle.record(-82, near: -68, home: true, action: .none, extra: false, at: at(5))
    cycle.requestedLock(at: at(17))
    precondition(cycle.complete(lock: true, at: at(17.3)))
    let lock = cycle.timing(for: "Mac 已锁定", at: at(18))
    precondition(lock?.started == start && lock?.finished == at(17.3))
    precondition(cycle.timing(for: "Mac 已解锁", at: at(18)) == nil)
    precondition(cycle.timing(for: "Mac 已锁定", at: at(26)) == nil)
    precondition(cycle.timing(for: "远程锁屏已确认", at: at(18)) == nil)
    for boosted in [true, false] {
      let t: Double = boosted ? 30 : 60
      cycle.record(-58, near: -68, home: false, action: .wake, extra: false, at: at(t))
      cycle.displayWoke(at: at(t + 0.2))
      cycle.record(nil, near: -68, home: false, action: .none, extra: true, at: at(t + 0.3))
      cycle.record(-55, near: -68, home: true, action: .none, extra: boosted, at: at(t + 1.3))
      cycle.submittedUnlock(at: at(t + 1.5))
      precondition(cycle.complete(lock: false, at: at(t + 2.5)))
      let unlock = cycle.timing(for: "已确认系统解除锁定", at: at(t + 4.6))
      precondition(unlock?.boosted == boosted && unlock?.started == at(t + 0.2))
      precondition(!cycle.complete(lock: false, at: at(t + 2.6)))
    }
    cycle.reset()
    cycle.submittedUnlock(at: at(80))
    precondition(!cycle.complete(lock: false, at: at(81)))
    cycle.record(-60, near: -68, home: true, action: .none, extra: false, at: at(90))
    cycle.requestedLock(at: at(110))
    precondition(!cycle.complete(lock: true, at: at(120)))
    let options = Options()
    var week = CalibrationWeek()
    for i in 0...1 {
      let base = Double(i * 86400)
      for s in 0..<300 {
        week.record(-54, near: -68, home: true, away: false, at: at(base + Double(s)))
      }
      for s in 0..<4 {
        week.record(-80, near: -68, home: true, away: false, at: at(base + 300 + Double(s)))
      }
      week.record(nil, near: -68, home: false, away: true, at: at(base + 308))
      if i == 0 { precondition(week.advice(options, now: at(310)).wake == nil) }
    }
    let answer = week.advice(options, now: at(87000))
    precondition(answer.samples == 128 && answer.days == 2)
    precondition(answer.wake == -62 && answer.far == -82)
    let saved = try JSONEncoder().encode(week)
    let restored = try JSONDecoder().decode(CalibrationWeek.self, from: saved)
    precondition(restored.advice(options, now: at(87000)) == answer)
    precondition(restored.advice(options, now: at(604800)).days == 1)
    precondition(restored.advice(options, now: at(604800)).wake == nil)
    precondition(restored.advice(options, now: at(691200)).samples == 0)
    print("锁屏与解锁计时、智能加速验证、七日分布与过期测试通过")
  }
}
