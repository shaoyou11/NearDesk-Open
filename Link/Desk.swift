import CryptoKit
import Foundation

struct DeskTiming: Codable, Equatable {
  var reason: String
  var started, finished: Date
  var boosted: Bool
}
struct DeskAdvice: Codable, Equatable {
  var days, samples: Int
  var wake, far: Int?
}
struct Moment: Codable, Identifiable, Equatable {
  var id = UUID(), date = Date()
  var title: String, icon: String
  var timing: DeskTiming?

  // Keep the synced state labels intact for history filters and report calculations.
  var activityTitle: String {
    switch title {
    case "在工位": return "回到工位"
    case "已离开": return "离开工位"
    default: return title
    }
  }
}
struct Reading: Codable, Identifiable {
  let id: Date
  let value: Int
}
struct Rules: Codable, Equatable {
  var active: Bool, lock: Bool, wake: Bool, quick: Bool
  var level: Int, count: Int, hits: Int, near: Int, far: Int
  var startup: Bool, unlock: Bool, allowed: Bool
  var schedule: String
}
struct Hardware: Codable {
  var telemetry: [Int], sample: [Int], mode: Int, points: [Reading]
  var keyboard: String, screen: String, resolution: String, controls: [Int: Int], maxima: [Int: Int]
  var version: String
}
struct SecurityPlan: Codable, Equatable, Identifiable {
  var id: UUID { revision }
  var revision: UUID
  var enabled: Bool
  var restricted: Bool
  var start: Int
  var end: Int
  var weekly: Bool
  var days: [Int]
  var overrides: [String: Bool]
  var valid: Bool {
    (0..<1440).contains(start) && (0..<1440).contains(end) && start < end
      && days == Array(Set(days)).sorted() && days.allSatisfy { (1...7).contains($0) }
      && (!restricted || !weekly || !days.isEmpty) && overrides.count <= 730
      && overrides.keys.allSatisfy { key in
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, (2026...2027).contains(parts[0]), (1...12).contains(parts[1]),
          (1...31).contains(parts[2])
        else { return false }
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        guard
          let date = c.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
        else { return false }
        return Self.key(date) == key
      }
  }
  static func key(_ date: Date) -> String {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "Asia/Shanghai")!
    let v = c.dateComponents([.year, .month, .day], from: date)
    return String(format: "%04d-%02d-%02d", v.year!, v.month!, v.day!)
  }
}
struct AccessoryCharge: Codable, Identifiable {
  let id: String
  let type: String
  let percent: Int?
  let millivolts: Int?
  let sampled: Date

  var model: String?
  var lastKnown: Bool?
  var isKeyboard: Bool { type == "logitechKeyboard" }
  var isMouse: Bool { type == "logitech" || type == "mouse" }

  // A voltage-only response cannot refresh a previously measured percentage.
  static func merged(_ readings: [AccessoryCharge], at now: Date) -> [AccessoryCharge] {
    var latest = [String: AccessoryCharge]()
    for item in readings {
      guard item.sampled <= now, !item.id.isEmpty else { continue }
      if let percent = item.percent {
        guard (0...100).contains(percent) else { continue }
      } else {
        guard let mv = item.millivolts, (2000...5000).contains(mv) else { continue }
      }
      if !item.isKeyboard && !item.isMouse && now.timeIntervalSince(item.sampled) >= 86400 { continue }
      if let old = latest[item.id] {
        if old.percent != nil && item.percent == nil { continue }
        if (old.percent == nil) == (item.percent == nil) && old.sampled >= item.sampled { continue }
      }
      latest[item.id] = item
    }
    return latest.values.sorted { $0.id < $1.id }
  }
}

struct MacVitals: Codable {
  var batteries: [AccessoryCharge]? = nil
  var pairedModels: [String: String]? = nil
  let sampled: Date
  let cpu, gpu: Double?
  let cores: Int
  let memoryUsed: UInt64?
  let memoryTotal: UInt64
  let available, capacity: Int64?
  let incoming, outgoing: Double?
  let pmu: Double?
  let thermal: Int
  let uptime: Int
  let system: String
}

