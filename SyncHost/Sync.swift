import Cocoa
import ServiceManagement

struct LogEntry: Decodable { let id: UUID, date: Date, text: String }
struct Grace: Decodable { let nearbySeconds: Int? }

@main final class SyncHost: NSObject, NSApplicationDelegate {
  static func main() {
    let app = NSApplication.shared
    let delegate = SyncHost()
    app.delegate = delegate
    withExtendedLifetime(delegate) { app.run() }
  }
  let prefs = UserDefaults(suiteName: "local.example.NearDesk")!
  let local = UserDefaults.standard
  let status = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(
    "Library/Caches/DeskPresenceOpen/status.txt")
  var desk = Desk()
  var first = true
  var key: String { "desk." + desk.id.uuidString }
  func applicationDidFinishLaunching(_ note: Notification) {
    desk.id = UUID(uuidString: local.string(forKey: "syncID") ?? "") ?? UUID()
    local.set(desk.id.uuidString, forKey: "syncID")
    desk.name = "Mac mini"
    desk.readOnly = true
    if CommandLine.arguments.contains("--stop-sync") {
      Sync.cloud.removeObject(forKey: key)
      Sync.cloud.synchronize()
      try? SMAppService.mainApp.unregister()
      NSApp.terminate(nil)
      return
    }
    Sync.cloud.synchronize()
    if CommandLine.arguments.contains("--login") {
      try? SMAppService.mainApp.register()
    }
    local.set(SMAppService.mainApp.status == .enabled, forKey: "login")
    tick()
    Timer.scheduledTimer(withTimeInterval: 4, repeats: true) { _ in self.tick() }
  }
  func tick() {
    guard FileManager.default.ubiquityIdentityToken != nil else {
      local.set("iCloud unavailable", forKey: "status")
      return
    }
    guard
      NSRunningApplication.runningApplications(withBundleIdentifier: "local.example.NearDesk")
        .isEmpty == false,
      let date = try? status.resourceValues(forKeys: [.contentModificationDateKey])
        .contentModificationDate,
      let text = try? String(contentsOf: status, encoding: .utf8),
      let session = CGSessionCopyCurrentDictionary() as? [String: Any]
    else {
      local.set("waiting", forKey: "status")
      return
    }
    let fields = text.components(separatedBy: " · ")
    let state = fields.first ?? ""
    let age = -date.timeIntervalSinceNow
    let connected =
      !state.hasPrefix("C3 离线")
      && fields.contains(where: { $0.hasPrefix("信号 ") || $0 == "USB 已连接" || $0 == "等待手机广播" })
    let secure = session["CGSSessionScreenIsLocked"] as? Bool ?? false
    let lit = CGDisplayIsAsleep(CGMainDisplayID()) == 0
    let grace =
      (try? JSONDecoder().decode(Grace.self, from: prefs.data(forKey: "rules") ?? Data()))?
      .nearbySeconds ?? 180
    let bark = prefs.bool(forKey: "barkEnabled")
    let ready = prefs.bool(forKey: "barkReady")
    guard
      first || desk.state != state || desk.lit != lit || desk.secure != secure
        || desk.connected != connected || desk.grace != grace || desk.bark != bark
        || desk.ready != ready || desk.stamp.timeIntervalSinceNow < -45
    else { return }
    desk.state = state
    desk.sampledAt = date
    desk.secure = secure
    desk.lit = lit
    desk.connected = connected
    desk.stamp = Date()
    desk.grace = grace
    desk.bark = bark
    desk.ready = ready
    desk.signal = nil
    if age < 60, let index = fields.firstIndex(where: { $0.hasPrefix("信号 ") }),
      fields.indices.contains(index + 1),
      let seconds = Int(fields[index + 1].prefix(while: { $0.isNumber })), seconds < 5,
      let rssi = Int(fields[index].dropFirst(3).prefix(while: { $0 != " " })),
      (-110 ... -1).contains(rssi)
    {
      desk.signal = rssi
    }
    let entries =
      (try? JSONDecoder().decode([LogEntry].self, from: prefs.data(forKey: "events") ?? Data()))
      ?? []
    desk.events = Array(
      entries.compactMap { e -> Moment? in
        let label: (String, String)
        switch e.text {
        case "确认离开": label = ("离开工位", "figure.walk.departure")
        case "确认在座", "回到工位": label = (e.text, "figure.walk.arrival")
        case "已确认系统锁屏": label = ("Mac 已锁定", "lock.fill")
        case "已确认系统解除锁定": label = ("Mac 已解锁", "lock.open.fill")
        case "系统报告显示器已关闭": label = ("屏幕熄灭", "moon.fill")
        case "系统报告显示器开启": label = ("屏幕亮起", "sun.max.fill")
        default:
          guard e.text.hasPrefix("系统报告亮屏 ·") else { return nil }
          label = ("屏幕亮起", "sun.max.fill")
        }
        return Moment(id: e.id, date: e.date, title: label.0, icon: label.1)
      }.prefix(40))
    Sync.put(desk, key)
    if first { Sync.cloud.synchronize() }
    first = false
    let copy: Desk? = Sync.read(key)
    local.set(copy?.stamp == desk.stamp ? "published" : "pending", forKey: "status")
    local.set(desk.stamp.timeIntervalSince1970, forKey: "stamp")
    local.set(desk.events.count, forKey: "eventCount")
    local.set(desk.signal, forKey: "rssi")
  }
}
