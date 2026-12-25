#if os(macOS)
  import SwiftUI
  import IOKit
  import Network
  import CryptoKit

  struct PhoneToggle: View {
    @AppStorage("phoneLink") var active = false
    @AppStorage("phonePublicKey") private var trusted = Data()
    @State private var candidate: Data?
    @State private var confirm = false
    private var pairKey: String { "pair." + (UserDefaults.standard.string(forKey: "linkID") ?? "") }
    var body: some View {
      Toggle(isOn: $active) {
        GeneralLabel(icon: "iphone", title: "远程锁屏与设置")
      }
      if active {
        TimelineView(.periodic(from: .now, by: 2)) { _ in
          let relay = MacRelay.shared
          VStack(alignment: .leading, spacing: 6) {
            HStack {
              GeneralLabel(icon: "arrow.triangle.2.circlepath", title: "同步状态")
              Spacer()
              Text(relay.networkStatus).foregroundStyle(.secondary)
              Button("立即同步") { relay.requestSync() }.disabled(!relay.canSync)
            }
            Label(relay.officeStatus, systemImage: "network")
              .font(.callout.weight(.medium)).foregroundStyle(.secondary).padding(.leading, 27)
            Text(relay.statusText).font(.callout).monospacedDigit().foregroundStyle(.secondary)
              .padding(.leading, 27)
          }
        }

        HStack {
          GeneralLabel(icon: "faceid", title: "Face ID 远程解锁")
          Spacer()
          if !trusted.isEmpty {
            Button("撤销授权") {
              trusted = Data()
              Sync.cloud.removeObject(forKey: pairKey)
              MacRelay.shared.rotate()
            }
          } else if let candidate {
            Text(PhoneProof.code(PhoneProof.fingerprint(candidate))).monospaced()
            Button("核对并授权") { confirm = true }
              .alert("仅当 iPhone 显示相同核对码时允许", isPresented: $confirm) {
                Button("取消", role: .cancel) {}
                Button("允许这台 iPhone") {
                  guard active, !locked(), trusted.isEmpty, candidate.count == 65,
                    let latest: Data = Sync.read(pairKey), latest == candidate
                  else { return }
                  trusted = candidate
                  Sync.cloud.removeObject(forKey: pairKey)
                  MacRelay.shared.rotate()
                }
              } message: {
                Text(
                  PhoneProof.code(PhoneProof.fingerprint(candidate))
                    + " · 授权后可在允许时段远程解锁，也可通过 Face ID 修改自动解锁开关。")
              }
          } else {
            Text("等待 iPhone 申请访问").foregroundStyle(.secondary)
          }
        }
        .onReceive(Timer.publish(every: 1, on: .main, in: .common).autoconnect()) { _ in
          guard !confirm else { return }
          let key: Data? = Sync.read(pairKey)
          candidate = key?.count == 65 ? key : nil
        }
      }
    }
  }
  final class MacRelay {
    static let shared = MacRelay()
    private let defaults = UserDefaults.standard
    private var desk = Desk()
    // Local views read the same history without requesting an iCloud refresh.
    var attendanceEvents: [Moment]? {
      since != nil && defaults.bool(forKey: "phoneLink") ? desk.events : nil
    }
    private var sampling = false
    private var latestVitals: MacVitals?
    var machineName: String { desk.name }
    var localVitals: MacVitals? { latestVitals }
    private func updateVitals() {
      guard !sampling, latestVitals.map({ $0.sampled.timeIntervalSinceNow < -43 }) ?? true else { return }
      sampling = true
      DispatchQueue.global(qos: .utility).async {
        let snapshot = SystemSampler.snapshot()
        DispatchQueue.main.async {
          self.sampling = false
          guard self.defaults.bool(forKey: "phoneLink") else { return }
          var updated = snapshot
          let current = snapshot.batteries ?? []
          DeskReminders.shared.batteries(current)
          let saved = self.latestVitals?.batteries ?? []
          let cacheKey = "lastAccessoryCharge." + self.desk.id.uuidString
          let local = self.defaults.data(forKey: cacheKey).flatMap {
            try? JSONDecoder().decode([AccessoryCharge].self, from: $0)
          } ?? []
          let previous = (local + saved).filter { item in
            guard let old = item.model, let paired = snapshot.pairedModels?[item.id] else { return true }
            return old == paired
          }
          let merged = AccessoryCharge.merged(previous + current, at: Date())
          updated.batteries = merged.map { reading in
            var row = reading
            row.lastKnown = !current.contains { $0.id == reading.id && $0.sampled == reading.sampled }
            return row
          }
          let retained = merged.filter { $0.isKeyboard || $0.isMouse }
          if let data = try? JSONEncoder().encode(retained) {
            self.defaults.set(data, forKey: cacheKey)
          }
          self.latestVitals = updated
        }
      }
    }
    private var trusted: Data? {
      guard let key = defaults.data(forKey: "phonePublicKey"), key.count == 65 else { return nil }
      return key
    }
    private var revision = UUID()
    private func plan(_ access: ReturnAccess) -> SecurityPlan {
      let h = access.hours
      return SecurityPlan(
        revision: revision, enabled: access.enabled, restricted: h.restricted, start: h.start,
        end: h.end, weekly: h.weekly == true, days: h.selectedDays.sorted(),
        overrides: h.exceptions ?? [:])
    }
    private var nonce = UUID()
    func rotate() { nonce = UUID() }
    private var schedule = SnapshotSchedule()
    private var since: Date?
    private var previous = Date.distantPast
    private var waiting: Request?
    private var deadline = 0.0
    private(set) var applyingTiming = false
    private var key: String { "desk." + desk.id.uuidString }
    private var cmd: String { "cmd." + desk.id.uuidString }
    // One-time migration for an older snapshot that already lost its curve.
    // Only the chart's timestamp and strength are retained, never the log text.
    private func previousTrace() -> [Reading] {
      func tail(_ url: URL) -> Data {
        guard let file = try? FileHandle(forReadingFrom: url) else { return Data() }
        defer { try? file.close() }
        guard let end = try? file.seekToEnd(),
          (try? file.seek(toOffset: end - min(end, 32768))) != nil,
          let data = try? file.read(upToCount: 32768) else { return Data() }
        return data
      }
      let current = SignalTrace.file
      let previous = current.deletingLastPathComponent().appendingPathComponent("Bluetooth.previous.log")
      let bytes = tail(previous) + Data([10]) + tail(current)
      let clock = DateFormatter()
      clock.locale = Locale(identifier: "en_US_POSIX")
      clock.timeZone = TimeZone(identifier: "Asia/Shanghai")
      clock.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
      var result = [Reading]()
      for line in String(decoding: bytes, as: UTF8.self).split(separator: "\n").reversed() {
        if line.contains("C3 断开") { break }
        guard line.contains("新样本"), line.contains(" dBm"),
          let raw = line.split(separator: " ").dropFirst(2).first,
          let value = Int(raw), (-110 ... -1).contains(value),
          let time = clock.date(from: String(line.prefix(23))) else { continue }
        if let newest = result.first, newest.id.timeIntervalSince(time) > 60 { break }
        if let last = result.last, last.id.timeIntervalSince(time) > 10 { break }
        result.append(Reading(id: time, value: value))
        if result.count == 61 { break }
      }
      return result.reversed()
    }
    func start(_ app: MenuApp) {
      desk.id = UUID(uuidString: defaults.string(forKey: "linkID") ?? "") ?? UUID()
      defaults.set(desk.id.uuidString, forKey: "linkID")
      desk.name = defaults.string(forKey: "linkName") ?? Host.current().localizedName ?? "Mac"
      var model = [CChar](repeating: 0, count: 64)
      var size = model.count
      if sysctlbyname("hw.model", &model, &size, nil, 0) == 0,
        ["Mac16,10", "Mac16,11"].contains(String(cString: model)) {
        var chip = [CChar](repeating: 0, count: 64)
        size = chip.count
        if sysctlbyname("machdep.cpu.brand_string", &chip, &size, nil, 0) == 0 {
          desk.name = "Mac mini " + String(cString: chip).replacingOccurrences(of: "Apple ", with: "")
        }
      }
      desk.readOnly = false
      app.screenSleeping = CGDisplayIsAsleep(CGMainDisplayID()) != 0
      let timer = Timer(timeInterval: 1, repeats: true) { [weak app] _ in
        if let app { self.tick(app) }
      }
      RunLoop.main.add(timer, forMode: .common)
      for event in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification] {
        NSWorkspace.shared.notificationCenter.addObserver(forName: event, object: nil, queue: .main) {
          [weak self] _ in self?.resumeSync()
        }
      }
      NotificationCenter.default.addObserver(
        forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main
      ) { [weak self] _ in self?.resumeSync() }
      path.pathUpdateHandler = { [weak self] update in
        guard let self else { return }
        let wasOnline = self.online
        self.online = update.status == .satisfied
        if self.online && !wasOnline { self.resumeSync() }
      }
      path.start(queue: .main)
      NotificationCenter.default.addObserver(
        forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification, object: nil,
        queue: .main
      ) { [weak app] note in
        guard let app, self.defaults.bool(forKey: "phoneLink") else { return }
        let keys = note.userInfo?[NSUbiquitousKeyValueStoreChangedKeysKey] as? [String] ?? []
        if keys.contains(self.cmd) || keys.contains(SnapshotQuery.key(self.desk.id)) {
          self.forceSync = true
        }
        self.tick(app)
      }
    }

    private let path = NWPathMonitor()
    private var online = true
    private var lastPull = Date.distantPast
    private var seenCommand: UUID?
    private var seenQuery: UUID?
    private var lastCloudRequest: Date?
    private var delay: Int?
    func resumeSync() {
      guard defaults.bool(forKey: "phoneLink"), online,
        lastPull.timeIntervalSinceNow < -15 else { return }
      lastPull = Date()
      Sync.cloud.synchronize()
      forceSync = true
    }
    private func observeRequest(_ sent: Date) {
      guard sent > (lastCloudRequest ?? .distantPast), sent <= Date().addingTimeInterval(5) else { return }
      lastCloudRequest = sent
      guard sent > (since ?? Date()) else { return }
      delay = max(0, Int(-sent.timeIntervalSinceNow))
      lastPhone = Date()
      route = "iCloud"
    }
    private func execute(_ r: Request, _ app: MenuApp) {
      previous = r.date
      waiting = r
      deadline = ProcessInfo.processInfo.systemUptime + 5
      desk.rejection = nil
      let bark = Bark.shared
      applyingTiming = true
      defer { applyingTiming = false }
      if r.kind.protected {
        guard let key = trusted, PhoneProof.verify(r, key: key, challenge: nonce) else {
          desk.rejection = "验证已过期或未授权，请重新验证 Face ID"
          return
        }
        rotate()
      }
      switch r.kind {
      case .security(let update):
        guard update.valid, update.revision == revision, desk.plan == plan(app.access) else {
          desk.rejection = "Mac 设置已变化，请刷新后重试"
          return
        }
        guard !update.enabled || (app.access.configured && AXIsProcessTrusted()) else {
          desk.rejection = "请先在 Mac 上配置登录凭据和辅助功能"
          return
        }
        var h = app.access.hours
        h.start = update.start
        h.end = update.end
        h.restricted = update.restricted
        h.weekly = update.weekly
        h.weekdays = Set(update.days)
        h.exceptions = update.overrides
        app.access.hours = h
        if update.enabled != app.access.enabled { app.access.setEnabled(update.enabled) }
        app.report("已通过 iPhone 更新解锁设置")
      case .faceAutomatic(let enabled):
        guard !enabled || (app.access.configured && AXIsProcessTrusted()) else {
          desk.rejection = "请先在 Mac 设置登录凭据和辅助功能"
          return
        }
        app.access.setEnabled(enabled)
        app.report(enabled ? "iPhone 已开启自动解锁" : "iPhone 已关闭自动解锁")
      case .faceUnlock:
        guard let pinned = trusted, desk.secure, locked(), app.access.phoneReady, !app.prefs.testing
        else {
          desk.rejection = "请检查锁定状态、允许时段和 Mac 凭据"
          return
        }
        let session = nonce
        deadline = ProcessInfo.processInfo.systemUptime + 9
        let accepted = app.access.manual(
          idle: app.idleTime, awake: { !app.screenSleeping },
          authorized: { [weak self] in
            guard let self else { return false }
            return self.nonce == session && self.waiting?.id == r.id && self.trusted == pinned
              && self.defaults.bool(forKey: "phoneLink") && r.valid
          }, log: app.report)
        if !accepted {
          desk.rejection = "Mac 正在操作或不在登录界面，请手动解锁"
        } else if app.screenSleeping {
          app.wakeDisplay()
        }
      case .lock:
        app.remoteLockRequested()
        if !locked() && !lockMac() { desk.rejection = "系统未接受锁屏请求" }
      case .grace(let value): app.prefs.options.nearbySeconds = value
      case .delay(let value): app.prefs.options.delay = value
      case .idle(let value): app.prefs.options.idle = value
      case .lossSeconds(let value): app.prefs.options.lossConfirmation = value
      case .sleepAfterLock(let on): app.prefs.options.sleepAfterLock = on
      case .ignoreWeakRebound(let on): app.prefs.options.ignoreWeakRebound = on
      case .awayRelock(let on): app.prefs.options.awayRelock = on
      case .awayIdleMinutes(let v): app.prefs.options.awayIdleMinutes = v
      case .smartReturn(let on): app.prefs.options.smartReturn = on
      case .pauseMinutes(let m):
        guard app.prefs.pauseUntil != nil || (m > 0 && app.prefs.options.enabled) else {
          desk.rejection = "请在 Mac 上检查工位感知状态"
          return
        }
        app.prefs.pauseFor(m)
      case .sitMinutes(let m): DeskReminders.shared.sitMinutes = m
      case .awayUnlockAlert(let on): DeskReminders.shared.awayUnlockAlert = on
      case .lowBatteryAlert(let on): DeskReminders.shared.lowBatteryAlert = on
      case .bark, .pushWake, .pushSleep:
        guard bark.configured else {
          desk.rejection = "请先在 Mac 配置 Bark"
          return
        }
        switch r.kind {
        case .bark(let on): bark.enabled = on
        case .pushWake(let on): bark.wake = on
        case .pushSleep(let on): bark.sleep = on
        default: break
        }
      case .wakeRule(let level, let count):
        var options = app.prefs.options
        guard level <= max(-62, options.near) else {
          desk.rejection = "亮屏阈值不能高于回座阈值"
          return
        }
        options.wakeRSSI = level
        options.wakeCount = count
        app.prefs.options = options
      case .wake(let on): app.prefs.options.wake = on
      case .quick(let on): app.prefs.options.earlyWake = on
      case .autoLock(let on): app.prefs.options.lock = on
      case .probe, .panel:
        let screen = ScreenControl.shared
        guard !app.screenSleeping, !screen.busy, screen.pending.isEmpty else {
          desk.rejection = "显示器休眠或正在操作"
          return
        }
        if case .panel(let code, let value) = r.kind {
          guard let item = screen.values[UInt8(code)], value <= item.max else {
            desk.rejection = "请先探测显示器"
            return
          }
          screen.adjust(UInt8(code), value)
        } else {
          screen.refresh()
        }
        deadline = ProcessInfo.processInfo.systemUptime + 12
      case .check: break
      }
    }
    private var officeCheck = Date.distantPast
    private var officeReady = false
    private var useDynamicPort = false
    private func advertiseOffice(_ key: Data) {
      guard listener?.state == .ready, officeCheck.timeIntervalSinceNow < -30 else { return }
      officeCheck = Date()
      let slot = DeskChannel.officeSlot(desk.id)
      let active = path.currentPath
      var list: UnsafeMutablePointer<ifaddrs>?
      guard getifaddrs(&list) == 0 else { return }
      defer { freeifaddrs(list) }
      var item = list
      while let entry = item?.pointee, !useDynamicPort {
        item = entry.ifa_next
        guard let addr = entry.ifa_addr, addr.pointee.sa_family == AF_INET,
          active.availableInterfaces.contains(where: {
            ($0.type == .wiredEthernet || $0.type == .wifi) && active.usesInterfaceType($0.type)
              && $0.name == String(cString: entry.ifa_name)
          }) else { continue }
        var bytes = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
        guard getnameinfo(addr, socklen_t(addr.pointee.sa_len), &bytes, socklen_t(bytes.count),
          nil, 0, NI_NUMERICHOST) == 0 else { continue }
        let host = String(cString: bytes)
        if DeskChannel.isPrivate(host) {
          let channel = DeskChannel(secret: key)
          channel.publishOffice(desk.id, host: host)
          officeReady = channel.officeHost(desk.id) == host
          return
        }
      }
      officeReady = false
      if online && Sync.cloud.data(forKey: slot) != nil { Sync.cloud.removeObject(forKey: slot) }
    }
    var officeStatus: String {
      officeReady && listener?.state == .ready ? "办公入口已就绪 · 需手机分流" : "办公入口未就绪"
    }
    private var listener: NWListener?
    private var listenerKey: Data?
    private var retryAt = Date.distantPast
    private var lastPhone: Date?
    private var route = ""
    private var published = Date.distantPast
    private var manual = Date.distantPast
    func reminder(_ title: String, icon: String) {
      guard defaults.bool(forKey: "phoneLink"), since != nil else { return }
      desk.events.insert(Moment(title: title, icon: icon), at: 0)
      desk.events = Array(desk.events.prefix(400))
      forceSync = true
    }
    private var forceSync = false
    private var queued = false
    private var activeConnections = 0
    var canSync: Bool { manual.timeIntervalSinceNow < -15 }
    func requestSync() {
      guard canSync, online else { return }
      manual = Date()
      lastPull = manual
      Sync.cloud.synchronize()
      forceSync = true
    }
    var networkStatus: String {
      if !online { return "网络不可用" }
      if route == "iCloud", let delay, delay > 60 { return "上次请求延迟 " + String(delay) + " 秒" }
      if forceSync { return "正在提交…" }
      if let lastPhone, lastPhone.timeIntervalSinceNow > -70 { return route + " · 收到请求" }
      if listener?.state == .ready { return "局域网就绪 · 等待手机" }
      return "iCloud · 等待手机"
    }
    var statusText: String {
      func label(_ date: Date?) -> String {
        guard let date, date != .distantPast else { return "暂无" }
        let f = DateFormatter()
        f.timeZone = TimeZone(identifier: "Asia/Shanghai")
        f.dateFormat = "MM-dd HH:mm:ss"
        return f.string(from: date)
      }
      return (queued ? "本机快照 " : "待提交快照 ") + label(published)
        + "   ·   最近手机请求 " + label(lastPhone)
    }

    private func startLocal(_ app: MenuApp) {
      let slot = DeskChannel.slot(desk.id)
      let saved: Data? = Sync.read(slot)
      if listener != nil, let saved, listenerKey == saved { advertiseOffice(saved); return }
      listener?.cancel()
      listener = nil
      guard Date() >= retryAt else { return }
      retryAt = Date().addingTimeInterval(60)
      let secret: Data
      if let saved, saved.count == 32 { secret = saved }
      else {
        secret = SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }
        Sync.put(secret, slot)
      }
      let channel = DeskChannel(secret: secret)
      let port = useDynamicPort ? NWEndpoint.Port.any : NWEndpoint.Port(rawValue: DeskChannel.port)!
      guard let service = try? NWListener(using: .tcp, on: port) else { useDynamicPort = true; return }
      listenerKey = secret
      listener = service
      service.service = .init(name: channel.name, type: DeskChannel.type)
      service.stateUpdateHandler = { [weak self, weak service] state in
        guard let self, self.listener === service else { return }
        if case .ready = state { self.officeCheck = .distantPast; self.advertiseOffice(secret) }
        if case .failed = state {
          service?.cancel()
          self.listener = nil
          self.officeReady = false
          if !self.useDynamicPort { self.useDynamicPort = true; self.retryAt = .distantPast }
        }
      }
      service.newConnectionHandler = { [weak self, weak service, weak app] c in
        guard let self, self.activeConnections < 8 else { c.cancel(); return }
        self.activeConnections += 1
        c.stateUpdateHandler = { [weak self] state in
          if case .cancelled = state { self?.activeConnections -= 1 }
        }
        c.start(queue: .main)
        channel.receive(c, context: "request") { [weak self, weak service, weak app] (packet: DeskChannel.Packet) in
          guard let self, let app, let service, self.listener === service,
            self.defaults.bool(forKey: "phoneLink"), let current: Data = Sync.read(slot), current == secret,
            packet.query.valid(for: self.desk.id, at: Date()) else { c.cancel(); return }
          self.lastPhone = Date()
          self.route = packet.office == true ? "办公入口" : "局域网"
          self.tick(app, local: packet)
          var snapshot = self.desk
          snapshot.refreshReceipt = packet.query.id
          channel.send(snapshot, over: c, context: packet.query.id.uuidString, finish: true)
        }
      }
      service.start(queue: .main)
    }
    private func tick(_ app: MenuApp, local: DeskChannel.Packet? = nil) {

      guard defaults.bool(forKey: "phoneLink") else {
        if since != nil {
          rotate()
          listener?.cancel()
          listener = nil
          listenerKey = nil
          officeReady = false
          useDynamicPort = false
          Sync.cloud.removeObject(forKey: DeskChannel.officeSlot(desk.id))
          retryAt = .distantPast
          lastPhone = nil
          lastCloudRequest = nil
          delay = nil
          seenCommand = nil
          seenQuery = nil
          route = ""
          published = .distantPast
          Sync.cloud.removeObject(forKey: DeskChannel.slot(desk.id))
          since = nil
          waiting = nil
          Sync.cloud.removeObject(forKey: key)
          Sync.cloud.removeObject(forKey: cmd)
          Sync.cloud.removeObject(forKey: SnapshotQuery.key(desk.id))
          desk.refreshReceipt = nil
          desk.events = []
          desk.hardware = nil
          desk.vitals = nil
          latestVitals = nil
        }
        return
      }
      updateVitals()
      let first = since == nil
      if first {
        since = Date()
        lastPull = Date()
        Sync.cloud.synchronize()
        let cached: Desk? = Sync.read(key)
        if let cached, cached.id == desk.id {
          desk.hardware = cached.hardware
          latestVitals = cached.vitals
          if cached.hardware?.points.isEmpty == true && app.prefs.lastTrace.isEmpty {
            desk.hardware?.points = previousTrace()
          }
        }
        let prior = cached?.id == desk.id ? (cached?.events ?? []) : []
        let boundary = prior.last?.date ?? Date.distantFuture
        let older = app.prefs.entries.compactMap { e -> Moment? in
          guard e.date < boundary else { return nil }
          let label: (String, String)
          switch e.text {
          case "C3 连接中断": label = ("C3 离线 · 自动暂停", "sensor.tag.radiowaves.forward.fill")
          case "确认离开": label = ("离开工位", "figure.walk.departure")
          case "确认在座", "回到工位": label = (e.text, "figure.walk.arrival")
          case "已确认系统锁屏": label = ("Mac 已锁定", "lock.fill")
          case "已确认 iPhone 远程锁屏": label = ("远程锁屏已确认", "lock.fill")
          case "已确认系统解除锁定": label = ("Mac 已解锁", "lock.open.fill")
          case "系统报告显示器已关闭": label = ("屏幕熄灭", "moon.fill")
          case "系统报告显示器开启": label = ("屏幕亮起", "sun.max.fill")
          default:
            guard e.text.hasPrefix("系统报告亮屏 ·") else { return nil }
            label = ("屏幕亮起", "sun.max.fill")
          }
          return Moment(id: e.id, date: e.date, title: label.0, icon: label.1,
            timing: SignalTrace.shared.timing(for: label.0, at: e.date))
        }
        desk.events = Array((prior + older).prefix(400))
      }
      startLocal(app)
      if desk.secure != locked() && waiting == nil { rotate() }
      // Pull the local iCloud cache even during a 30-minute resting snapshot interval.
      // A delayed request can refresh status but never extend a command's lifetime.
      if online && lastPull.timeIntervalSinceNow <= -60 {
        lastPull = Date()
        Sync.cloud.synchronize()
      }
      let cloudCommand: Request? = Sync.read(cmd)
      if let r = cloudCommand, r.id != seenCommand, r.target == desk.id {
        seenCommand = r.id
        observeRequest(r.date)
      }
      if waiting == nil, let r: Request = local?.command ?? cloudCommand,
        r.accepted(by: desk.id, since: since ?? Date(), previous: previous),
        defaults.string(forKey: "linkLast") != r.id.uuidString
      {
        defaults.set(r.id.uuidString, forKey: "linkLast")
        lastPhone = Date()
        route = local?.command == nil ? "iCloud" : (local?.office == true ? "办公入口" : "局域网")
        execute(r, app)
      }
      let p = app.prefs
      let secure = locked()
      let lit = !app.screenSleeping
      let sample = p.latestSample
      let connected = p.mode >= 0 && sample.count >= 6 && sample[4] < 12000
      let bark = Bark.shared
      let o = p.options
      let h = app.access.hours
      let rules = Rules(
        active: o.enabled, lock: o.lock, wake: o.wake, quick: o.quick, level: o.displayLevel,
        count: o.displayCount, hits: o.hits, near: o.near, far: o.far, startup: p.startup,
        unlock: app.access.enabled, allowed: h.allows(Date()),
        schedule: h.restricted
          ? (h.weekly == true ? "自定星期 " : "法定工作日 ") + WorkHours.label(h.start) + "–"
            + WorkHours.label(h.end) : "不限时段")
      let phone = trusted.map(PhoneProof.fingerprint)
      let ready = app.access.phoneReady
      var dirty =
        first || rules != desk.rules || desk.challenge != nonce || phone != desk.trustedPhone
        || desk.phoneReady != ready
      if desk.plan != plan(app.access) {
        revision = UUID()
        desk.plan = plan(app.access)
        dirty = true
      }
      desk.trustedPhone = phone
      desk.phoneReady = ready
      desk.challenge = nonce
      func add(_ title: String, _ icon: String) {
        desk.events.insert(Moment(title: title, icon: icon), at: 0)
        desk.events = Array(desk.events.prefix(400))
        dirty = true
      }
      let remoteLock: Bool
      if case .lock? = waiting?.kind { remoteLock = true } else { remoteLock = false }
      if !first && desk.secure != secure && !(secure && remoteLock) {
        add(secure ? "Mac 已锁定" : "Mac 已解锁", secure ? "lock.fill" : "lock.open.fill")
      }
      if !first && desk.lit != lit {
        add(lit ? "屏幕亮起" : "屏幕熄灭", lit ? "sun.max.fill" : "moon.fill")
        #if CLOUD_PUSH
          AlertFeed.publish(desk.name, lit)
        #endif
      }
      if !first && desk.state != p.state && ["在工位", "已离开", "已暂停", "C3 离线 · 自动暂停"].contains(p.state)
      {
        add(p.state, "sensor.tag.radiowaves.forward.fill")
      }
      let screen = ScreenControl.shared
      if let r = waiting {
        if desk.rejection == nil {
          switch r.kind {
          case .panel, .probe:
            if screen.busy || !screen.pending.isEmpty {
              if ProcessInfo.processInfo.systemUptime < deadline { return }
              desk.rejection = "显示器操作超时"
            } else if case .panel(let code, let value) = r.kind,
              screen.values[UInt8(code)]?.value != value
            {
              desk.rejection = "显示器未确认写入"
            } else if screen.values.isEmpty {
              desk.rejection = "未读取到 DDC/CI 参数"
            }
          default: break
          }
        }
        if case .faceUnlock = r.kind, desk.rejection == nil {
          if secure {
            if ProcessInfo.processInfo.systemUptime < deadline { return }
            desk.rejection = "Mac 仍处于锁定状态，未重试"
          } else {
            app.report("系统已解除锁定 · Face ID 请求后")
          }
        }
        if case .lock = r.kind, !secure, desk.rejection == nil {
          if ProcessInfo.processInfo.systemUptime < deadline { return }
          desk.rejection = "未确认锁屏，请检查 Mac"
        }
        if case .lock = r.kind, secure {
          app.remoteLockRequested()
          app.report("已确认 iPhone 远程锁屏")
          add("远程锁屏已确认", "lock.fill")
        }
        desk.receipt = r.id
        waiting = nil
        dirty = true
      }
      let signalPresent = connected && sample[1] == 1 && sample[3] < 5000 && sample[0] == 2
        && (-110 ... -1).contains(sample[2])
      let now = Date()
      let query: SnapshotQuery? = Sync.read(SnapshotQuery.key(desk.id))
      if let query, query.target == desk.id, query.id != seenQuery {
        seenQuery = query.id
        observeRequest(query.date)
      }
      if let reply = schedule.accept(query, for: desk.id, at: now) {
        lastPhone = Date()
        route = "iCloud"
        desk.refreshReceipt = reply
        dirty = true
      }
      // Keep local telemetry on its original cadence. Only publish periodic snapshots here.
      for i in 0..<min(10, desk.events.count) where desk.events[i].timing == nil {
        let event = desk.events[i]
        if let timing = SignalTrace.shared.timing(for: event.title, at: event.date) {
          desk.events[i].timing = timing
          dirty = true
        }
      }
      let reminders = DeskReminders.shared
      if desk.pauseUntil != p.pauseUntil || desk.timedPause != true ||
         desk.sitMinutes != reminders.sitMinutes || desk.awayUnlockAlert != reminders.awayUnlockAlert ||
         desk.lowBatteryAlert != reminders.lowBatteryAlert { dirty = true }
      let resting = secure && !lit && p.state == "已离开"
      let changed = dirty || desk.connected != connected || desk.grace != p.options.nearby
          || desk.delay != p.options.delay || desk.idle != p.options.idle
          || desk.lossSeconds != p.options.lossSeconds
          || desk.sleepAfterLock != p.options.sleepsOnDeparture
          || desk.ignoreWeakRebound != p.options.filtersRebound
          || desk.awayRelock != p.options.relocks
          || desk.awayIdleMinutes != p.options.relockMinutes
          || desk.smartReturn != p.options.smart
          || desk.bark != bark.enabled || desk.ready != bark.configured
          || desk.pushWake != bark.wake || desk.pushSleep != bark.sleep
          || desk.firmware != p.firmware
      let publish = forceSync || SnapshotSchedule.due(after: published, at: now, resting: resting, changed: changed)
      guard publish || local != nil else { return }
      desk.restingSync = resting
      desk.vitals = latestVitals
      desk.advice = SignalTrace.shared.advice(o)
      desk.timedPause = true
      desk.pauseUntil = p.pauseUntil
      desk.sitMinutes = reminders.sitMinutes
      desk.awayUnlockAlert = reminders.awayUnlockAlert
      desk.lowBatteryAlert = reminders.lowBatteryAlert
      desk.rules = rules
      let points = p.lastTrace.isEmpty ? (desk.hardware?.points ?? []) : p.lastTrace.suffix(61).map {
        Reading(id: $0.id, value: $0.value)
      }
      desk.hardware = Hardware(
        telemetry: p.telemetry, sample: p.mode < 0 ? [] : sample, mode: p.mode, points: points,
        keyboard: KeyboardLink.shared.state, screen: screen.title, resolution: screen.mode,
        controls: Dictionary(
          uniqueKeysWithValues: screen.values.map { (Int($0.key), $0.value.value) }),
        maxima: Dictionary(uniqueKeysWithValues: screen.values.map { (Int($0.key), $0.value.max) }),
        version: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
          ?? "")
      desk.secure = secure
      desk.lit = lit
      desk.connected = connected
      desk.state = p.state
      desk.signal =
        signalPresent
        ? sample[2] : nil
      desk.sampledAt =
        desk.signal == nil ? nil : Date().addingTimeInterval(-Double(sample[3]) / 1000)
      desk.firmware = p.firmware
      desk.bark = bark.enabled
      desk.ready = bark.configured
      desk.pushWake = bark.wake
      desk.pushSleep = bark.sleep
      desk.grace = p.options.nearby
      desk.delay = p.options.delay
      desk.idle = p.options.idle
      desk.lossSeconds = p.options.lossSeconds
      desk.sleepAfterLock = p.options.sleepsOnDeparture
      desk.ignoreWeakRebound = p.options.filtersRebound
      desk.awayRelock = p.options.relocks
      desk.awayIdleMinutes = p.options.relockMinutes
      desk.smartReturn = p.options.smart
      desk.stamp = Date()
      guard publish else { return }
      forceSync = false
      published = desk.stamp
      Sync.put(desk, key)
      queued = Sync.cloud.synchronize()
      defaults.set(desk.stamp.timeIntervalSince1970, forKey: "linkStamp")
      defaults.set(desk.events.count, forKey: "linkCount")
      defaults.set(AXIsProcessTrusted(), forKey: "linkAX")
    }
  }

