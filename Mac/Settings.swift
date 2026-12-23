import ServiceManagement
import SwiftUI

enum DeskTheme: String, CaseIterable {
  case ocean = "海青"
  case blue = "深蓝"
  case purple = "紫藤"
  case rose = "玫瑰"
  case pine = "松绿"
  case slate = "石墨"
  var hue: Double {
    switch self {
    case .ocean: 0.505
    case .blue: 0.60
    case .purple: 0.73
    case .rose: 0.954
    case .pine: 0.423
    case .slate: 0.61
    }
  }
  var gradient: [Color] {
    [
      Color(
        hue: hue, saturation: self == .slate ? 0.16 : 0.82,
        brightness: self == .blue || self == .purple ? 0.85 : 0.55),
      Color(
        hue: hue + 0.045, saturation: self == .slate ? 0.21 : 0.78,
        brightness: self == .slate ? 0.30 : 0.61),
    ]
  }
  func accent(_ scheme: ColorScheme) -> Color {
    if scheme == .dark {
      return Color(hue: hue, saturation: self == .slate ? 0.12 : 0.53, brightness: 0.98)
    }
    return gradient[0]
  }
}
extension EnvironmentValues {
  @Entry var deskTheme = DeskTheme.ocean
}
struct SettingsView: View {
  @AppStorage("deskTheme") private var theme = DeskTheme.ocean
  @AppStorage("deskAppearance") private var appearance = "自动"
  @Environment(\.colorScheme) private var scheme
  private func updateAppearance() {
    NSApp.appearance =
      appearance == "自动" ? nil : NSAppearance(named: appearance == "深色" ? .darkAqua : .aqua)
  }
  @ObservedObject var p: Preferences
  @State var tab = 0
  @State private var details = false
  @State var ask = false
  @Namespace private var selection
  @Environment(\.accessibilityReduceMotion) var reduceMotion
  @State var hover: Int?
  var motion: Animation? { reduceMotion ? nil : .smooth(duration: 0.24) }
  let titles = ["设备", "锁屏与亮屏", "信号校准", "配件", "显示器", "运行记录", "通用", "自动解锁", "Bark 推送"]
  let symbols = [
    "iphone", "lock.display", "waveform.path.ecg", "keyboard", "display", "clock.arrow.circlepath",
    "gearshape", "lock.open", "bell.badge",
  ]
  var body: some View {
    HStack(spacing: 0) {
      VStack(alignment: .leading, spacing: 5) {
        HStack {
          Spacer()
          Text("NearDesk").font(.system(size: 15, weight: .semibold, design: .rounded))
            .foregroundStyle(.secondary)
        }.frame(height: 24).padding(.bottom, 12)
        ForEach([0, 1, 7, 8, 2, 3, 4, 5, 6], id: \.self) { i in
          if i == 3 || i == 5 { Divider().padding(.vertical, 4) }
          Button {
            withAnimation(motion) { tab = i }
          } label: {
            HStack(spacing: 10) {
              Image(systemName: symbols[i]).frame(width: 22).foregroundStyle(
                tab == i ? Color.white : theme.accent(scheme))
              Text(titles[i])
              Spacer()
            }.padding(10).contentShape(Rectangle()).background {
              if tab == i {
                RoundedRectangle(cornerRadius: 12).fill(
                  LinearGradient(
                    colors: theme.gradient,
                    startPoint: .leading, endPoint: .trailing)
                ).matchedGeometryEffect(id: "selection", in: selection)
              } else if hover == i {
                RoundedRectangle(cornerRadius: 12).fill(.secondary.opacity(0.08))
              }
            }.onHover { over in hover = over ? i : nil }
          }.buttonStyle(DeskPress()).foregroundStyle(tab == i ? Color.white : Color.primary)
        }
        Spacer()
        Button {
          details.toggle()
        } label: {
          HStack(spacing: 8) {
            Circle().fill(p.mode < 0 ? Color.secondary : Color.green).frame(width: 7, height: 7)
            Text(p.mode < 0 ? "C3 离线" : "C3 已连接").font(.callout.weight(.medium))
            Spacer()
            Image(systemName: "info.circle").foregroundStyle(.secondary)
          }.padding(10).background(.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 11))
        }.buttonStyle(DeskPress()).popover(isPresented: $details, arrowEdge: .trailing) {
          C3Details(p: p)
        }
      }.padding(14).frame(width: 184).frame(maxHeight: .infinity).background(.ultraThinMaterial)
      Divider()
      VStack(alignment: .leading, spacing: 0) {
        if tab == 3 {
          Panel()
        } else {
          HStack(spacing: 10) {
            DeskBadge(symbol: symbols[tab])
            Text(titles[tab]).font(.system(size: 21, weight: .semibold))
            Spacer()
            if tab == 1 { Button(p.testing ? "测试中…" : "测试亮屏…") { ask = true }.disabled(p.testing) }
          }.padding(.horizontal, 22).padding(.top, 18)
          if tab == 8 {
            BarkSettings()
          } else if tab == 7 {
            UnlockSettings()
          } else if tab == 4 {
            DisplayPane()
          } else if tab == 5 {
            history
          } else {
            DeskPage {
              switch tab {
              case 0: device
              case 1: rules
              case 2: calibration
              default: general
              }
            }
          }
        }
      }.id(tab).transition(reduceMotion ? .identity : .opacity.combined(with: .offset(y: 4)))
        .frame(width: 670, height: 590, alignment: .topLeading).background(
          Color(nsColor: .windowBackgroundColor).overlay(
            theme.accent(scheme).opacity(scheme == .dark ? 0.025 : 0.035)))
    }.frame(width: 855, height: 590).ignoresSafeArea().environment(\.deskTheme, theme)
      .tint(theme.accent(scheme))
      .onChange(of: appearance, initial: true) { _, _ in updateAppearance() }
      .onAppear { p.live = tab == 0 || tab == 2 }
      .onChange(of: tab) { _, next in p.live = next == 0 || next == 2 }
      .onDisappear { p.live = false }
  }
  var graph: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack {
        Text("最近 60 秒").font(.headline)
        Spacer()
        Text(p.detail).monospacedDigit().foregroundStyle(.secondary)
      }
      SignalStrip(points: p.points, near: p.options.near, far: p.options.far)
        .frame(height: 108).accessibilityLabel("近一分钟的蓝牙信号，" + p.detail)
      HStack {
        Text("靠近  \(p.options.near) dBm").foregroundStyle(theme.gradient[1])
        Text("离开  \(p.options.far) dBm").foregroundStyle(.orange)
      }.font(.caption)
    }.padding(.vertical, 6)
  }
  @ViewBuilder var device: some View {
    DeskCard {
      HStack(spacing: 15) {
        Image(systemName: "iphone.radiowaves.left.and.right").font(.largeTitle).foregroundStyle(
          theme.accent(scheme))
        VStack(alignment: .leading, spacing: 4) {
          Text(p.state).font(.title3.bold())
          Text(
            p.mode == 2
              ? "iPhone 已绑定  ·  ESP32-C3" : p.mode == 1 ? "在 iPhone 蓝牙设置里选择 Desk C3" : "等待设备"
          ).foregroundStyle(.secondary)
        }
        Spacer()
        if p.mode == 0 { Button("开始配对") { p.pair?() } }
      }.padding(.vertical, 6)
      Toggle("启用工位感知", isOn: $p.options.enabled)
    }
    DeskCard("蓝牙信号") { graph }
    DeskCard("最近事件") {
      HStack {
        Text(p.entries.first?.text ?? "暂无记录")
        Spacer()
        if let e = p.entries.first {
          Text(e.date, formatter: Self.format).monospacedDigit().foregroundStyle(.secondary)
        }
      }
    }
  }
  @ViewBuilder var rules: some View {
    DeskCard("离开工位") {
      Toggle("自动锁定 Mac", isOn: $p.options.lock)
      Divider()
      DeskValue(
        title: "离开延迟", icon: "timer", value: $p.options.delay, range: 10...300, step: 5, unit: " 秒")
      DeskValue(
        title: "键鼠空闲", icon: "keyboard", value: $p.options.idle, range: 5...300, step: 5, unit: " 秒"
      )
      DeskChoices(
        title: "短暂离座", icon: "cup.and.saucer", values: [0, 60, 120, 180, 300],
        selection: Binding(get: { p.options.nearby }, set: { p.options.nearbySeconds = $0 })
      ) { $0 == 0 ? "关闭" : "\($0 / 60) 分钟" }
      Text(
        p.options.nearby > p.options.delay
          ? "持续收到附近弱信号时延后锁屏。信号消失按离开延迟处理，仍需键鼠空闲。" : "宽限未启用。持续弱信号和信号消失均使用离开延迟。"
      ).font(.callout).foregroundStyle(.secondary)
    }
    DeskCard("回到工位") {
      HStack(spacing: 36) {
        Toggle("靠近自动亮屏", isOn: $p.options.wake)
        Toggle("提前亮屏", isOn: Binding(get: { p.options.quick }, set: { p.options.earlyWake = $0 }))
          .disabled(!p.options.wake)
      }
      if !p.options.quick {
        DeskValue(
          title: "亮屏阈值", icon: "sun.max",
          value: Binding(get: { p.options.displayLevel }, set: { p.options.wakeRSSI = $0 }),
          range: -85...max(-62, p.options.near), unit: " dBm"
        ).disabled(!p.options.wake)
        DeskChoices(
          title: "亮屏确认次数", icon: "display", values: [1, 2, 3],
          selection: Binding(get: { p.options.displayCount }, set: { p.options.wakeCount = $0 })
        ) { "\($0) 次" }.disabled(!p.options.wake)
      }
      Divider()
      DeskChoices(
        title: p.options.quick ? "15 秒内确认在座" : "确认在座次数", icon: "checkmark.circle",
        values: Array(2...6),
        selection: $p.options.hits
      ) { "\($0) 次" }
      Text(
        p.options.quick && p.options.wake
          ? "收到强信号或短时间内多次靠近广播即亮屏。自动解锁仍需单独确认。"
          : "亮屏与确认在座分开判断。回座要求连续 \(max(3,p.options.hits)) 次达到 \(max(-62,p.options.near)) dBm。"
      ).font(.callout).foregroundStyle(.secondary)
        .alert(
          "测试显示器唤醒？", isPresented: $ask
        ) {
          Button("取消", role: .cancel) {}
          Button("开始测试") { p.test?() }
        } message: {
          Text("显示器将息屏，8 秒后请求亮屏。期间请勿碰键鼠。系统可能要求重新解锁。")
        }
    }
  }
  @ViewBuilder var calibration: some View {
    DeskCard { graph }
    DeskCard("信号阈值") {
      DeskValue(
        title: "靠近", icon: "arrow.down.left", value: $p.options.near,
        range: (p.options.far + 5)...(-35), unit: " dBm")
      DeskValue(
        title: "离开", icon: "arrow.up.right", value: $p.options.far,
        range: (-100)...(p.options.near - 5), unit: " dBm")
      Text("数值越接近 0，信号越强。两个阈值至少相差 5 dBm，减少反复触发。").foregroundStyle(.secondary)
    }
    DeskCard("在座校准") {
      Text("将手机放在平时的位置。根据最近 30 秒的信号中位数计算建议值，点击后生效。")
      HStack {
        Button(p.suggested.map { "应用建议   \($0) / \($0-11) dBm" } ?? "等待 10 个有效样本") {
          if let n = p.suggested {
            var o = p.options
            o.near = n
            o.far = n - 11
            p.options = o
          }
        }.disabled(p.suggested == nil)
        Spacer()
        Button("恢复默认阈值") {
          var o = p.options
          o.near = -68
          o.far = -79
          p.options = o
        }
      }
    }
  }
  var history: some View {
    VStack(alignment: .leading) {
      HStack {
        Text("最近 200 条事件 · 北京时间").foregroundStyle(.secondary)
        Spacer()
        Button("蓝牙信号日志") {
          NSWorkspace.shared.activateFileViewerSelecting([SignalTrace.file])
        }.help("在访达中查看本机信号变化和回座计数")
      }.padding(.horizontal, 24)
      List(p.entries) { e in
        HStack(spacing: 16) {
          Text(e.date, formatter: Self.format).monospacedDigit().foregroundStyle(.secondary)
          Text(e.text)
        }.padding(.vertical, 5)
      }.listStyle(.inset)
    }.padding(.vertical, 14)
  }
  static let format: DateFormatter = {
    let f = DateFormatter()
    f.timeZone = TimeZone(identifier: "Asia/Shanghai")
    f.dateFormat = "MM-dd HH:mm:ss.SSS"
    return f
  }()
  @ViewBuilder var general: some View {
    DeskCard("外观") {
      HStack {
        GeneralLabel(icon: "circle.lefthalf.filled", title: "明暗模式")
        Spacer()
        DeskSegments(title: "明暗模式", values: ["自动", "浅色", "深色"], selection: $appearance) {
          $0 == "自动" ? "跟随系统" : $0
        }.frame(width: 378)
      }
      HStack(spacing: 12) {
        GeneralLabel(icon: "paintpalette", title: "主题色")
        Spacer()
        ForEach(DeskTheme.allCases, id: \.self) { choice in
          Button {
            withAnimation(motion) { theme = choice }
          } label: {
            VStack(spacing: 6) {
              Circle().fill(
                LinearGradient(
                  colors: choice.gradient, startPoint: .topLeading, endPoint: .bottomTrailing)
              )
              .frame(width: 28, height: 28)
              .overlay {
                if choice == theme {
                  Image(systemName: "checkmark").font(.system(size: 13, weight: .bold))
                    .foregroundStyle(.white)
                }
              }
              Text(choice.rawValue).font(.caption).foregroundStyle(
                choice == theme ? choice.accent(scheme) : Color.secondary)
            }.frame(width: 44).contentShape(Rectangle())
          }.buttonStyle(DeskPress()).accessibilityLabel(choice.rawValue)
            .accessibilityValue(choice == theme ? "已选" : "未选")
        }
      }.padding(.vertical, 5)
    }
    #if DESK_LINK
      DeskCard("iPhone 联动") {
        PhoneToggle()
      }
    #endif
    DeskCard("后台运行") {
      Toggle(isOn: Binding(get: { p.startup }, set: p.login)) {
        GeneralLabel(icon: "power", title: "登录时启动 NearDesk")
      }
        .onReceive(
          NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)
        ) { _ in
          p.startup = SMAppService.mainApp.status == .enabled
          if p.startup { p.startupMessage = "" }
        }

      if !p.startupMessage.isEmpty {
        HStack {
          Text(p.startupMessage).font(.caption).lineLimit(1).help(p.startupMessage)
          Spacer()
          Button("打开登录项") { SMAppService.openSystemSettingsLoginItems() }
        }.padding(.leading, 29)
      }
      HStack {
        GeneralLabel(icon: "menubar.rectangle", title: "菜单栏图标")
        Spacer()
        DeskSegments(
          title: "菜单栏图标", values: ["自动", "手机", "无线电波", "锁"], selection: $p.options.symbol
        ) { $0 }.frame(width: 378)
      }
      Text("关闭设置窗口后，NearDesk 仍在菜单栏运行。")
        .font(.callout).foregroundStyle(.secondary).padding(.leading, 29)
    }
    HStack {
      GeneralLabel(icon: "info.circle", title: "NearDesk " + (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""))
      Spacer()
      Text("信号在本机处理，蓝牙配对信息保存在 C3 上。")
    }.font(.callout).foregroundStyle(.secondary).padding(.horizontal, 16)
  }
}

