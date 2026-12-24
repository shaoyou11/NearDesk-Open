import Cocoa
import LocalAuthentication
import Security
import SwiftUI

private enum LocalLogin {
  static let key: [String: Any] = [
    kSecClass as String: kSecClassGenericPassword,
    kSecAttrService as String: "local.example.NearDesk.return.v1",
    kSecAttrAccount as String: "this-user",
    kSecAttrSynchronizable as String: false,
  ]
  static func store(_ value: String) -> Bool {
    var item = key
    item[kSecAttrLabel as String] = "NearDesk · 回到工位"
    item[kSecValueData as String] = Data(value.utf8)
    let result = SecItemAdd(item as CFDictionary, nil)
    if result == errSecDuplicateItem {
      return SecItemUpdate(
        key as CFDictionary, [kSecValueData as String: Data(value.utf8)] as CFDictionary)
        == errSecSuccess
    }
    return result == errSecSuccess
  }
  static func remove() -> Bool {
    let result = SecItemDelete(key as CFDictionary)
    return result == errSecItemNotFound || result == errSecSuccess
  }
  static func localSession() -> Bool {
    guard let session = CGSessionCopyCurrentDictionary() as? [String: Any] else { return false }
    return session["CGSSessionScreenIsLocked"] as? Bool == true
      && session["kCGSSessionOnConsoleKey"] as? Bool == true
      && session["kCGSSessionUserIDKey"] as? UInt32 == getuid()
  }
  static func field() -> (AXUIElement, pid_t)? {
    guard localSession(), AXIsProcessTrusted() else { return nil }
    let apps = NSRunningApplication.runningApplications(
      withBundleIdentifier: "com.apple.loginwindow")
    guard apps.count == 1, let app = apps.first,
      app.bundleURL?.path == "/System/Library/CoreServices/loginwindow.app"
    else { return nil }
    let pid = app.processIdentifier
    let login = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(login, 0.35)
    var item: CFTypeRef?
    guard
      AXUIElementCopyAttributeValue(login, kAXFocusedUIElementAttribute as CFString, &item)
        == .success, let item, CFGetTypeID(item) == AXUIElementGetTypeID()
    else { return nil }
    let box = item as! AXUIElement
    var owner: pid_t = 0
    var kind: CFTypeRef?
    var editable: DarwinBoolean = false
    guard AXUIElementGetPid(box, &owner) == .success, owner == pid,
      AXUIElementCopyAttributeValue(box, kAXSubroleAttribute as CFString, &kind) == .success,
      kind as? String == "AXSecureTextField",
      AXUIElementIsAttributeSettable(box, kAXValueAttribute as CFString, &editable) == .success,
      editable.boolValue
    else { return nil }
    return (box, pid)
  }
  // Only use a verified loginwindow secure field. No clipboard or global text events.
  static func fill(_ box: AXUIElement, pid: pid_t, allowed: () -> Bool) -> Bool {
    guard allowed() else { return false }
    var query = key
    query[kSecReturnData as String] = true
    let auth = LAContext()
    auth.interactionNotAllowed = true
    query[kSecUseAuthenticationContext as String] = auth
    var result: CFTypeRef?
    guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
      let bytes = result as? Data, let value = String(data: bytes, encoding: .utf8), !value.isEmpty,
      let (again, owner) = field(), owner == pid, CFEqual(again, box), allowed()
    else { return false }
    guard
      AXUIElementSetAttributeValue(box, kAXValueAttribute as CFString, value as CFString)
        == .success
    else { return false }
    return true
  }
  static func focused(_ box: AXUIElement, pid: pid_t) -> Bool {
    guard let (current, owner) = field() else { return false }
    return owner == pid && CFEqual(current, box)
  }
  static func clear(_ box: AXUIElement, pid: pid_t) {
    guard focused(box, pid: pid) else { return }
    AXUIElementSetAttributeValue(box, kAXValueAttribute as CFString, "" as CFString)
  }
  static func confirm(_ box: AXUIElement, pid: pid_t, allowed: () -> Bool) -> Bool {
    guard focused(box, pid: pid), allowed(),
      let down = CGEvent(keyboardEventSource: nil, virtualKey: 36, keyDown: true),
      let up = CGEvent(keyboardEventSource: nil, virtualKey: 36, keyDown: false)
    else { return false }
    down.flags = []
    up.flags = []
    down.postToPid(pid)
    up.postToPid(pid)
    return true
  }
}
final class ReturnAccess: ObservableObject {
  static let shared = ReturnAccess()
  let defaults = UserDefaults.standard
  @Published private(set) var enabled = UserDefaults.standard.bool(forKey: "returnEnabled")
  @Published private(set) var configured = UserDefaults.standard.bool(forKey: "returnConfigured")
  @Published var hours =
    (try? JSONDecoder().decode(
      WorkHours.self, from: UserDefaults.standard.data(forKey: "returnHours") ?? Data()))
    ?? WorkHours()
  {
    didSet {
      cancel()
      defaults.set(try? JSONEncoder().encode(hours), forKey: "returnHours")
    }
  }
  @Published var note = ""
  var gate = ReturnGate()
  private var warmedGeneration: Int?
  var generation = 0
  var observedCount: Int?
  private var pending = false
  var phoneReady: Bool { configured && hours.allows(Date()) && AXIsProcessTrusted() }
  var ready: Bool { enabled && phoneReady }
  func manual(
    idle: @escaping () -> Double, awake: @escaping () -> Bool,
    authorized: @escaping () -> Bool, log: @escaping (String) -> Void
  ) -> Bool {
    guard !pending, phoneReady, LocalLogin.localSession(), idle() > 2, authorized() else {
      return false
    }
    cancel()
    let token = generation
    let until = ProcessInfo.processInfo.systemUptime + 5
    let allowed = {
      self.generation == token && self.phoneReady && authorized() && idle() > 2
        && ProcessInfo.processInfo.systemUptime < until && LocalLogin.localSession()
    }
    func attempt() {
      guard allowed() else { return }
      guard awake(), let (box, pid) = LocalLogin.field() else {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: attempt)
        return
      }
      guard LocalLogin.fill(box, pid: pid, allowed: { awake() && allowed() }) else {
        log("Face ID 请求未能提交，保持锁定")
        return
      }
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
        if !LocalLogin.confirm(box, pid: pid, allowed: { awake() && allowed() }) {
          if idle() > 2 { LocalLogin.clear(box, pid: pid) }
          log("Face ID 授权或焦点变化，已取消")
        } else { DeskReminders.shared.authorizedUnlock() }
      }
    }
    DispatchQueue.main.async(execute: attempt)
    return true
  }
  func cancel() {
    gate.cancel()
    generation += 1
    observedCount = nil
    pending = false
  }
  func setEnabled(_ yes: Bool) {
    cancel()
    enabled = yes && configured && AXIsProcessTrusted()
    defaults.set(enabled, forKey: "returnEnabled")
    note = yes && !enabled ? "需要先完成本机设置并允许辅助功能。" : ""
  }
  func save(_ secret: String) -> Bool {
    guard AXIsProcessTrusted(), LocalLogin.store(secret) else { return false }
    configured = true
    defaults.set(true, forKey: "returnConfigured")
    setEnabled(true)
    return true
  }
  func forget() {
    setEnabled(false)
    guard LocalLogin.remove() else {
      note = "未能清除钥匙串项目，请检查钥匙串。"
      return
    }
    configured = false
    defaults.set(false, forKey: "returnConfigured")
    note = "本机凭据已移除"
  }
  func sample(
    _ a: [Int], home: Bool, opts: Options, idle: @escaping () -> Double,
    awake: @escaping () -> Bool, log: @escaping (String) -> Void
  ) {
    guard gate.armed || pending else { return }
    let now = ProcessInfo.processInfo.systemUptime
    let valid = ready && opts.enabled && opts.lock && opts.wake && LocalLogin.localSession()
    if opts.smart && valid && gate.armed && !home && warmedGeneration != generation
      && a[3] < 1500 && a[2] >= max(opts.near, -62) && a[2] < 0 && awake() && idle() > 2 {
      warmedGeneration = generation
      // Read-only AX warm-up. Never retain a field or obtain credentials before final validation.
      DispatchQueue.global(qos: .userInitiated).async { _ = LocalLogin.field() }
    }
    if pending {
      if !valid || !home || a[0] != 2 || a[1] != 1 || a[4] >= 12000 || a[3] >= 1500
        || a[2] >= 0 || a[2] < max(opts.near, -65) || a[5] < (observedCount ?? 0)
      {
        cancel()
        log("返回条件变化，已取消提交")
      }
      return
    }
    observedCount = a[5]
    guard gate.accept(a, now: now, valid: valid, atDesk: home, near: opts.near, required: opts.hits)
    else { return }
    guard idle() > 2 else {
      log("已有键鼠操作，请手动解锁")
      return
    }
    let token = generation
    let received = now - Double(a[3]) / 1000
    pending = true
    let allowed = {
      self.generation == token && self.pending && self.ready && idle() > 2
        && ProcessInfo.processInfo.systemUptime - received < 1.8 && LocalLogin.localSession()
    }
    func waitForField() {
      guard self.generation == token else { return }
      guard allowed() else {
        self.pending = false
        log("系统未就绪或条件变化，已取消解锁")
        return
      }
      guard awake(), let (box, pid) = LocalLogin.field() else {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08, execute: waitForField)
        return
      }
      guard LocalLogin.fill(box, pid: pid, allowed: { awake() && allowed() }) else {
        self.pending = false
        log("系统输入框或本机钥匙串不可用，保持锁定")
        return
      }
      // Let loginwindow process the value change before sending one targeted Return.
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
        let sent = LocalLogin.confirm(box, pid: pid, allowed: { awake() && allowed() })
        if self.generation == token { self.pending = false }
        guard sent else {
          if idle() > 2 { LocalLogin.clear(box, pid: pid) }
          log("焦点或授权已变化，未提交回车")
          return
        }
        SignalTrace.shared.submittedUnlock()
        log("已向系统登录窗口发送一次回车")
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
          if !locked() {
            log("已确认系统解除锁定")
            return
          }
          guard self.generation == token else { return }
          if idle() > 2.8 { LocalLogin.clear(box, pid: pid) }
          self.setEnabled(false)
          log("回车后仍锁定，已关闭自动解锁，未重试")
        }
      }
    }
    log("已确认近距离信号，等待系统登录窗口")
    waitForField()
  }
}