private func pmuTemperature() -> Double? {
  guard let io = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_LAZY) else { return nil }
  defer { dlclose(io) }
  guard let create = dlsym(io,"IOHIDEventSystemClientCreate"),
        let match = dlsym(io,"IOHIDEventSystemClientSetMatching"),
        let list = dlsym(io,"IOHIDEventSystemClientCopyServices"),
        let prop = dlsym(io,"IOHIDServiceClientCopyProperty"),
        let copy = dlsym(io,"IOHIDServiceClientCopyEvent"),
        let read = dlsym(io,"IOHIDEventGetFloatValue") else { return nil }
  typealias Client = @convention(c) (CFAllocator?) -> Unmanaged<CFTypeRef>?
  typealias Match = @convention(c) (CFTypeRef,CFDictionary) -> Void
  typealias List = @convention(c) (CFTypeRef) -> Unmanaged<CFArray>?
  typealias Prop = @convention(c) (CFTypeRef,CFString) -> Unmanaged<CFTypeRef>?
  typealias Event = @convention(c) (CFTypeRef,Int32,Int32,Int32) -> Unmanaged<CFTypeRef>?
  typealias Read = @convention(c) (CFTypeRef,Int32) -> Double
  guard let client = unsafeBitCast(create,to:Client.self)(nil)?.takeRetainedValue() else { return nil }
  unsafeBitCast(match,to:Match.self)(client,["PrimaryUsagePage":0xff00,"PrimaryUsage":5] as CFDictionary)
  guard let services = unsafeBitCast(list,to:List.self)(client)?.takeRetainedValue() else { return nil }
  var values = [Double]()
  for item in services as NSArray {
    let service = item as AnyObject
    guard let name = unsafeBitCast(prop,to:Prop.self)(service,"Product" as CFString)?.takeRetainedValue() as? String,
      name.hasPrefix("PMU tdie") || name.hasPrefix("PMU2 tdie"),
      let event = unsafeBitCast(copy,to:Event.self)(service,15,0,0)?.takeRetainedValue() else { continue }
    let value = unsafeBitCast(read,to:Read.self)(event,15 << 16)
    if (1...125).contains(value) { values.append(value) }
  }
  return values.isEmpty ? nil : values.reduce(0,+) / Double(values.count)
}

