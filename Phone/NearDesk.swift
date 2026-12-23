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
  @State var refreshed = 0
  @State private var pullDistance: CGFloat = 0
  @State private var armed = false
  @State private var feedback = RefreshPhase.idle
  @State private var requestStamp: Date?
  @State private var rotating = false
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
  var tint: Color { [sea, Color.indigo, .blue, .orange, .pink][min(4, max(0, accent))] }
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
              MachineSheet(desk: d)
            } else {
              MachineSheet(desk: d).navigationTransition(.zoom(sourceID: d.id, in: machineZoom))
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
            .background(scheme == .dark ? tint : navy, in: RoundedRectangle(cornerRadius: 16))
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
    let dates = Set(d.events.map { SecurityPlan.key($0.date) }).sorted(by: >)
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
        Menu {
          Picker("选择日期", selection: $historyDay) {
            Text("全部日期").tag(String?.none)
            ForEach(dates, id: \.self) { day in
              Text(day).tag(Optional(day))
            }
          }
        } label: {
          Label(selected.map { String($0.suffix(5)) } ?? "全部日期", systemImage: "calendar")
            .font(.caption.monospacedDigit()).lineLimit(1).minimumScaleFactor(0.8)
            .frame(minHeight: 42)
        }.accessibilityValue("\(list.count) 条记录")
          .onChange(of: d.id) { _, _ in historyDay = nil }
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
        Image(systemName: feedback.icon)
          .contentTransition(quiet ? .identity : .symbolEffect(.replace))
          .foregroundStyle(feedback == .updated ? Color.green : feedback == .stale ? .orange : tint)
          .rotationEffect(
            .degrees(
              quiet
                ? 0
                : rotating ? 360 : feedback == .idle ? min(1, pullDistance / threshold) * 250 : 0)
          )
          .frame(width: 42, height: 42).background(.background, in: Circle())
      }
    }
    .allowsHitTesting(requestStamp == nil)
    .accessibilityLabel("同步快照").accessibilityValue(feedback.label)
    .sensoryFeedback(.impact(weight: .light), trigger: pulse) { _, _ in haptics }
    .onChange(of: d.id) { _, _ in resetRefresh() }
    .onDisappear { resetRefresh() }
    .task(id: requestStamp) {
      guard let stamp = requestStamp else { return }
      if !quiet {
        withAnimation(.linear(duration: 0.85).repeatForever(autoreverses: false)) {
          rotating = true
        }
      }
      do {
        for i in 0..<15 {
          try await Task.sleep(for: .milliseconds(200))
          if i >= 1, let snapshot = m.desk, snapshot.id == d.id, snapshot.stamp > stamp { break }
        }
        guard !Task.isCancelled, let latest = m.desk, latest.id == d.id else { return }
        rotating = false
        let updated = latest.stamp > stamp && latest.recent
        withAnimation(motion) {
          feedback = updated ? .updated : latest.recent ? .unchanged : .stale
        }
        if updated && !quiet {
          withAnimation(.easeOut(duration: 0.65)) { ripple = true }
        }
        try await Task.sleep(for: .milliseconds(1250))
        resetRefresh()
      } catch {}
    }
  }
  private func resetRefresh() {
    rotating = false
    ripple = false
    requestStamp = nil
    feedback = .idle
    armed = false
    pullDistance = 0
  }
}

