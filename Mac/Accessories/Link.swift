import IOKit
import SwiftUI

func keyboardTransport() -> String {
  let query = IOServiceMatching("IOHIDDevice") as NSMutableDictionary
  query[kIOPropertyMatchKey] = ["Product": "EM-TouchFish III"]
  var iterator: io_iterator_t = 0
  guard IOServiceGetMatchingServices(kIOMainPortDefault, query, &iterator) == 0 else {
    return "状态未知"
  }
  defer { IOObjectRelease(iterator) }
  var ble = false
  while true {
    let device = IOIteratorNext(iterator)
    if device == 0 { break }
    defer { IOObjectRelease(device) }
    let transport =
      IORegistryEntryCreateCFProperty(device, "Transport" as CFString, nil, 0)?.takeRetainedValue()
      as? String
    if transport == "USB" { return "USB 已连接" }
    if transport?.contains("Bluetooth") == true { ble = true }
  }
  return ble ? "蓝牙已连接" : "离线"
}
func knownKeyboard() -> Bool {
  let raw = run("/usr/sbin/system_profiler", ["SPBluetoothDataType", "-json"])
  guard let obj = try? JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [String: Any],
    let data = obj["SPBluetoothDataType"] as? [[String: Any]]
  else { return false }
  for row in data {
    for key in ["device_connected", "device_not_connected", "device_not_connected_old"] {
      if let list = row[key] as? [[String: Any]],
        list.contains(where: { $0["EM-TouchFish III"] != nil })
      {
        return true
      }
    }
  }
  return false
}
final class KeyboardLink: ObservableObject {
  static let shared = KeyboardLink()
  @Published var state = "检测中"
  @Published var events = UserDefaults.standard.stringArray(forKey: "keyboardEvents") ?? []
  @Published var monitor = UserDefaults.standard.bool(forKey: "keyboardMonitor") {
    didSet {
      UserDefaults.standard.set(monitor, forKey: "keyboardMonitor")
      if state != "USB 已连接" { state = "检测中" }
      start()
    }
  }
  var since = Date(), known = false, visible = false
  var timer: Timer?

  private init() { if monitor || !Remaps.shared.saved.isEmpty { start() } }
  func start() {
    timer?.invalidate()
    timer = nil
    guard visible || monitor || !Remaps.shared.saved.isEmpty else { return }
    poll()
    timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.poll()
    }
    timer?.tolerance = 0.3
  }
  func poll() {
    let t = keyboardTransport()
    if t == "蓝牙已连接" { known = true }
    if t == "离线", !known, state != "未检测到键盘" {
      DispatchQueue.global().async {
        let k = knownKeyboard()
        DispatchQueue.main.async {
          if k {
            self.known = true
            self.poll()
          }
        }
      }
    }
    let value = t == "离线" ? (known ? "已配对 · 未连接" : "未检测到键盘") : t
    guard value != state else { return }
    let now = Date()
    if monitor {
      let elapsed = state == "检测中" ? "" : " · 上一状态 \(Int(now.timeIntervalSince(since))) 秒"
      let fmt = DateFormatter()
      fmt.timeZone = TimeZone(identifier: "Asia/Shanghai")
      fmt.dateFormat = "MM-dd HH:mm:ss"
      events.insert(fmt.string(from: now) + "   " + value + elapsed, at: 0)
      events = Array(events.prefix(80))
      UserDefaults.standard.set(events, forKey: "keyboardEvents")
    }
    since = now
    state = value
    if value == "蓝牙已连接" { Remaps.shared.restore() }
  }
}
