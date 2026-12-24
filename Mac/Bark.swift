import LocalAuthentication
import Security
import SwiftUI
import UserNotifications

private final class NoRedirect: NSObject, URLSessionTaskDelegate {
  func urlSession(
    _ session: URLSession, task: URLSessionTask,
    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
    completionHandler: @escaping (URLRequest?) -> Void
  ) { completionHandler(nil) }
}

final class Bark: ObservableObject {
  static let shared = Bark()
  private let defaults = UserDefaults.standard
  private let session = URLSession(
    configuration: .ephemeral, delegate: NoRedirect(), delegateQueue: nil)
  @Published var enabled = UserDefaults.standard.bool(forKey: "barkEnabled") {
    didSet { defaults.set(enabled, forKey: "barkEnabled") }
  }
  @Published var wake = UserDefaults.standard.object(forKey: "barkWake") as? Bool ?? true {
    didSet { defaults.set(wake, forKey: "barkWake") }
  }
  @Published var sleep = UserDefaults.standard.object(forKey: "barkSleep") as? Bool ?? true {
    didSet { defaults.set(sleep, forKey: "barkSleep") }
  }
  @Published var configured = UserDefaults.standard.bool(forKey: "barkReady")
  @Published var result = ""
  private var lastState: Bool?
  private var query: [String: Any] {
    [
      kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "com.example.NearDesk.Open.Bark",
      kSecAttrAccount as String: "device", kSecAttrSynchronizable as String: false,
    ]
  }
  func save(_ input: String) {
    let key = input.trimmingCharacters(in: .whitespacesAndNewlines)
    guard key.range(of: "^[a-zA-Z0-9_-]{8,128}$", options: .regularExpression) != nil else {
      result = "请只输入设备密钥"
      return
    }
    let data = [kSecValueData as String: Data(key.utf8)]
    var code = SecItemUpdate(query as CFDictionary, data as CFDictionary)
    if code == errSecItemNotFound {
      code = SecItemAdd(query.merging(data) { $1 } as CFDictionary, nil)
    }
    guard code == errSecSuccess else {
      result = "钥匙串保存失败"
      return
    }
    configured = true
    defaults.set(true, forKey: "barkReady")
    enabled = true
    result = "已保存到本机钥匙串"
  }
  func remove() {
    let code = SecItemDelete(query as CFDictionary)
    if code == errSecSuccess || code == errSecItemNotFound {
      configured = false
      enabled = false
      defaults.set(false, forKey: "barkReady")
      result = "已移除"
    } else {
      result = "移除失败"
    }
  }
  private var previousEvent: Date?
  func event(_ lit: Bool) {
    guard lastState != lit else { return }
    let now = Date()
    let elapsed = previousEvent.map { now.timeIntervalSince($0) }
    lastState = lit
    previousEvent = now
    guard enabled, lit ? wake : sleep else { return }
    send(ScreenNotice(lit: lit, date: now, elapsed: elapsed))
  }
  func send(_ notice: ScreenNotice) {
    guard configured else { return }
    var q = query
    q[kSecReturnData as String] = true
    let context = LAContext()
    context.interactionNotAllowed = true
    q[kSecUseAuthenticationContext as String] = context
    var item: CFTypeRef?
    guard SecItemCopyMatching(q as CFDictionary, &item) == errSecSuccess, let data = item as? Data,
      let key = String(data: data, encoding: .utf8)
    else {
      result = "无法读取本机钥匙串"
      return
    }
    var request = URLRequest(url: URL(string: "https://api.day.app/push")!, timeoutInterval: 10)
    request.httpMethod = "POST"
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    request.httpBody = try? JSONEncoder().encode([
      "device_key": key, "title": notice.title, "body": notice.body, "group": "NearDesk",
    ])
    result = "正在发送…"
    session.dataTask(with: request) { data, response, _ in
      let json = (try? JSONSerialization.jsonObject(with: data ?? Data())) as? [String: Any]
      let ok = (response as? HTTPURLResponse)?.statusCode == 200 && json?["code"] as? Int == 200
      DispatchQueue.main.async {
        self.result = ok ? "Bark 已接收 · " + notice.title + " · " + notice.time : "发送失败，请检查设备密钥或网络"
      }
    }.resume()
  }
}

final class DeskReminders: NSObject, ObservableObject, UNUserNotificationCenterDelegate {
  static let shared = DeskReminders()
  private let defaults = UserDefaults.standard
  @Published var sitMinutes = UserDefaults.standard.integer(forKey: "sitMinutes") {
    didSet { defaults.set(sitMinutes, forKey: "sitMinutes") }
  }
  @Published var awayUnlockAlert = UserDefaults.standard.bool(forKey: "awayUnlockAlert") {
    didSet { defaults.set(awayUnlockAlert, forKey: "awayUnlockAlert") }
  }
  @Published var lowBatteryAlert = UserDefaults.standard.bool(forKey: "lowBatteryAlert") {
    didSet { defaults.set(lowBatteryAlert, forKey: "lowBatteryAlert") }
  }
  @Published private(set) var local = UserDefaults.standard.bool(forKey: "localDeskAlerts")
  @Published private(set) var permissionNote = ""
  @Published private(set) var requesting = false
  private var clock = PresenceReminderClock()
  private var battery = BatteryReminderLatch(
    low: Set(UserDefaults.standard.stringArray(forKey: "lowBatterySent") ?? []))

