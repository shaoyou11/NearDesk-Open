import SwiftUI
import WidgetKit

@main struct NearDeskPhone: App {
  @UIApplicationDelegateAdaptor(Notices.self) var delegate
  @AppStorage("appearance") var appearance = 0
  var body: some Scene {
    WindowGroup {
      Dashboard().preferredColorScheme(appearance == 0 ? nil : appearance == 1 ? .light : .dark)
    }
  }
}
struct Dashboard: View {
  @StateObject var m = Monitor()
  @StateObject var live = PulseController()
  @Environment(\.scenePhase) var scene
  @State var tab = 0
  @State var target: UUID?
  var body: some View {
    Group {
      if let d = m.desk {
        Connected(m: m, live: live, d: d, tab: $tab, target: $target)
      } else {
        ContentUnavailableView {
          Label("等待 Mac 同步", systemImage: "icloud")
        } description: {
          Text("请在 Mac 开启 iPhone 联动，并使用同一 iCloud 账户。")
        } actions: {
          Button("重新同步") { m.refresh() }.buttonStyle(.borderedProminent)
        }
      }
    }
    .onChange(of: scene) { _, s in
      if s == .active {
        m.refresh()
        live.update(m.devices, m.pending)
      }
    }
    .onReceive(
      NotificationCenter.default.publisher(
        for: NSUbiquitousKeyValueStore.didChangeExternallyNotification)
    ) { _ in m.read() }
    .onReceive(Timer.publish(every: 5, on: .main, in: .common).autoconnect()) { _ in
      if scene == .active { m.read() }
    }
    .onChange(of: m.devices.map(\.stamp), initial: true) { _, _ in live.update(m.devices, m.pending)
    }
    .onChange(of: m.pending?.id) { _, _ in live.update(m.devices, m.pending) }
    .onOpenURL { url in
      guard url.scheme == "neardesk-open" else { return }
      m.refresh()
      tab = 0
      guard let id = UUID(uuidString: url.lastPathComponent),
        let item = m.devices.first(where: { $0.id == id })
      else { return }
      m.selected = id
      if url.host == "lock" && item.recent && !item.secure && item.readOnly == false
        && m.pending == nil
      {
        target = id
      }
    }
    .alert(
      "NearDesk", isPresented: Binding(get: { !m.result.isEmpty }, set: { _ in m.result = "" })
    ) {
      Button("好") {}
    } message: {
      Text(m.result)
    }
  }
}
struct Connected: View {
  @ObservedObject var m: Monitor
  @ObservedObject var live: PulseController
  let d: Desk
  @Binding var tab: Int
  @Binding var target: UUID?
  @Environment(\.dynamicTypeSize) private var textSize
  @State private var unlockHint: UUID?
  @State private var folded = false
  @State private var showSecurity = false
  @State var securityEditor: SecurityPlan?
  @State var filter = 0
  @State private var historyDay: String?
  @State private var showCalendar = false
  @State var refreshed = 0
  @State private var pullDistance: CGFloat = 0
  @State private var armed = false
  @State private var feedback = RefreshPhase.idle
  @State private var requestStamp: Date?
  @State private var ripple = false
  @State private var pulse = 0
  private let threshold: CGFloat = 70
  @State var editing = false
  @State var disableLock = false
  @State var panel: Int?
  @State private var showMachine = false
  @Namespace private var machineZoom
  @Namespace var selector
  @AppStorage("accent") var accent = 0
  @AppStorage("appearance") var appearance = 0
  @AppStorage("haptics") var haptics = true
  @Environment(\.accessibilityReduceMotion) var quiet
  @Environment(\.colorScheme) var scheme
  var themeColors: [Color] { [sea, .indigo, .blue, .orange, .pink] }
  var themeIndex: Int { themeColors.indices.contains(accent) ? accent : 0 }
  var tint: Color { themeColors[themeIndex] }
  private var actionGradient: LinearGradient {
    let colors: [[Color]] = [
      [Color(red:0, green:0.51, blue:0.49), Color(red:0, green:0.36, blue:0.41)],
      [Color(red:0.37, green:0.34, blue:0.82), Color(red:0.27, green:0.21, blue:0.69)],
      [Color(red:0.04, green:0.43, blue:0.89), Color(red:0.16, green:0.28, blue:0.78)],
      [Color(red:0.78, green:0.35, blue:0.02), Color(red:0.66, green:0.23, blue:0.03)],
      [Color(red:0.84, green:0.18, blue:0.4), Color(red:0.69, green:0.09, blue:0.34)]
    ]
    return LinearGradient(colors: colors[themeIndex], startPoint: .topLeading, endPoint: .bottomTrailing)
  }
  var paired: Bool { FaceApproval.matches(d) }
  private var operation: Request? { m.pending ?? m.receipt }
  private var inlineAction: Bool {
    guard let op = operation, op.target == d.id, tab == 0 else { return false }
    switch op.kind {
    case .lock, .faceUnlock: return true
    default: return false
    }
  }
  private var operationText: String {
    let done = m.receipt != nil
    switch operation?.kind {
    case .lock: return done ? "已锁定" : "正在锁定"
    case .faceUnlock: return done ? "已解锁" : "正在解锁"
    case .check: return done ? "连接正常" : "检查连接"
    case .probe: return done ? "已更新" : "正在探测"
    default: return done ? "Mac 已确认" : "等待 Mac 确认"
    }
  }
  private var operationIcon: String {
    m.receipt != nil ? "checkmark.circle.fill" : "arrow.triangle.2.circlepath"
  }
  var blocked: Bool { m.authenticating || d.readOnly != false || !d.recent || m.pending != nil }
  var mac: Desk { m.displayed(d) }
  var active: Bool { live.running == d.id }
  var motion: Animation? { quiet ? nil : .snappy(duration: 0.23) }
  var lockPrompt: Binding<Bool> {
    Binding<Bool>(
      get: { self.target != nil },
      set: { visible in
        if !visible { self.target = nil }
      })
  }
  var body: some View {
    pages.sheet(isPresented: lockPrompt) {
      VStack(spacing: 16) {
        HStack(spacing: 6) {
          Text("锁定 " + d.name + "？").lineLimit(1).truncationMode(.middle)
          Text("本次靠近不会自动解锁").foregroundStyle(.secondary).layoutPriority(1)
        }
        .font(.subheadline).lineLimit(1).minimumScaleFactor(0.8)
        .accessibilityElement(children: .combine)
        HStack(spacing: 12) {
          Button {
            target = nil
          } label: {
            Text("取消").frame(maxWidth: .infinity, minHeight: 48)
              .background(.secondary.opacity(0.12), in: Capsule())
          }.keyboardShortcut(.cancelAction)
          Button {
            guard let id = target, id == d.id, !blocked, !d.secure else { return }
            target = nil
            m.send(.lock, to: id)
          } label: {
            Label("立即锁定", systemImage: "lock.fill")
              .frame(maxWidth: .infinity, minHeight: 48).foregroundStyle(.white)
              .background(navy, in: Capsule())
          }.disabled(blocked || d.secure || target != d.id)
        }.buttonStyle(Press()).font(.subheadline)
      }
      .padding(.horizontal, 20).padding(.top, 12)
      .presentationDetents([.height(textSize.isAccessibilitySize ? 190 : 132)])
      .presentationDragIndicator(.visible)
      .onChange(of: d.id) { _, _ in target = nil }
      .onChange(of: d.secure) { _, locked in if locked { target = nil } }
    }
  }
  var pages: some View {
    TabView(selection: $tab) {
      Tab("工位", systemImage: "macmini", value: 0) { page("工位", 0) { home } }
      Tab("设备", systemImage: "cpu", value: 1) { page("设备", 1) { device } }
      Tab("动态", systemImage: "clock.arrow.circlepath", value: 2) { page("动态", 2) { history } }
      Tab("设置", systemImage: "gearshape", value: 3) { page("设置", 3) { settings } }
    }
    .overlay(alignment: .bottom) {
      DeskDock(tab: $tab, folded: $folded, tint: tint)
        .padding(.horizontal, 22).padding(.bottom, 8)
    }
    .overlay(alignment: .bottom) {
      let hint = unlockHint != nil && tab == 0 && d.secure && operation == nil
      if (operation != nil && !inlineAction) || hint {
        let reason = d.rules?.allowed == false ? "当前不在解锁时段" : "请检查 Mac 解锁权限"
        Label(hint ? reason : operationText, systemImage: hint ? "lock.fill" : operationIcon)
          .font(.subheadline)
          .padding(.horizontal, 16).padding(.vertical, 10).background(
            .regularMaterial, in: Capsule()
          )
          .padding(.bottom, 84).allowsHitTesting(false)
          .transition(.opacity.combined(with: .scale(scale: 0.96)))
      }
    }
    .animation(motion, value: operation?.id)
    .animation(motion, value: unlockHint != nil)
    .task(id: unlockHint) {
      guard let token = unlockHint else { return }
      try? await Task.sleep(for: .seconds(2))
      if unlockHint == token { unlockHint = nil }
    }
    .onChange(of: d.id) { _, _ in unlockHint = nil }
    .onChange(of: d.phoneReady) { _, _ in unlockHint = nil }
    .sensoryFeedback(.success, trigger: m.receipt?.id) { _, id in haptics && id != nil }
    .onChange(of: tab) { folded = false; unlockHint = nil }
    .tint(tint)
    .sensoryFeedback(.selection, trigger: tab) { _, _ in haptics }
    .sensoryFeedback(.selection, trigger: filter) { _, _ in haptics }
    .sensoryFeedback(.impact(weight: .light), trigger: refreshed) { _, _ in haptics }
    .sensoryFeedback(.impact(weight: .medium), trigger: target) { _, new in haptics && new != nil
    }
    .sensoryFeedback(.success, trigger: m.result) { _, new in haptics && new.hasSuffix("已确认") }
    .sensoryFeedback(.selection, trigger: active) { _, _ in haptics }
    .sensoryFeedback(.selection, trigger: m.pending?.id) { _, id in haptics && id != nil }
  }
  func page<C: View>(_ title: String, _ index: Int, @ViewBuilder content: @escaping () -> C)
    -> some View
  {
    ScrollViewReader { proxy in
      ScrollView {
        VStack(alignment: .leading, spacing: 14) {
          HStack {
            Text(title).font(.system(size: 32, weight: .bold))
            Spacer()
            if index == 0 && m.devices.count > 1 {
              Menu("切换设备") {
                ForEach(m.devices) { item in
                  Button(item.name) {
                    m.selected = item.id
                    Sync.cloud.set(item.id.uuidString, forKey: "widgetDesk")
                    WidgetCenter.shared.reloadAllTimelines()
                  }
                }
              }
            }
            if index < 2 {
              if index == 0 {
                refreshControl
              } else {
                Button {
                  refresh()
                } label: {
                  Image(systemName: "arrow.clockwise").symbolEffect(.rotate, value: refreshed)
                    .frame(width: 42, height: 42).background(.background, in: Circle())
                }.accessibilityLabel("同步快照")
              }
            }
          }.frame(minHeight: 44)
          if !d.recent {
            Label("上次更新 " + china(d.stamp, "MM-dd HH:mm") + " · 等待同步", systemImage: "icloud.slash")
              .font(.footnote).foregroundStyle(.orange)
          }
          content()
        }.padding(.horizontal, 18).padding(.top, 10).padding(.bottom, 98)
          .offset(y: index == 0 ? -pullDistance : 0)
      }.background(scheme == .dark ? Color.black : mist).modifier(
        OtherRefresh(enabled: index != 0, refresh: refresh)
      )
      .toolbar(.hidden, for: .tabBar)
      .modifier(
        DockScroll(
          visible: tab == index, folded: $folded,
          pull: index == 0 ? trackPull : nil, release: index == 0 ? releasePull : nil)
      )
      .task(id: showSecurity && tab == 3 && index == 3) {
        guard showSecurity, tab == 3, index == 3 else { return }
        await Task.yield()
        guard !Task.isCancelled else { return }
        withAnimation(motion) { proxy.scrollTo("security", anchor: .center) }
        showSecurity = false
      }
    }
  }
  func refresh() {
    refreshed += 1
    m.refresh()
  }
  func toggleLive() {
    Task { do { try await live.toggle(d) } catch { m.result = "无法开启实时活动，请检查系统设置中的实时活动权限。" } }
  }
  var home: some View {
    Group {
      VStack(spacing: 16) {
        HStack(spacing: 13) {
          Button {
            showMachine = true
          } label: {
            Group {
              if d.name.localizedCaseInsensitiveContains("mac mini") {
                Image("Mini2024").renderingMode(.original).resizable().scaledToFit()
                  .frame(width: 74, height: 74)
                  .shadow(color: .black.opacity(0.14), radius: 2, y: 2)
                  .frame(width: 58, height: 58)
                  .accessibilityHidden(true)
              } else {
                Image(systemName: "macmini.fill").font(.system(size: 30, weight: .medium))
                  .foregroundStyle(tint).frame(width: 58, height: 58)
                  .background(tint.opacity(0.11), in: RoundedRectangle(cornerRadius: 18))
              }
            }
              .overlay {
                if !quiet {
                  Circle().stroke(.blue.opacity(ripple ? 0 : 0.35), lineWidth: 1.5)
                    .scaleEffect(ripple ? 1.55 : 0.75).opacity(ripple ? 1 : 0)
                    .allowsHitTesting(false)
                }
              }
          }
          .buttonStyle(Press())
          .accessibilityLabel("查看 " + d.name + " 运行状态")
          .sensoryFeedback(.selection, trigger: showMachine) { _, opened in haptics && opened }
          .matchedTransitionSource(id: d.id, in: machineZoom)
          .sheet(isPresented: $showMachine) {
            if quiet {
              MachineSheet(desk: d).tint(tint)
            } else {
              MachineSheet(desk: d).tint(tint).navigationTransition(.zoom(sourceID: d.id, in: machineZoom))
            }
          }
          VStack(alignment: .leading, spacing: 4) {
            Text(d.name).font(.title3.bold()).lineLimit(1)
            Text("更新于 " + china(d.stamp, "HH:mm:ss")).font(.caption.monospacedDigit())
              .foregroundStyle(.secondary)
          }
          Spacer()
          HStack(spacing: 5) {
            Circle().frame(width: 7, height: 7)
            Text(d.recent ? d.state.components(separatedBy: " · ")[0] : "待同步").lineLimit(1)
          }
          .font(.caption.bold()).foregroundStyle(tint).padding(9).background(
            tint.opacity(0.09), in: Capsule())
        }
        HStack(spacing: 0) {
          metric(d.secure ? "lock.fill" : "lock.open.fill", d.secure ? "已锁定" : "未锁定")
          Divider().frame(height: 20)
          metric(d.lit ? "sun.max.fill" : "moon.fill", d.lit ? "已亮屏" : "已熄屏")
          Divider().frame(height: 20)
          Button {
            tab = 1
          } label: {
            metric("cpu", d.connected ? "C3 在线" : "C3 离线")
          }.buttonStyle(Press())
        }
        HStack(spacing: 10) {
          Button {
            if !d.secure {
              target = d.id
            } else if !paired {
              showSecurity = true
              tab = 3
            } else if d.phoneReady != true || d.rules?.allowed == false {
              unlockHint = UUID()
            } else {
              m.send(.faceUnlock, to: d.id)
            }
          } label: {
            Group {
              if inlineAction {
                Label {
                  Text(operationText)
                } icon: {
                  Image(systemName: operationIcon).symbolEffect(
                    .rotate, isActive: m.pending != nil && !quiet)
                }
              } else {
                Label(
                  d.secure ? (paired ? "Face ID 解锁 Mac" : "检查 Face ID 授权") : "锁定 Mac",
                  systemImage: d.secure ? "faceid" : "lock")
              }
            }
            .contentTransition(.opacity).animation(motion, value: operationText)
            .frame(maxWidth: .infinity, minHeight: 48).foregroundStyle(.white)
            .background {
              let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
              if !d.secure || paired {
                shape.fill(actionGradient)
                  .overlay(shape.fill(.black.opacity(d.secure ? 0 : 0.18)))
                  .overlay(shape.strokeBorder(.white.opacity(0.16), lineWidth: 1))
                  .shadow(color: tint.opacity(0.16), radius: 5, y: 3)
              } else {
                shape.fill(scheme == .dark ? tint : navy)
              }
            }
          }.disabled(inlineAction || blocked)
        }.font(.subheadline.bold()).buttonStyle(Press())
      }.slab()
      TodayCard(day: DeskDay(d))
      SignalPlot(d: d)
      HStack {
        Text("最近动态").font(.headline)
        Spacer()
        Button {
          filter = 0
          historyDay = nil
          tab = 2
        } label: {
          HStack(spacing: 4) {
            Text("查看全部")
            Image(systemName: "chevron.right").font(.caption)
          }
        }.font(.subheadline)
      }.padding(.horizontal, 3)
      rows(DeskDay.summary(d.events), compact: true)
    }
  }
  func metric(_ icon: String, _ title: String) -> some View {
    Label(title, systemImage: icon).font(.subheadline.weight(.medium)).lineLimit(1)
      .minimumScaleFactor(0.8).frame(maxWidth: .infinity).contentTransition(.symbolEffect(.replace))
  }
  func rows(_ list: [Moment], compact: Bool = false) -> some View {
    VStack(spacing: 0) {
      if list.isEmpty { Text("暂无记录").foregroundStyle(.secondary) }
      ForEach(list) { e in EventRow(event: e, last: list.last?.id == e.id, compact: compact) }
    }.padding(.horizontal, 6).slab(8)
  }
  var history: some View {
    let days = Set(d.events.map { HistoryCalendar.day($0.date) })
    let dates = Set(days.map(SecurityPlan.key))
    let selected = historyDay.flatMap { dates.contains($0) ? $0 : nil }
    let list = d.events.filter { e in
      if let selected, SecurityPlan.key(e.date) != selected { return false }
      return filter == 0
        || (e.icon.contains("lock.") && !e.icon.contains("clock")
          ? 1 : e.icon.contains("sun") || e.icon.contains("moon") ? 2 : 3) == filter
    }
    let groups = Dictionary(grouping: list) { china($0.date, "yyyy年M月d日") }
    return VStack(alignment: .leading, spacing: 12) {
      HStack(spacing: 21) {
        ForEach(0..<4) { i in
          Button {
            withAnimation(motion) { filter = i }
          } label: {
            VStack(spacing: 9) {
              Text(["全部", "锁屏", "屏幕", "进出"][i]).font(
                .subheadline.weight(filter == i ? .bold : .medium)
              ).foregroundStyle(filter == i ? tint : .secondary)
              ZStack {
                Color.clear
                if i == filter {
                  Capsule().fill(tint).matchedGeometryEffect(id: "line", in: selector)
                }
              }.frame(width: 22, height: 3)
            }.frame(minHeight: 42)
          }.buttonStyle(Press())
        }
        Spacer()
        Button { showCalendar = true } label: {
          HStack(spacing: 4) {
            Label(selected.map { String($0.suffix(5)) } ?? "全部日期", systemImage: "calendar")
            Image(systemName: "chevron.down").font(.caption2)
          }.font(.caption.monospacedDigit()).lineLimit(1).minimumScaleFactor(0.8)
            .frame(minHeight: 44).contentShape(Rectangle())
        }.buttonStyle(Press()).foregroundStyle(tint).disabled(days.isEmpty)
          .accessibilityValue("\(list.count) 条记录")
          .popover(isPresented: $showCalendar, attachmentAnchor: .rect(.bounds), arrowEdge: .top) {
            HistoryCalendar(days: days, selected: selected, tint: tint) { day in
              historyDay = day
              showCalendar = false
            }
          }
          .sensoryFeedback(.selection, trigger: showCalendar) { _, open in haptics && open }
          .onChange(of: d.id) { _, _ in historyDay = nil; showCalendar = false }
          .onChange(of: days.isEmpty) { _, empty in if empty { showCalendar = false } }
      }
      if list.isEmpty { ContentUnavailableView("暂无相关动态", systemImage: "clock") }
      ForEach(groups.keys.sorted { groups[$0]!.first!.date > groups[$1]!.first!.date }, id: \.self)
      { day in
        if let date = groups[day]?.first?.date {
          let total = DeskDay(d, on: date).total
          HStack {
            Text(day + " · 北京时间").foregroundStyle(.secondary)
            Spacer()
            Text("累计在座 " + DeskDay.duration(total)).foregroundStyle(sea).monospacedDigit()
          }.font(.caption.weight(.medium)).padding(.horizontal, 3)
        }
        rows(groups[day] ?? [])
      }
    }
  }
}


