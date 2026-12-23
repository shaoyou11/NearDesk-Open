import SwiftUI

extension Connected {
  func title(_ name: String) -> some View {
    Text(name).font(.headline).padding(.leading, 3).padding(.top, 3)
  }
  func line(_ icon: String, _ name: String, _ value: String) -> some View {
    LabeledContent {
      Text(value).multilineTextAlignment(.trailing)
    } label: {
      Label(name, systemImage: icon)
    }.font(.subheadline).monospacedDigit().frame(minHeight: 30)
  }
  var device: some View {
    let h = d.hardware
    let t = h?.telemetry ?? []
    let sample = h?.sample ?? []
    return Group {
      VStack(alignment: .leading, spacing: 8) {
        HStack {
          Badge(icon: "cpu.fill", hue: tint)
          VStack(alignment: .leading, spacing: 3) {
            Text("ESP32-C3").font(.headline)
            Text(d.firmware.isEmpty ? "固件未报告" : "固件 v" + d.firmware).font(.caption).foregroundStyle(
              .secondary)
          }
          Spacer()
          Text((h?.mode ?? -1) >= 0 ? "USB · 115200" : "USB 离线").font(.caption.weight(.medium))
            .foregroundStyle(tint)
        }
        Divider()
        if t.count == 6 {
          HStack {
            stat("运行时长", String(format: "%02d:%02d:%02d", t[0] / 3600, t[0] / 60 % 60, t[0] % 60))
            stat("可用内存", "\(t[1]/1024) KB")
            stat("收到广播", sample.count == 6 ? "\(sample[5])" : "—")
          }.padding(.vertical, 5)
          Divider()
          line("cpu", "处理器", "\(t[4]) MHz · Rev \(t[5])")
          line("memorychip", "闪存 / 最低可用内存", "\(t[3]/1_048_576) MB / \(t[2]/1024) KB")
        } else {
          Text("等待 C3 上报运行数据").font(.footnote).foregroundStyle(.secondary)
        }
        if sample.count == 6 {
          line("iphone", "iPhone", sample[0] == 2 ? "已绑定" : "未绑定")
          line(
            "antenna.radiowaves.left.and.right", "蓝牙扫描",
            sample[1] == 1 && sample[4] < 12000 ? "运行中" : "暂停")
          line(
            "waveform", "最近一次广播",
            sample[3] > 3_600_000 ? "暂无" : "\(sample[2]) dBm · 采样前 \(sample[3]) ms")
        }
        line("clock", "快照时间", china(d.stamp, "MM-dd HH:mm:ss"))
      }.slab()
      SignalPlot(d: d, expanded: true)
      if let h {
        VStack(spacing: 6) {
          line("macmini", d.name, "NearDesk " + h.version)
          line("keyboard", "TouchFish III", h.keyboard)
          line("power", "登录时启动", d.rules?.startup == true ? "已开启" : "已关闭")
        }.slab()
        panelControls(h)
      }
    }
  }
  func stat(_ label: String, _ value: String) -> some View {
    VStack(alignment: .leading, spacing: 5) {
      Text(label).font(.caption).foregroundStyle(.secondary)
      Text(value).font(.system(.headline, design: .rounded)).monospacedDigit().lineLimit(1)
        .minimumScaleFactor(0.72)
    }.frame(maxWidth: .infinity, alignment: .leading)
  }
  func panelControls(_ h: Hardware) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack {
        Label(h.screen, systemImage: "display").font(.headline)
        Spacer()
        Button("探测显示器") { m.send(.probe, to: d.id) }.disabled(blocked || !d.lit).font(.subheadline)
      }
      Text(!d.lit ? "屏幕已熄灭" : h.controls.isEmpty ? "点按探测，读取 DDC/CI 硬件参数。" : h.resolution).font(
        .caption
      ).foregroundStyle(.secondary)
      ForEach([16, 18, 98], id: \.self) { code in
        if let value = h.controls[code], let limit = h.maxima[code], limit > 0 {
          HardwareSlider(
            name: code == 16 ? "亮度" : code == 18 ? "对比度" : "音量", actual: value, limit: limit
          ) { v in m.send(.panel(code, v), to: d.id) }.disabled(blocked || !d.lit)
        }
      }
    }.slab()
  }
  func control(
    _ label: String, _ icon: String, _ value: Bool, _ kind: @escaping (Bool) -> Request.Kind
  ) -> some View {
    Toggle(isOn: Binding(get: { value }, set: { m.send(kind($0), to: d.id) })) {
      Label(label, systemImage: icon)
    }.disabled(blocked).font(.subheadline)
  }
  func duration(
    _ name: String, _ icon: String, _ value: Int, _ minValue: Int,
    kind: @escaping (Int) -> Request.Kind
  ) -> some View {
    HStack {
      Label(name, systemImage: icon)
      Spacer()
      Picker(name, selection: Binding(get: { value }, set: { m.send(kind($0), to: d.id) })) {
        ForEach(stride(from: minValue, through: 300, by: 5).map { $0 }, id: \.self) {
          Text("\($0) 秒").tag($0)
        }
      }.labelsHidden().pickerStyle(.menu).disabled(blocked).font(.subheadline)
    }
  }
  private var themeNames: [String] { ["松绿", "靛紫", "海蓝", "暖橙", "玫瑰", "折尺"] }
  private func themeChoice(_ index: Int) -> some View {
    let color = themeColors[index]
    let chosen = index == accent
    return Button {
      withAnimation(motion) { accent = index }
    } label: {
      Circle().fill(color).frame(width: 27, height: 27)
        .overlay {
          if chosen {
            Circle().stroke(color, lineWidth: 2).frame(width: 35, height: 35)
            Image(systemName: "checkmark").font(.system(size: 12, weight: .semibold))
              .foregroundStyle(index == 5 && scheme == .dark ? Color.black : .white)
          }
        }
        .frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
    }.buttonStyle(Press()).accessibilityLabel(themeNames[index])
      .accessibilityAddTraits(chosen ? .isSelected : [])
  }
  @ViewBuilder private var appearancePicker: some View {
    if palette.fold {
      HStack(spacing: 0) {
        ForEach(0..<3, id: \.self) { i in
          Button { withAnimation(motion) { appearance = i } } label: {
            Text(["跟随系统", "浅色", "深色"][i]).font(.footnote).lineLimit(1).minimumScaleFactor(0.7)
              .foregroundStyle(appearance == i ? Color(red: 0.105, green: 0.132, blue: 0.091) : palette.ink)
              .frame(maxWidth: .infinity, minHeight: 32)
              .background(appearance == i ? palette.leaf : Color.clear, in: Capsule())
              .contentShape(Rectangle())
          }.buttonStyle(Press()).accessibilityAddTraits(appearance == i ? .isSelected : [])
        }
      }.padding(3).background(palette.ink.opacity(0.07), in: Capsule()).frame(maxWidth: 235)
    } else {
      Picker("外观", selection: $appearance) {
        Text("跟随系统").tag(0)
        Text("浅色").tag(1)
        Text("深色").tag(2)
      }.labelsHidden().pickerStyle(.segmented).frame(maxWidth: 235)
    }
  }
  var settings: some View {
    Group {
      if let r = mac.rules {
        title("离开工位")
        VStack(spacing: 11) {
          Toggle(
            isOn: Binding(
              get: { r.lock },
              set: { on in if on { m.send(.autoLock(true), to: d.id) } else { disableLock = true } }
            )
          ) {
            Label("自动锁定 Mac", systemImage: "lock")
          }.font(.subheadline).disabled(blocked)
            .confirmationDialog(
              "关闭后离开工位不会自动锁屏", isPresented: $disableLock, titleVisibility: .visible
            ) {
              Button("关闭自动锁屏", role: .destructive) { m.send(.autoLock(false), to: d.id) }
            }
          if let delay = mac.delay, let idle = mac.idle {
            duration("离开延迟", "timer", delay, 10, kind: Request.Kind.delay)
            duration("键鼠空闲", "keyboard", idle, 5, kind: Request.Kind.idle)
          }
          HStack {
            Label("短暂离座", systemImage: "cup.and.saucer").font(.subheadline)
            Spacer()
            Picker(
              "短暂离座", selection: Binding(get: { mac.grace }, set: { m.send(.grace($0), to: d.id) })
            ) {
              ForEach([0, 60, 120, 180, 300], id: \.self) { v in
                Text(v == 0 ? "关闭" : "\(v/60) 分钟").tag(v)
              }
            }.labelsHidden().disabled(blocked)
          }
        }.slab()
        title("回到工位")
        VStack(alignment: .leading, spacing: 12) {
          control("靠近自动亮屏", "sun.max", r.wake, Request.Kind.wake)
          control("提前亮屏", "bolt.fill", r.quick, Request.Kind.quick).disabled(!r.wake)
          if !r.quick {
            Button {
              editing = true
            } label: {
              HStack {
                Label("标准亮屏", systemImage: "sunrise")
                Spacer()
                Text("\(r.level) dBm · 连续 \(r.count) 次").monospacedDigit()
                Image(systemName: "chevron.right").font(.caption)
              }
              .font(.subheadline.weight(.medium)).padding(12).background(
                tint.opacity(0.1), in: RoundedRectangle(cornerRadius: 13))
            }.buttonStyle(Press()).disabled(blocked || !r.wake)
          }
          Divider()
          line("cellularbars", "靠近 / 离开", "\(r.near) / \(r.far) dBm")
          line("sensor", "工位感知", r.active ? "运行中" : "已暂停")
        }.slab()
          .sheet(isPresented: $editing) {
            WakeEditor(r: r) { level, count in m.send(.wakeRule(level, count), to: d.id) }
              .presentationBackground(palette.fold ? paper : Color(uiColor: .systemBackground))
              .presentationDetents([.medium, .large]).presentationDragIndicator(.visible)
          }
        title("Mac 安全").id("security")
        VStack(alignment: .leading, spacing: 9) {
          Button {
            if let plan = d.plan {
              securityEditor = plan
            } else {
              m.result = "请等待 Mac 1.7.3 或更新版本同步安全设置"
            }
          } label: {
            VStack(spacing: 7) {
              line("lock.open", "靠近自动解锁", r.unlock ? "已开启" : "已关闭")
              line("calendar", "北京时间", r.schedule)
              Divider()
              HStack {
                Label("编辑解锁设置", systemImage: "slider.horizontal.3")
                Spacer()
                Image(systemName: "chevron.right").font(.caption)
              }.foregroundStyle(tint).frame(minHeight: 34)
            }.contentShape(Rectangle())
          }.buttonStyle(Press()).disabled(blocked)
          if !paired && d.challenge != nil {
            if d.trustedPhone != nil {
              line("person.badge.key", "手机授权", FaceApproval.diagnosis(d.id))
              Button("刷新授权",systemImage:"arrow.clockwise") { refresh() }
            } else {
              let code = FaceApproval.pendingCode(d)
              let hasKey = FaceApproval.fingerprint(d.id) != nil
              if let code {
                LabeledContent("本次核对码") {
                  Text(code).monospacedDigit().foregroundStyle(.primary)
                }
              }
              Button {
                m.authorize(d, request: nil)
              } label: {
                Label(m.authenticating ? "正在验证…" : (hasKey ? "重新申请访问" : "申请此 Mac 的访问权限"),
                  systemImage: "faceid")
                  .frame(maxWidth: .infinity, minHeight: 44)
                  .background(tint.opacity(0.09), in: RoundedRectangle(cornerRadius: 14))
              }.buttonStyle(Press()).foregroundStyle(tint).disabled(blocked)
            }
          }
        }.sheet(item: $securityEditor) { original in
          SecurityEditor(
            original: original, ready: paired,
            disabled: blocked || d.plan?.revision != original.revision
          ) { next in
            m.send(.security(next), to: d.id)
          }
        }.slab()
      }
      title("iPhone 锁屏与灵动岛")
      VStack(alignment: .leading, spacing: 10) {
        Toggle(isOn: Binding(get: { active }, set: { _ in toggleLive() })) {
          Label("实时活动", systemImage: "capsule.tophalf.filled")
        }.disabled(
          !active && !d.recent)
      }.slab()
      title("通知")
      VStack(alignment: .leading, spacing: 10) {
        Toggle(
          isOn: Binding(get: { m.native }, set: { on in Task { await m.notifications(on) } })
        ) { Label("原生通知", systemImage: "bell") }.disabled(m.syncing)
        control("Bark 推送", "paperplane", mac.bark, Request.Kind.bark).disabled(!mac.ready)
        if mac.bark && mac.ready, let w = mac.pushWake, let s = mac.pushSleep {
          control("亮屏通知", "sun.max", w, Request.Kind.pushWake)
          control("熄屏通知", "moon", s, Request.Kind.pushSleep)
        }
      }.slab()
      title("外观与交互")
      VStack(spacing: 14) {
        HStack {
          Label("外观", systemImage: "circle.lefthalf.filled")
          Spacer()
          appearancePicker
        }
        VStack(spacing: 4) {
          HStack {
            Label("主题", systemImage: "paintpalette")
            Spacer()
            Text(themeNames[min(5, max(0, accent))]).font(.subheadline).foregroundStyle(tint)
          }
          HStack(spacing: 0) {
            ForEach(themeColors.indices, id: \.self) { i in themeChoice(i) }
          }
        }
        Divider()
        Toggle(isOn: $haptics) { Label("触感反馈", systemImage: "hand.tap") }
      }.slab()
      VStack(spacing: 0) {
        Button { m.send(.check, to: d.id) } label: {
          HStack {
            Label("检查双向连接", systemImage: "arrow.left.arrow.right")
            Spacer()
            if case .check? = m.pending?.kind {
              Text("检查中…").font(.caption).foregroundStyle(.secondary)
            } else {
              Image(systemName: "arrow.up.right.circle").foregroundStyle(tint)
            }
          }.frame(minHeight: 52).contentShape(Rectangle())
        }.buttonStyle(Press()).disabled(blocked)
        Divider().padding(.leading, 31)
        AboutNearDesk(desk: d)
      }.font(.subheadline).padding(.horizontal, 16).slab(0)
    }.labelStyle(PreferenceLabel(tint: tint)).font(.subheadline).animation(
      motion, value: m.pending?.id)
  }
}
private struct PreferenceLabel: LabelStyle {
  let tint: Color
  func makeBody(configuration: Configuration) -> some View {
    HStack(spacing: 10) {
      configuration.icon.foregroundStyle(tint).frame(width: 21)
      configuration.title
    }
  }
}
struct HardwareSlider: View {
  let name: String, actual: Int, limit: Int
  let commit: (Int) -> Void
  @State private var draft: Double?
  var body: some View {
    HStack {
      Text(name).font(.subheadline)
      Slider(
        value: Binding(get: { draft ?? Double(actual) }, set: { draft = $0 }),
        in: 0...Double(limit), step: 1
      ) { editing in
        if !editing, let value = draft {
          draft = nil
          if Int(value) != actual { commit(Int(value)) }
        }
      }
      Text("\(Int(draft ?? Double(actual)))").monospacedDigit().frame(width: 44)
    }
  }
}
struct WakeEditor: View {
  let r: Rules
  let commit: (Int, Int) -> Void
  @State var level: Double
  @State var count: Int
  @Environment(\.dismiss) var dismiss
  init(r: Rules, commit: @escaping (Int, Int) -> Void) {
    self.r = r
    self.commit = commit
    _level = State(initialValue: Double(r.level))
    _count = State(initialValue: r.count)
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 19) {
      HStack {
        Text("标准亮屏").font(.title2.bold())
        Spacer()
        Button("取消") { dismiss() }
      }
      Text("\(Int(level)) dBm").font(.system(size: 32, weight: .bold, design: .rounded))
        .monospacedDigit().contentTransition(.numericText())
      Slider(value: $level, in: -85...Double(max(-62, r.near)), step: 1)
      HStack {
        Text("更远")
        Spacer()
        Text("更近")
      }.font(.caption).foregroundStyle(.secondary)
      Picker("连续次数", selection: $count) {
        ForEach(1...3, id: \.self) { i in Text("\(i) 次").tag(i) }
      }.pickerStyle(.segmented)
      Button {
        commit(Int(level), count)
        dismiss()
      } label: {
        Text("应用到 Mac").frame(maxWidth: .infinity)
      }.buttonStyle(.borderedProminent).controlSize(.large)
    }.padding(24)
  }
}