private final class ReceiverMeter {
  var packets = [[UInt8]]()
  func read(models: inout [String: String]) -> [AccessoryCharge] {
    let match = IOServiceMatching("IOHIDDevice") as NSMutableDictionary
    match["VendorID"] = 0x046d
    match["ProductID"] = 0xc52b
    match["PrimaryUsagePage"] = 0xff00
    let service = IOServiceGetMatchingService(kIOMainPortDefault, match)
    guard service != 0 else { return [] }
    defer { IOObjectRelease(service) }
    guard let device = IOHIDDeviceCreate(nil, service),
      IOHIDDeviceOpen(device, 0) == kIOReturnSuccess
    else { return [] }
    let buf = UnsafeMutablePointer<UInt8>.allocate(capacity: 64)
    let loop = CFRunLoopGetCurrent()!
    IOHIDDeviceScheduleWithRunLoop(device, loop, CFRunLoopMode.defaultMode.rawValue)
    IOHIDDeviceRegisterInputReportCallback(
      device, buf, 64,
      { ctx, status, _, _, _, bytes, n in
        guard let ctx, status == kIOReturnSuccess, n >= 7, n <= 64 else { return }
        let target = Unmanaged<ReceiverMeter>.fromOpaque(ctx).takeUnretainedValue()
        target.packets.append(Array(UnsafeBufferPointer(start: bytes, count: n)))
      }, Unmanaged.passUnretained(self).toOpaque())
    defer {
      IOHIDDeviceUnscheduleFromRunLoop(device, loop, CFRunLoopMode.defaultMode.rawValue)
      IOHIDDeviceClose(device, 0)
      buf.deallocate()
    }
    func ask(_ slot: UInt8, _ index: UInt8, _ fn: UInt8, _ a: UInt8 = 0, _ b: UInt8 = 0) -> [UInt8]?
    {
      packets.removeAll()
      let command: [UInt8] = [16, slot, index, slot == 255 ? fn : fn | 0x0d, a, b, 0]
      guard IOHIDDeviceSetReport(device, kIOHIDReportTypeOutput, 16, command, 7) == kIOReturnSuccess
      else { return nil }
      let until = ProcessInfo.processInfo.systemUptime + 0.22
      while ProcessInfo.processInfo.systemUptime < until {
        CFRunLoopRunInMode(.defaultMode, 0.02, true)
        for r in packets where r[1] == slot {
          if r[2] == index && r[3] == command[3] { return Array(r.dropFirst(4)) }
          if (r[2] == 0x8f || r[2] == 0xff) && r[3] == index && r[4] == command[3] { return nil }
        }
      }
      return nil
    }
    var levels = [AccessoryCharge]()
    // Query only mouse and keyboard battery features on the vendor interface.
    for slot: UInt8 in 1...6 {
      guard let info = ask(255, 0x83, 0xb5, 0x1f + slot), info.count > 7 else { continue }
      let kind = info[7] & 15
      guard kind == 1 || kind == 2 else { continue }
      let id = (kind == 1 ? "keyboard-" : "mouse-") + String(slot)
      let type = kind == 1 ? "logitechKeyboard" : "logitech"
      if let bytes = ask(255, 0x83, 0xb5, 0x3f + slot), bytes.count >= 3,
        (1...min(16, bytes.count - 2)).contains(Int(bytes[1])),
        let model = String(bytes: bytes.dropFirst(2).prefix(Int(bytes[1])), encoding: .ascii),
        model.range(of: "^[a-zA-Z0-9 +.-]+$", options: .regularExpression) != nil {
        models[id] = model
      }
      for code: UInt8 in [4, 0, 1] {
        guard let reply = ask(slot, 0, 0, 16, code) else { break }
        guard let index = reply.first, index > 0, index < 0x80,
          let report = ask(slot, index, code == 4 ? 16 : 0)
        else { continue }
        if code == 1 {
          let mv = Int(report[0]) * 256 + Int(report[1])
          if (2000...5000).contains(mv) {
            levels.append(
              AccessoryCharge(
                id: id, type: type, percent: nil, millivolts: mv, sampled: Date(), model: models[id]))
          }
        } else if (1...100).contains(report[0]) {
          levels.append(
            AccessoryCharge(
              id: id, type: type, percent: Int(report[0]), millivolts: nil, sampled: Date(), model: models[id]))
          break
        }
      }
    }
    return levels
  }
}

