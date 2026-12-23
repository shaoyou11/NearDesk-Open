import Foundation

@main struct NoticeTests {
  static func main() {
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
