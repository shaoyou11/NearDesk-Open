import Foundation

// Keep raw RSSI out of the general event history, iCloud and Bark.
final class SignalTrace: NSObject {
  // Passive measurements only. Nothing here can arm, cancel or perform a login.
  private var analysis = DepartureAnalysis()
  private var bins = CalibrationWeek()
  private var lastSaved = Date.distantPast
  private static let cacheKey = "signal.calibration.week.v1"
  private static let timingKey = "signal.timings.v1"
  private override init() {
    super.init()
    let defaults = UserDefaults.standard
    if let data = defaults.data(forKey: Self.cacheKey),
      let saved = try? JSONDecoder().decode(CalibrationWeek.self, from: data) { bins = saved }
    if let data = defaults.data(forKey: Self.timingKey),
      let saved = try? JSONDecoder().decode([TimedChange].self, from: data) {
      analysis.history = Array(saved.prefix(200))
    }
    for name in ["com.apple.screenIsLocked", "com.apple.screenIsUnlocked"] {
      DistributedNotificationCenter.default().addObserver(
        self, selector: #selector(screenChange(_:)), name: .init(name), object: nil)
    }
  }
  @objc private func screenChange(_ notification: Notification) {
    let lock = notification.name.rawValue == "com.apple.screenIsLocked"
    let now = Date()
    DispatchQueue.main.async { [self] in
      guard analysis.complete(lock: lock, at: now) else { return }
      UserDefaults.standard.set(try? JSONEncoder().encode(analysis.history), forKey: Self.timingKey)
    }
  }
  func displayWoke() { analysis.displayWoke(at: Date()) }
  func requestedLock() { analysis.requestedLock(at: Date()) }
  func submittedUnlock() { analysis.submittedUnlock(at: Date()) }
  func timing(for title: String, at date: Date) -> DeskTiming? {
    analysis.timing(for: title, at: date)
  }
  func advice(_ options: Options) -> DeskAdvice { bins.advice(options, now: Date()) }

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
    analysis.reset()
    bins.resetPending()
    lastCount = nil
    lastRSSI = nil
    lastPhase = ""
    write("C3 断开")
  }
  func record(_ a: [Int], detector d: Detector, action: Action, options o: Options,
    extra: Bool = false, testing: Bool = false
  ) {
    let fresh =
      a[0] == 2 && a[1] == 1 && a[4] < 12000 && a[3] < 1500 && (-110 ... -1).contains(a[2])
    let rssi: Int? = fresh ? a[2] : nil
    let new = lastCount != a[5]
    if testing || !o.enabled || a[0] != 2 || a[1] != 1 || a[4] >= 12000 {
      analysis.reset()
      bins.resetPending()
    } else {
      let now = Date()
      let valid = new && fresh && a[3] >= 0
      let sample = valid ? rssi : nil
      let date = valid ? now.addingTimeInterval(-Double(a[3]) / 1000) : now
      analysis.record(sample, near: o.near, home: d.home, action: action, extra: extra, at: date)
      if !extra {
        bins.record(sample, near: o.near, home: d.home, away: d.away, at: date)
        if now.timeIntervalSince(lastSaved) >= 60 || action == .lock {
          lastSaved = now
          let snapshot = bins
          queue.async {
            UserDefaults.standard.set(try? JSONEncoder().encode(snapshot), forKey: Self.cacheKey)
          }
        }
      }
    }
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

struct TimedChange: Codable {
  let lock: Bool
  let timing: DeskTiming
}

struct DepartureAnalysis {
  var history = [TimedChange]()
  private var nearAt: Date?
  private var wakeRequested: Date?
  private var lit: Date?
  private var receivedExtra = false
  private var request: (lock: Bool, start: Date, sent: Date)?
  mutating func reset() {
    nearAt = nil
    wakeRequested = nil
    lit = nil
    receivedExtra = false
    request = nil
  }
  mutating func record(_ level: Int?, near: Int, home: Bool, action: Action, extra: Bool, at t: Date) {
    if action == .wake {
      wakeRequested = t
      lit = nil
      receivedExtra = false
    }
    if let level {
      if home && level >= near { nearAt = t }
      if extra, let wakeRequested, (0...14).contains(t.timeIntervalSince(wakeRequested)) {
        receivedExtra = true
      }
    }
  }
  mutating func requestedLock(at t: Date) {
    let start = nearAt
    reset()
    if let start, (0...600).contains(t.timeIntervalSince(start)) { request = (true, start, t) }
  }
  mutating func displayWoke(at t: Date) {
    guard let wakeRequested, (0...10).contains(t.timeIntervalSince(wakeRequested)) else { return }
    lit = t
  }
  mutating func submittedUnlock(at t: Date) {
    guard let lit, (0...46).contains(t.timeIntervalSince(lit)) else { return }
    request = (false, lit, t)
  }
  mutating func complete(lock: Bool, at t: Date) -> Bool {
    guard let pending = request else { return false }
    request = nil
    guard pending.lock == lock, (0...3).contains(t.timeIntervalSince(pending.sent)) else { return false }
    let timing = DeskTiming(reason: lock ? "离座后自动锁屏" : "回座后自动解锁",
      started: pending.start, finished: t, boosted: !lock && receivedExtra)
    history.insert(TimedChange(lock: lock, timing: timing), at: 0)
    if history.count > 200 { history.removeLast() }
    return true
  }
  func timing(for title: String, at date: Date) -> DeskTiming? {
    let lock: Bool
    switch title {
    case "Mac 已锁定", "已确认系统锁屏": lock = true
    case "Mac 已解锁", "已确认系统解除锁定": lock = false
    default: return nil
    }
    return history.first { $0.lock == lock &&
      (-1...4).contains(date.timeIntervalSince($0.timing.finished))
    }?.timing
  }
}

// Fixed-size daily histograms only. The transient weak sample buffer is not encoded.
struct CalibrationWeek: Codable {
  private struct Day: Codable {
    var desk = [Int: Int]()
    var away = [Int: Int]()
  }
  private enum CodingKeys: CodingKey { case days }
  private var days = [Int: Day]()
  private var weak = [(date: Date, level: Int)]()
  private var lastHome: Date?
  private static func day(_ date: Date) -> Int {
    Int(floor((date.timeIntervalSince1970 + 8 * 3600) / 86400))
  }
  mutating func resetPending() { weak.removeAll(); lastHome = nil }
  mutating func record(_ level: Int?, near: Int, home: Bool, away: Bool, at date: Date) {
    let key = Self.day(date)
    if days.keys.contains(where: { $0 < key - 6 || $0 > key }) {
      days = days.filter { (key-6...key).contains($0.key) }
    }
    if home, let level, (-100 ... -25).contains(level) {
      if level >= near {
        weak.removeAll()
        // Avoid oversampling a single visit and ignore extra wake packets.
        if date.timeIntervalSince(lastHome ?? .distantPast) >= 5 {
          days[key, default: Day()].desk[level, default: 0] += 1
          lastHome = date
        }
      } else {
        weak.append((date, level))
        if weak.count > 12 { weak.removeFirst() }
      }
    } else if away {
      // Classify weak samples only after the existing detector confirms departure.
      for sample in weak where (0...60).contains(date.timeIntervalSince(sample.date)) {
        days[Self.day(sample.date), default: Day()].away[sample.level, default: 0] += 1
      }
      resetPending()
    } else if !home { resetPending() }
  }
  func advice(_ o: Options, now: Date) -> DeskAdvice {
    let key = Self.day(now)
    let active = days.filter { (key-6...key).contains($0.key) }
    var seated = [Int: Int](), away = [Int: Int]()
    for day in active.values {
      seated.merge(day.desk, uniquingKeysWith: +)
      away.merge(day.away, uniquingKeysWith: +)
    }
    let n = seated.values.reduce(0,+), m = away.values.reduce(0,+)
    var result = DeskAdvice(days: active.count, samples: n + m, wake: nil, far: nil)
    guard active.count >= 2, n >= 120, m >= 8 else { return result }
    func quantile(_ values: [Int:Int], rank: Int) -> Int? {
      var total = 0
      for level in values.keys.sorted() {
        total += values[level] ?? 0
        if total >= rank { return level }
      }
      return nil
    }
    guard let seat = quantile(seated, rank: (n+9)/10),
      let weak = quantile(away, rank: (9*m+9)/10), seat - weak >= 10 else { return result }
    // Leave room for transient fading. Never alter the proximity or login thresholds.
    let wake = min(max(-62, o.near), max(-85, seat - 3))
    let far = max(-100, min(o.near - 5, wake - 6, weak - 2))
    guard wake - far >= 6 else { return result }
    result.wake = wake
    result.far = far
    return result
  }
}
