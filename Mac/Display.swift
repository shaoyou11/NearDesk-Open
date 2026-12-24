import IOKit
import SwiftUI

private typealias CreateAV = @convention(c) (CFAllocator?, io_service_t) -> Unmanaged<CFTypeRef>?
private typealias Tx =
  @convention(c) (CFTypeRef, UInt32, UInt32, UnsafeMutableRawPointer, UInt32) -> IOReturn
struct VCP: Equatable {
  var value: Int
  var max: Int
}
final class DDC {
  private let service: CFTypeRef
  private let send: Tx
  private let read: Tx
  init() throws {
    guard let h = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_LAZY) else {
      throw Issue("无法使用 IOKit")
    }
    defer { dlclose(h) }
    guard let c = dlsym(h, "IOAVServiceCreateWithService"), let w = dlsym(h, "IOAVServiceWriteI2C"),
      let r = dlsym(h, "IOAVServiceReadI2C")
    else { throw Issue("系统未提供显示器接口") }
    send = unsafeBitCast(w, to: Tx.self)
    read = unsafeBitCast(r, to: Tx.self)
    var iter: io_iterator_t = 0
    guard
      IOServiceGetMatchingServices(
        kIOMainPortDefault, IOServiceMatching("DCPAVServiceProxy"), &iter) == 0
    else { throw Issue("找不到显示器") }
    defer { IOObjectRelease(iter) }
    var found = [CFTypeRef]()
    while true {
      let svc = IOIteratorNext(iter)
      if svc == 0 { break }
      defer { IOObjectRelease(svc) }
      guard
        IORegistryEntryCreateCFProperty(svc, "Location" as CFString, nil, 0)?.takeRetainedValue()
          as? String == "External"
      else { continue }
      if let av = unsafeBitCast(c, to: CreateAV.self)(nil, svc)?.takeRetainedValue() {
        found.append(av)
      }
    }
    guard found.count == 1 else { throw Issue("未找到唯一的外接显示器，请检查连接") }
    service = found[0]
  }
  func transmit(_ bytes: [UInt8]) throws {
    var packet = bytes + [bytes.reduce(0x6e ^ 0x51, ^)]
    let count = UInt32(packet.count)
    guard send(service, 0x37, 0x51, &packet, count) == 0 else { throw Issue("DDC/CI 请求失败") }
  }
  func get(_ code: UInt8) throws -> VCP {
    for _ in 0..<3 {
      try transmit([0x82, 1, code])
      usleep(65000)
      var b = [UInt8](repeating: 0, count: 11)
      if read(service, 0x37, 0, &b, 11) == 0 && b[0] == 0x6e && b[1] == 0x88 && b[2] == 2
        && b[3] == 0 && b[4] == code && b.reduce(0x50, ^) == 0
      {
        return VCP(value: Int(b[8]) * 256 + Int(b[9]), max: Int(b[6]) * 256 + Int(b[7]))
      }
      usleep(50000)
    }
    throw Issue("显示器未响应")
  }
  func set(_ code: UInt8, _ value: Int) throws {
    guard (0...65535).contains(value), [0x10, 0x12, 0x62, 0x60].contains(code) else {
      throw Issue("参数无效")
    }
    try transmit([0x84, 3, code, UInt8(value >> 8), UInt8(value & 255)])
    usleep(160000)
  }
}

