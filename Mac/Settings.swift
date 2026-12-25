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
  @AppStorage("journalAccent") private var journalAccent = DeskTheme.pine
  @AppStorage("journalStyle") private var journal = true
  @AppStorage("deskMotion") private var animate = true
  @AppStorage("showSeatClock") private var showSeatClock = false
  @State private var filter = EventKind.all
  @State var tab = 0
  @State private var details = false
  @State var ask = false
  @State private var historyDate: Date? = Date()
  @Namespace private var selection
  @Environment(\.accessibilityReduceMotion) var reduceMotion
  @State var hover: Int?
  var motion: Animation? { reduceMotion || !animate ? nil : .smooth(duration: 0.24) }
  let titles = ["设备", "锁屏与亮屏", "信号校准", "配件", "显示器", "运行记录", "通用", "自动解锁", "通知与提醒"]
  let symbols = [
    "iphone", "lock.display", "waveform.path.ecg", "keyboard", "display", "clock.arrow.circlepath",
    "gearshape", "lock.open", "bell.badge",
  ]
  @ViewBuilder private var navigation: some View {
    ForEach([0, 1, 7, 8, 2, 3, 4, 5, 6], id: \.self) { i in
      if i == 2 || i == 5 { Divider().padding(.vertical, 4) }
      Button {
        withAnimation(motion) { tab = i }
      } label: {
        HStack(spacing: 10) {
          Image(
            systemName: journal
              ? [
                "desktopcomputer", "lock", "antenna.radiowaves.left.and.right", "keyboard",
                "display", "clock.arrow.circlepath", "gearshape", "lock.open", "bell",
              ][i] : symbols[i]
          ).font(.system(size: journal ? 16 : 13, weight: .medium)).symbolEffect(
            .bounce, options: .nonRepeating, value: tab == i && animate && !reduceMotion
          ).frame(width: 22).foregroundStyle(
            tab == i
              ? (journal ? Paper.green : Color.white) : (journal ? Paper.ink : theme.accent(scheme))
          )
          Text(titles[i]).font(
            .system(size: journal ? 14 : 13, weight: journal ? .medium : .regular))
          Spacer()
        }.padding(.horizontal, 12).frame(height: journal ? 39 : 36).contentShape(Rectangle())
          .background {
            if tab == i {
              RoundedRectangle(cornerRadius: 12).fill(
                LinearGradient(
                  colors: journal ? [Paper.selected, Paper.selected] : theme.gradient,
                  startPoint: .leading, endPoint: .trailing)
              ).matchedGeometryEffect(id: "selection", in: selection)
            } else if hover == i {
              RoundedRectangle(cornerRadius: 12).fill(.secondary.opacity(0.08))
            }
          }.onHover { over in hover = over ? i : nil }
      }.buttonStyle(DeskPress()).foregroundStyle(
        tab == i ? (journal ? Paper.green : Color.white) : (journal ? Paper.ink : Color.primary))
    }
  }
  var body: some View {
    HStack(spacing: 0) {
      VStack(alignment: .leading, spacing: journal ? 7 : 5) {
        HStack {
          if !journal { Spacer() }
          Text("NearDesk").font(
            .system(size: journal ? 23 : 15, weight: .semibold, design: .default)
          )
          .foregroundStyle(journal ? Paper.ink : Color.secondary)
        }.frame(height: journal ? 76 : 24, alignment: .bottom).padding(.leading, journal ? 10 : 0)
          .padding(.bottom, 12)
        navigation
        Spacer()
        Button {
          details.toggle()
        } label: {
          HStack(spacing: 8) {
            Circle().fill(p.mode < 0 ? Color.secondary : Color.green).frame(width: 7, height: 7)
            Text(p.mode < 0 ? "C3 离线" : "C3 已连接").font(.callout.weight(.medium))
            Spacer()
            Image(systemName: "info.circle").foregroundStyle(.secondary)
          }.padding(10).foregroundStyle(.secondary).background(
            .primary.opacity(journal ? 0 : 0.045), in: RoundedRectangle(cornerRadius: 11))
        }.buttonStyle(DeskPress()).popover(isPresented: $details, arrowEdge: .trailing) {
          C3Details(p: p)
        }
      }.padding(12).frame(width: 194).frame(maxHeight: .infinity).background(
        journal ? Paper.soft : Color(nsColor: .windowBackgroundColor))
      Divider()
      VStack(alignment: .leading, spacing: 0) {
        if tab == 3 {
          Panel()
        } else {
          HStack(spacing: 10) {
            if !journal {
              DeskBadge(symbol: symbols[tab])
            }
            Text(titles[tab]).font(.system(size: journal ? 23 : 21, weight: .semibold))
            Spacer()
            if tab == 5 && journal {
              Button {
                NSWorkspace.shared.activateFileViewerSelecting([SignalTrace.file])
              } label: {
                HStack {
                  Text("蓝牙信号日志")
                  Image(systemName: "arrow.up.right")
                }
                .padding(.horizontal, 16).frame(height: 34).background(Paper.soft, in: Capsule())
              }.buttonStyle(DeskPress()).foregroundStyle(Paper.green).help("在访达中查看本机信号日志")
            }
            if tab == 6 { UpdateButton() }
            if tab == 0 && journal && p.mode == 0 { Button("开始配对") { p.pair?() } }
            if tab == 0 && journal && p.mode == 1 {
              Text("在 iPhone 蓝牙设置里选择 Desk C3").foregroundStyle(.secondary)
            }
            if tab == 0 && journal { Toggle("工位感知", isOn: $p.options.enabled).toggleStyle(.switch) }
            if journal && tab == 1 {
              Label(
                p.options.lock ? "离开 " + String(p.options.delay) + " 秒" : "自动锁屏已关闭",
                systemImage: "lock"
              )
              .foregroundStyle(.secondary)
            }
            if tab == 1 { Button(p.testing ? "测试中…" : "测试亮屏…") { ask = true }.disabled(p.testing) }
          }.frame(height: 40).padding(.horizontal, 22).padding(.top, 18)
          if tab == 8 {
            BarkSettings()
          } else if tab == 7 {
            UnlockSettings()
          } else if tab == 4 {
            DisplayPane()
          } else if tab == 5 {
            if journal {
              JournalRecords(p: p, date: $historyDate, filter: $filter)
            } else {
              history
            }
          } else {
            DeskPage {
              switch tab {
              case 0: if journal { JournalHome(p: p, tab: $tab) } else { device }
              case 1: rules
              case 2: calibration
              default: general
              }
            }
          }
        }
      }.id(tab).transition(
        reduceMotion || !animate ? .identity : .opacity.combined(with: .offset(y: 4))
      )
      .frame(width: 745, height: 658, alignment: .topLeading).background(
        (journal ? Paper.base : Color(nsColor: .windowBackgroundColor)).overlay(
          theme.accent(scheme).opacity(journal ? 0 : (scheme == .dark ? 0.025 : 0.035))))
    }.frame(width: 940, height: 658).ignoresSafeArea().environment(
      \.deskTheme, journal ? journalAccent : theme
    )
    .foregroundStyle(journal ? Paper.ink : Color.primary)
    .tint(
      journal
        ? (journalAccent == .pine ? Paper.green : journalAccent.accent(scheme))
        : theme.accent(scheme)
    )
    .environment(\.journalStyle, journal)
    .onReceive(NotificationCenter.default.publisher(for: .deskGeneral)) { _ in tab = 6 }
    .onReceive(NotificationCenter.default.publisher(for: .deskHistory)) { _ in
      tab = 5
      historyDate = Date()
      filter = .all
    }
    .transaction { if !animate { $0.disablesAnimations = true } }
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
      HStack {
        Label("临时暂停", systemImage: "pause.circle")
        Spacer()
        Menu(p.pauseUntil.map { "至 " + DateFormatter.localizedString(from: $0, dateStyle: .none, timeStyle: .short) } ?? "选择时长") {
          ForEach([15,30,60], id: \.self) { n in Button("\(n) 分钟") { p.pauseFor(n) } }
          if p.pauseUntil != nil { Button("立即恢复") { p.pauseFor(0) } }
        }.fixedSize().disabled(!p.options.enabled && p.pauseUntil == nil)
      }
    }
    AttendanceCard(p: p, date: nil)
    DeskCard("蓝牙信号") { graph }
    HStack {
      Text("最近事件").foregroundStyle(.secondary)
      Text(p.entries.first?.text ?? "暂无记录").lineLimit(1)
      Spacer()
      if let e = p.entries.first {
        if journal {
          Image(systemName: EventKind(e.text).symbol).frame(width: 30, height: 30)
            .background(EventKind(e.text).color, in: RoundedRectangle(cornerRadius: 10))
        }
        Text(e.date, formatter: Self.format).monospacedDigit().foregroundStyle(.secondary)
      }
    }
  }
  @ViewBuilder var rules: some View {
    DeskCard("离开工位", tone: Paper.peach) {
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
          ? "持续收到附近弱信号时延后锁屏。" : "短暂离座宽限已关闭。"
      ).font(.callout).foregroundStyle(.secondary)
      Divider()
      DeskChoices(
        title: "弱信号消失确认", icon: "antenna.radiowaves.left.and.right.slash", values: [3, 6],
        selection: Binding(get: { p.options.lossSeconds }, set: { p.options.lossConfirmation = $0 })
      ) { "\($0) 秒" }.disabled(!p.options.lock || p.options.delay > 20)
      Text(p.options.delay > 20
        ? "离开延迟超过 20 秒，按原延迟锁屏。"
        : "仅在信号持续减弱后消失时加速，仍需满足键鼠空闲和短暂离座设置。")
        .font(.callout).foregroundStyle(.secondary)
      Toggle("忽略单次弱信号回升", isOn: Binding(
        get: { p.options.filtersRebound }, set: { p.options.ignoreWeakRebound = $0 }
      )).disabled(!p.options.lock || p.options.delay > 20)
      Toggle("自动锁定后熄屏", isOn: Binding(
        get: { p.options.sleepsOnDeparture }, set: { p.options.sleepAfterLock = $0 }
      )).disabled(!p.options.lock)
      Divider()
      VStack(alignment: .leading, spacing: 10) {
        Toggle("离座期间重新锁定", isOn: Binding(
          get: { p.options.relocks }, set: { p.options.awayRelock = $0 }
        ))
        if p.options.relocks {
          DeskValue(title: "空闲时长", icon: "timer", value: Binding(
            get: { p.options.relockMinutes }, set: { p.options.awayIdleMinutes = $0 }
          ), range: 1...60, unit: " 分钟")
          Text("离座后 Mac 被解锁，空闲满设定时长再锁定。系统屏幕共享期间暂停计时，断开后重新计时。")
            .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
      }.disabled(!p.options.lock).animation(motion, value: p.options.relocks)
    }
    DeskCard("回到工位", tone: Paper.lime) {
      HStack(spacing: 36) {
        Toggle("靠近自动亮屏", isOn: $p.options.wake)
        Toggle("提前亮屏", isOn: Binding(get: { p.options.quick }, set: { p.options.earlyWake = $0 }))
          .disabled(!p.options.wake)
      }
      DeskChoices(
        title: "回座解锁", icon: "bolt.shield", values: [0, 1],
        selection: Binding(get: { p.options.smart ? 1 : 0 }, set: { p.options.smartReturn = $0 == 1 })
      ) { $0 == 0 ? "标准" : "智能加速" }.disabled(!p.options.wake)
      if p.options.smart {
        Text(p.supportsBurst ? "亮屏后短时提高采样频率，仍需连续达标。"
          : "需连接固件 1.5.6 或以上的 C3 才可提高采样频率。")
          .font(.callout).foregroundStyle(.secondary)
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
    DeskCard(tone: Paper.sky) { graph }
    DeskCard("信号阈值") {
      DeskValue(
        title: "靠近", icon: "arrow.down.left", value: $p.options.near,
        range: (p.options.far + 5)...(-35), unit: " dBm")
      DeskValue(
        title: "离开", icon: "arrow.up.right", value: $p.options.far,
        range: (-100)...(p.options.near - 5), unit: " dBm")
      Text("数值越接近 0，信号越强。两个阈值至少相差 5 dBm，减少反复触发。").foregroundStyle(.secondary)
    }
    CalibrationAdvice(p: p)
    DeskCard("在座校准", tone: Paper.lime) {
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
          o.wakeRSSI = nil
          p.options = o
        }
      }
    }
  }
  var history: some View {
    let key = historyDate.map(SecurityPlan.key)
    let entries = p.entries.filter {
      (key == nil || SecurityPlan.key($0.date) == key)
        && (filter == .all || EventKind($0.text) == filter)
    }
    return VStack(alignment: .leading, spacing: 10) {

      HStack {
        Button("全部日期") { historyDate = nil }.disabled(historyDate == nil)
        Button("今天") { historyDate = Date() }
        DatePicker(
          "按日查看", selection: Binding(get: { historyDate ?? Date() }, set: { historyDate = $0 }),
          in: ...Date(), displayedComponents: .date
        )
        .environment(\.locale, Locale(identifier: "zh_CN"))
        .environment(\.timeZone, TimeZone(identifier: "Asia/Shanghai")!)
        .labelsHidden()
        Text("最近 200 条事件 · 北京时间").foregroundStyle(.secondary)
        Spacer()
        Button("蓝牙信号日志") {
          NSWorkspace.shared.activateFileViewerSelecting([SignalTrace.file])
        }.help("在访达中查看本机信号变化和回座计数")
      }.padding(.horizontal, 24)
      if historyDate != nil {
        WeekPicker(date: $historyDate, entries: p.entries).padding(.horizontal, 22)
      }
      AttendanceCard(p: p, date: historyDate).padding(.horizontal, 22)
      Picker("事件", selection: $filter) {
        ForEach(EventKind.allCases, id: \.self) { kind in Text(kind.rawValue).tag(kind) }
      }.pickerStyle(.segmented).labelsHidden().padding(.horizontal, 22)
      List(entries) { e in
        HStack(spacing: 16) {
          if journal {
            Image(systemName: EventKind(e.text).symbol).frame(width: 30, height: 30)
              .background(EventKind(e.text).color, in: RoundedRectangle(cornerRadius: 10))
          }
          Text(e.date, formatter: Self.format).monospacedDigit().foregroundStyle(.secondary)
          Text(e.text)
          TimingBadge(entry: e)
        }.padding(.vertical, 5)
      }.listStyle(.inset).scrollContentBackground(.hidden)
        .overlay { if entries.isEmpty { Text("当天暂无事件记录").foregroundStyle(.secondary) } }
    }.padding(.vertical, 14)
  }
  static let format: DateFormatter = {
    let f = DateFormatter()
    f.timeZone = TimeZone(identifier: "Asia/Shanghai")
    f.dateFormat = "MM-dd HH:mm:ss.SSS"
    return f
  }()
  @ViewBuilder var general: some View {
    StylePicker(machine: p.machine, journal: $journal)
    DeskCard(journal ? "" : "外观") {
      Toggle(isOn: $animate) { GeneralLabel(icon: "sparkles", title: "图标动画") }
      HStack {
        GeneralLabel(icon: "circle.lefthalf.filled", title: "明暗模式")
        Spacer()
        DeskSegments(title: "明暗模式", values: ["自动", "浅色", "深色"], selection: $appearance) {
          $0 == "自动" ? "跟随系统" : $0
        }.frame(width: 378)
      }
      HStack(spacing: journal ? 4 : 12) {
        GeneralLabel(icon: "paintpalette", title: "主题色")
        Spacer()
        ForEach(DeskTheme.allCases, id: \.self) { choice in
          Button {
            withAnimation(motion) { if journal { journalAccent = choice } else { theme = choice } }
          } label: {
            VStack(spacing: 6) {
              Circle().fill(
                LinearGradient(
                  colors: choice.gradient, startPoint: .topLeading, endPoint: .bottomTrailing)
              )
              .frame(width: journal ? 23 : 28, height: journal ? 23 : 28)
              .overlay {
                if choice == (journal ? journalAccent : theme) {
                  Image(systemName: "checkmark").font(.system(size: 13, weight: .bold))
                    .foregroundStyle(.white)
                }
              }
              if !journal {
                Text(choice.rawValue).font(.caption).foregroundStyle(
                  choice == theme ? choice.accent(scheme) : Color.secondary)
              }
            }.frame(width: 44).contentShape(Rectangle())
          }.buttonStyle(DeskPress()).accessibilityLabel(choice.rawValue)
            .accessibilityValue(choice == (journal ? journalAccent : theme) ? "已选" : "未选")
        }
      }.padding(.vertical, journal ? 0 : 5)
    }
    #if DESK_LINK
      DeskCard("iPhone 联动", tone: Paper.color(0xECF6FF, 0x203D55)) {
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
      Toggle("菜单栏显示连续在座时间", isOn: $showSeatClock)
      Text("关闭设置窗口后，NearDesk 仍在菜单栏运行。")
        .font(.callout).foregroundStyle(.secondary).padding(.leading, 29)
    }
    HStack {
      GeneralLabel(
        icon: "info.circle",
        title: "NearDesk "
          + (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""))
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
      var fill = Path()
      var origin: CGFloat?
      func closeArea() {
        guard let x = origin, let last else { return }
        fill.addLine(to: CGPoint(x: last.x, y: size.height))
        fill.addLine(to: CGPoint(x: x, y: size.height))
        fill.closeSubpath()
      }
      for pt in points {
        let age = now.timeIntervalSince(pt.id)
        guard age < 60 else { continue }
        let xy = CGPoint(x: width * (1 - age / 60), y: y(pt.value))
        if let prior = last, xy.x - prior.x < width / 12 {
          path.addLine(to: xy)
          fill.addLine(to: xy)
        } else {
          closeArea()
          origin = xy.x
          fill.move(to: xy)
          path.move(to: xy)
        }
        last = xy
      }
      closeArea()
      context.fill(
        fill,
        with: .linearGradient(
          Gradient(colors: [theme.accent(scheme).opacity(0.26), .clear]),
          startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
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

extension Preferences {
  func attendanceSnapshot(now: Date = Date()) -> Desk {
    var snapshot = Desk()
    snapshot.stamp = now
    snapshot.connected = mode == 2 && options.enabled
    snapshot.state = state
    // A pending leave countdown is still part of the last confirmed seated span.
    if state.hasPrefix("离开确认中") || state.hasPrefix("手机在附近") || state == "正在操作，暂缓锁屏" {
      snapshot.state = "在工位"
    }
    #if DESK_LINK
      if let events = MacRelay.shared.attendanceEvents, !events.isEmpty {
        snapshot.events = events
        return snapshot
      }
    #endif
    snapshot.events = entries.compactMap { entry in
      let title: String
      switch entry.text {
      case "确认在座", "回到工位": title = entry.text
      case "确认离开": title = "已离开"
      case "已暂停工位感知", "C3 连接中断": title = "已暂停"
      default: return nil
      }
      return Moment(id: entry.id, date: entry.date, title: title, icon: "")
    }
    return snapshot
  }
}

struct AttendanceCard: View {
  @ObservedObject var p: Preferences
  let date: Date?
  @Environment(\.deskTheme) private var theme
  @Environment(\.colorScheme) private var scheme
  @State private var details = false
  static let clock: DateFormatter = {
    let f = DateFormatter()
    f.timeZone = TimeZone(identifier: "Asia/Shanghai")
    f.dateFormat = "HH:mm"
    return f
  }()
  static func interval(_ span: DeskDay.Span) -> String {
    Self.clock.string(from: span.start) + " – "
      + (SecurityPlan.key(span.end) == SecurityPlan.key(span.start)
        ? Self.clock.string(from: span.end) : "24:00")
  }
  var body: some View {
    TimelineView(.everyMinute) { _ in
      let now = Date()
      let today = date.map { SecurityPlan.key($0) == SecurityPlan.key(now) } ?? true
      let day = DeskDay(p.attendanceSnapshot(now: now), on: today ? nil : date, now: now)
      let accent = theme.accent(scheme)
      DeskCard {
        HStack {
          Label(today ? "今日工位" : SecurityPlan.key(day.start), systemImage: "clock")
            .font(.headline)
          Spacer()
          if let start = day.current {
            Text("连续在座 " + DeskDay.duration(day.end.timeIntervalSince(start))).foregroundStyle(
              accent)
          } else if let away = day.lastAway {
            Text("上次离开 " + Self.interval(away)).foregroundStyle(.secondary)
          }
          Text("累计 " + DeskDay.duration(day.total))
          Text("离开 \(day.spans.filter { !$0.seated }.count) 次").foregroundStyle(.secondary)
          Button("明细") { details = true }.disabled(day.spans.isEmpty)
            .popover(isPresented: $details) {
              DayDetails(day: day)
            }
        }
        if day.spans.isEmpty {
          Text("暂无在座或离开记录").foregroundStyle(.secondary).font(.caption)
        } else {
          GeometryReader { geo in
            let scale = geo.size.width / max(1, day.end.timeIntervalSince(day.start))
            ZStack(alignment: .leading) {
              Rectangle().fill(.primary.opacity(0.05))
              ForEach(day.spans) { span in
                Rectangle().fill(span.seated ? accent : Color.secondary.opacity(0.26))
                  .frame(width: span.end.timeIntervalSince(span.start) * scale)
                  .offset(x: span.start.timeIntervalSince(day.start) * scale)
              }
            }.clipShape(Capsule())
          }.frame(height: 8)
          HStack {
            Text(day.start, formatter: Self.clock)
            Spacer()
            Text("在座").foregroundStyle(accent)
            Text("离开").foregroundStyle(.secondary)
            Spacer()
            Text(today ? Self.clock.string(from: day.end) : "24:00")
          }.font(.caption).foregroundStyle(.secondary)
        }
      }.monospacedDigit()
    }
  }
}

struct DayDetails: View {
  let day: DeskDay
  var body: some View {
    let accent = Color.accentColor
    if day.spans.isEmpty {
      Text("暂无在座或离开记录").padding()
    } else {
      ScrollView {
        LazyVStack(spacing: 10) {
          ForEach(day.spans.reversed()) { span in
            HStack {
              Text(span.seated ? "在座" : "离开").foregroundStyle(span.seated ? accent : .secondary)
              Spacer()
              Text(AttendanceCard.interval(span))
              Text(DeskDay.duration(span.end.timeIntervalSince(span.start)))
                .frame(width: 120, alignment: .trailing)
            }
          }
        }.padding()
      }.frame(width: 340, height: min(300, 30 + CGFloat(day.spans.count) * 29))
    }
  }
}