// Read-only snapshot requests never share a key or a receipt with control commands.
struct SnapshotQuery: Codable, Equatable {
  let target: UUID
  var id = UUID()
  var date = Date()
  static func key(_ target: UUID) -> String { "refresh." + target.uuidString }
  func valid(for device: UUID, at now: Date) -> Bool {
    target == device && (-5...60).contains(now.timeIntervalSince(date))
  }
  func answered(by snapshot: Desk) -> Bool {
    snapshot.id == target && snapshot.refreshReceipt == id && snapshot.recent
  }
}

struct SnapshotSchedule {
  private var lastReply: Date = .distantPast
  private var lastQuery: UUID?
  mutating func accept(_ query: SnapshotQuery?, for device: UUID, at now: Date) -> UUID? {
    guard let query, query.valid(for: device, at: now), query.id != lastQuery,
      now.timeIntervalSince(lastReply) >= 15 else { return nil }
    lastReply = now
    lastQuery = query.id
    return query.id
  }
  static func due(after stamp: Date, at now: Date, resting: Bool, changed: Bool) -> Bool {
    let age = now.timeIntervalSince(stamp)
    return changed || age < -5 || age >= (resting ? 1800 : 120)
  }
}

struct Desk: Codable, Identifiable {
  var vitals: MacVitals?
  var id = UUID(), stamp = Date(), name = "Mac mini"
  var secure = false, lit = true, state = "在工位", firmware = ""
  var signal: Int?, connected = true, grace = 120, bark = true, ready = true
  var events = [Moment]()
  var rules: Rules?
  var hardware: Hardware?
  var plan: SecurityPlan?
  var trustedPhone: String?
  var challenge: UUID?
  var phoneReady: Bool?
  var refreshReceipt: UUID?
  var restingSync: Bool?
  var receipt: UUID?
  var delay: Int?, idle: Int?
  var lossSeconds: Int?, sleepAfterLock: Bool?
  var smartReturn: Bool?
  var advice: DeskAdvice?
  var pauseUntil: Date?
  var timedPause: Bool?
  var sitMinutes: Int?
  var awayUnlockAlert: Bool?
  var lowBatteryAlert: Bool?
  var ignoreWeakRebound: Bool?
  var awayRelock: Bool?, awayIdleMinutes: Int?
  var pushWake: Bool?, pushSleep: Bool?
  var rejection: String?
  var readOnly: Bool?
  var sampledAt: Date?
  var recent: Bool { (-5...150).contains(-stamp.timeIntervalSinceNow) }
  var headline: String { !lit ? "屏幕已熄灭" : secure ? "已锁定" : "正在使用" }
}
struct Request: Codable {
  enum Kind: Codable {
    case wakeRule(Int, Int)
    case wake(Bool)
    case quick(Bool)
    case autoLock(Bool)
    case probe
    case panel(Int, Int)
    case check
    case delay(Int)
    case idle(Int)
    case pushWake(Bool)
    case pushSleep(Bool)
    case lock
    case security(SecurityPlan)
    case faceUnlock
    case faceAutomatic(Bool)
    case grace(Int)
    case lossSeconds(Int)
    case sleepAfterLock(Bool)
    case ignoreWeakRebound(Bool)
    case awayRelock(Bool)
    case awayIdleMinutes(Int)
    case smartReturn(Bool)
    case pauseMinutes(Int)
    case sitMinutes(Int)
    case awayUnlockAlert(Bool)
    case lowBatteryAlert(Bool)
    case bark(Bool)
  }
  var id = UUID(), date = Date()
  var target: UUID
  var kind: Kind
  var challenge: UUID?
  var proof: Data?
  var valid: Bool { (-3...(kind.protected ? 25.0 : 60.0)).contains(-date.timeIntervalSinceNow) }
  func accepted(by desk: UUID, since: Date, previous: Date) -> Bool {
    guard target == desk, date > since, date > previous, valid else { return false }
    switch kind {
    case .security(let plan): return plan.valid
    case .wakeRule(let level, let count):
      return (-85 ... -35).contains(level) && (1...3).contains(count)
    case .panel(let code, let value):
      return [16, 18, 98].contains(code) && (0...65535).contains(value)
    case .grace(let v): return [0, 60, 120, 180, 300].contains(v)
    case .lossSeconds(let v): return v == 3 || v == 6
    case .awayIdleMinutes(let v): return (1...60).contains(v)
    case .pauseMinutes(let v): return [0, 15, 30, 60].contains(v)
    case .sitMinutes(let v): return [0, 60, 90, 120].contains(v)
    case .delay(let v): return (10...300).contains(v) && v % 5 == 0
    case .idle(let v): return (5...300).contains(v) && v % 5 == 0
    default: return true
    }
  }
  func confirmed(by d: Desk) -> Bool {
    guard d.id == target, d.receipt == id, d.rejection == nil else { return false }
    switch kind {
    case .wakeRule(let level, let count): return d.rules?.level == level && d.rules?.count == count
    case .wake(let on): return d.rules?.wake == on
    case .quick(let on): return d.rules?.quick == on
    case .autoLock(let on): return d.rules?.lock == on
    case .panel(let code, let value): return d.hardware?.controls[code] == value
    case .probe, .check: return true
    case .security(let plan):
      guard var saved = d.plan else { return false }
      saved.revision = plan.revision
      return plan == saved
    case .faceUnlock: return !d.secure
    case .faceAutomatic(let value): return d.rules?.unlock == value
    case .lock: return d.secure
    case .grace(let v): return d.grace == v
    case .lossSeconds(let v): return d.lossSeconds == v
    case .sleepAfterLock(let on): return d.sleepAfterLock == on
    case .ignoreWeakRebound(let on): return d.ignoreWeakRebound == on
    case .awayRelock(let on): return d.awayRelock == on
    case .awayIdleMinutes(let v): return d.awayIdleMinutes == v
    case .smartReturn(let on): return d.smartReturn == on
    case .pauseMinutes(let minutes):
      if minutes == 0 { return d.pauseUntil == nil && d.rules?.active == true }
      guard let end = d.pauseUntil, d.rules?.active == false else { return false }
      return abs(end.timeIntervalSince(date) - Double(minutes * 60)) < 35
    case .sitMinutes(let v): return d.sitMinutes == v
    case .awayUnlockAlert(let on): return d.awayUnlockAlert == on
    case .lowBatteryAlert(let on): return d.lowBatteryAlert == on
    case .delay(let v): return d.delay == v
    case .idle(let v): return d.idle == v
    case .bark(let v): return d.bark == v
    case .pushWake(let v): return d.pushWake == v
    case .pushSleep(let v): return d.pushSleep == v
    }
  }
}
enum Sync {
  static let cloud = NSUbiquitousKeyValueStore.default
  static func put<T: Encodable>(_ item: T, _ key: String) {
    if let data = try? JSONEncoder().encode(item) { cloud.set(data, forKey: key) }
  }
  static func read<T: Decodable>(_ key: String) -> T? {
    guard let data = cloud.data(forKey: key) else { return nil }
    return try? JSONDecoder().decode(T.self, from: data)
  }
}

