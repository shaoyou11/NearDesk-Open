import Darwin
import Foundation

struct Issue: LocalizedError {
  var message: String
  init(_ message: String) { self.message = message }
  var errorDescription: String? { message }
}
func run(_ bin: String, _ args: [String]) -> String {
  let task = Process()
  let pipe = Pipe()
  task.executableURL = URL(fileURLWithPath: bin)
  task.arguments = args
  task.standardOutput = pipe
  guard (try? task.run()) != nil else { return "" }
  let bytes = pipe.fileHandleForReading.readDataToEndOfFile()
  task.waitUntilExit()
  return String(decoding: bytes, as: UTF8.self)
}
let slots: [UInt8] = [1, 2, 3, 4, 5, 19, 22, 23]
let labels = ["按键 1", "按键 2", "按键 3", "按键 4", "按键 5", "旋钮按下", "逆时针", "顺时针"]
let media: [UInt8: String] = [
  1: "音量增加", 2: "音量减小", 3: "亮度增加", 4: "亮度减小", 6: "上一曲", 7: "下一曲", 8: "播放 / 暂停", 10: "静音",
]
let names =
  ["", "", "", ""] + Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ1234567890").map(String.init) + [
    "Return", "Esc", "⌫", "Tab", "Space", "-", "=", "[", "]", "\\", "#", ";", "'", "`", ",", ".",
    "/", "Caps",
  ] + (1...12).map { "F\($0)" } + [
    "Print", "Scroll", "Pause", "Insert", "Home", "PgUp", "Delete", "End", "PgDn", "→", "←", "↓",
    "↑",
  ]
let mods = ["⌃", "⇧", "⌥", "⌘", "右⌃", "右⇧", "右⌥", "右⌘"]
struct BindingData: Codable, Equatable {
  var mode: UInt8
  var bytes: [UInt8]
  var label: String {
    if mode == 2 { return media[bytes[0]] ?? "功能 \(bytes[0])" }
    guard mode == 1 else { return "其他模式 \(mode)" }
    let m = mods.indices.filter { Int(bytes[0]) & (1 << $0) != 0 }.map { mods[$0] }.joined()
    return m
      + bytes.dropFirst(2).filter { $0 != 0 }.map {
        Int($0) < names.count ? names[Int($0)] : "HID \($0)"
      }.joined(separator: " + ")
  }
}
struct Snapshot: Codable {
  let version: String
  let bindings: [BindingData]
  let sleepMinutes: Int?
}
func frame(_ op: UInt8, _ payload: [UInt8]) -> [UInt8] {
  var a: [UInt8] = [170, op, UInt8(payload.count + 4)]
  a += payload + [238]
  return a + [a.reduce(0, &+)]
}
final class Board {
  let fd: Int32
  var prior = termios()
  var configured = false
  #if TESTING
    var mock: ((UInt8, [UInt8]) throws -> [UInt8])?
    init(mock: @escaping (UInt8, [UInt8]) throws -> [UInt8]) {
      self.fd = -1
      self.mock = mock
    }
  #endif
  init() throws {
    guard let path = usbPath(vendor: 4617, product: 50512) else { throw Issue("请用 USB 连接一把摸鱼三代") }
    fd = Darwin.open(path, O_RDWR | O_NOCTTY | O_NONBLOCK)
    guard fd >= 0 else { throw Issue("串口不可用，请关闭网页控制中心") }
    guard ioctl(fd, TIOCEXCL) == 0, tcgetattr(fd, &prior) == 0 else { throw Issue("串口被占用") }
    configured = true
    var t = prior
    cfmakeraw(&t)
    t.c_cflag = tcflag_t(CLOCAL | CREAD | CS8)
    cfsetspeed(&t, 9600)
    var rate: UInt32 = 921600
    guard tcsetattr(fd, TCSANOW, &t) == 0, ioctl(fd, 0x8004_5402, &rate) == 0 else {
      throw Issue("串口初始化失败")
    }
    let id = try request(1)
    guard id.count == 6, id[3] == 102 else { throw Issue("设备型号不符") }
  }
  deinit {
    if fd >= 0 {
      if configured { tcsetattr(fd, TCSANOW, &prior) }
      close(fd)
    }
  }
  func request(_ op: UInt8, _ payload: [UInt8] = []) throws -> [UInt8] {
    #if TESTING
      if let mock { return try mock(op, payload) }
    #endif
    let q = frame(op, payload)
    guard Darwin.write(fd, q, q.count) == q.count else { throw Issue("发送失败") }
    var b = [UInt8](repeating: 0, count: 256)
    var a = [UInt8]()
    for _ in 0..<90 {
      usleep(10000)
      let n = Darwin.read(fd, &b, b.count)
      if n > 0 { a += b.prefix(n) }
      if a.count >= 3 && a.count >= Int(a[2]) + 1 {
        guard a.count >= 5, a.count == Int(a[2]) + 1, a[0] == 170, a[1] == op,
          a[a.count - 2] == 238, a.last == a.dropLast().reduce(0, &+)
        else { throw Issue("回包校验失败") }
        return a
      }
    }
    throw Issue("指令 \(op) 未应答，无法确认结果")
  }
  func binding(_ slot: UInt8) throws -> BindingData {
    let a = try request(2, [1, slot])
    guard a.count == 16, a[3] == 1, a[4] == slot else { throw Issue("按键回包不符") }
    if a[13] == 2 {
      let b = try request(3, [1, slot])
      guard b.count == 9, b[3] == 1, b[4] == slot, b[6] == 2 else { throw Issue("功能回包不符") }
      return BindingData(mode: 2, bytes: [b[5]])
    }
    return BindingData(mode: a[13], bytes: Array(a[5...12]))
  }
  func sleepValue() throws -> Int {
    let s = try request(32)
    guard s.count >= 7, s[3] <= 1 else { throw Issue("休眠值无效") }
    return s[3] == 0 ? 0 : Int(s[4])
  }
  func snapshot() throws -> Snapshot {
    let a = try request(9)
    guard a.count == 12, a[3] == 102 else { throw Issue("无法识别固件") }
    let v = String(format: "TF3_v%d.%02d%02d.%02d", Int(a[4]), Int(a[5]), Int(a[6]), Int(a[7]))
    let keys = try slots.map { try binding($0) }
    let sleep = v == "TF3_v26.0114.02" ? nil : try? sleepValue()
    guard try request(9) == a else { throw Issue("连接已变化") }
    return Snapshot(version: v, bindings: keys, sleepMinutes: sleep)
  }
  func change(_ index: Int, _ old: BindingData, _ next: BindingData) throws {
    let slot = slots[index]
    guard [1, 2].contains(old.mode), try binding(slot) == old else { throw Issue("原配置已变化，请重新读取") }
    guard (next.mode == 1 && next.bytes.count == 8) || (next.mode == 2 && next.bytes.count == 1)
    else { throw Issue("配置格式无效") }
    let r = try request(next.mode == 1 ? 18 : 19, [1, slot] + next.bytes)
    guard r.count >= 8, r[5] == 119 else { throw Issue("键盘未确认，请重新读取") }
    usleep(180000)
    guard try binding(slot) == next else { throw Issue("回读不一致，请重新读取") }
  }
}