final class ScreenControl: ObservableObject {
  static let shared = ScreenControl()
  @Published var busy = false
  @Published var pending = [UInt8: Int]()
  private var work: DispatchWorkItem?
  private var writing = false
  private var reload = false
  func adjust(_ code: UInt8, _ value: Int) {
    guard !busy, let state = values[code], (0...state.max).contains(value) else { return }
    pending[code] = value
    message = "正在调整…"
    work?.cancel()
    let task = DispatchWorkItem { [weak self] in self?.flush() }
    work = task
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.16, execute: task)
  }
  private func flush() {
    guard !writing, !busy, let code = pending.keys.sorted().first, let value = pending[code] else {
      return
    }
    let screens = readScreens().filter { CGDisplayIsBuiltin($0.id) == 0 }
    guard screens.count == 1, screens.first?.id == target else {
      pending = [:]
      refresh()
      return
    }
    writing = true
    message = "正在同步显示器…"
    DispatchQueue.global(qos: .userInitiated).async {
      let result: VCP?
      do {
        let d = try DDC()
        try d.set(code, value)
        result = try d.get(code)
      } catch { result = nil }
      DispatchQueue.main.async {
        self.writing = false
        if self.reload {
          self.reload = false
          self.pending = [:]
          self.refresh()
          return
        }
        if let actual = result, actual.max > 0, actual.value <= actual.max {
          self.values[code] = actual
        }
        if self.pending[code] == value { self.pending[code] = nil }
        self.message = result?.value == value ? "已同步显示器" : "未确认写入，请重新探测"
        if !self.pending.isEmpty { self.flush() }
      }
    }
  }
  @Published var values = [UInt8: VCP]()
  @Published var title = "外接显示器"
  @Published var mode = "正在探测"
  @Published var message = ""
  private var target: CGDirectDisplayID?
  static let inputs = [(17, "HDMI 1"), (18, "HDMI 2"), (15, "DisplayPort")]
  func refresh(_ write: UInt8? = nil, _ value: Int = 0) {
    if writing || busy {
      if write == nil { reload = true }
      return
    }
    pending = [:]
    work?.cancel()
    let screens = readScreens().filter { CGDisplayIsBuiltin($0.id) == 0 }
    guard screens.count == 1, let m = screens.first else {
      target = nil
      values = [:]
      title = "外接显示器"
      mode = "共 \(screens.count) 台"
      message = "硬件控制需要单台可识别的外接显示器。多屏请使用排列校准。"
      return
    }
    if let k = write {
      guard m.id == target, let state = values[k],
        k == 96 ? Self.inputs.contains(where: { $0.0 == value }) : (0...state.max).contains(value)
      else {
        message = "连接已变化，请重新探测"
        return
      }
    }
    target = m.id
    title = m.label
    let hz = CGDisplayCopyDisplayMode(m.id)?.refreshRate ?? 0
    mode =
      (m.id == CGMainDisplayID() ? "主屏" : "副屏")
      + "  ·  \(Int(m.rect.width)) × \(Int(m.rect.height))"
      + (hz > 0 ? "  ·  \(Int(hz.rounded())) Hz" : "")
    busy = true
    message = write == nil ? "正在读取硬件参数…" : "正在写入…"
    DispatchQueue.global(qos: .userInitiated).async {
      var data = [UInt8: VCP]()
      var text = ""
      do {
        let d = try DDC()
        if let k = write {
          try d.set(k, value)
          if k == 96 { text = "已发送信号源切换请求，请以显示器为准" }
        }
        if write != 96 {
          for k: UInt8 in [16, 18, 98, 96] {
            if let v = try? d.get(k), k == 96 || (v.max > 0 && v.value <= v.max) { data[k] = v }
          }
          if let k = write {
            text = data[k]?.value == value ? "已回读确认" : "未确认写入，请重新探测"
          } else {
            text = data.isEmpty ? "请检查显示器是否启用 DDC/CI" : "已读取显示器硬件参数"
          }
        }
      } catch { text = error.localizedDescription }
      let result = data
      let note = text
      DispatchQueue.main.async {
        self.values = result
        self.message = note
        self.busy = false
        if self.reload {
          self.reload = false
          self.refresh()
        }
      }
    }
  }
}
struct DisplayPane: View {
  @Environment(\.deskTheme) private var theme
  @Environment(\.colorScheme) private var scheme
  @ObservedObject var d = ScreenControl.shared
  @Environment(\.accessibilityReduceMotion) private var reduced
  @State var input = 17
  @State var confirm = false
  var body: some View {
    DeskPage {
      DeskCard(tone:Paper.sky) {
        HStack(spacing: 14) {
          DeskBadge(symbol: "display")
          VStack(alignment: .leading, spacing: 5) {
            HStack {
              Text(d.title).font(.headline)
              if !d.values.isEmpty { Text("DDC/CI").font(.caption.bold()).foregroundStyle(.green) }
            }
            Text(d.mode).foregroundStyle(.secondary)
          }
          Spacer()
          if d.busy { ProgressView().controlSize(.small) }
          Button("重新探测", systemImage: "arrow.clockwise") { d.refresh() }.disabled(
            d.busy || !d.pending.isEmpty)
        }.padding(.vertical, 6)
        ForEach([UInt8(16), 18, 98], id: \.self) { code in
          if let v = d.values[code] {
            DeskValue(
              title: code == 16 ? "亮度" : code == 18 ? "对比度" : "硬件音量",
              icon: code == 16
                ? "sun.max" : code == 18 ? "circle.lefthalf.filled" : "speaker.wave.2",
              value: Binding(
                get: { d.pending[code] ?? d.values[code]?.value ?? v.value },
                set: { d.adjust(code, $0) }),
              range: 0...v.max
            ).disabled(d.busy)
          }
        }
        HStack(spacing: 7) {
          Image(systemName: d.pending.isEmpty ? "display" : "arrow.triangle.2.circlepath")
            .contentTransition(.symbolEffect(.replace))
          Text(d.message)
        }.font(.callout).foregroundStyle(.secondary)
      }
      if let active = d.values[96]?.value {
        DeskCard("信号源") {
          DeskSegments(
            title: "信号源", values: ScreenControl.inputs.map(\.0),
            selection: Binding(
              get: { active },
              set: {
                input = $0
                confirm = true
              })
          ) { code in
            ScreenControl.inputs.first(where: { $0.0 == code })?.1 ?? "未知"
          }.disabled(d.busy || !d.pending.isEmpty).padding(.vertical, 4)
        }
      }
      if !readScreens().isEmpty {
        DeskCard("当前屏幕") {
          ForEach(readScreens(),id:\.id) { screen in
            HStack {
              Label(screen.label,systemImage:"display")
              if screen.id == CGMainDisplayID() { Text("主屏幕").font(.caption).foregroundStyle(Paper.green) }
              Spacer()
              Text("\(Int(screen.rect.width)) × \(Int(screen.rect.height)) pt").monospacedDigit()
            }
          }
        }
      }
      DeskCard("多屏排列", tone:Paper.violet) {
        HStack {
          VStack(alignment: .leading, spacing: 4) {
            Text("DSPA 屏幕排列校准").font(.headline)
            Text("实屏对齐与方向键微调，试用 15 秒后自动还原。").foregroundStyle(.secondary)
          }
          Spacer()
          Button("打开校准") { LayoutTool.shared.show() }
        }.padding(.vertical, 6)
      }
    }.animation(reduced ? nil : .smooth(duration: 0.18), value: d.values.isEmpty).onAppear {
      if d.pending.isEmpty { d.refresh() }
    }
    .onReceive(
      NotificationCenter.default.publisher(
        for: NSApplication.didChangeScreenParametersNotification)
    ) { _ in d.refresh() }
    .alert("切换到 \(ScreenControl.inputs.first{$0.0==input}?.1 ?? "其他输入")？", isPresented: $confirm) {
      Button("取消", role: .cancel) {}
      Button("切换") { d.refresh(96, input) }
    } message: {
      Text("当前 Mac 画面可能消失，需要用显示器实体按钮切回。")
    }
  }
}