extension Request.Kind {
  var protected: Bool {
    switch self {
    case .faceUnlock, .faceAutomatic, .security, .pauseMinutes, .awayUnlockAlert, .awayRelock, .awayIdleMinutes: return true
    default: return false
    }
  }
  var approvalText: String {
    switch self {
    case .security: return "保存 Mac 安全设置"
    case .faceUnlock: return "远程解锁"
    case .pauseMinutes(let minutes): return minutes == 0 ? "恢复工位感知" : "临时暂停工位感知"
    case .awayUnlockAlert: return "更改离座解锁提醒"
    case .awayRelock, .awayIdleMinutes: return "更改离座期间重新锁定设置"
    case .faceAutomatic(let value): return value ? "开启自动解锁" : "关闭自动解锁"
    default: return ""
    }
  }
}
extension Request {
  func signedMessage() throws -> Data {
    var copy = self
    copy.proof = nil
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    return try encoder.encode(copy)
  }
}
enum PhoneProof {
  static func fingerprint(_ bytes: Data) -> String {
    SHA256.hash(data: bytes).map { String(format: "%02X", $0) }.joined()
  }
  static func code(_ fingerprint: String) -> String {
    String(fingerprint.prefix(6)) + " " + String(fingerprint.dropFirst(6).prefix(6))
  }
  static func verify(_ r: Request, key: Data?, challenge: UUID?) -> Bool {
    guard r.kind.protected, r.valid, let challenge, r.challenge == challenge,
      let key, let bytes = r.proof, let message = try? r.signedMessage(),
      let publicKey = try? P256.Signing.PublicKey(x963Representation: key),
      let signature = try? P256.Signing.ECDSASignature(derRepresentation: bytes)
    else { return false }
    return publicKey.isValidSignature(signature, for: message)
  }
}