  func setLocal(_ on: Bool) {
    guard !requesting else { return }
    permissionNote = ""
    guard on else {
      local = false
      defaults.set(false, forKey: "localDeskAlerts")
      return
    }
    requesting = true
    UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { allowed, _ in
      DispatchQueue.main.async {
        self.requesting = false
        self.local = allowed
        self.defaults.set(allowed, forKey: "localDeskAlerts")
        if !allowed { self.permissionNote = "请在系统设置的「通知」中允许 NearDesk 发送通知。" }
      }
    }
  }

  func userNotificationCenter(
    _ center: UNUserNotificationCenter, willPresent notification: UNNotification,
    withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
  ) { completionHandler([.banner, .sound]) }

  func resetPresence() { clock = PresenceReminderClock() }
  func authorizedUnlock() {
    clock.authorizedUnlock(at: ProcessInfo.processInfo.systemUptime)
  }

  func observe(
    _ detector: Detector, active: Bool, secure: @autoclosure () -> Bool, now: TimeInterval
  ) {
    guard active && (sitMinutes > 0 || awayUnlockAlert) else {
      resetPresence()
      return
    }
    let returning = !detector.near.isEmpty || !detector.displayHits.isEmpty
      || detector.earlyRequest.map { now - $0 < 6 } == true
    guard let trigger = clock.observe(
      seated: detector.home, clearlyAway: detector.away && !returning, locked: secure(),
      recentSignal: now - detector.lastGood < 5, now: now,
      sitMinutes: sitMinutes, alertAway: awayUnlockAlert
    ) else { return }
    switch trigger {
    case .stretch(let minutes):
      notify("已连续在座 \(minutes) 分钟，起来活动一下吧", icon: "figure.stand")
    case .awayUnlock:
      guard let session = CGSessionCopyCurrentDictionary() as? [String: Any],
        session["kCGSSessionOnConsoleKey"] as? Bool == true,
        session["kCGSSessionUserIDKey"] as? UInt32 == getuid(),
        session["CGSSessionScreenIsLocked"] as? Bool != true else { return }
      notify("手机仍处于离座状态，Mac 已解锁，请确认是否本人操作", icon: "lock.trianglebadge.exclamationmark")
    }
  }

  #if DESK_LINK
  func batteries(_ current: [AccessoryCharge]) {
    guard lowBatteryAlert else { return }
    let old = battery.low
    let now = Date()
    var levels: [String] = []
    for reading in current where reading.isMouse || reading.isKeyboard {
      let key = reading.id + ":" + (reading.model ?? "")
      guard battery.observe(id: key, percent: reading.percent,
        age: now.timeIntervalSince(reading.sampled), cached: reading.lastKnown == true),
        let percent = reading.percent else { continue }
      let device = reading.isMouse ? "鼠标" : "键盘"
      let message = "\(device)剩余 \(percent)%"
      if !levels.contains(message) { levels.append(message) }
    }
    if old != battery.low { defaults.set(Array(battery.low), forKey: "lowBatterySent") }
    if !levels.isEmpty {
      notify(levels.joined(separator: "，") + "，请及时充电", icon: "battery.25percent")
    }
  }
  #endif

  private func notify(_ title: String, icon: String) {
    if local {
      let center = UNUserNotificationCenter.current()
      center.delegate = self
      let content = UNMutableNotificationContent()
      content.title = "NearDesk"
      content.body = title
      content.sound = .default
      center.add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)) {
        error in
        if error != nil {
          DispatchQueue.main.async { self.permissionNote = "本机通知未送达，请检查系统通知权限。" }
        }
      }
    }
    let bark = Bark.shared
    if bark.enabled && bark.configured { bark.send(ScreenNotice(reminder: title)) }
    #if DESK_LINK
      MacRelay.shared.reminder(title, icon: icon)
      #if CLOUD_PUSH
        if defaults.bool(forKey: "phoneLink") && !bark.enabled { AlertFeed.remind(title) }
      #endif
    #endif
  }
}

private struct ReminderSettings: View {
  @ObservedObject private var reminders = DeskReminders.shared
  @Environment(\.accessibilityReduceMotion) private var reduced
  #if DESK_LINK
    @AppStorage("phoneLink") private var phoneLink = false
  #endif