private struct HistoryCalendar: View {
  let days: Set<Date>
  let selected: String?
  let tint: Color
  let choose: (String?) -> Void
  @State private var visibleMonth: Date?
  @Environment(\.accessibilityReduceMotion) private var quiet
  private static let calendar: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "Asia/Shanghai")!
    return c
  }()
  static func day(_ date: Date) -> Date { calendar.startOfDay(for: date) }

  var body: some View {
    let c = Self.calendar
    let months = Set(days.compactMap { c.dateInterval(of: .month, for: $0)?.start }).sorted()
    let initial = days.first { SecurityPlan.key($0) == selected } ?? days.max() ?? Date()
    let index = months.firstIndex { $0 == visibleMonth }
      ?? months.firstIndex { c.isDate($0, equalTo: initial, toGranularity: .month) } ?? 0
    if months.indices.contains(index) {
      let month = months[index]
      let offset = (c.component(.weekday, from: month) + 5) % 7
      let count = c.range(of: .day, in: .month, for: month)?.count ?? 0
      VStack(spacing: 4) {
        HStack {
          arrow(-1, index, months)
          Spacer()
          Text(china(month, "yyyy年M月")).font(.headline).monospacedDigit()
          Spacer()
          arrow(1, index, months)
        }
        Grid(horizontalSpacing: 0, verticalSpacing: 0) {
          GridRow {
            ForEach(Array("一二三四五六日"), id: \.self) { name in
              Text(String(name)).font(.caption).foregroundStyle(.secondary).frame(height: 24)
            }
          }
          ForEach(0..<6, id: \.self) { row in
            GridRow {
              ForEach(0..<7, id: \.self) { column in
                let n = row * 7 + column - offset
                if n >= 0, n < count, let date = c.date(byAdding: .day, value: n, to: month) {
                  cell(date, number: n + 1)
                } else {
                  Color.clear.frame(maxWidth: .infinity).frame(height: 38)
                }
              }
            }
          }
        }.animation(quiet ? nil : .easeOut(duration: 0.16), value: month)
        Button { choose(nil) } label: {
          HStack {
            Image(systemName: "calendar").foregroundStyle(tint)
            Text("全部日期")
            Spacer()
            if selected == nil { Image(systemName: "checkmark").foregroundStyle(tint) }
          }.padding(.horizontal, 12).frame(minHeight: 44)
            .background(tint.opacity(selected == nil ? 0.12 : 0), in: RoundedRectangle(cornerRadius: 14))
            .contentShape(Rectangle())
        }
      }.font(.callout).buttonStyle(Press()).padding(12).frame(width: 316)
        .presentationBackground(Color(.systemBackground))
        .presentationCompactAdaptation(.popover)
    }
  }

  private func arrow(_ step: Int, _ index: Int, _ months: [Date]) -> some View {
    let target = index + step
    return Button {
      if months.indices.contains(target) { visibleMonth = months[target] }
    } label: {
      Image(systemName: step < 0 ? "chevron.left" : "chevron.right")
        .foregroundStyle(tint).frame(width: 44, height: 44).contentShape(Rectangle())
    }.accessibilityLabel(step < 0 ? "上一个有记录的月份" : "下一个有记录的月份")
      .disabled(!months.indices.contains(target)).opacity(months.indices.contains(target) ? 1 : 0.25)
  }

  private func cell(_ date: Date, number: Int) -> some View {
    let key = SecurityPlan.key(date)
    let active = selected == key
    let available = days.contains(date)
    return Button { choose(key) } label: {
      Text(String(number)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.65)
        .foregroundStyle(active ? Color.white : available ? tint : Color.secondary.opacity(0.5))
        .frame(maxWidth: .infinity).frame(height: 38)
        .background(Circle().fill(tint.opacity(active ? 1 : available ? 0.1 : 0)).padding(2))
        .contentShape(Rectangle())
    }.disabled(!available).accessibilityLabel(china(date, "M月d日"))
      .accessibilityAddTraits(active ? .isSelected : [])
  }
}