private struct AboutNearDesk: View {
  @Environment(\.deskPalette) private var palette
  let desk: Desk
  @State private var open = false
  private var version: String {
    let info = Bundle.main.infoDictionary
    return (info?["CFBundleShortVersionString"] as? String ?? "—")
      + " (" + (info?["CFBundleVersion"] as? String ?? "—") + ")"
  }
  var body: some View {
    Button { open = true } label: {
      HStack {
        Label("关于 NearDesk", systemImage: "info.circle")
        Spacer()
        Text(version).foregroundStyle(.secondary)
        Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
      }.frame(minHeight: 52).contentShape(Rectangle())
    }.buttonStyle(Press())
      .sheet(isPresented: $open) {
        NavigationStack {
          List {
            Section {
              LabeledContent("NearDesk", value: version)
              LabeledContent("C3 固件", value: desk.firmware.isEmpty ? "未报告" : desk.firmware)
            }.listRowBackground(palette.card)
            Section("使用帮助") {
              DisclosureGroup("首次授权与重新授权") {
                Text("在 iPhone「设置 → Mac 安全」申请访问并验证 Face ID。在 Mac 的 NearDesk「通用 → iPhone 联动」核对最新核对码，一致后允许。")
                Text("撤销后，点「重新申请访问」生成新码。如果 Mac 仍在等待，请先刷新，再用最新核对码确认。无需重新配对 C3。")
                Text("授权不匹配时先刷新。确认需要更换授权后，在 Mac 撤销旧授权，再从这台 iPhone 发起申请。")
              }
              DisclosureGroup("Face ID 与解锁时段") {
                Text("远程解锁和保存安全设置都需要验证 Face ID。登录凭据只保存在 Mac。解锁时段同时限制靠近自动解锁和远程解锁。")
                Text("按北京时间执行。特殊日期优先于重复规则，法定工作日含调休补班，未知年份仅支持手动解锁。")
              }
              DisclosureGroup("亮屏与回座") {
                Text("标准亮屏要求 6 秒内连续达到设定阈值。数值越接近 0，路过时越不容易触发。提前亮屏允许强信号或短时间多次靠近先点亮屏幕。")
                if let r = desk.rules {
                  Text("亮屏设置不改变解锁条件。确认回座仍需连续 \(max(3, r.hits)) 次达到 \(max(-62, r.near)) dBm。")
                }
              }
              DisclosureGroup("Mac 运行状态与采样") {
                Text("点按工位页面的 Mac 图标查看运行状态。Mac 约每 45 秒采样一次，iCloud 同步可能有延迟。")
                Text("CPU 和网络速率取约 1 秒的采样值。上下行速率为有线与无线网卡的合计。PMU 温度是电源管理芯片传感器的平均值。系统热状态由 macOS 提供。")
              }
              DisclosureGroup("实时活动与通知") {
                Text("锁屏和灵动岛随 NearDesk 同步显示 Mac 锁定和亮屏状态，数据过期会提示刷新。")
                Text("原生通知在 App 运行并同步时触发。Bark 由 Mac 独立发送。")
              }
            }.listRowBackground(palette.card)
          }.scrollContentBackground(palette.fold ? .hidden : .automatic)
            .background(palette.fold ? palette.paper : .clear).navigationTitle("关于 NearDesk").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("完成") { open = false } }
        }
      }
  }
}