  var body: some View {
    DeskCard("工位提醒", tone: Paper.lime) {
      DeskChoices(title: "久坐提醒", icon: "figure.stand", values: [0, 60, 90, 120],
        selection: $reminders.sitMinutes) { $0 == 0 ? "关闭" : "\($0) 分钟" }
      if reminders.sitMinutes > 0 {
        Text("连续在座时提醒一次，离座后重新计时。")
          .font(.callout).foregroundStyle(.secondary)
          .transition(.opacity)
      }
      Divider()
      Toggle(isOn: $reminders.awayUnlockAlert) {
        Label("离座后 Mac 解锁", systemImage: "lock.trianglebadge.exclamationmark")
      }
      if reminders.awayUnlockAlert {
        Text("仅在手机仍离座时提醒。已授权的 Face ID 解锁不提醒。")
          .font(.callout).foregroundStyle(.secondary)
          .transition(.opacity)
      }
      #if DESK_LINK
        Divider()
        Toggle(isOn: $reminders.lowBatteryAlert) {
          Label("鼠标或键盘电量低于 20%", systemImage: "battery.25percent")
        }.disabled(!phoneLink)
        if !phoneLink {
          Text("开启 iPhone 联动后可读取外设电量。").font(.callout).foregroundStyle(.secondary)
        }
      #endif
      Divider()
      Toggle(isOn: Binding(get: { reminders.local }, set: reminders.setLocal)) {
        Label("在 Mac 上通知", systemImage: "bell")
      }.disabled(reminders.requesting)
      if !reminders.permissionNote.isEmpty {
        Text(reminders.permissionNote).font(.callout).foregroundStyle(.secondary)
      }
      #if DESK_LINK
        Text("可通过 Mac 通知或 Bark 接收。未开启 Bark 时，也可通过 iPhone 原生通知在同步后接收。")
          .font(.callout).foregroundStyle(.secondary)
      #else
        Text("请开启 Mac 通知或 Bark 接收提醒。").font(.callout).foregroundStyle(.secondary)
      #endif
    }
    .animation(reduced ? nil : .smooth(duration: 0.2), value: reminders.sitMinutes)
    .animation(reduced ? nil : .smooth(duration: 0.2), value: reminders.awayUnlockAlert)
  }
}

struct BarkSettings: View {
  @ObservedObject private var bark = Bark.shared
  @State private var key = ""
  @State private var editing = false
  @State private var removing = false
  @Environment(\.accessibilityReduceMotion) var reduced
  var body: some View {
    DeskPage {
      ReminderSettings()
      DeskCard(tone:Paper.lime) {
        HStack(spacing: 12) {
          DeskBadge(symbol: "iphone.radiowaves.left.and.right")
          VStack(alignment: .leading, spacing: 4) {
            Text("发送到 iPhone").font(.headline)
            Text(bark.configured ? (bark.enabled ? "已开启 · Bark 官方服务器" : "推送已暂停") : "尚未设置设备密钥")
              .foregroundStyle(.secondary)
          }
          Spacer()
          Toggle("发送到 iPhone", isOn: $bark.enabled).labelsHidden().toggleStyle(.switch).disabled(
            !bark.configured)
        }
      }
      DeskCard("屏幕事件", tone:Paper.peach) {
        Toggle(isOn: $bark.wake) { Label("显示器亮屏", systemImage: "sun.max") }
        Divider()
        Toggle(isOn: $bark.sleep) { Label("显示器熄屏", systemImage: "moon") }
      }.disabled(!bark.enabled)
      DeskCard("设备与连接", tone:Paper.sky) {
        if bark.configured {
          HStack {
            Label("密钥已保存到本机钥匙串", systemImage: "key")
            Spacer()
            Button(editing ? "取消" : "更换密钥") {
              key = ""
              editing.toggle()
            }
            Button("移除", role: .destructive) { removing = true }
          }
        }
        if !bark.configured || editing {
          HStack {
            SecureField("Bark 设备密钥", text: $key).accessibilityIdentifier("bark-device-key")
              .textFieldStyle(.roundedBorder)
            Button("保存并开启") {
              bark.save(key)
              key = ""
              editing = false
            }.disabled(key.isEmpty)
          }
        }
        if bark.configured {
          Divider()
          HStack {
            Text(bark.result.isEmpty ? "通过蜂窝网络或 Wi-Fi 接收" : bark.result).font(.callout)
              .foregroundStyle(.secondary)
            Spacer()
            Button("发送测试", systemImage: "paperplane") { bark.send(ScreenNotice(lit: nil)) }
              .disabled(
                bark.result == "正在发送…"
              ).buttonStyle(.borderedProminent)
          }
        }
      }
      Label("推送屏幕状态、北京时间和上一次状态持续时长。Mac 离线或休眠时，通知可能无法送达。", systemImage: "info.circle").font(.callout)
        .foregroundStyle(.secondary).padding(.leading, 6)
    }.animation(reduced ? nil : .smooth(duration: 0.18), value: editing)
      .alert("移除本机 Bark 密钥并关闭通知？", isPresented: $removing) {
        Button("取消", role: .cancel) {}
        Button("移除", role: .destructive) {
          bark.remove()
          editing = false
          key = ""
        }
      }
  }
}