private enum BatteryReader {
  static func current(models: inout [String: String]) -> [AccessoryCharge] {
    var result = ReceiverMeter().read(models: &models)
    var iterator: io_iterator_t = 0
    guard
      IOServiceGetMatchingServices(
        kIOMainPortDefault, IOServiceMatching("IOHIDEventService"), &iterator) == KERN_SUCCESS
    else { return result }
    defer { IOObjectRelease(iterator) }
    while true {
      let entry = IOIteratorNext(iterator)
      if entry == 0 { break }
      defer { IOObjectRelease(entry) }
      func property(_ key: String) -> AnyObject? {
        IORegistryEntryCreateCFProperty(entry, key as CFString, nil, 0)?.takeRetainedValue()
      }
      guard let level = (property("BatteryPercent") as? NSNumber)?.intValue,
        (0...100).contains(level)
      else { continue }
      let name = (property("Product") as? String ?? "").lowercased()
      let usage = (property("PrimaryUsage") as? NSNumber)?.intValue
      let type: String
      if name.contains("keyboard") || name.contains("mx keys") || usage == 6 {
        guard (property("VendorID") as? NSNumber)?.intValue == 0x046d else { continue }
        type = "logitechKeyboard"
      } else if name.contains("trackpad") {
        type = "trackpad"
      } else if name.contains("mouse") || usage == 2 {
        type = "mouse"
      } else if name.contains("headphone") || name.contains("airpods") {
        type = "audio"
      } else {
        continue
      }
      if !result.contains(where: { $0.id == type }) {
        result.append(
          AccessoryCharge(id: type, type: type, percent: level, millivolts: nil, sampled: Date()))
      }
    }
    return result
  }
}

