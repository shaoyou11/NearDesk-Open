import Foundation

struct ScreenNotice {
  let title: String
  let body: String
  let time: String

  init(lit: Bool?, date: Date = Date(), elapsed: TimeInterval? = nil) {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "zh_CN")
    formatter.calendar = WorkHours.calendar
    formatter.timeZone = WorkHours.zone
    formatter.dateFormat = "HH:mm:ss"
    time = formatter.string(from: date)
    formatter.dateFormat = "yyyy年M月d日 EEE"
    let stamp = "\(formatter.string(from: date)) · \(time)（北京时间）"
    guard let lit else {
      title = "🔔 Mac mini · 推送测试"
      body = stamp + "\nNearDesk 屏幕通知测试"
      return
    }
    title = lit ? "☀️ Mac mini 已亮屏" : "🌙 Mac mini 已熄屏"
    guard let elapsed, elapsed >= 0, elapsed.isFinite, elapsed < Double(Int.max) else {
      body = stamp
      return
    }
    let seconds = Int(elapsed)
    let duration: String
    if seconds >= 3600 {
      duration = "\(seconds / 3600) 小时 \(seconds / 60 % 60) 分钟"
    } else if seconds >= 60 {
      duration = "\(seconds / 60) 分 \(seconds % 60) 秒"
    } else {
      duration = seconds == 0 ? "不足 1 秒" : "\(seconds) 秒"
    }
    body = stamp + "\n" + (lit ? "此前熄屏 " : "此前亮屏 ") + duration
  }
}

// Timing is observational. Never send commands to the lock or presence state machines.
struct PresenceReminderClock {
  enum Trigger: Equatable { case stretch(Int), awayUnlock }
  private var seatedSince: TimeInterval?
  private var stretchSent = false
  private var wasLockedAway = false
  private var checkUnlockAt: TimeInterval?
  private var authorizedUntil: TimeInterval?

  mutating func authorizedUnlock(at now: TimeInterval) {
    authorizedUntil = now + 8
    checkUnlockAt = nil
  }

  mutating func observe(
    seated: Bool, clearlyAway: Bool, locked: Bool, recentSignal: Bool, now: TimeInterval,
    sitMinutes: Int, alertAway: Bool
  ) -> Trigger? {
    if !seated || sitMinutes == 0 {
      seatedSince = nil
      stretchSent = false
    } else if seatedSince == nil {
      seatedSince = now
    }

    if !alertAway || !clearlyAway || seated {
      wasLockedAway = false
      checkUnlockAt = nil
    } else {
      if locked {
        checkUnlockAt = nil
      } else if wasLockedAway {
        // Allow the next BLE readings to identify an ordinary return to the desk.
        checkUnlockAt = (authorizedUntil ?? -1) >= now ? nil : now + 2
        authorizedUntil = nil
      }
      wasLockedAway = locked
      if let check = checkUnlockAt, now >= check {
        checkUnlockAt = nil
        return .awayUnlock
      }
    }

    if let since = seatedSince, !locked, recentSignal, !stretchSent,
      [60,90,120].contains(sitMinutes), now - since >= Double(sitMinutes * 60)
    {
      stretchSent = true
      return .stretch(sitMinutes)
    }
    return nil
  }
}

struct BatteryReminderLatch {
  private(set) var low: Set<String>
  init(low: Set<String> = []) { self.low = low }

  // Only a fresh reading can trigger or clear the warning. A five-point buffer
  // avoids a notification loop if a device alternates between 19 and 20 percent.
  mutating func observe(id: String, percent: Int?, age: TimeInterval, cached: Bool) -> Bool {
    guard !cached, (0...120).contains(age), !id.isEmpty, let percent,
      (0...100).contains(percent) else { return false }
    if percent >= 25 { low.remove(id) }
    return percent < 20 && low.insert(id).inserted
  }
}

extension ScreenNotice {
  init(reminder: String, date: Date = Date()) {
    let screen = ScreenNotice(lit: true, date: date)
    title = reminder
    body = screen.body
    time = screen.time
  }
}
