import SwiftUI
import UserNotifications
import WidgetKit

func china(_ date: Date, _ format: String = "HH:mm") -> String {
  let f = DateFormatter()
  f.locale = Locale(identifier: "zh_CN")
  f.timeZone = TimeZone(identifier: "Asia/Shanghai")
  f.dateFormat = format
  return f.string(from: date)
}
class Notices: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
  func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil
  ) -> Bool {
    UNUserNotificationCenter.current().delegate = self
    #if CLOUD_PUSH
      application.registerForRemoteNotifications()
    #endif
    return true
  }
  func userNotificationCenter(
    _ center: UNUserNotificationCenter, willPresent notification: UNNotification
  ) async -> UNNotificationPresentationOptions { [.banner, .sound] }
  static func show(_ message: String) {
    let content = UNMutableNotificationContent()
    content.title = "NearDesk"
    content.body = message
    content.sound = .default
    UNUserNotificationCenter.current().add(
      UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
  }
}

@MainActor final class Monitor: ObservableObject {
  @Published var devices = [Desk]()
  @Published var selected: UUID?
  @Published var pending: Request?
  @Published var result = ""
  @Published var receipt: Request?
  func confirmed(_ request: Request) {
    finish("")
    receipt = request
    Task {
      try? await Task.sleep(for: .seconds(1.8))
      if receipt?.id == request.id { receipt = nil }
    }
  }
  @Published var native = UserDefaults.standard.bool(forKey: "notices")
  @Published private(set) var authenticating = false
  @Published var syncing = false
  var desk: Desk? { devices.first { $0.id == selected } ?? devices.first }
  private var needsCheck = CommandLine.arguments.contains("-check-link")
  init() {
    if let data = UserDefaults.standard.data(forKey: "inFlight") {
      pending = try? JSONDecoder().decode(Request.self, from: data)
    }
    refresh()
  }
  func finish(_ text: String) {
    pending = nil
    UserDefaults.standard.removeObject(forKey: "inFlight")
    result = text
  }
  func displayed(_ source: Desk) -> Desk {
    var d = source
    guard let pending, pending.target == source.id else { return d }
    switch pending.kind {
    case .wakeRule(let level, let n):
      d.rules?.level = level
      d.rules?.count = n
    case .wake(let on): d.rules?.wake = on
    case .quick(let on): d.rules?.quick = on
    case .autoLock(let on): d.rules?.lock = on
    case .bark(let on): d.bark = on
    case .pushWake(let on): d.pushWake = on
    case .pushSleep(let on): d.pushSleep = on
    case .grace(let t): d.grace = t
    case .delay(let t): d.delay = t
    case .idle(let t): d.idle = t
    case .lossSeconds(let t): d.lossSeconds = t
    case .sleepAfterLock(let on): d.sleepAfterLock = on
    case .ignoreWeakRebound(let on): d.ignoreWeakRebound = on
    case .awayRelock(let on): d.awayRelock = on
    case .awayIdleMinutes(let v): d.awayIdleMinutes = v
    case .smartReturn(let on): d.smartReturn = on
    case .sitMinutes(let v): d.sitMinutes = v
    case .awayUnlockAlert(let on): d.awayUnlockAlert = on
    case .lowBatteryAlert(let on): d.lowBatteryAlert = on
    case .pauseMinutes: break
    default: break
    }
    return d
  }
  private var nearby = [UUID: (desk: Desk, key: Data)]()
  private var lanDates = [UUID: Date]()
  private var officeDates = [UUID: Date]()
  enum Channel: String, CaseIterable {
    case lan = "局域网直连", office = "办公入口", cloud = "iCloud"
  }
  enum Check: Equatable {
    case testing, unconfigured, timeout, success(Int)
  }
  struct Diagnostics {
    let query: SnapshotQuery
    let started = DispatchTime.now().uptimeNanoseconds
    var results: [Channel: Check] = [.lan: .testing, .office: .testing, .cloud: .testing]
    var running: Bool { results.values.contains(.testing) }
    var elapsed: Int { Int((DispatchTime.now().uptimeNanoseconds - started) / 1_000_000) }
  }
  @Published private(set) var checks = [UUID: Diagnostics]()