struct DeskDay {
  struct Span: Identifiable {
    let start, end: Date
    let seated: Bool
    var id: Date { start }
  }
  let start, end: Date
  var spans = [Span]()
  var recentSpans: ReversedCollection<ArraySlice<Span>> { spans.suffix(5).reversed() }
  var current: Date?
  var lastAway: Span? { spans.last { !$0.seated && $0.end < end } }

  static func summary(_ events: [Moment], limit: Int = 4) -> [Moment] {
    var result = [Moment]()
    for event in events {
      if let previous = result.last, previous.title == event.title,
        SecurityPlan.key(previous.date) == SecurityPlan.key(event.date)
      {
        continue
      }
      result.append(event)
      if result.count >= limit { break }
    }
    return result
  }

  var total: TimeInterval {
    spans.reduce(0) { $0 + ($1.seated ? $1.end.timeIntervalSince($1.start) : 0) }
  }
  static func duration(_ seconds: TimeInterval) -> String {
    if seconds <= 0 { return "0 分钟" }
    let minutes = Int(seconds / 60)
    if minutes < 1 { return "不足 1 分钟" }
    return minutes < 60 ? "\(minutes) 分钟" : "\(minutes/60) 小时 \(minutes%60) 分"
  }
  init(_ desk: Desk, on date: Date? = nil, now: Date = Date()) {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Asia/Shanghai")!
    let midnight = calendar.startOfDay(for: date ?? now)
    let nextDay = calendar.date(byAdding: .day, value: 1, to: midnight)!
    let cutoff = min(desk.stamp, now)
    end = max(midnight, min(cutoff, nextDay))
    var began: Date?
    var seated = false
    // Events are newest first. Keep the first confirmation until a real state change.
    for event in desk.events.reversed() where event.date <= cutoff {
      let next: Bool?
      switch event.title {
      case "在工位", "确认在座", "回到工位": next = true
      case "已离开", "离开工位": next = false
      case "已暂停", "C3 离线 · 自动暂停": next = nil
      default: continue
      }
      if let began {
        if next == seated { continue }
        if min(end, event.date) > max(midnight, began) {
          spans.append(Span(start: max(midnight, began), end: min(end, event.date), seated: seated))
        }
      }
      began = next == nil ? nil : event.date
      seated = next ?? false
    }
    if let began, desk.connected, desk.rules?.active != false,
      (seated && desk.state == "在工位") || (!seated && desk.state == "已离开")
    {
      if end > max(began, midnight) {
        spans.append(Span(start: max(began, midnight), end: end, seated: seated))
      }
      if seated && date == nil && desk.stamp >= midnight && (-5...150).contains(now.timeIntervalSince(desk.stamp)) {
        current = max(midnight, began)
      }
    }
    start = min(end, spans.first?.start ?? end, midnight.addingTimeInterval(8 * 3600))
  }
}