private struct OtherRefresh: ViewModifier {
  let enabled: Bool
  let refresh: @MainActor () -> Void
  @ViewBuilder func body(content: Content) -> some View {
    if enabled { content.refreshable { await refresh() } } else { content }
  }
}

private enum RefreshPhase {
  case idle, syncing, updated, unchanged, stale
  var icon: String {
    switch self {
    case .idle, .syncing: "arrow.clockwise"
    case .updated: "checkmark"
    case .unchanged: "clock"
    case .stale: "icloud.slash"
    }
  }
  var label: String {
    switch self {
    case .idle: ""
    case .syncing: "正在同步"
    case .updated: "已更新"
    case .unchanged: "暂无新数据"
    case .stale: "快照已过期"
    }
  }
}
extension Connected {
  private func trackPull(_ value: CGFloat, dragging: Bool) {
    pullDistance = value
    if value == 0 { armed = false }
    if dragging && value >= threshold && !armed && requestStamp == nil {
      armed = true
      pulse += 1
    }
  }
  private func releasePull() {
    guard armed else { return }
    if pullDistance >= threshold { beginRefresh() }
    armed = false
  }
  private func beginRefresh() {
    guard requestStamp == nil else { return }
    requestStamp = d.stamp
    feedback = .syncing
    m.refresh()
  }
  private var refreshControl: some View {
    Button {
      refreshed += 1
      beginRefresh()
    } label: {
      HStack(spacing: 6) {
        if feedback != .idle {
          Text(feedback.label).font(.caption).lineLimit(1).foregroundStyle(.secondary)
        }
        Group {
          if feedback == .syncing && !quiet {
            Image(systemName: "arrow.clockwise").symbolEffect(.rotate, options: .repeating, isActive: true)
          } else {
            Image(systemName: feedback.icon)
          }
        }
          .contentTransition(quiet ? .identity : .symbolEffect(.replace))
          .foregroundStyle(feedback == .updated ? Color.green : feedback == .stale ? .orange : tint)
          .rotationEffect(
            .degrees(
              quiet
                ? 0
                : feedback == .idle ? min(1, pullDistance / threshold) * 250 : 0)
          )
          .frame(width: 42, height: 42).background(.background, in: Circle())
      }
    }
    .allowsHitTesting(requestStamp == nil)
    .accessibilityLabel("同步快照").accessibilityValue(feedback.label)
    .sensoryFeedback(.impact(weight: .light), trigger: pulse) { _, _ in haptics }
    .onChange(of: d.id) { _, _ in resetRefresh() }
    .onChange(of: tab) { _, value in if value != 0 { resetRefresh() } }
    .onDisappear { resetRefresh() }
    .task(id: requestStamp) {
      guard let stamp = requestStamp else { return }
      defer { if !Task.isCancelled && requestStamp == stamp { resetRefresh() } }
      do {
        for i in 0..<15 {
          try await Task.sleep(for: .milliseconds(200))
          if i >= 1, let snapshot = m.desk, snapshot.id == d.id, snapshot.stamp > stamp { break }
        }
        guard !Task.isCancelled, let latest = m.desk, latest.id == d.id else { return }
        let updated = latest.stamp > stamp && latest.recent
        withAnimation(motion) {
          feedback = updated ? .updated : latest.recent ? .unchanged : .stale
        }
        if updated && !quiet {
          withAnimation(.easeOut(duration: 0.65)) { ripple = true }
        }
        try await Task.sleep(for: .milliseconds(1250))
      } catch {}
    }
  }
  private func resetRefresh() {
    ripple = false
    requestStamp = nil
    feedback = .idle
    armed = false
    pullDistance = 0
  }
}