// A single drawing pass for a minute of samples. Never interpolate across a lost signal.
struct SignalStrip: View {
  @Environment(\.deskTheme) private var theme
  @Environment(\.colorScheme) private var scheme
  let points: [SignalPoint]
  let near: Int
  let far: Int
  var body: some View {
    Canvas { context, size in
      let now = Date()
      let width = size.width - 36
      func y(_ n: Int) -> CGFloat {
        6 + CGFloat(max(0, min(85, -20 - n))) / 85 * (size.height - 12)
      }
      func line(_ n: Int, _ color: Color, _ dashed: Bool) {
        var path = Path()
        path.move(to: CGPoint(x: 0, y: y(n)))
        path.addLine(to: CGPoint(x: width, y: y(n)))
        context.stroke(
          path, with: .color(color), style: StrokeStyle(lineWidth: 1, dash: dashed ? [4, 4] : []))
      }
      for level in [-25, -50, -75, -100] {
        line(level, .secondary.opacity(0.13), false)
        context.draw(
          Text(String(level)).font(.caption2.monospacedDigit()).foregroundColor(.secondary),
          at: CGPoint(x: size.width, y: y(level)), anchor: .trailing)
      }
      line(near, theme.gradient[1], true)
      line(far, .orange, true)
      var path = Path()
      var last: CGPoint?
      for pt in points {
        let age = now.timeIntervalSince(pt.id)
        guard age < 60 else { continue }
        let xy = CGPoint(x: width * (1 - age / 60), y: y(pt.value))
        if let prior = last, xy.x - prior.x < width / 12 {
          path.addLine(to: xy)
        } else {
          path.move(to: xy)
        }
        last = xy
      }
      context.stroke(
        path, with: .color(theme.accent(scheme)),
        style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
      if let last {
        context.fill(
          Path(ellipseIn: CGRect(x: last.x - 4, y: last.y - 4, width: 8, height: 8)),
          with: .color(theme.accent(scheme)))
      }
    }
  }
}
