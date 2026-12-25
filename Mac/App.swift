import Cocoa
import IOKit.pwr_mgt
import SwiftUI

func locked() -> Bool {
  let info = CGSessionCopyCurrentDictionary() as? [String: Any]
  return info?["CGSSessionScreenIsLocked"] as? Bool ?? false
}
func lockMac() -> Bool {
  guard let lib = dlopen("/System/Library/PrivateFrameworks/login.framework/login", RTLD_LAZY),
    let ptr = dlsym(lib, "SACLockScreenImmediate")
  else { return false }
  typealias Lock = @convention(c) () -> Void
  unsafeBitCast(ptr, to: Lock.self)()
  return true
}
func brighten() -> Bool {
  var id = IOPMAssertionID(0)
  return IOPMAssertionDeclareUserActivity("NearDesk" as CFString, kIOPMUserActiveLocal, &id)
    == kIOReturnSuccess
}
@main final class MenuApp: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuDelegate {
  func remoteLockRequested() {
    relock.revokeReturn()
    access.cancel()
  }
  private var relock = AwayRelock()
  // Screen Sharing keeps an assertion while connected, including when the viewer is reading.
  // An unavailable power/session snapshot is not evidence that the Mac is unattended.
  private func remoteOrUnknown() -> Bool {
    var raw: Unmanaged<CFDictionary>?
    guard IOPMCopyAssertionsByProcess(&raw) == kIOReturnSuccess,
      let assertions = raw?.takeRetainedValue() as? [AnyHashable: [[String: Any]]],
      !assertions.isEmpty else { return true }
    return assertions.values.contains { rows in
      rows.contains { row in
        let process = row["Process Name"] as? String
        let name = row["AssertName"] as? String ?? ""
        return process == "screensharingd" || name == "Remote user is connected"
          || name == "Remote user active"
      }
    }
  }
  private func localUnlocked() -> Bool {
    guard let s = CGSessionCopyCurrentDictionary() as? [String: Any] else { return false }
    return s["kCGSSessionOnConsoleKey"] as? Bool == true
      && s["kCGSSessionUserIDKey"] as? UInt32 == getuid()
      && s["CGSSessionScreenIsLocked"] as? Bool != true
  }
  private func relockIdle() -> Double {
    let source = CGEventSourceStateID.combinedSessionState
    guard !CGEventSource.buttonState(source, button: .left),
          !CGEventSource.buttonState(source, button: .right),
          !CGEventSource.buttonState(source, button: .center) else { return 0 }
    return min(idleTime(), CGEventSource.secondsSinceLastEventType(source, eventType: .keyUp),
      CGEventSource.secondsSinceLastEventType(source, eventType: .leftMouseUp),
      CGEventSource.secondsSinceLastEventType(source, eventType: .rightMouseDragged),
      CGEventSource.secondsSinceLastEventType(source, eventType: .otherMouseDragged))
  }
  private let attendance = NSMenuItem()
  private let quickPanel = NSPopover()
  private let classicMenu = NSMenu()
  @objc private func openPanel() {
    guard let button = item.button else { return }
    if quickPanel.isShown {
      quickPanel.performClose(nil)
      return
    }
    #if DESK_LINK
      MacRelay.shared.resumeSync()
    #endif
    if UserDefaults.standard.object(forKey: "journalStyle") as? Bool == false {
      classicMenu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.minY - 3), in: button)
      return
    }
    let overview = MenuOverview(p: prefs) { [weak self] target in
      guard let self else { return }
      quickPanel.performClose(nil)
      switch target {
      case .quit: NSApp.terminate(nil)
      case .history: showHistory()
      case .general:
        showSettings()
        DispatchQueue.main.async {
          NotificationCenter.default.post(name: .deskGeneral, object: nil)
        }
      case .pair: enroll()
      }
    }
    let controller = NSHostingController(rootView: overview)
    quickPanel.behavior = .transient
    quickPanel.contentViewController = controller
    quickPanel.contentSize = controller.view.fittingSize
    quickPanel.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
  }
  func menuNeedsUpdate(_ menu: NSMenu) {
    temporary.isEnabled = prefs.options.enabled || prefs.pauseUntil != nil
    temporary.title = prefs.pauseUntil.map { "暂停至 " + DateFormatter.localizedString(from: $0, dateStyle: .none, timeStyle: .short) } ?? "临时暂停"
    temporary.submenu?.items.last?.isHidden = prefs.pauseUntil == nil
    let day = DeskDay(prefs.attendanceSnapshot())
    let current =
      day.current.map { "连续在座 " + DeskDay.duration(day.end.timeIntervalSince($0)) + "  ·  " } ?? ""
    attendance.title = current + "今日累计 " + DeskDay.duration(day.total)
  }

  func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
  func windowWillClose(_ notification: Notification) { settings = nil }
  func applicationWillTerminate(_ note: Notification) {
    LayoutTool.current?.shutdown()
    if fd >= 0 {
      if let source = reader {
        reader = nil
        source.cancel()
      } else {
        close(fd)
      }
    }
  }

  @objc func focusSettings(_ notification: Notification) { showSettings() }
  static let delegate = MenuApp()
  static func main() {
    if let id = Bundle.main.bundleIdentifier,
      NSRunningApplication.runningApplications(withBundleIdentifier: id).contains(where: {
        $0.processIdentifier != getpid() && !$0.isTerminated
      })
    {
      DistributedNotificationCenter.default().postNotificationName(
        Notification.Name("local.example.NearDesk.show"), object: nil, userInfo: nil,
        deliverImmediately: true)
      return
    }
    let app = NSApplication.shared
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    app.run()
  }
  let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
  let state = NSMenuItem(), detail = NSMenuItem(), toggle = NSMenuItem(), pair = NSMenuItem(),
    event = NSMenuItem()
  var detector = Detector(), fd: Int32 = -1, buffer = "", last = 0.0, nextTry = 0.0, active = true
  let prefs = Preferences()
  let access = ReturnAccess.shared
  @objc func revokeReturn(_ n: Notification) {
    relock.restart()
    access.cancel()
    #if DESK_LINK
      MacRelay.shared.rotate()
    #endif
  }
  var settings: NSWindow?
  var timer: Timer?
  var screenSleeping = false
  var pending: Double?
  var wakeID = 0
  func report(_ text: String) {
    event.title = text
    prefs.log(text)
  }
  @objc func showHistory() {
    showSettings()
    DispatchQueue.main.async { NotificationCenter.default.post(name: .deskHistory, object: nil) }
  }
  @objc func showSettings() {
    if settings == nil {
      let v = NSHostingController(
        rootView: SettingsView(
          p: prefs,
          tab: CommandLine.arguments.contains("--unlock-settings")
            ? 7 : CommandLine.arguments.contains("--accessories") ? 3 : 0))
      let w = NSWindow(contentViewController: v)
      w.title = "NearDesk 设置"
      w.delegate = self
      w.titlebarAppearsTransparent = true
      w.titleVisibility = .hidden
      w.styleMask = [.titled, .closable, .miniaturizable, .fullSizeContentView]
      w.titlebarSeparatorStyle = .none
      w.isMovableByWindowBackground = true
      v.sizingOptions = []
      v.safeAreaRegions = []
      w.isReleasedWhenClosed = false
      w.setContentSize(NSSize(width: 940, height: 658))
      w.center()
      w.setFrameAutosaveName("NearDeskSettings")
      settings = w
    }
    NSApp.activate(ignoringOtherApps: true)
    settings?.deminiaturize(nil)
    settings?.makeKeyAndOrderFront(nil)
  }
  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool
  {
    showSettings()
    return true
  }
  @objc func dark() {
    screenSleeping = true
    Bark.shared.event(false)
    prefs.log("系统报告显示器已关闭")
  }
  @objc func light() {
    SignalTrace.shared.displayWoke()
    screenSleeping = false
    Bark.shared.event(true)
    if let start = pending {
      let delay = ProcessInfo.processInfo.systemUptime - start
      let input = idleTime() <= delay
      report(
        "系统报告亮屏 · " + String(format: "%.2f 秒", delay) + (input ? " · 期间有键鼠活动" : " · 期间未检测到键鼠活动"))
      pending = nil
    } else {
      prefs.log("系统报告显示器开启")
    }
  }
  func idleTime() -> Double {
    [
      CGEventType.keyDown, .flagsChanged, .mouseMoved, .leftMouseDown, .rightMouseDown,
      .scrollWheel, .leftMouseDragged, .otherMouseDown,
    ].map { CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: $0) }.min()
      ?? 0
  }
  func wakeDisplay(early: Bool = false) {
    wakeID += 1
    let serial = wakeID
    pending = ProcessInfo.processInfo.systemUptime
    report(brighten() ? (early ? "已提前请求亮屏" : "已请求亮屏") : "亮屏请求失败")
    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [self] in
      guard wakeID == serial, pending != nil, screenSleeping, idleTime() > 1.5,
        prefs.testing
          || (active && prefs.options.wake && (detector.home || detector.earlyRequest != nil)
            && locked())
      else { return }
      report(brighten() ? "未收到系统反馈，已重试一次" : "亮屏重试失败")
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 7) { [self] in
      if wakeID == serial, pending != nil {
        pending = nil
        report("未收到新的亮屏通知")
      }
      prefs.testing = false
    }
  }
  func testDisplay() {
    prefs.testing = true
    report("开始息屏测试")
    guard requestDisplaySleep() else {
      report("息屏请求失败")
      prefs.testing = false
      return
    }
    runWakeTest()
  }
  func requestDisplaySleep() -> Bool {
    let task = Process()
    task.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
    task.arguments = ["displaysleepnow"]
    do { try task.run(); return true } catch { return false }
  }
  func runWakeTest() {
    DispatchQueue.main.asyncAfter(deadline: .now() + 8) { [self] in
      guard screenSleeping else {
        report("测试中止 · 未息屏或已提前唤醒")
        prefs.testing = false
        return
      }
      wakeDisplay()
    }
  }
  func applicationDidFinishLaunching(_ note: Notification) {
    #if DESK_LINK
      MacRelay.shared.start(self)
    #endif
    DistributedNotificationCenter.default().addObserver(
      self, selector: #selector(focusSettings(_:)),
      name: Notification.Name("local.example.NearDesk.show"), object: nil)
    if CommandLine.arguments.contains("--enable-login") && !prefs.startup { prefs.login(true) }
    prefs.log(prefs.startup ? "已启动 · 登录自启已开启" : "已启动 · 登录自启未开启")
    _ = KeyboardLink.shared
    active = prefs.options.enabled
    if active && locked() && CommandLine.arguments.contains("--resume-away") {
      detector.away = true
      screenSleeping = true
      prefs.log("更新后继续等待返回")
    }
    prefs.pair = { [weak self] in self?.enroll() }
    prefs.test = { [weak self] in self?.testDisplay() }
    prefs.changed = { [weak self] old in
      guard let self else { return }
      let o = self.prefs.options
      var departureOnly = old
      departureOnly.awayRelock = o.awayRelock
      departureOnly.awayIdleMinutes = o.awayIdleMinutes
      if old.relocks != o.relocks || old.relockMinutes != o.relockMinutes { self.relock.restart() }
      if old.enabled != o.enabled || old.lock != o.lock { self.relock = AwayRelock() }
      departureOnly.lossConfirmation = o.lossConfirmation
      departureOnly.sleepAfterLock = o.sleepAfterLock
      departureOnly.ignoreWeakRebound = o.ignoreWeakRebound
      if old.filtersRebound != o.filtersRebound { self.detector.reboundBase = nil }
      departureOnly.smartReturn = o.smartReturn
      if old.smart != o.smart { self.detector.stopBoost() }
      if departureOnly == o { return }
      var displayOnly = old
      displayOnly.wakeRSSI = o.wakeRSSI
      displayOnly.wakeCount = o.wakeCount
      if displayOnly == o {
        self.detector.displayHits.removeAll()
        return
      }
      #if DESK_LINK
        if MacRelay.shared.applyingTiming {
          var timing = old
          timing.nearbySeconds = o.nearbySeconds
          timing.idle = o.idle
          timing.delay = o.delay
          if timing == o { return }
        }
      #endif
      self.access.cancel()
      self.active = o.enabled
      self.toggle.state = self.active ? .on : .off
      if old.enabled != o.enabled {
        self.detector = Detector()
        self.report(self.active ? "已恢复工位感知" : "已暂停工位感知")
      } else if old.near != o.near || old.far != o.far || old.hits != o.hits || old.quick != o.quick
        || old.wake != o.wake
      {
        self.detector.displayHits = []
        self.detector.near = []
        self.detector.lastGood = ProcessInfo.processInfo.systemUptime
        self.detector.weakSince = nil
        self.detector.departureSamples = []
        self.detector.fadingSince = nil
        self.detector.reboundBase = nil
        self.detector.nearbyHits = []
        self.detector.deskHits = []
      }
      self.icon(self.active ? "iphone" : "pause.circle")
    }
    let nc = NSWorkspace.shared.notificationCenter
    for event in ["com.apple.screenIsUnlocked"] {
      DistributedNotificationCenter.default().addObserver(
        self, selector: #selector(revokeReturn(_:)), name: Notification.Name(event), object: nil)
    }
    nc.addObserver(
      self, selector: #selector(revokeReturn(_:)),
      name: NSWorkspace.sessionDidResignActiveNotification, object: nil)
    nc.addObserver(
      self, selector: #selector(dark), name: NSWorkspace.screensDidSleepNotification, object: nil)
    nc.addObserver(
      self, selector: #selector(light), name: NSWorkspace.screensDidWakeNotification, object: nil)
    let menu = classicMenu
    menu.delegate = self
    for row in [state, attendance, detail, event, NSMenuItem.separator(), toggle, pair] {
      menu.addItem(row)
    }
    state.title = "NearDesk · 等待连接"
    detail.title = "USB · 离线"
    event.title = "NearDesk 已启动"
    toggle.title = "启用工位感知"
    toggle.state = active ? .on : .off
    toggle.target = self
    toggle.action = #selector(pause)
    let durations = NSMenu()
    for m in [15, 30, 60, 0] {
      let option = durations.addItem(withTitle: m == 0 ? "立即恢复" : "\(m) 分钟", action: #selector(pauseTimed(_:)), keyEquivalent: "")
      option.tag = m
      option.target = self
    }
    temporary.submenu = durations
    menu.addItem(temporary)
    pair.title = "开启 3 分钟配对"
    pair.target = self
    pair.action = #selector(enroll)
    pair.isHidden = true
    menu.addItem(withTitle: "运行记录…", action: #selector(showHistory), keyEquivalent: "").target =
      self
    let prefsItem = menu.addItem(
      withTitle: "设置…", action: #selector(showSettings), keyEquivalent: ",")
    prefsItem.target = self
    let main = NSMenu()
    let appMenu = NSMenu()
    let root = NSMenuItem()
    main.addItem(root)
    root.submenu = appMenu
    appMenu.addItem(withTitle: "设置…", action: #selector(showSettings), keyEquivalent: ",").target =
      self
    appMenu.addItem(
      withTitle: "关闭窗口", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
    appMenu.addItem(
      withTitle: "退出 NearDesk", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    NSApp.mainMenu = main
    menu.addItem(.separator())
    menu.addItem(
      withTitle: "退出 NearDesk", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    item.button?.target = self
    item.button?.action = #selector(openPanel)
    icon("iphone.slash")
    if CommandLine.arguments.contains("--settings") { showSettings() }
    timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in self?.tick() }
    timer?.tolerance = 0.1
    RunLoop.main.add(timer!, forMode: .common)
    NSWorkspace.shared.notificationCenter.addObserver(
      self, selector: #selector(reset), name: NSWorkspace.willSleepNotification, object: nil)
  }
  let cacheQueue = DispatchQueue(label: "NearDesk.status", qos: .utility)
  var cachedEvent = ""
  var lastSymbol = ""
  var lastReport = ""
  var lastCache = 0.0
  lazy var cacheURL: URL = {
    let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(
      "Library/Caches/DeskPresenceOpen")
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir.appendingPathComponent("status.txt")
  }()
  func icon(_ n: String) {
    if prefs.state != state.title { prefs.state = state.title }
    if prefs.detail != detail.title { prefs.detail = detail.title }
    if prefs.live && settings?.occlusionState.contains(.visible) == true {
      prefs.objectWillChange.send()
    }
    let symbol =
      ["手机": "iphone", "无线电波": "dot.radiowaves.left.and.right", "锁": "lock.fill"][
        prefs.options.symbol] ?? n
    let report = state.title + " · " + detail.title + " · " + event.title
    let now = ProcessInfo.processInfo.systemUptime
    if report != lastReport
      && (now - lastCache > 15 || symbol != lastSymbol || event.title != cachedEvent)
    {
      lastReport = report
      lastCache = now
      cachedEvent = event.title
      let url = cacheURL
      cacheQueue.async { try? report.write(to: url, atomically: true, encoding: .utf8) }
    }
    guard lastSymbol != symbol else {
      item.button?.toolTip = state.title
      return
    }
    lastSymbol = symbol
    item.button?.image =
      NSImage(systemSymbolName: symbol, accessibilityDescription: "NearDesk")
      ?? NSImage(systemSymbolName: "iphone", accessibilityDescription: "NearDesk")
    item.button?.toolTip = state.title
  }
  let temporary = NSMenuItem()
  @objc func pauseTimed(_ sender: NSMenuItem) { prefs.pauseFor(sender.tag) }
  private var nextDuration = 0.0
  private func refreshDuration(_ now: Double) {
    guard let b = item.button else { return }
    guard active && detector.home && prefs.mode == 2 && UserDefaults.standard.bool(forKey: "showSeatClock") else {
      if !b.title.isEmpty { b.title = ""; b.imagePosition = .imageOnly }
      nextDuration = 0
      return
    }
    guard now >= nextDuration else { return }
    nextDuration = now + 5
    let day = DeskDay(prefs.attendanceSnapshot())
    guard let start = day.current else { b.title = ""; return }
    let minutes = max(0, Int(day.end.timeIntervalSince(start)) / 60)
    b.imagePosition = .imageLeading
    b.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
    b.title = String(format: " %d:%02d", minutes / 60, minutes % 60)
  }
  @objc func pause() { prefs.options.enabled.toggle() }
  @objc func enroll() {
    if fd >= 0 {
      let b = Array("PAIR\n".utf8)
      _ = Darwin.write(fd, b, b.count)
    }
  }
  @objc func reset() {
    relock = AwayRelock()
    DeskReminders.shared.resetPresence()
    access.cancel()
    if fd >= 0 {
      if let source = reader {
        reader = nil
        source.cancel()
      } else {
        close(fd)
      }
    }
    prefs.telemetry = []
    prefs.firmware = ""
    nextInfo = 0
    nextTry = 0
    prefs.mode = -1
    prefs.points = []
    SignalTrace.shared.reset()
    prefs.log("C3 连接中断")
    fd = -1
    buffer = ""
    detector = Detector()
    state.title = "C3 离线 · 自动暂停"
    detail.title = "请检查 USB"
    pair.isHidden = true
    icon("iphone.slash")
  }
  var nextInfo = 0.0
  var reader: DispatchSourceRead?
  var chunk = [UInt8](repeating: 0, count: 2048)
  func tick() {
    let now = ProcessInfo.processInfo.systemUptime
    prefs.resumeIfDue(Date())
    refreshDuration(now)
    DeskReminders.shared.observe(detector, active: active && !prefs.testing && fd >= 0 && now - last < 4,
      secure: locked(), now: now)
    if fd < 0 {
      guard now >= nextTry else { return }
      nextTry = now + 1
      guard let p = usbPath(vendor: 12346, product: 4097) else { return }
      fd = Darwin.open(p, O_RDWR | O_NOCTTY | O_NONBLOCK)
      guard fd >= 0 else { return }
      var t = termios()
      guard ioctl(fd, TIOCEXCL) == 0, tcgetattr(fd, &t) == 0 else {
        reset()
        return
      }
      cfmakeraw(&t)
      cfsetspeed(&t, 115200)
      tcsetattr(fd, TCSANOW, &t)
      tcflush(fd, TCIFLUSH)
      let handle = fd
      let source = DispatchSource.makeReadSource(fileDescriptor: handle, queue: .main)
      source.setEventHandler { [weak self] in
        guard let self, self.fd == handle else { return }
        if self.reader?.data == 0 {
          self.reset()
          return
        }
        self.tick()
      }
      source.setCancelHandler { close(handle) }
      reader = source
      source.resume()
      last = now
    }
    if now - last > 4 {
      reset()
      return
    }
    let count = Darwin.read(fd, &chunk, chunk.count)
    if count < 0 && errno != EAGAIN && errno != EINTR {
      reset()
      return
    }
    guard count > 0 else { return }
    buffer += String(decoding: chunk.prefix(count), as: UTF8.self)
    let lines = buffer.components(separatedBy: "\n")
    buffer = lines.last ?? ""
    if buffer.count > 512 { buffer = "" }
    if let info = lines.dropLast().last(where: { $0.hasPrefix("C3INFO ") }) {
      let fields = info.split(whereSeparator: { $0.isWhitespace })
      let stats = fields.dropFirst(2).compactMap { Int($0) }
      if fields.count == 8 && stats.count == 6 && stats.allSatisfy({ $0 >= 0 }) {
        prefs.firmware = String(fields[1])
        prefs.telemetry = stats
      }
    }
    let boost = detector.boostUntil > now && detector.away && prefs.options.smart
      && active && !prefs.testing && access.gate.armed && access.ready
    if !boost { detector.stopBoost() }
    let frames = lines.dropLast().filter { $0.hasPrefix("DESK1 ") || (boost && $0.hasPrefix("FAST1 ")) }
    guard let line = frames.last else { return }
    // A coalesced read is at most one hit. An intervening weak report breaks the streak.
    if boost {
      for frame in frames.dropLast() {
        let v = frame.split(whereSeparator: { $0.isWhitespace }).dropFirst().compactMap { Int($0) }
        guard v.count == 6, v[0] == 2, v[1] == 1, v[4] < 12000, v[5] >= detector.lastCount else {
          detector.stopBoost()
          access.cancel()
          return
        }
        if v[3] >= 1500 || v[2] < max(prefs.options.near, -62) || v[2] >= 0 {
          detector.near.removeAll()
        }
      }
    }
    let a = line.split(whereSeparator: { $0.isWhitespace }).dropFirst().compactMap { Int($0) }
    guard a.count == 6 else { return }
    if prefs.mode != a[0] { prefs.log(a[0] == 2 ? "C3 已连接 · iPhone 已绑定" : "C3 已连接 · 等待配对") }
    if frames.contains(where: { $0.hasPrefix("DESK1 ") }) { prefs.record(a) }
    if a[0] == 2 && now >= nextInfo {
      nextInfo = now + 5
      let msg = Array("INFO\n".utf8)
      _ = Darwin.write(fd, msg, msg.count)
    }
    prefs.latestSample = a
    last = now
    pair.isHidden = a[0] != 0
    detail.title =
      a[0] != 2 ? "USB 已连接" : a[3] > 3_600_000 ? "等待手机广播" : "信号 \(a[2]) dBm · \(a[3]/1000) 秒前"
    guard active else {
      state.title = "已暂停"
      icon("pause.circle")
      return
    }
    let wasHome = detector.home
    let wasAway = detector.away
    let action = detector.step(
      a, now: now, idle: idleTime(), locked: locked(), options: prefs.options)
    if action == .wake && !prefs.testing {
      wakeDisplay(early: prefs.options.quick && !detector.home)
      if prefs.options.smart && prefs.supportsBurst && detector.away && access.gate.armed && access.ready {
        let command = Array("BURST\n".utf8)
        if Darwin.write(fd, command, command.count) == command.count {
          if prefs.options.quick { detector.near.removeAll() }
          detector.boostUntil = now + 12
        }
      }
    }
    SignalTrace.shared.record(a, detector: detector, action: action, options: prefs.options,
      extra: line.hasPrefix("FAST1 "), testing: prefs.testing)
    if !wasHome && detector.home { prefs.log(wasAway ? "回到工位" : "确认在座") }
    if !wasAway && detector.away { prefs.log("确认离开") }
    state.title = detector.status
    icon(detector.home ? "iphone.radiowaves.left.and.right" : "iphone")
    if !detector.home && !detector.away { access.cancel() }
    access.sample(
      a, home: detector.home, opts: prefs.options, idle: idleTime,
      awake: { [weak self] in self?.screenSleeping == false }
    ) { [weak self] text in
      self?.report(text)
    }
    if detector.away && prefs.options.relocks && frames.count > 1 {
      for frame in frames.dropLast() {
        let v = frame.split(whereSeparator: { $0.isWhitespace }).dropFirst().compactMap { Int($0) }
        if v.count != 6 || v[0] != 2 || v[1] != 1 || v[4] >= 12000
          || (v[3] < 5000 && v[2] >= prefs.options.far) { relock.restart() }
      }
    }
    let repeatLock = relock.evaluate(detector, wasHome: wasHome, sample: a, now: now,
      options: prefs.options, testing: prefs.testing, unlocked: localUnlocked(),
      busy: remoteOrUnknown(), idle: relockIdle())
    if action == .lock || repeatLock {
      if prefs.options.relocks && (remoteOrUnknown() || !localUnlocked()) {
        relock.restart()
        prefs.log("远程连接中或会话状态不明，暂缓锁屏")
        return
      }
      if repeatLock && relockIdle() < Double(max(prefs.options.relockMinutes * 60, prefs.options.idle)) { return }
      access.cancel()
      let token = access.generation
      let allowed = access.ready && prefs.options.wake && !prefs.testing
        && (!repeatLock || relock.permitsReturn)
      let requestedAt = ProcessInfo.processInfo.systemUptime
      let wakeAtLock = wakeID
      let sleepRequested = prefs.options.sleepsOnDeparture && !prefs.testing
      let initiated = !locked() && lockMac()
      if initiated && !repeatLock { SignalTrace.shared.requestedLock() }
      report(initiated ? (repeatLock ? "离座期间空闲，已请求重新锁屏" : "已请求锁屏") : "未发起自动锁屏")
      DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
        guard let self else { return }
        let success = locked()
        if self.access.generation == token && self.detector.away && self.active && allowed
          && self.access.ready
        {
          self.access.gate.confirm(initiated: initiated, locked: success, enabled: true)
        }
        self.report(success ? "已确认系统锁屏" : "未确认锁屏，请手动锁屏")
        // Only this automatic lock may turn off the display. Never delay or reset the return gate.
        guard initiated, success, sleepRequested, self.active, !self.prefs.testing,
          self.access.generation == token, self.wakeID == wakeAtLock, !self.screenSleeping,
          self.detector.canSleepAfterLock(self.prefs.options,
            elapsed: ProcessInfo.processInfo.systemUptime - requestedAt, idle: self.idleTime()),
          locked()
        else { return }
        self.prefs.log(self.requestDisplaySleep() ? "离开锁定后已请求熄屏" : "熄屏请求失败")
      }
    }
  }
}