  // Read-only probes never enter the command queue or select the normal data route.
  func checkChannels(_ id: UUID) {
    guard let d = desk, d.id == id, d.readOnly == false, pending == nil, !authenticating,
      checks[id]?.running != true, (checks[id]?.elapsed ?? 15000) >= 15000 else { return }
    let query = SnapshotQuery(target: id)
    checks[id] = Diagnostics(query: query)
    let slot = DeskChannel.slot(id)
    if let key: Data = Sync.read(slot), key.count == 32 {
      let channel = DeskChannel(secret: key)
      for route in [Channel.lan, .office] {
        let remote = route == .office
        let host = remote ? channel.officeHost(id) : nil
        if remote && host == nil { checks[id]?.results[route] = .unconfigured; continue }
        let probe = SnapshotQuery(target: id)
        channel.fetch(.init(query: probe, command: nil), office: host, officeOnly: remote) {
          [weak self] snapshot, viaOffice, ms in
          guard let self, self.checks[id]?.query == query, self.checks[id]?.results[route] == .testing,
            let active: Data = Sync.read(slot), active == key, viaOffice == remote,
            probe.answered(by: snapshot) else { return }
          self.checks[id]?.results[route] = .success(ms)
          if remote { self.officeDates[id] = snapshot.stamp } else { self.lanDates[id] = snapshot.stamp }
        }
      }
    } else {
      checks[id]?.results[.lan] = .unconfigured
      checks[id]?.results[.office] = .unconfigured
    }
    cloudPoll = Date()
    Sync.put(query, SnapshotQuery.key(id))
    Sync.cloud.synchronize()
    Task { [weak self] in
      try? await Task.sleep(for: .seconds(7))
      guard self?.checks[id]?.query == query else { return }
      for route in [Channel.lan, .office] where self?.checks[id]?.results[route] == .testing {
        self?.checks[id]?.results[route] = .timeout
      }
      try? await Task.sleep(for: .seconds(23))
      guard self?.checks[id]?.query == query, self?.checks[id]?.results[.cloud] == .testing else { return }
      self?.read()
      if self?.checks[id]?.results[.cloud] == .testing { self?.checks[id]?.results[.cloud] = .timeout }
    }
  }
  private var lastDirectOffice = [UUID: Bool]()
  func hasOffice(_ id: UUID) -> Bool {
    guard let key: Data = Sync.read(DeskChannel.slot(id)), key.count == 32 else { return false }
    return DeskChannel(secret: key).officeHost(id) != nil
  }
  private var cloudDates = [UUID: Date]()
  private var lastCloudRead = Date.distantPast