private enum SystemSampler {
  private static func ticks() -> [UInt32]? {
    let host = mach_host_self()
    defer { mach_port_deallocate(mach_task_self_, host) }
    var load = host_cpu_load_info()
    var n = mach_msg_type_number_t(MemoryLayout.size(ofValue: load)/4)
    let result = withUnsafeMutablePointer(to: &load) { ptr in
      ptr.withMemoryRebound(to: integer_t.self, capacity: Int(n)) {
        host_statistics(host, HOST_CPU_LOAD_INFO, $0, &n)
      }
    }
    guard result == KERN_SUCCESS else { return nil }
    return [load.cpu_ticks.0,load.cpu_ticks.1,load.cpu_ticks.2,load.cpu_ticks.3]
  }

  private static func memory() -> UInt64? {
    let host = mach_host_self()
    defer { mach_port_deallocate(mach_task_self_, host) }
    var vm = vm_statistics64()
    var n = mach_msg_type_number_t(MemoryLayout.size(ofValue: vm)/4)
    let result = withUnsafeMutablePointer(to: &vm) { ptr in
      ptr.withMemoryRebound(to: integer_t.self, capacity: Int(n)) {
        host_statistics64(host, HOST_VM_INFO64, $0, &n)
      }
    }
    guard result == KERN_SUCCESS else { return nil }
    let pages = Int64(vm.internal_page_count) + Int64(vm.wire_count)
      + Int64(vm.compressor_page_count) - Int64(vm.purgeable_count)
    return UInt64(max(0,pages)) * UInt64(vm_kernel_page_size)
  }

