import Foundation
import SwiftUI

// HID usages, scoped to the TouchFish BLE service. Never change the system-wide map.
enum HIDMap {
  static let match =
    #"{"Product":"EM-TouchFish III","Transport":"Bluetooth Low Energy","PrimaryUsagePage":1,"PrimaryUsage":6}"#
  static let prefix = ["/usr/bin/hidutil", "property", "--matching", match]
  static let consumer: [UInt8: Int] = [
    1: 0xe9, 2: 0xea, 3: 0x6f, 4: 0x70, 6: 0xb6, 7: 0xb5, 8: 0xcd, 10: 0xe2,
  ]
  static func usage(_ key: BindingData) -> Int? {
    if key.mode == 2, let id = key.bytes.first, let c = consumer[id] { return 0xc_0000_0000 + c }
    if key.mode == 1, key.bytes.count == 8, key.bytes.dropFirst(3).allSatisfy({ $0 == 0 }),
      key.bytes[2] >= 4
    {
      return 0x7_0000_0000 + Int(key.bytes[2])
    }
    return nil
  }
  static func parse(_ text: String) throws -> [Int: Int] {
    guard text.components(separatedBy: "UserKeyMapping").count == 2,
      let start = text.firstIndex(of: "(")
    else { throw Issue("没有找到唯一的蓝牙键盘") }
    let value = String(text[start...]).trimmingCharacters(in: .whitespacesAndNewlines)
    if value == "(null)" { return [:] }
    guard
      let rows = try? PropertyListSerialization.propertyList(from: Data(value.utf8), format: nil)
        as? [[String: Any]]
    else { throw Issue("无法核对系统映射") }
    var result = [Int: Int]()
    for row in rows {
      guard let a = row["HIDKeyboardModifierMappingSrc"],
        let b = row["HIDKeyboardModifierMappingDst"], let x = Int(String(describing: a)),
        let y = Int(String(describing: b)), result[x] == nil
      else { throw Issue("存在其他映射，未覆盖") }
      result[x] = y
    }
    return result
  }
  static func read() throws -> [Int: Int] {
    try parse(run(prefix[0], Array(prefix.dropFirst()) + ["--get", "UserKeyMapping"]))
  }
  static func write(_ map: [Int: Int], before old: [Int: Int]) throws {
    let current = try read()
    guard current.isEmpty || current == old else { throw Issue("该键盘已有其他映射，未覆盖") }
    if current == map { return }
    let rows = map.map {
      ["HIDKeyboardModifierMappingSrc": $0.key, "HIDKeyboardModifierMappingDst": $0.value]
    }
    let json = try JSONSerialization.data(withJSONObject: ["UserKeyMapping": rows])
    _ = run(
      prefix[0], Array(prefix.dropFirst()) + ["--set", String(decoding: json, as: UTF8.self)])
    guard try read() == map else { throw Issue("系统未确认改键，请检查输入监控权限") }
  }
}
final class Remaps: ObservableObject {
  static let shared = Remaps()
  @Published var saved =
    (try? JSONDecoder().decode(
      [Int: Int].self, from: UserDefaults.standard.data(forKey: "TouchFishMaps") ?? Data())) ?? [:]
  @Published var message = ""
  @Published var busy = false
  func effective(_ key: BindingData) -> BindingData {
    guard let src = HIDMap.usage(key), let dest = saved[src] else { return key }
    var k = key
    if key.mode == 1 {
      k.bytes[2] = UInt8(truncatingIfNeeded: dest)
    } else if let id = HIDMap.consumer.first(where: { $0.value + 0xc_0000_0000 == dest })?.key {
      k.bytes[0] = id
    }
    return k
  }
  func apply(_ next: [Int: Int], persist: Bool = true) {
    guard !busy else { return }
    let old = saved
    busy = true
    message = "正在核对系统映射…"
    DispatchQueue.global(qos: .userInitiated).async {
      do {
        try HIDMap.write(next, before: old)
        DispatchQueue.main.async {
          if persist {
            self.saved = next
            UserDefaults.standard.set(try? JSONEncoder().encode(next), forKey: "TouchFishMaps")
          }
          self.message = next.isEmpty ? "已恢复键盘原始输出" : "本机映射已回读确认"
          self.busy = false
          KeyboardLink.shared.start()
        }
      } catch {
        DispatchQueue.main.async {
          self.message = error.localizedDescription
          self.busy = false
        }
      }
    }
  }
  func restore() {
    if !saved.isEmpty { apply(saved, persist: false) }
  }
}