  func transport(for d: Desk) -> String {
    let viaLAN = nearby[d.id]?.desk.stamp == d.stamp
    let name = viaLAN ? (lastDirectOffice[d.id] == true ? "办公入口" : "局域网直连") : "iCloud"
    return d.recent ? name : "待同步 · 上次" + name
  }
  func channelDates(for id: UUID) -> (local: Date?, office: Date?, cloud: Date?) {
    (lanDates[id], officeDates[id], cloudDates[id])
  }
  private var lastPoll = Date.distantPast
  private var cloudPoll = Date.distantPast
  private var lastQuery: SnapshotQuery?
  @discardableResult
  func requestSnapshot(for id: UUID) -> SnapshotQuery? {
    guard let current = desk, current.id == id, current.readOnly == false else { return nil }
    let now = Date()
    if let check = checks[id], check.results[.cloud] == .testing, check.query.valid(for: id, at: now) {
      direct(check.query)
      return check.query
    }
    if let lastQuery, lastQuery.valid(for: id, at: now),
       now.timeIntervalSince(lastQuery.date) < 15, !lastQuery.answered(by: current) {
      direct(lastQuery)
      return lastQuery
    }
    let query = SnapshotQuery(target: id, date: now)
    lastQuery = query
    let available = direct(query)
    Task {
      if available { try? await Task.sleep(for: .seconds(hasOffice(id) ? 5 : 3)) }
      guard lastQuery == query, let current = desk, current.id == id, !query.answered(by: current),
        Date().timeIntervalSince(cloudPoll) >= 15 else { return }
      cloudPoll = Date()
      Sync.put(query, SnapshotQuery.key(id))
      Sync.cloud.synchronize()
    }
    return query
  }
  @discardableResult
  private func direct(_ query: SnapshotQuery, command: Request? = nil) -> Bool {
    let slot = DeskChannel.slot(query.target)
    guard let key: Data = Sync.read(slot), key.count == 32 else { return false }
    let channel = DeskChannel(secret: key)
    channel.fetch(.init(query: query, command: command), office: channel.officeHost(query.target)) {
      [weak self] d, office, _ in
      guard let self, let active: Data = Sync.read(slot), active == key,
            d.stamp > (self.nearby[d.id]?.desk.stamp ?? .distantPast) else { return }
      if office { self.officeDates[d.id] = d.stamp } else { self.lanDates[d.id] = d.stamp }
      self.lastDirectOffice[d.id] = office
      self.nearby[d.id] = (d, key)
      self.read()
    }
    return true
  }
  func poll(force: Bool = false) {
    if force || (desk?.recent != true && lastCloudRead.timeIntervalSinceNow <= -60) {
      lastCloudRead = Date()
      Sync.cloud.synchronize()
    }
    read()
    guard let d = desk, d.readOnly == false else { return }
    let interval: TimeInterval = pending == nil ? 30 : 4
    guard force || Date().timeIntervalSince(lastPoll) >= interval else { return }
    lastPoll = Date()
    if !d.recent && Date().timeIntervalSince(cloudPoll) >= 180 {
      requestSnapshot(for: d.id)
    } else {
      direct(SnapshotQuery(target: d.id))
    }
  }
  func refresh() {
    poll(force: true)
  }
  // Retain only a continuous sequence from overlapping snapshots, never bridge a gap.
  private var history = [UUID: [Moment]]()
  private func withHistory(_ snapshot: Desk) -> Desk {
    guard let oldest = snapshot.events.last else { return snapshot }
    let file = URL.applicationSupportDirectory.appending(path: "history-\(snapshot.id).json")
    if history[snapshot.id] == nil, let data = try? Data(contentsOf: file) {
      history[snapshot.id] = try? JSONDecoder().decode([Moment].self, from: data)
    }
    let old = history[snapshot.id] ?? []
    var desk = snapshot
    if let overlap = old.firstIndex(where: { $0.id == oldest.id }) {
      let limit = snapshot.stamp.addingTimeInterval(-95 * 86400)
      desk.events += old.dropFirst(overlap + 1).prefix(6000).prefix { $0.date >= limit }
    }
    if desk.events != old, (old.first?.date ?? .distantPast) <= snapshot.events[0].date {
      history[snapshot.id] = desk.events
      try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
      try? JSONEncoder().encode(desk.events).write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
    return desk
  }
  func read() {
    let fresh = Sync.cloud.dictionaryRepresentation.keys.filter { $0.hasPrefix("desk.") }.compactMap
    { key -> Desk? in
      guard let d: Desk = Sync.read(key), key == "desk." + d.id.uuidString else { return nil }
      // Match the raw iCloud snapshot before merging a newer local snapshot.
      if let check = checks[d.id], check.results[.cloud] == .testing, check.elapsed <= 30000,
        check.query.answered(by: d) {
        checks[d.id]?.results[.cloud] = .success(check.elapsed)
      }
      cloudDates[d.id] = d.stamp
      if let local = nearby[d.id] {
        if let current: Data = Sync.read(DeskChannel.slot(d.id)), current == local.key {
          if local.desk.stamp >= d.stamp { return local.desk }
        } else {
          nearby.removeValue(forKey: d.id)
        }
      }
      return d
    }.sorted { $0.id.uuidString < $1.id.uuidString }.map { withHistory($0) }
    for d in fresh {
      #if !CLOUD_PUSH
        if native && !(d.bark && d.ready) {
          let key = "alerts." + d.id.uuidString
          var seen = UserDefaults.standard.stringArray(forKey: key) ?? []
          for event in d.events.prefix(40).reversed() where
            ["figure.stand", "lock.trianglebadge.exclamationmark", "battery.25percent"].contains(event.icon)
              && (0...120).contains(Date().timeIntervalSince(event.date)) && !seen.contains(event.id.uuidString) {
            seen.append(event.id.uuidString)
            UserDefaults.standard.set(Array(seen.suffix(40)), forKey: key)
            Notices.show(d.name + " · " + event.title)
          }
        }
        if native, let old = devices.first(where: { $0.id == d.id }), old.lit != d.lit,
          d.stamp > old.stamp
        {
          Notices.show(d.name + (d.lit ? " · 屏幕亮起 " : " · 屏幕熄灭 ") + china(d.stamp))
        }
      #endif
      if let r = pending, r.target == d.id, r.id == d.receipt {
        if let reason = d.rejection {
          finish(reason)
        } else if r.confirmed(by: d) {
          if case .check = r.kind {
            try? String(Int(d.stamp.timeIntervalSince1970)).write(
              to: URL.cachesDirectory.appending(path: "link-confirmed.txt"), atomically: true,
              encoding: .utf8)
            finish(CommandLine.arguments.contains("-check-link") ? "" : "双向连接已确认")
          } else {
            confirmed(r)
          }
        }
      }
    }
    let changed = fresh.map(\.stamp) != devices.map(\.stamp)
    devices = fresh
    if changed { WidgetCenter.shared.reloadTimelines(ofKind: "DeskStatus") }
    if let d = desk {
      let stamp = d.stamp.timeIntervalSince1970
      if UserDefaults.standard.double(forKey: "received") != stamp {
        UserDefaults.standard.set(stamp, forKey: "received")
        let receipt =
          "\(Int(stamp)) \(d.events.count) \(d.signal != nil) telemetry=\(d.hardware?.telemetry.count ?? 0) points=\(d.hardware?.points.count ?? 0) wake=\(d.rules?.level ?? 0)/\(d.rules?.count ?? 0)"
        try? receipt.write(
          to: URL.cachesDirectory.appending(path: "sync-receipt.txt"), atomically: true,
          encoding: .utf8)
      }
    }
    if let r = pending, !r.valid {
      finish("未收到 Mac 回执，操作结果未知。请刷新状态后再检查，避免重复操作。")
    }
    if needsCheck, let desk, desk.readOnly == false, desk.recent, pending == nil, devices.count == 1
    {
      needsCheck = false
      send(.check, to: desk.id)
    }
  }
  func send(_ action: Request.Kind, to id: UUID) {
    guard let desk, desk.readOnly == false, id == desk.id, pending == nil else { return }
    guard desk.recent || action.isConnectionTest else {
      result = "快照已过期，请等待同步"
      return
    }
    guard !authenticating else { return }
    let r = Request(target: id, kind: action)
    if action.protected {
      authorize(desk, request: r)
      return
    }
    transmit(r)
  }
  func authorize(_ source: Desk, request: Request?) {
    guard !authenticating, pending == nil, source.recent, source.readOnly == false,
      source.challenge != nil, source.id == desk?.id
    else { return }
    authenticating = true
    Task {
      defer { authenticating = false }
      do {
        guard let signed = try await FaceApproval.approve(source, request: request) else {
          read()
          return
        }
        guard let current = desk, current.id == signed.target, current.recent,
          current.challenge == signed.challenge, current.readOnly == false,
          pending == nil, signed.valid
        else {
          result = "Mac 状态已变化，请刷新后重试"
          return
        }
        transmit(signed)
      } catch FaceApproval.Failure.storage {
        result = "无法保存本机授权，未发送申请。请解锁 iPhone 后重试。"
      } catch FaceApproval.Failure.changed where request == nil {
        read()
        result = "Mac 授权状态已变化，请刷新后重试。"
      } catch FaceApproval.Failure.changed {
        result = "请先检查这台 iPhone 的 Mac 访问权限"
      } catch {
        result = "Face ID 验证未完成，没有发送请求。若已重新录入面容，请在 Mac 撤销后重新授权。"
      }
    }
  }
  private func transmit(_ r: Request) {
    let id = r.target
    receipt = nil
    pending = r
    UserDefaults.standard.set(try? JSONEncoder().encode(r), forKey: "inFlight")
    let sent = direct(SnapshotQuery(target: id), command: r)
    Task {
      if sent { try? await Task.sleep(for: .seconds(hasOffice(id) ? 5 : 2)) }
      guard pending?.id == r.id, r.valid, desk?.id == id else { return }
      Sync.put(r, "cmd." + id.uuidString)
      Sync.cloud.synchronize()
    }
  }
  func notifications(_ on: Bool) async {
    syncing = true
    defer { syncing = false }
    do {
      if on {
        guard
          try await UNUserNotificationCenter.current().requestAuthorization(options: [
            .alert, .sound,
          ])
        else {
          result = "请在系统设置里允许 NearDesk 发送通知"
          return
        }
      }
      #if CLOUD_PUSH
        try await AlertFeed.subscribe(on)
      #endif
      native = on
      UserDefaults.standard.set(on, forKey: "notices")
      if on { Notices.show("测试通知 · " + china(Date(), "M月d日 HH:mm:ss")) }
    } catch { result = "无法更新通知设置，请检查网络和权限" }
  }
}


private extension Request.Kind {
  var isConnectionTest: Bool {
    if case .check = self { return true }
    return false
  }
}