  private static func traffic() -> [String:(UInt32,UInt32)] {
    var head: UnsafeMutablePointer<ifaddrs>?
    guard getifaddrs(&head) == 0 else { return [:] }
    defer { freeifaddrs(head) }
    var result = [String:(UInt32,UInt32)]()
    var cursor = head
    while let node = cursor?.pointee {
      cursor = node.ifa_next
      guard node.ifa_addr?.pointee.sa_family == UInt8(AF_LINK),
        node.ifa_flags & UInt32(IFF_RUNNING) != 0,
        let data = node.ifa_data?.assumingMemoryBound(to: if_data.self).pointee else { continue }
      let name = String(cString:node.ifa_name)
      if name.hasPrefix("en") { result[name] = (data.ifi_ibytes, data.ifi_obytes) }
    }
    return result
  }

  private static func gpu() -> Double? {
    let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOAccelerator"))
    guard service != 0 else { return nil }
    defer { IOObjectRelease(service) }
    guard let stats = IORegistryEntryCreateCFProperty(service,"PerformanceStatistics" as CFString,nil,0)?.takeRetainedValue() as? [String:Any],
      let percent = stats["Device Utilization %"] as? NSNumber,
      (0...100).contains(percent.doubleValue) else { return nil }
    return percent.doubleValue
  }

