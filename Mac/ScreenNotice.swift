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
