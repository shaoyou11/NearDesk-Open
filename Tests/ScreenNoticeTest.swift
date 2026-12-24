import Foundation

@main struct NoticeTests {
  static func main() {
    var clock = PresenceReminderClock()
    func observe(_ now: Double, seated: Bool = false, away: Bool = false, locked: Bool = false,
      recent: Bool = true, minutes: Int = 60, alert: Bool = true) -> PresenceReminderClock.Trigger? {
      clock.observe(seated: seated, clearlyAway: away, locked: locked, recentSignal: recent,
        now: now, sitMinutes: minutes, alertAway: alert)
    }
    for minutes in [60, 90, 120] {
      clock = PresenceReminderClock()
      let limit = Double(minutes * 60)
      precondition(observe(0, seated: true, minutes: minutes) == nil)
      precondition(observe(limit - 1, seated: true, minutes: minutes) == nil)
      precondition(observe(limit, seated: true, recent: false, minutes: minutes) == nil)
      precondition(observe(limit + 1, seated: true, minutes: minutes) == .stretch(minutes))
      precondition(observe(limit + 2, seated: true, minutes: minutes) == nil)
      precondition(observe(limit + 3, away: true, minutes: minutes) == nil)
      precondition(observe(limit + 4, seated: true, minutes: minutes) == nil)
      precondition(observe(2 * limit + 4, seated: true, minutes: minutes) == .stretch(minutes))
    }
    clock = PresenceReminderClock()
    precondition(observe(0, away: true) == nil)
    precondition(observe(1, away: true, locked: true) == nil)
    precondition(observe(2, away: true) == nil)
    precondition(observe(3, away: true) == nil)
    precondition(observe(4, away: true) == .awayUnlock)
    precondition(observe(5, away: true) == nil)
    precondition(observe(6, away: true, locked: true) == nil)
    clock.authorizedUnlock(at: 6.5)
    precondition(observe(7, away: true) == nil)
    precondition(observe(10, away: true) == nil)
    precondition(observe(11, away: true, locked: true) == nil)
    precondition(observe(12, away: true) == nil)
    precondition(observe(13, seated: true) == nil)
    precondition(observe(15, away: true) == nil)
    precondition(observe(16, away: true, locked: true) == nil)
    precondition(observe(17, away: true) == nil)
    precondition(observe(20, away: true, alert: false) == nil)
    var battery = BatteryReminderLatch()
    precondition(!battery.observe(id: "a", percent: 20, age: 1, cached: false))
    precondition(!battery.observe(id: "a", percent: 6, age: 190, cached: false))
    precondition(!battery.observe(id: "a", percent: 6, age: 0, cached: true))
    precondition(battery.observe(id: "a", percent: 19, age: 1, cached: false))
    precondition(battery.observe(id: "b", percent: 12, age: 1, cached: false))
    battery = BatteryReminderLatch(low: battery.low)
    precondition(!battery.observe(id: "a", percent: 21, age: 0, cached: false))
    precondition(!battery.observe(id: "a", percent: 18, age: 0, cached: false))
    precondition(!battery.observe(id: "a", percent: 25, age: 0, cached: false))
    precondition(battery.observe(id: "a", percent: 16, age: 0, cached: false))
    print("久坐计时、离座解锁与低电量去重测试通过")
    let date = ISO8601DateFormatter().date(from: "2026-12-22T16:03:09Z")!
    let wake = ScreenNotice(lit: true, date: date, elapsed: 3911)
    precondition(wake.title.contains("已亮屏"))
    precondition(wake.body == "2026年12月23日 周三 · 00:03:09（北京时间）\n此前熄屏 1 小时 5 分钟")
    precondition(ScreenNotice(lit: false, elapsed: 62).body.hasSuffix("此前亮屏 1 分 2 秒"))
    precondition(!ScreenNotice(lit: false).body.contains("此前"))
    precondition(ScreenNotice(lit: nil).title.contains("测试"))
    print("通知跨日、持续时长、首次事件和测试格式通过")
  }
}