  static func snapshot() -> MacVitals {
    let system = ProcessInfo.processInfo
    let start = system.systemUptime
    let before = ticks()
    let interfaces = traffic()
    Thread.sleep(forTimeInterval: 1)
    let interval = max(1,system.systemUptime-start)
    var cpu: Double?
    if let before, let after = ticks() {
      let delta = zip(after,before).map { Double($0 &- $1) }
      let total = delta.reduce(0,+)
      if total > 0 { cpu = 100 * (1 - delta[2]/total) }
    }
    var down = 0.0, up = 0.0, found = false
    for (name,b) in traffic() {
      guard let a = interfaces[name] else { continue }
      found = true
      down += Double(b.0 &- a.0)/interval
      up += Double(b.1 &- a.1)/interval
    }
    let disk = try? FileManager.default.homeDirectoryForCurrentUser.resourceValues(
      forKeys: [.volumeAvailableCapacityForImportantUsageKey,.volumeTotalCapacityKey])
    let os = system.operatingSystemVersion
    var models = [String: String]()
    let batteries = BatteryReader.current(models: &models)
    return MacVitals(batteries: batteries, pairedModels: models, sampled:Date(),cpu:cpu,gpu:gpu(),cores:system.activeProcessorCount,
      memoryUsed:memory(),memoryTotal:system.physicalMemory,
      available:disk?.volumeAvailableCapacityForImportantUsage,capacity:disk?.volumeTotalCapacity.map(Int64.init),
      incoming:found ? down : nil,outgoing:found ? up : nil,pmu:pmuTemperature(),
      thermal:system.thermalState.rawValue,uptime:Int(system.systemUptime),
      system:"macOS \(os.majorVersion).\(os.minorVersion).\(os.patchVersion)")
  }
}
#endif