private struct MachineSheet: View {
  let desk: Desk
  @Environment(\.dismiss) private var dismiss
  @Environment(\.accessibilityReduceMotion) private var quiet
  private func rate(_ bytes: Double?) -> String {
    guard let bytes else { return "—" }
    if bytes < 1000 { return "\(Int(bytes)) B/s" }
    return bytes < 1e6
      ? String(format: "%.1f KB/s", bytes / 1e3) : String(format: "%.2f MB/s", bytes / 1e6)
  }
  private func gauge(_ label: String, _ value: Double?, _ color: Color) -> some View {
    VStack(spacing: 9) {
      ZStack {
        Circle().stroke(color.opacity(0.12), lineWidth: 8)
        Circle().trim(from: 0, to: min(1, max(0, (value ?? 0) / 100)))
          .stroke(color, style: StrokeStyle(lineWidth: 8, lineCap: .round))
          .rotationEffect(.degrees(-90))
          .animation(quiet ? nil : .easeOut(duration: 0.42), value: value)
        Text(value.map { "\(Int($0.rounded()))%" } ?? "—")
          .font(.system(.title3, design: .rounded).monospacedDigit())
          .contentTransition(.numericText()).minimumScaleFactor(0.65).lineLimit(1)
      }.frame(maxWidth: 94).aspectRatio(1, contentMode: .fit).padding(5)
      Text(label).font(.subheadline)
    }.frame(maxWidth: .infinity).accessibilityElement(children: .combine)
  }
  private func metric(_ name: String, _ icon: String, _ value: String) -> some View {
    LabeledContent {
      Text(value).monospacedDigit()
    } label: {
      Label(name, systemImage: icon)
    }.font(.subheadline).padding(.vertical, 4)
  }
  private func speed(_ label: String, _ icon: String, _ bytes: Double?) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      Label(label, systemImage: icon).font(.caption).foregroundStyle(.secondary)
      Text(rate(bytes)).font(.system(.title3, design: .rounded).monospacedDigit())
        .lineLimit(1).minimumScaleFactor(0.7).contentTransition(.numericText())
    }.frame(maxWidth: .infinity, alignment: .leading)
  }
  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: 14) {
          if let v = desk.vitals {
            HStack {
              Label(v.system, systemImage: "macmini")
                .font(.subheadline.monospacedDigit()).foregroundStyle(Color.accentColor)
                .padding(.horizontal, 11).padding(.vertical, 7)
                .background(Color.accentColor.opacity(0.12), in: Capsule())
              Spacer()
              Text(
                (desk.recent && v.sampled.timeIntervalSinceNow > -150 ? "采样 " : "历史快照 ")
                  + china(v.sampled, "MM-dd HH:mm:ss"))
            }.font(.caption).foregroundStyle(.secondary).padding(.horizontal, 4)
            VStack(spacing: 14) {
              HStack {
                gauge("CPU", v.cpu, .blue)
                gauge("GPU", v.gpu, .indigo)
                gauge(
                  "内存", v.memoryUsed.map { 100 * Double($0) / Double(max(1, v.memoryTotal)) }, sea)
              }
              Divider()
              metric("处理器", "cpu", "\(v.cores) 核")
              if let used = v.memoryUsed {
                metric(
                  "内存占用", "memorychip",
                  String(
                    format: "%.1f / %.0f GB", Double(used) / 1_073_741_824,
                    Double(v.memoryTotal) / 1_073_741_824))
              }
              if let free = v.available, let total = v.capacity, total > 0 {
                VStack(spacing: 6) {
                  metric(
                    "磁盘可用", "internaldrive",
                    ByteCountFormatter.string(fromByteCount: free, countStyle: .file) + " / "
                      + ByteCountFormatter.string(fromByteCount: total, countStyle: .file))
                  ProgressView(value: min(1, max(0, Double(free) / Double(total)))).tint(sea)
                }
              }
            }.slab()
            HStack(spacing: 18) {
              speed("网络下载", "arrow.down.circle", v.incoming)
              Divider()
              speed("网络上传", "arrow.up.circle", v.outgoing)
            }.slab()
            VStack(spacing: 9) {
              if let degrees = v.pmu {
                metric("PMU 温度", "thermometer.medium", String(format: "%.1f °C", degrees))
                Divider()
              }
              metric(
                "系统热状态", "waveform.path.ecg",
                [0: "正常", 1: "略高", 2: "较高", 3: "严重"][v.thermal] ?? "未知")
              Divider()
              metric(
                "开机时长", "clock", "\(v.uptime/86400) 天 \(v.uptime/3600%24) 小时 \(v.uptime/60%60) 分")
            }.slab()
            if let h = desk.hardware {
              VStack(spacing: 9) {
                VStack(alignment: .trailing, spacing: 1) {
                  metric("显示器", "display", h.screen.isEmpty ? "未探测" : h.screen)
                  if !h.resolution.isEmpty {
                    Text(h.resolution).font(.caption).foregroundStyle(.secondary)
                      .multilineTextAlignment(.trailing)
                  }
                }
                Divider()
                metric("TouchFish III", "keyboard", h.keyboard.isEmpty ? "未连接" : h.keyboard)
                Divider()
                metric("ESP32-C3", "cpu", (desk.connected ? "在线" : "离线")
                  + (desk.firmware.isEmpty ? "" : " · v" + desk.firmware))
              }.slab()
            }
          } else {
            ContentUnavailableView(
              "暂无运行快照", systemImage: "macmini", description: Text("请确认 Mac 端已更新至 1.7.5 或更高版本并开启联动。")
            )
          }
        }.padding()
      }.background(Color(uiColor: .systemGroupedBackground))
        .navigationTitle(desk.name).navigationBarTitleDisplayMode(.inline)
        .toolbar { Button("完成") { dismiss() } }
    }
  }
}