private struct MachineSheet: View {
  let desk: Desk
  @AppStorage private var preferredMouse: String

  init(desk: Desk) {
    self.desk = desk
    _preferredMouse = AppStorage(wrappedValue: "", "preferredModel." + desk.id.uuidString + ".mouse-")
  }
  @Environment(\.dismiss) private var dismiss
  @Environment(\.accessibilityReduceMotion) private var quiet
  private func digits(_ style: Font.TextStyle) -> Font {
    .system(style).monospacedDigit()
  }
  private func measure(_ value: String, _ unit: String) -> Text {
    let suffix = Text(unit).font(.footnote).foregroundStyle(.secondary)
    return Text("\(value)\u{2009}\(suffix)")
  }
  private func rate(_ bytes: Double?) -> Text {
    guard let bytes else { return Text("—") }
    if bytes < 1000 { return measure(String(Int(bytes)), "B/s") }
    return bytes < 1e6
      ? measure(String(format: "%.1f", bytes / 1e3), "KB/s")
      : measure(String(format: "%.2f", bytes / 1e6), "MB/s")
  }
  private func uptime(_ seconds: Int) -> Text {
    let hours = measure(String(seconds / 3600 % 24), "时")
    let minutes = measure(String(seconds / 60 % 60), "分")
    if seconds < 86400 { return Text("\(hours) \(minutes)") }
    let days = measure(String(seconds / 86400), "天")
    return Text("\(days) \(hours) \(minutes)")
  }
  @Environment(\.dynamicTypeSize) private var size
  private var layout: AnyLayout {
    size.isAccessibilitySize
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
      : AnyLayout(HStackLayout(spacing: 16))
  }
  private func dial(_ title: String, _ value: String, _ ratio: Double?, unit: String? = nil) -> some View {
    VStack(spacing: 10) {
      ZStack {
        Circle().stroke(Color.secondary.opacity(0.14), lineWidth: 10)
        if let ratio, ratio > 0 {
          Circle().trim(from: 0, to: min(1, ratio))
            .stroke(.tint, style: StrokeStyle(lineWidth: 10, lineCap: .round))
            .rotationEffect(.degrees(-90))
            .animation(quiet ? nil : .easeInOut(duration: 0.36), value: ratio)
        }
        VStack(spacing: 1) {
          Text(value).font(digits(.title3))
            .contentTransition(.numericText())
          if let unit { Text(unit).font(.subheadline).foregroundStyle(.secondary) }
        }.lineLimit(1).minimumScaleFactor(0.5).padding(9)
      }.frame(maxWidth: 92).aspectRatio(1, contentMode: .fit).padding(6)
      Text(title).font(.subheadline).foregroundStyle(.secondary)
    }.frame(maxWidth: .infinity).accessibilityElement(children: .combine)
  }
  private func bar(_ icon: String, _ title: String, _ value: String, _ fraction: Double?)
    -> some View
  {
    HStack(spacing: 12) {
      Image(systemName: icon).foregroundStyle(.tint).frame(width: 22)
      VStack(spacing: 7) {
        LabeledContent(title, value: value).font(digits(.subheadline))
          .contentTransition(.numericText())
        if let fraction {
          Capsule().fill(Color.secondary.opacity(0.18))
            .overlay(alignment: .leading) {
              GeometryReader { bounds in
                Capsule().fill(.tint).frame(width: bounds.size.width * min(1, max(0, fraction)))
              }
            }.frame(height: 8).accessibilityHidden(true)
            .animation(quiet ? nil : .easeOut(duration: 0.32), value: fraction)
        }
      }
    }.accessibilityElement(children: .combine)
  }
  private func stat(_ icon: String, _ label: String, _ value: Text) -> some View {
    VStack(alignment: .leading, spacing: 5) {
      HStack(spacing: 5) {
        Image(systemName: icon).foregroundStyle(.tint).frame(width: 15)
        Text(label).foregroundStyle(.secondary)
      }.font(digits(.footnote))
      value.font(digits(.body))
        .lineLimit(1).minimumScaleFactor(0.72).contentTransition(.numericText())
    }.frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
  }
  private func summary(_ v: MacVitals) -> some View {
    VStack(spacing: 17) {
      HStack(spacing: 14) {
        if desk.name.localizedCaseInsensitiveContains("mac mini") {
          Image("Mini2024").resizable().scaledToFit().frame(width: 72, height: 62)
            .shadow(color: .black.opacity(0.14), radius: 2, y: 2).accessibilityHidden(true)
        } else {
          Image(systemName: "desktopcomputer").font(.largeTitle).foregroundStyle(.tint)
        }
        VStack(alignment: .leading, spacing: 5) {
          Text(desk.name).font(digits(.headline))
          Text("\(v.cores) 核 · \(v.memoryTotal / 1_073_741_824) GB 内存").font(digits(.caption)).foregroundStyle(.secondary)
          Text(v.system).font(digits(.subheadline)).foregroundStyle(.tint)
        }
        Spacer(minLength: 0)
        VStack(alignment: .trailing, spacing: 5) {
          Text(desk.recent && v.sampled.timeIntervalSinceNow > -150 ? "采样时间" : "历史快照")
            .foregroundStyle(.secondary)
          Text(
            china(
              v.sampled,
              SecurityPlan.key(v.sampled) == SecurityPlan.key(Date()) ? "HH:mm:ss" : "MM-dd HH:mm"))
        }.font(digits(.caption))
      }
      Divider()
      layout {
        dial("CPU", v.cpu.map { String(format: "%.0f%%", $0) } ?? "—", v.cpu.map { $0 / 100 })
        dial("内存", v.memoryUsed.map { String(format: "%.2f", Double($0) / 1_073_741_824) } ?? "—",
          v.memoryUsed.map { Double($0) / Double(max(1, v.memoryTotal)) },
          unit: v.memoryUsed == nil ? nil : "GB")
        dial("GPU", v.gpu.map { String(format: "%.0f%%", $0) } ?? "—", v.gpu.map { $0 / 100 })
      }
      Divider()
      if let free = v.available, let total = v.capacity, total > 0 {
        bar(
          "internaldrive", "磁盘 · " + String(format: "%.0f%%", max(0, 100 - 100 * Double(free) / Double(total))),
          "可用 " + ByteCountFormatter.string(fromByteCount: free, countStyle: .file) + " / "
            + ByteCountFormatter.string(fromByteCount: total, countStyle: .file),
          1 - Double(free) / Double(total))
      }
    }.slab(18)
  }
  private func environment(_ v: MacVitals) -> some View {
    VStack(alignment: .leading, spacing: 14) {
      layout {
        stat("arrow.down.circle", "下载", rate(v.incoming))
        stat("arrow.up.circle", "上传", rate(v.outgoing))
      }
      Divider()
      layout {
        let state = [0: "正常", 1: "略高", 2: "较高", 3: "严重"][v.thermal] ?? "未知"
        stat(
          "thermometer.medium", v.pmu == nil ? "系统热状态" : "PMU · " + state,
          v.pmu.map { measure(String(format: "%.1f", $0), "°C") } ?? Text(state))
        stat("clock", "开机时长", uptime(v.uptime))
      }
      if let h = desk.hardware, !h.screen.isEmpty, !h.resolution.isEmpty, h.resolution != "正在探测" {
        Divider()
        LabeledContent {
          Text(h.resolution).multilineTextAlignment(.trailing)
        } label: {
          Label { Text(h.screen) } icon: { Image(systemName: "display").foregroundStyle(.tint) }
        }.font(digits(.footnote))
      }
    }.slab(18)
  }
  private func batteryRow(_ charge: AccessoryCharge?, _ v: MacVitals, fallback: String = "mouse", mouseName: String? = nil) -> some View {
    let kind = charge?.type ?? fallback
    let prefix = kind == "logitechKeyboard" ? "keyboard-" : "mouse-"
    let paired = v.pairedModels ?? [:]
    let names = Set(paired.filter { $0.key.hasPrefix(prefix) }.values).sorted()
    let model = mouseName ?? charge?.model ?? charge.flatMap { paired[$0.id] }
      ?? (charge == nil && names.count == 1 ? names.first : nil)
    let ambiguous = mouseName == nil && charge == nil && names.count > 1
    let selectable = mouseName != nil && names.count > 1
    let name = model ?? ["mouse": "鼠标", "trackpad": "触控板", "audio": "耳机", "logitech": "罗技鼠标", "logitechKeyboard": "罗技键盘"][kind] ?? "外设"
    let icon = kind == "audio" ? "headphones" : "rectangle.and.hand.point.up.left"
    return HStack(spacing: 12) {
      Group {
        if kind == "logitechKeyboard" {
          ZStack {
            RoundedRectangle(cornerRadius: 3).stroke(lineWidth: 1.5).frame(width: 24, height: 15)
            VStack(spacing: 1.6) {
              ForEach(0..<2, id: \.self) { _ in
                HStack(spacing: 1.5) {
                  ForEach(0..<6, id: \.self) { _ in RoundedRectangle(cornerRadius: 0.7).frame(width: 2, height: 2) }
                }
              }
              Capsule().frame(width: 11, height: 1.6)
            }
          }
        } else if kind == "mouse" || kind == "logitech" {
          ZStack(alignment: .top) {
            RoundedRectangle(cornerRadius: 7).stroke(lineWidth: 1.6).frame(width: 15, height: 23)
            Capsule().frame(width: 2.6, height: 6).padding(.top, 3)
            Capsule().frame(width: 6, height: 1.6).offset(x: -3.7, y: 10)
          }
        } else { Image(systemName: icon) }
      }.foregroundStyle(.tint).frame(width: 36, height: 36).accessibilityHidden(true)
        .background(.tint.opacity(0.1), in: RoundedRectangle(cornerRadius: 11))
      VStack(alignment: .leading, spacing: 3) {
        if selectable {
          Menu {
            Picker("常用鼠标", selection: $preferredMouse) {
              Text("显示全部已配对型号").tag("")
              ForEach(names, id: \.self) { Text($0).tag($0) }
            }
          } label: {
            HStack(spacing: 5) {
              Text(name).font(.subheadline).foregroundStyle(.primary)
              Image(systemName: "chevron.up.chevron.down").font(.caption2).foregroundStyle(.tint)
            }.frame(minHeight: charge == nil ? 44 : 24).contentShape(Rectangle())
          }.buttonStyle(.plain)
        } else if ambiguous {
          PairedModels(deskID: desk.id, prefix: prefix, names: names)
        } else {
          Text(name).font(.subheadline)
        }
        if let charge, (charge.lastKnown ?? (v.sampled.timeIntervalSince(charge.sampled) > 10))
          || !desk.recent || charge.sampled.timeIntervalSinceNow < -150 {
          Text("上次 " + china(charge.sampled, "MM-dd HH:mm")).font(digits(.caption)).foregroundStyle(
            .secondary)
        }
      }
      Spacer()
      if let level = charge?.percent {
        Text("\(level)%").font(digits(.subheadline))
        ProgressView(value: Double(level), total: 100).frame(width: 74).accessibilityHidden(true)
      } else if let mv = charge?.millivolts {
        Text(String(format: "%.2f V", Double(mv) / 1000)).font(digits(.subheadline))
      } else {
        Text("暂无读数").font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: true, vertical: false)
      }
    }.accessibilityElement(children: ambiguous || selectable ? .contain : .combine)
  }
  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: 14) {
          if let v = desk.vitals {
            summary(v)
            environment(v)
            VStack(alignment: .leading, spacing: 14) {
              Text("外设电量").font(.headline)
              let items = v.batteries ?? []
              let mice = items.filter { $0.isMouse }
              let keyboards = items.filter { $0.isKeyboard }
              let paired = v.pairedModels ?? [:]
              let mouseNames = Set(paired.filter { $0.key.hasPrefix("mouse-") }.values).sorted()
              if mouseNames.count > 1 {
                let shown = mouseNames.contains(preferredMouse) ? [preferredMouse] : mouseNames
                ForEach(shown, id: \.self) { name in
                  let reading = mice.filter { ($0.model ?? paired[$0.id]) == name }
                    .max { $0.sampled < $1.sampled }
                  batteryRow(reading, v, mouseName: name)
                }
                ForEach(mice.filter { !$0.id.hasPrefix("mouse-") && $0.model == nil }) { charge in
                  batteryRow(charge, v)
                }
              } else {
                if mice.isEmpty { batteryRow(nil, v) }
                ForEach(mice) { charge in batteryRow(charge, v) }
              }
              Divider()
              if keyboards.isEmpty { batteryRow(nil, v, fallback: "logitechKeyboard") }
              ForEach(keyboards) { charge in batteryRow(charge, v) }
              ForEach(items.filter { !$0.isMouse && !$0.isKeyboard }) { charge in
                Divider()
                batteryRow(charge, v)
              }
            }.slab(18)
          } else {
            ContentUnavailableView(
              "暂无运行快照", systemImage: "macmini", description: Text("请确认 Mac 端已更新并开启联动。"))
          }
        }.padding()
      }.background(Color(uiColor: .systemGroupedBackground))
        .navigationTitle("运行状态").navigationBarTitleDisplayMode(.inline)
        .toolbar { Button("完成") { dismiss() } }
    }
  }
}


// A receiver can remember several devices. A display preference never assigns battery data.
private struct PairedModels: View {
  let names: [String]
  @AppStorage private var preferred: String

  init(deskID: UUID, prefix: String, names: [String]) {
    self.names = names
    _preferred = AppStorage(wrappedValue: "", "preferredModel." + deskID.uuidString + "." + prefix)
  }

  var body: some View {
    let chosen = names.contains(preferred) ? preferred : ""
    Menu {
      Picker("常用型号", selection: Binding(get: { chosen }, set: { preferred = $0 })) {
        Text("显示全部已配对型号").tag("")
        ForEach(names, id: \.self) { Text($0).tag($0) }
      }
    } label: {
      VStack(alignment: .leading, spacing: 3) {
        ForEach(chosen.isEmpty ? names : [chosen], id: \.self) { name in
          Text(name).font(.subheadline).foregroundStyle(.primary)
        }
        HStack(spacing: 4) {
          Text(chosen.isEmpty ? "已配对 · 选择常用型号" : "常用型号")
          Image(systemName: "chevron.up.chevron.down")
        }.font(.caption).foregroundStyle(.tint)
      }.frame(minHeight: 44).contentShape(Rectangle())
    }.buttonStyle(.plain)
  }
}
