import Foundation

// Keep raw RSSI out of the general event history, iCloud and Bark.
final class SignalTrace {
  static let shared = SignalTrace()
  static let file = FileManager.default.homeDirectoryForCurrentUser
    .appendingPathComponent("Library/Caches/DeskPresenceOpen/Bluetooth.log")
  private let queue = DispatchQueue(label: "NearDesk.signal-trace", qos: .utility)
  private var lastCount: Int?
  private var lastRSSI: Int?
  private var lastPhase = ""
  private lazy var clock: DateFormatter = {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.timeZone = TimeZone(identifier: "Asia/Shanghai")
    f.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
    return f
  }()
  func reset() {
    lastCount = nil
    lastRSSI = nil
    lastPhase = ""
    write("C3 断开")
  }
  func record(_ a: [Int], detector d: Detector, action: Action, options o: Options) {
    let fresh =
      a[0] == 2 && a[1] == 1 && a[4] < 12000 && a[3] < 1500 && (-110 ... -1).contains(a[2])
    let rssi: Int? = fresh ? a[2] : nil
    let new = lastCount != a[5]
    let phase = d.home ? "在座" : d.away ? "离座" : "等待"
    let changed = phase != lastPhase || lastRSSI != rssi
    lastCount = a[5]
    lastRSSI = rssi
    lastPhase = phase
    guard changed || (d.away && new && fresh) || action != .none else { return }
    let power = rssi.map { "\($0) dBm" } ?? "无新鲜信号"
    let trigger = action == .wake ? "请求亮屏" : action == .lock ? "请求锁屏" : ""
    var counts = ""
    if d.away && o.wake && !o.quick {
      counts =
        " · 亮屏 \(d.displayHits.count)/\(o.displayCount) (≥\(o.displayLevel)) · 回座 \(d.near.count)/\(max(3,o.hits)) (≥\(max(o.near,-62)))"
    }
    write("\(power) · 样本年龄 \(a[3]) ms · \(new ? "新样本":"重复") · \(phase)\(counts) \(trigger)")
  }
  private func write(_ message: String) {
    let time = Date()
    queue.async {
      let url = Self.file
      let fm = FileManager.default
      let line = Data("\(self.clock.string(from:time))  \(message)\n".utf8)
      do {
        try fm.createDirectory(
          at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0 >= 512 * 1024 {
          let previous = url.deletingLastPathComponent().appendingPathComponent(
            "Bluetooth.previous.log")
          if fm.fileExists(atPath: previous.path) {
            _ = try fm.replaceItemAt(previous, withItemAt: url)
          } else {
            try fm.moveItem(at: url, to: previous)
          }
        }
        if !fm.fileExists(atPath: url.path) {
          guard
            fm.createFile(atPath: url.path, contents: line, attributes: [.posixPermissions: 0o600])
          else { return }
          return
        }
        let file = try FileHandle(forWritingTo: url)
        defer { try? file.close() }
        try file.seekToEnd()
        try file.write(contentsOf: line)
      } catch { NSLog("NearDesk 蓝牙信号日志写入失败") }
    }
  }
}
