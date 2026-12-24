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
      if scene == .active { m.poll() }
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
    .modifier(DeskFeedback(m: m))
  }
}
struct Connected: View {
  @AppStorage("classicCards") var classic = false
  @ObservedObject var m: Monitor
  @ObservedObject var live: PulseController
  let d: Desk
  @Binding var tab: Int
  @Binding var target: UUID?
  @Environment(\.dynamicTypeSize) private var textSize
  @State private var unlockHint: UUID?
  @State private var folded = false
  @State private var showSecurity = false
  @State var settingsRoute: SettingsRoute?
  @Namespace var settingsZoom
  @Namespace private var receiptZoom
  @State private var selectedEvent: Moment?
  @State private var homeHeight: CGFloat = 0
  @State private var historyTop: CGFloat = 0
  // Reserve the dock, its inset and a small gap above the last row.
  private let dockInset: CGFloat = 2
  private var homeClearance: CGFloat { 62 + dockInset + 6 }
  private var recentSpace: CGFloat {
    homeHeight - historyTop - homeClearance - (classic ? 16 : 0)
  }
  private func extraRowHeight(_ count: Int) -> CGFloat {
    guard count > 1, historyTop > 0, textSize <= .large else { return 0 }
    let base = classic ? ClassicEventRow.compactHeight : (count >= 5 ? EventRow.denseHeight : 53)
    return min(2, max(0, floor(recentSpace / CGFloat(count) - base)))
  }
  private var recentLimit: Int {
    guard textSize <= .large, historyTop > 0 else { return 4 }
    let row = classic ? ClassicEventRow.compactHeight : EventRow.denseHeight
    return min(6, max(4, Int(recentSpace / row)))
  }
  @AppStorage("iconMotion") var iconMotion = true
  @State var securityEditor: SecurityPlan?
  @State var filter = 0
  @State private var historyDay: String?
  @State private var showCalendar = false
  @State var refreshed = 0
  @State private var pullDistance: CGFloat = 0
  @State private var armed = false
  @State private var feedback = RefreshPhase.idle
  @State private var requestStamp: Date?
  @State private var query: SnapshotQuery?
  @Environment(\.scenePhase) private var appPhase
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
  var body: some View {
    pages
      .onChange(of: d.id, initial: true) {
        resetRefresh()
        if !d.recent { beginRefresh() }
      }
      .onChange(of: appPhase) {
        if appPhase == .active && !d.recent { beginRefresh() }
      }
      .task(id: requestStamp) { await awaitSnapshot() }
      .onChange(of: classic) {
        folded = false
        settingsRoute = nil
        securityEditor = nil
        historyDay = nil
      }
      .onChange(of: d.id) { target = nil }
      .onChange(of: d.secure) { target = nil }
      .onChange(of: tab) { if tab != 0 { target = nil } }
      .onChange(of: blocked) { if blocked { target = nil } }
      .task(id: target) {
        guard let id = target else { return }
        do { try await Task.sleep(for: .seconds(15)) } catch { return }
        if target == id { target = nil }
      }
  }
  var pages: some View {
    TabView(selection: $tab) {
      Tab("工位", systemImage: "macmini", value: 0) { page(classic ? "工位" : "NearDesk", 0) { if classic { classicHome } else { home } } }
      Tab("设备", systemImage: "cpu", value: 1) { page("设备", 1) { if classic { classicDevice } else { device } } }
      Tab("动态", systemImage: "clock.arrow.circlepath", value: 2) { page("动态", 2) { if classic { classicHistory } else { history } } }
      Tab("设置", systemImage: "gearshape", value: 3) { page("设置", 3) { if classic { classicSettings } else { settings } } }
    }
    .overlay(alignment: .bottom) {
      DeskDock(tab: $tab, folded: $folded, classicTint: classic ? tint : nil)
        .padding(.horizontal, 22).padding(.bottom, dockInset)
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
    .onChange(of: d.id) { _, _ in unlockHint = nil; selectedEvent = nil; showMachine = false }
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
        VStack(alignment: .leading, spacing: index == 0 ? 11 : 14) {
          HStack {
            Text(title).font(.system(size: 28, weight: .bold))
            Spacer()
            if index == 0 && m.devices.count > 1 {
              Menu {
                ForEach(m.devices) { item in
                  Button(item.name) {
                    m.selected = item.id
                    Sync.cloud.set(item.id.uuidString, forKey: "widgetDesk")
                    WidgetCenter.shared.reloadAllTimelines()
                  }
                }
              } label: {
                Image(systemName: "chevron.up.chevron.down").frame(width: 32, height: 44)
              }.accessibilityLabel("切换设备")
            }
            if index == 2 {
              ReportEntry(desk: d, selection: $historyDay, filter: $filter,
                          classic: classic, tint: tint, haptics: haptics)
            }
            refreshControl
          }.frame(minHeight: 44)
          content()
            .foregroundStyle(classic ? Color.primary : Journal.ink)
            .opacity(quiet || tab == index ? 1 : 0)
            .offset(y: quiet || tab == index ? 0 : 14)
            .animation(quiet ? nil : .spring(duration: 0.36, bounce: 0.12), value: tab == index)
        }.padding(.horizontal, 18).padding(.top, 10)
          .coordinateSpace(name: "deskContent")
          .padding(.bottom, index == 0 ? homeClearance : 98)
          .offset(y: index == 0 ? -pullDistance : 0)
      }.onGeometryChange(for: CGFloat.self) { g in
        g.size.height
      } action: { height in
        if index == 0 { homeHeight = height }
      }.background(classic ? (scheme == .dark ? Color.black : mist) : Color(uiColor: .systemBackground)).modifier(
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
        if classic {
          withAnimation(motion) { proxy.scrollTo("security", anchor: .center) }
        } else {
          securityEditor = d.plan
          settingsRoute = d.rules == nil ? .banner : .security
        }
        showSecurity = false
      }
    }
  }
  func refresh() {
    beginRefresh()
  }
  func toggleLive() {
    Task { do { try await live.toggle(d) } catch { m.result = "无法开启实时活动，请检查系统设置中的实时活动权限。" } }
  }
  private var lockControl: some View {
    HStack(spacing: 8) {
      if target == d.id && !d.secure {
        Button { target = nil } label: {
          Text("取消").padding(.horizontal, 18).frame(minHeight: 48)
            .background(.thinMaterial,in: Capsule())
        }.keyboardShortcut(.cancelAction).transition(.scale.combined(with: .opacity))
        Button {
          guard target == d.id, !blocked, !d.secure else { return }
          target = nil
          m.send(.lock, to:d.id)
        } label: {
          Text("确认锁定 · 本次暂停靠近解锁").lineLimit(1).minimumScaleFactor(0.68)
            .foregroundStyle(.white).padding(.horizontal, 8).frame(maxWidth:.infinity,minHeight:48)
            .background(navy,in: Capsule())
        }.disabled(blocked)
      } else {
          Button {
            if !d.secure {
              withAnimation(motion) { target = d.id }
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
                    .rotate, isActive: m.pending != nil && !quiet && iconMotion)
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
              let shape = RoundedRectangle(cornerRadius: classic ? 16 : 24)
              if !d.secure || paired {
                shape.fill(!classic && themeIndex == 0 ? LinearGradient(colors: d.secure ? [sea, Color(red:0,green:0.32,blue:0.30)] : [Color(red:0.08,green:0.23,blue:0.17),Color(red:0.04,green:0.16,blue:0.12)], startPoint:.leading,endPoint:.trailing) : actionGradient)
                  .overlay(shape.fill(.black.opacity(d.secure ? 0 : 0.18)))
                  .overlay(shape.strokeBorder(.white.opacity(0.16), lineWidth: 1))
                  .shadow(color: tint.opacity(0.16), radius: 5, y: 3)
              } else {
                shape.fill(scheme == .dark ? tint : navy)
              }
            }
          }.disabled(inlineAction || blocked)

      }
    }.font(.subheadline.weight(.medium)).buttonStyle(Press())
      .animation(quiet ? nil : .spring(duration:0.32,bounce:0.16),value:target)
  }
  private var macSticker: some View {
    Button { showMachine = true } label: {
      Group {
        if d.name.localizedCaseInsensitiveContains("mac mini") {
          Image("JournalMac").resizable().scaledToFit()
        } else {
          Image(systemName: "desktopcomputer").resizable().scaledToFit().padding(18)
        }
      }.frame(maxWidth: 146).shadow(color:.black.opacity(0.13),radius:3,y:4)
        .modifier(StickerArrival())
        .overlay {
          if !quiet && iconMotion {
            Circle().stroke(tint.opacity(0.35),lineWidth:1.5)
              .scaleEffect(ripple ? 1.5 : 0.7).opacity(ripple ? 0 : 1)
              .opacity(ripple ? 1 : 0).allowsHitTesting(false)
          }
        }
    }.buttonStyle(Press())
      .accessibilityLabel("查看 " + d.name + " 运行状态")
      .sensoryFeedback(.selection,trigger:showMachine) { _, open in open && haptics }
      .matchedTransitionSource(id:d.id,in:machineZoom)
      .sheet(isPresented:$showMachine) {
        MachineSheet(desk:d).tint(tint).journalZoom(d.id,machineZoom,quiet)
      }
  }
  private func hero(_ day: DeskDay) -> some View {
    let current = d.recent ? day.current : nil
    let minutes = max(0,Int((current.map { day.end.timeIntervalSince($0) } ?? day.total)/60))
    return VStack(spacing: 8) {
      HStack(spacing: 0) {
        VStack(alignment:.leading,spacing:4) {
          Text(d.name).font(.headline).lineLimit(1).minimumScaleFactor(0.72)
          Text(String(format:"%d:%02d",minutes/60,minutes%60))
            .font(.system(size:42,weight:.medium)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.65)
            .accessibilityLabel(DeskDay.duration(Double(minutes*60)))
            .contentTransition(.numericText()).animation(motion,value:minutes)
          Text(current.map { "连续在座 · " + china($0) + " 起" } ?? ("今日累计 · " + (d.recent ? d.state : "待同步")))
            .font(.caption).lineLimit(1).minimumScaleFactor(0.75)
        }.frame(maxWidth:.infinity,alignment:.leading)
        macSticker.frame(maxWidth:146,maxHeight:118)
      }
      HStack(spacing: 0) {
        metric(d.lit ? "sun.max" : "moon", d.lit ? "已亮屏" : "已熄屏")
        metric(d.secure ? "lock" : "lock.open", d.secure ? "已锁定" : "未锁定")
        Button { tab = 1 } label: { metric("cpu",d.connected ? "C3 在线" : "C3 离线") }.buttonStyle(Press())
      }.frame(minHeight:32)
      lockControl
    }.padding(16).background(Journal.lime,in:RoundedRectangle(cornerRadius:28))
  }
  var home: some View {
    let day = DeskDay(d)
    return Group {
      hero(day)
      let layout = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing:12)) : AnyLayout(HStackLayout(spacing:12))
      layout {
        TodayCard(day:day)
        JournalSignal(d:d)
      }.frame(height: textSize.isAccessibilitySize ? 430 : 156)
      HStack {
        Text("最近动态").font(.headline)
        Spacer()
        Button {
          filter = 0
          historyDay = ""
          tab = 2
        } label: {
          HStack(spacing: 4) {
            Text("查看全部")
            Image(systemName: "chevron.right").font(.caption)
          }
        }.font(.subheadline).foregroundStyle(Journal.paper(0x217653, 0xB8F4CD))
      }.padding(.horizontal, 3)
      rows(DeskDay.summary(d.events, limit: recentLimit))
        .onGeometryChange(for: CGFloat.self) { g in
          g.frame(in: .named("deskContent")).minY
        } action: { historyTop = $0 }
        .fullScreenCover(item:$selectedEvent) { e in
          JournalReceipt(d:d,event:e).journalZoom(e.id,receiptZoom,quiet).tint(tint)
        }
    }
  }
  func metric(_ icon: String, _ title: String) -> some View {
    Label(title, systemImage: icon).font(.subheadline.weight(.medium)).lineLimit(1)
      .minimumScaleFactor(0.8).frame(maxWidth: .infinity).contentTransition(quiet || !iconMotion ? .identity : .symbolEffect(.replace))
  }
  func rows(_ list: [Moment]) -> some View {
    VStack(spacing: 0) {
      if list.isEmpty { Text("暂无记录").foregroundStyle(.secondary) }
      ForEach(list) { e in
        Button { selectedEvent = e } label: {
          EventRow(event:e,last:list.last?.id == e.id,compact:true, dense:list.count >= 5, extraHeight:extraRowHeight(list.count))
        }.buttonStyle(Press()).matchedTransitionSource(id:e.id,in:receiptZoom)
      }
    }.padding(.horizontal, 3)
  }
  var history: some View {
    JournalHistory(d: d, filter: $filter, historyDay: $historyDay, showCalendar: $showCalendar,
                   haptics: haptics)
      .id(d.id)
      .onChange(of: d.id) { _, _ in historyDay = nil; showCalendar = false }
  }
}

private enum JournalDates {
  static let calendar: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "Asia/Shanghai")!
    return c
  }()
  static let ink = Color(red: 0.06, green: 0.15, blue: 0.12)
  static let sky = Color(red: 0.77, green: 0.89, blue: 1)
  static let blue = Color(red: 0.10, green: 0.35, blue: 0.70)
  static func day(_ date: Date) -> Date { calendar.startOfDay(for: date) }
  static func week(_ date: Date) -> [Date] {
    ReportPeriod.week(date)
  }
}

private struct JournalHistory: View {
  @AppStorage("iconMotion") private var iconMotion = true
  let d: Desk
  @Binding var filter: Int
  @Binding var historyDay: String?
  @Binding var showCalendar: Bool
  let haptics: Bool
  @State private var detail: Moment?
  @Namespace private var zoom
  @Namespace private var marker
  @Environment(\.accessibilityReduceMotion) private var quiet
  @Environment(\.colorScheme) private var scheme
  private var motion: Animation? { quiet ? nil : .spring(duration: 0.38, bounce: 0.19) }

  var body: some View {
    let groups = Dictionary(grouping: d.events) { JournalDates.day($0.date) }
    let days = groups.keys.sorted(by: >)
    // nil follows the newest day, "" is the explicit all-dates filter.
    let all = historyDay == ""
    let focus = days.first { SecurityPlan.key($0) == historyDay } ?? days.first ?? JournalDates.day(Date())
    let visible = all ? days : [focus]
    let events = visible.map { day in (groups[day] ?? []).filter(matches) }
    VStack(spacing: 12) {
      weekCard(focus, days: Set(days), all: all)
        .padding(.bottom, 12)
        .matchedTransitionSource(id: "calendar", in: zoom)
        .fullScreenCover(isPresented: $showCalendar) {
          let calendar = HistoryCalendar(d: d, days: days, focus: focus, all: all) { key in
            withAnimation(motion) { historyDay = key }
            showCalendar = false
          }
          if quiet { calendar }
          else { calendar.navigationTransition(.zoom(sourceID: "calendar", in: zoom)) }
        }
      categoryBar
      if events.allSatisfy(\.isEmpty) {
        ContentUnavailableView("暂无相关动态", systemImage: "clock")
      } else {
        LazyVStack(spacing: 0) {
          ForEach(visible.indices, id: \.self) { index in
            if !events[index].isEmpty {
              if all {
                HStack {
                  Text(china(visible[index], "yyyy年M月d日") + " · 北京时间")
                  Spacer()
                  Text("累计在座 " + DeskDay.duration(DeskDay(d, on: visible[index]).total))
                    .foregroundStyle(sea).monospacedDigit()
                }.font(.caption.weight(.medium)).foregroundStyle(.secondary).padding(.vertical, 10)
              }
              ForEach(events[index]) { e in
                Button { detail = e } label: {
                  EventRow(event: e, last: events[index].last?.id == e.id)
                    .frame(minHeight: 54).contentShape(Rectangle())
                }.buttonStyle(Press()).matchedTransitionSource(id: e.id, in: zoom)
              }
            }
          }
        }.transition(.opacity)
      }
    }
    .fullScreenCover(item: $detail) { e in
      if quiet { JournalReceipt(d: d, event: e) }
      else { JournalReceipt(d: d, event: e).navigationTransition(.zoom(sourceID: e.id, in: zoom)) }
    }
    .sensoryFeedback(.selection, trigger: showCalendar) { _, open in haptics && open }
    .sensoryFeedback(.selection, trigger: historyDay) { _, _ in haptics }
    .onChange(of: d.events.isEmpty) { _, empty in if empty { showCalendar = false } }
  }

  private func matches(_ event: Moment) -> Bool {
    let icon = event.icon
    let category = icon.contains("lock.") && !icon.contains("clock")
      ? 1 : icon.contains("sun") || icon.contains("moon") ? 2 : 3
    return filter == 0 || category == filter
  }

  private var categoryBar: some View {
    HStack(spacing: 0) {
      ForEach(0..<4) { i in
        Button { withAnimation(motion) { filter = i } } label: {
          Text(["全部", "锁屏", "屏幕", "进出"][i])
            .font(.subheadline.weight(.medium))
            .foregroundStyle(filter == i ? Color.white : Color.primary)
            .frame(maxWidth: .infinity, minHeight: 36)
            .background {
              if filter == i {
                Capsule().fill(scheme == .dark ? Color(red: 0.12, green: 0.41, blue: 0.32) : JournalDates.ink)
                  .matchedGeometryEffect(id: "category", in: marker)
              }
            }.contentShape(Rectangle())
        }.buttonStyle(Press()).accessibilityAddTraits(filter == i ? .isSelected : [])
      }
    }.padding(4).background(Color.secondary.opacity(0.09), in: Capsule())
  }

  private func weekCard(_ focus: Date, days: Set<Date>, all: Bool) -> some View {
    let week = JournalDates.week(focus)
    let totals = week.map { days.contains($0) ? DeskDay(d, on: $0).total : 0 }
    let ceiling = max(1, totals.max() ?? 0)
    return VStack(spacing: 8) {
      Button { showCalendar = true } label: {
        HStack {
          VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 5) {
              Text(all ? "全部日期" : china(focus, "M 月 d 日"))
              Image(systemName: "chevron.down").font(.caption2)
            }.font(.subheadline.weight(.medium)).foregroundStyle(JournalDates.blue)
              .padding(.horizontal, 15).frame(minHeight: 34).background(.white.opacity(0.60), in: Capsule())
            Text(DeskDay.duration(DeskDay(d, on: focus).total))
              .font(.system(size: 25, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.52).monospacedDigit()
              .contentTransition(.numericText())
            Text(all ? china(focus, "M 月 d 日") + " · 累计在座" : "累计在座")
              .font(.footnote).foregroundStyle(JournalDates.blue)
          }
          Spacer(minLength: 0)
          Image("JournalCalendar").resizable().scaledToFit().frame(width: 96, height: 96)
            .modifier(StickerArrival())
            .accessibilityHidden(true)
            .phaseAnimator([0.0, -7, 3], trigger: focus) { view, angle in
              view.rotationEffect(.degrees(quiet || !iconMotion ? 0 : angle))
            } animation: { _ in quiet ? nil : .snappy(duration: 0.16) }
        }.padding(.horizontal, 9).contentShape(Rectangle())
      }.buttonStyle(Press()).disabled(days.isEmpty).accessibilityHint("按日期查看")
      HStack(spacing: 0) {
        ForEach(week.indices, id: \.self) { i in
          let date = week[i]
          let active = focus == date
          let available = days.contains(date)
          Button {
            withAnimation(motion) { historyDay = SecurityPlan.key(date) }
          } label: {
            VStack(spacing: 4) {
              Capsule()
                .fill(active ? JournalDates.blue : JournalDates.blue.opacity(available ? 0.48 : 0.17))
                .frame(width: 23, height: max(5, CGFloat(totals[i] / ceiling) * 87 + (active && totals[i] > 0 ? 5 : 0)))
                .frame(height: 95, alignment: .bottom)
              Text(["一","二","三","四","五","六","日"][i]).font(.caption)
              Text(china(date, "d")).font(.footnote.monospacedDigit())
            }.foregroundStyle(active ? JournalDates.blue : JournalDates.ink)
              .frame(maxWidth: .infinity, minHeight: 150)
              .background {
                if active {
                  RoundedRectangle(cornerRadius: 22).fill(.white.opacity(0.72))
                    .matchedGeometryEffect(id: "day", in: marker)
                }
              }.contentShape(Rectangle())
          }.buttonStyle(Press()).disabled(!available)
            .accessibilityLabel(china(date, "M月d日"))
            .accessibilityValue(available ? DeskDay.duration(totals[i]) : "无记录")
            .accessibilityAddTraits(active ? .isSelected : [])
        }
      }
    }.padding(8).padding(.top, 8).foregroundStyle(JournalDates.ink)
      .background(JournalDates.sky, in: RoundedRectangle(cornerRadius: 27))
  }
}

private struct JournalPage<Content: View>: View {
  let title: String
  let action: String
  let enabled: Bool
  let perform: () -> Void
  @ViewBuilder let content: () -> Content
  @Environment(\.dismiss) private var dismiss
  var body: some View {
    VStack(spacing: 16) {
      Text(title).font(.headline).frame(maxWidth: .infinity, minHeight: 44)
        .overlay(alignment: .leading) {
          Button { dismiss() } label: {
            Image(systemName: "arrow.left").frame(width: 44, height: 44)
              .background(.secondary.opacity(0.09), in: Circle())
          }.accessibilityLabel("返回")
        }
      ScrollView {
        VStack(spacing: 24, content: content).padding(.top, 4)
      }.scrollBounceBehavior(.basedOnSize)
      Button(action: perform) {
        Text(action).font(.subheadline.weight(.medium))
          .frame(maxWidth: .infinity, minHeight: 54).contentShape(Capsule())
          .foregroundStyle(Color(.systemBackground)).background(Color.primary, in: Capsule())
      }
        .disabled(!enabled).opacity(enabled ? 1 : 0.4)
        .padding(.bottom, 18)
    }.padding(.horizontal, 22).padding(.top, 4).buttonStyle(Press()).foregroundStyle(.primary)
  }
}

private struct HistoryCalendar: View {
  let d: Desk
  let days: [Date]
  let focus: Date
  let all: Bool
  let choose: (String) -> Void
  @State private var visibleMonth: Date?
  @Environment(\.accessibilityReduceMotion) private var quiet
  @AppStorage("haptics") private var haptics = true
  private let c = JournalDates.calendar
  var body: some View {
    let months = Set(days.compactMap { c.dateInterval(of: .month, for: $0)?.start }).sorted()
    let index = months.firstIndex { $0 == visibleMonth }
      ?? months.firstIndex { c.isDate($0, equalTo: focus, toGranularity: .month) } ?? 0
    let today = JournalDates.day(Date())
    JournalPage(title: "按日期查看", action: "回到今天", enabled: days.contains(today),
                perform: { choose(SecurityPlan.key(today)) }) {
      if months.indices.contains(index) {
        let month = months[index]
        let dates = Set(days.filter { c.isDate($0, equalTo: month, toGranularity: .month) })
        let total = dates.reduce(0.0) { $0 + DeskDay(d, on: $1).total }
        HStack(spacing: 4) {
          VStack(alignment: .leading, spacing: 14) {
            Text(china(month, "M 月") + "累计在座").font(.subheadline)
            Text(DeskDay.duration(total)).font(.system(size: 25, weight: .semibold)).monospacedDigit()
              .minimumScaleFactor(0.5).lineLimit(1).contentTransition(.numericText())
            Text("\(dates.count) 天有记录").font(.footnote)
          }
          Spacer(minLength: 0)
          Image("JournalCalendar").resizable().scaledToFit().frame(width: 108, height: 118)
            .accessibilityHidden(true)
        }.padding(20).foregroundStyle(JournalDates.ink)
          .background(JournalDates.sky, in: RoundedRectangle(cornerRadius: 26))
        VStack(spacing: 10) {
          HStack {
            Text(china(month, "yyyy 年 M 月")).font(.headline).monospacedDigit()
              .contentTransition(.numericText())
            Spacer()
            arrow(-1, index, months)
            arrow(1, index, months)
          }
          grid(month, dates: dates).id(month).transition(.opacity)
        }.padding(16).background(.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 26))
          .gesture(DragGesture(minimumDistance: 36).onEnded { value in
            let dx = value.translation.width
            guard abs(dx) > abs(value.translation.height) else { return }
            change(index + (dx < 0 ? 1 : -1), months)
          })
          .sensoryFeedback(.selection, trigger: visibleMonth) { _, _ in haptics }
        HStack {
          Text("有标记的日期包含工位记录").foregroundStyle(.secondary)
          Spacer()
          Button { choose("") } label: {
            HStack {
              Text("全部日期")
              if all { Image(systemName: "checkmark") }
            }.padding(.horizontal, 12).frame(minHeight: 44)
              .background(.secondary.opacity(0.1), in: Capsule())
          }
        }.font(.footnote)
      }
    }
  }

  private func change(_ target: Int, _ months: [Date]) {
    guard months.indices.contains(target) else { return }
    withAnimation(quiet ? nil : .snappy(duration: 0.28)) { visibleMonth = months[target] }
  }

  private func arrow(_ step: Int, _ index: Int, _ months: [Date]) -> some View {
    let enabled = months.indices.contains(index + step)
    return Button { change(index + step, months) } label: {
      Image(systemName: step < 0 ? "chevron.left" : "chevron.right")
        .frame(width: 44, height: 44).background(Color(.systemBackground), in: Circle())
    }.accessibilityLabel(step < 0 ? "上一个有记录的月份" : "下一个有记录的月份")
      .disabled(!enabled).opacity(enabled ? 1 : 0.3)
  }

  private func grid(_ month: Date, dates: Set<Date>) -> some View {
    let offset = (c.component(.weekday, from: month) + 5) % 7
    let count = c.range(of: .day, in: .month, for: month)?.count ?? 0
    return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 7), spacing: 1) {
      ForEach(Array("一二三四五六日"), id: \.self) { name in
        Text(String(name)).font(.caption).foregroundStyle(.secondary).frame(height: 40)
      }
      ForEach(0..<42, id: \.self) { i in
        let n = i - offset
        if n >= 0, n < count, let date = c.date(byAdding: .day, value: n, to: month) {
          let active = !all && date == focus
          let available = dates.contains(date)
          Button { choose(SecurityPlan.key(date)) } label: {
            Text(String(n + 1)).font(.subheadline.monospacedDigit()).lineLimit(1).minimumScaleFactor(0.65)
              .foregroundStyle(active ? Color.white : available ? Color.primary : .secondary.opacity(0.42))
              .frame(maxWidth: .infinity, minHeight: 44)
              .background(Circle().fill(active ? JournalDates.ink : Color.clear))
              .overlay(alignment: .bottom) {
                if available {
                  Capsule().fill(active ? Color.green : sea).frame(width: 14, height: 3).padding(.bottom, 5)
                }
              }.contentShape(Rectangle())
          }.disabled(!available).accessibilityLabel(china(date, "M月d日"))
            .accessibilityAddTraits(active ? .isSelected : [])
        } else { Color.clear.frame(height: 44) }
      }
    }
  }
}

struct JournalReceipt: View {
  let d: Desk
  let event: Moment
  @Environment(\.dismiss) private var dismiss
  @Environment(\.accessibilityReduceMotion) private var quiet

  private var preceding: ArraySlice<Moment> {
    guard let index = d.events.firstIndex(where: { $0.id == event.id }) else { return [] }
    return d.events.suffix(from: index + 1)
  }
  private var screen: String {
    let source = ([event] + Array(preceding)).first { $0.icon.contains("moon") || $0.icon.contains("sun") }
    guard let source else { return "暂无记录" }
    return source.icon.contains("moon") ? "已熄屏" : "已亮屏"
  }
  var body: some View {
    JournalPage(title: "动态详情", action: "完成", enabled: true, perform: { dismiss() }) {
      VStack(spacing: 16) {
        Image("JournalMac").resizable().scaledToFit().frame(width: 144, height: 124)
          .modifier(StickerArrival())
          .accessibilityHidden(true)
        Text(event.activityTitle).font(.title3.weight(.semibold)).multilineTextAlignment(.center)
        Text(china(event.date, "M 月 d 日  ·  HH:mm:ss")).font(.callout.monospacedDigit())
      }.foregroundStyle(JournalDates.ink).padding(.horizontal, 12)
        .frame(maxWidth: .infinity, minHeight: 316)
        .background(Color(red: 1, green: 0.90, blue: 0.68), in: RoundedRectangle(cornerRadius: 26))
        .overlay(alignment: .bottom) {
          Canvas { ctx, size in
            let count = Int(size.width / 20)
            for i in 0..<count {
              let x = (size.width - CGFloat(count) * 20) / 2 + 2 + CGFloat(i) * 20
              ctx.fill(Path(ellipseIn: CGRect(x: x, y: 0, width: 16, height: 16)),
                       with: .color(Color(.systemBackground)))
            }
          }.frame(height: 16).offset(y: 6)
        }
      VStack(spacing: 0) {
        row("desktopcomputer", "设备", d.name)
        row("sun.max", "屏幕", screen)
        if let prior = preceding.first {
          let format = JournalDates.day(prior.date) == JournalDates.day(event.date) ? "HH:mm:ss" : "MM-dd HH:mm:ss"
          row("clock.arrow.circlepath", "前一条动态", prior.activityTitle + " · " + china(prior.date, format))
        }
      }
    }
  }

  private func row(_ icon: String, _ title: String, _ value: String) -> some View {
    HStack(spacing: 12) {
      Image(systemName: icon).frame(width: 36, height: 36)
        .background(.secondary.opacity(0.09), in: RoundedRectangle(cornerRadius: 12))
      Text(title).layoutPriority(1)
      Spacer(minLength: 0)
      Text(value).foregroundStyle(.secondary).multilineTextAlignment(.trailing)
    }.font(.subheadline).frame(minHeight: 68)
      .overlay(alignment: .bottom) { Divider().padding(.leading, 48) }
  }
}

private struct OtherRefresh: ViewModifier {
  let enabled: Bool
  let refresh: @MainActor () -> Void
  @ViewBuilder func body(content: Content) -> some View {
    if enabled { content.refreshable { refresh() } } else { content }
  }
}

private extension View {
  func refreshBadge(stale: Bool = false, classicTint: Color?) -> some View {
    self.font(.system(size: 18, weight: .semibold, design: .rounded))
      .foregroundStyle(stale ? Journal.paper(0x953C0A, 0xFFD3B1) : classicTint ?? Journal.paper(0x217653, 0xB8F4CD))
      .frame(width: 40, height: 40)
      .background(stale ? Journal.orange : classicTint.map { $0.opacity(0.10) } ?? Journal.mint, in: Circle())
      .frame(width: 44, height: 44).contentShape(Circle())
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
    case .stale: "同步延迟"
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
    refreshed += 1
    query = m.requestSnapshot(for: d.id)
  }
  private var syncLabel: String {
    if feedback != .idle { return feedback.label }
    if d.recent { return "" }
    return d.restingSync == true && d.stamp.timeIntervalSinceNow > -1950 ? "离座低频同步" : "等待同步"
  }
  private var refreshControl: some View {
    Button {
      beginRefresh()
    } label: {
      HStack(spacing: 6) {
        if !syncLabel.isEmpty {
          ViewThatFits(in: .horizontal) {
            if !d.recent && feedback == .idle {
              Text(china(d.stamp, SecurityPlan.key(d.stamp) == SecurityPlan.key(Date()) ? "HH:mm" : "MM-dd HH:mm") + " · " + syncLabel)
                .fixedSize(horizontal: true, vertical: false)
            }
            Text(syncLabel).lineLimit(1).minimumScaleFactor(0.8)
          }.font(.caption.monospacedDigit())
            .foregroundStyle(feedback == .stale || !d.recent ? Color.orange : .secondary)
        }
        Group {
          if feedback == .syncing && !quiet && iconMotion {
            Image(systemName: "arrow.clockwise").symbolEffect(.rotate, options: .repeating, isActive: true)
          } else {
            Image(systemName: feedback.icon)
          }
        }
          .contentTransition(quiet || !iconMotion ? .identity : .symbolEffect(.replace))
          .rotationEffect(
            .degrees(
              quiet || !iconMotion
                ? 0
                : feedback == .idle ? min(1, pullDistance / threshold) * 250 : 0)
          )
          .refreshBadge(stale: feedback == .stale, classicTint: classic ? tint : nil)
      }
    }
    .allowsHitTesting(requestStamp == nil)
    .accessibilityLabel("同步快照").accessibilityValue(syncLabel + "，上次更新 " + china(d.stamp, "MM-dd HH:mm"))
    .sensoryFeedback(.impact(weight: .light), trigger: pulse) { _, _ in haptics }
  }
  private func awaitSnapshot() async {
    guard let stamp = requestStamp else { return }
    let device = d.id
    let sent = query
    defer { if !Task.isCancelled && requestStamp == stamp { resetRefresh() } }
    do {
      for _ in 0..<(sent == nil ? 3 : 24) {
        try await Task.sleep(for: .milliseconds(500))
        guard let latest = m.desk, latest.id == device else { return }
        if sent?.answered(by: latest) ?? (latest.stamp > stamp && latest.recent) { break }
      }
      guard !Task.isCancelled, let latest = m.desk, latest.id == device else { return }
      let updated = latest.recent && latest.stamp > stamp
      let delayed = sent.map { !$0.answered(by: latest) } ?? !latest.recent
      withAnimation(motion) {
        feedback = delayed ? .stale : updated ? .updated : .unchanged
      }
      if updated && !delayed && !quiet && iconMotion {
        withAnimation(.easeOut(duration: 0.65)) { ripple = true }
      }
      try await Task.sleep(for: .milliseconds(delayed ? 3000 : 1250))
    } catch {}
  }
  private func resetRefresh() {
    query = nil
    ripple = false
    requestStamp = nil
    feedback = .idle
    armed = false
    pullDistance = 0
  }
}

struct MachineSheet: View {
  let desk: Desk
  @Environment(\.dismiss) private var dismiss
  @Environment(\.accessibilityReduceMotion) private var quiet
  private func digits(_ style: Font.TextStyle) -> Font {
    .system(style).monospacedDigit()
  }
  private func measure(_ value: String, _ unit: String) -> Text {
    let suffix = Text(unit).font(.footnote)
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
        Circle().stroke(Color.blue.opacity(0.12), lineWidth: 8)
        if let ratio, ratio > 0 {
          Circle().trim(from: 0, to: entered ? min(1, ratio) : 0)
            .stroke(.tint, style: StrokeStyle(lineWidth: 8, lineCap: .round))
            .rotationEffect(.degrees(-90))
            .animation(quiet ? nil : .easeInOut(duration: 0.36), value: ratio)
        }
        VStack(spacing: 1) {
          Text(value).font(digits(.body))
            .contentTransition(.numericText())
          if let unit { Text(unit).font(.subheadline).foregroundStyle(.secondary) }
        }.lineLimit(1).minimumScaleFactor(0.5).padding(9)
      }.frame(maxWidth: 84).aspectRatio(1, contentMode: .fit).padding(5)
      Text(title).font(.subheadline).foregroundStyle(.secondary)
    }.frame(maxWidth: .infinity).accessibilityElement(children: .combine)
  }
  private func bar(_ icon: String, _ title: String, _ value: String, _ fraction: Double?)
    -> some View
  {
    HStack(spacing: 7) {
      Image(systemName: icon).foregroundStyle(.tint).frame(width: 17)
      VStack(spacing: 7) {
        LabeledContent(title, value: value).font(digits(.caption))
          .contentTransition(.numericText())
        if let fraction {
          Capsule().fill(Color.secondary.opacity(0.18))
            .overlay(alignment: .leading) {
              GeometryReader { bounds in
                Capsule().fill(.tint).frame(width: bounds.size.width * (entered ? min(1, max(0, fraction)) : 0))
              }
            }.frame(height: 8).accessibilityHidden(true)
            .animation(quiet ? nil : .easeOut(duration: 0.32), value: fraction)
        }
      }
    }.accessibilityElement(children: .combine)
  }
  private let ink = Color(red: 0.06, green: 0.15, blue: 0.12)
  @State private var entered = false

  private func summary(_ v: MacVitals) -> some View {
    VStack(spacing: 16) {
      VStack(spacing: 5) {
        Group {
          if desk.name.localizedCaseInsensitiveContains("mac mini") {
            Image("JournalMac").resizable().scaledToFit()
          } else {
            Image(systemName: "desktopcomputer").font(.system(size: 60))
          }
        }
        .frame(height: 116)
        .modifier(StickerArrival())
        .accessibilityHidden(true)
        Text(desk.name).font(.title3.bold())
        Text("\(v.system)   ·   \(v.cores) 核   ·   \(v.memoryTotal / 1_073_741_824) GB")
          .font(digits(.footnote)).opacity(0.8)
      }
      .padding(13).frame(maxWidth: .infinity, minHeight: 203)
      .foregroundStyle(ink)
      .background(Color(red: 0.77, green: 0.94, blue: 0.64), in: RoundedRectangle(cornerRadius: 26))
      VStack(spacing: 12) {
        layout {
          dial("CPU", v.cpu.map { String(format: "%.0f%%", $0) } ?? "—", v.cpu.map { $0 / 100 })
          dial("内存", v.memoryUsed.map { String(format: "%.2f", Double($0) / 1_073_741_824) } ?? "—",
            v.memoryUsed.map { Double($0) / Double(max(1, v.memoryTotal)) },
            unit: v.memoryUsed == nil ? nil : "GB")
          dial("GPU", v.gpu.map { String(format: "%.0f%%", $0) } ?? "—", v.gpu.map { $0 / 100 })
        }
        if let free = v.available, let total = v.capacity, total > 0 {
          bar(
            "internaldrive", "磁盘 · " + String(format: "%.0f%%", max(0, 100 - 100 * Double(free) / Double(total))),
            "可用 " + ByteCountFormatter.string(fromByteCount: free, countStyle: .file) + " / "
              + ByteCountFormatter.string(fromByteCount: total, countStyle: .file),
            1 - Double(free) / Double(total))
        }
      }.padding(15).background(Color.blue.opacity(0.075), in: RoundedRectangle(cornerRadius: 22)).tint(.blue)
    }
  }

  private func tile(_ title: String, _ reading: Text, _ note: Text, _ color: Color) -> some View {
    VStack(alignment: .leading, spacing: 12) {
      Text(title).font(.subheadline.weight(.medium))
      reading.font(digits(.title3)).lineLimit(1).minimumScaleFactor(0.72)
        .contentTransition(quiet ? .identity : .numericText())
      note.font(digits(.footnote)).opacity(0.85)
    }.padding(15).frame(maxWidth: .infinity, minHeight: 123, alignment: .leading)
      .foregroundStyle(ink).background(color, in: RoundedRectangle(cornerRadius: 22))
      .accessibilityElement(children: .combine)
  }

  private func environment(_ v: MacVitals) -> some View {
    let state = [0: "正常", 1: "略高", 2: "较高", 3: "严重"][v.thermal] ?? "未知"
    return layout {
      tile("网络下载", rate(v.incoming), Text("上传 \(rate(v.outgoing))"),
           Color(red: 0.77, green: 0.89, blue: 1))
      tile("PMU 温度", v.pmu.map { measure(String(format: "%.1f", $0), "°C") } ?? Text("—"),
           Text("热状态" + state), Color(red: 1, green: 0.82, blue: 0.71))
    }
  }

  private func systemRow(_ icon: String, _ color: Color, _ title: String, _ value: Text) -> some View {
    HStack(spacing: 12) {
      Image(systemName: icon).font(.system(size: 17, weight: .medium))
        .frame(width: 40, height: 40).background(color, in: RoundedRectangle(cornerRadius: 12))
      Text(title).font(.subheadline)
      Spacer(minLength: 6)
      value.font(digits(.footnote)).foregroundStyle(.secondary).multilineTextAlignment(.trailing)
    }.accessibilityElement(children: .combine)
  }
  @ViewBuilder private func systemInfo(_ v: MacVitals) -> some View {
    Divider()
    systemRow("clock", Journal.sky, "开机时长", uptime(v.uptime))
    if let h = desk.hardware, !h.screen.isEmpty, !h.resolution.isEmpty, h.resolution != "正在探测" {
      Divider()
      systemRow("display", Journal.lavender, h.screen, Text(h.resolution))
    }
  }
  var body: some View {
    NavigationStack {
      Group {
        ScrollView {
          VStack(alignment: .leading, spacing: 14) {
          if let v = desk.vitals {
            summary(v)
            environment(v)
            VStack(alignment: .leading, spacing: 14) {
              Text("外设电量").font(.headline)
              PeripheralRows(desk: desk, v: v, classic: false)
            }.padding(.top, 5)
            systemInfo(v)
            Text((desk.recent && v.sampled.timeIntervalSinceNow > -150 ? "采样于 " : "历史快照 ") +
                 china(v.sampled, SecurityPlan.key(v.sampled) == SecurityPlan.key(Date()) ? "HH:mm:ss" : "MM-dd HH:mm"))
              .font(digits(.caption)).foregroundStyle(.secondary).frame(maxWidth: .infinity)

          } else {
            ContentUnavailableView(
              "暂无运行快照", systemImage: "macmini", description: Text("请确认 Mac 端已更新并开启联动。"))
          }
          }.padding(.horizontal, 20).padding(.vertical, 15)
        }
        .onAppear {
          withAnimation(quiet ? nil : .spring(duration: 0.54, bounce: 0.22)) { entered = true }
        }
      }
        .homeDetail("运行状态")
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

// Classic card layouts share the dashboard state and action handlers.
extension Connected {
  var classicHome: some View {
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
                if !quiet && iconMotion {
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
              ClassicMachineSheet(desk: d).tint(tint)
            } else {
              ClassicMachineSheet(desk: d).tint(tint).navigationTransition(.zoom(sourceID: d.id, in: machineZoom))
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
        lockControl
      }.slab()
      ClassicTodayCard(day: DeskDay(d))
      SignalPlot(d: d, opensDetail: true)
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
      classicRows(DeskDay.summary(d.events, limit: recentLimit), compact: true)
        .onGeometryChange(for: CGFloat.self) { g in
          g.frame(in: .named("deskContent")).minY
        } action: { historyTop = $0 }
    }
  }

  func classicRows(_ list: [Moment], compact: Bool = false) -> some View {
    VStack(spacing: 0) {
      if list.isEmpty { Text("暂无记录").foregroundStyle(.secondary) }
      ForEach(list) { e in ClassicEventRow(event: e, last: list.last?.id == e.id, compact: compact, extraHeight: compact ? extraRowHeight(list.count) : 0) }
    }.padding(.horizontal, 6).slab(8)
  }
  var classicHistory: some View {
    let days = Set(d.events.map { ClassicHistoryCalendar.day($0.date) })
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
            ClassicHistoryCalendar(days: days, selected: selected, tint: tint) { day in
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
        classicRows(groups[day] ?? [])
      }
    }
  }
}


private struct ClassicHistoryCalendar: View {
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


private struct ClassicMachineSheet: View {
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
        .homeDetail("运行状态")
    }
  }
}

struct DeskFeedback: ViewModifier {
  @ObservedObject var m: Monitor
  @AppStorage("classicCards") private var classic = false
  @AppStorage("accent") private var accent = 0
  private var colors: [Color] { [sea, .indigo, .blue, .orange, .pink] }
  func body(content: Content) -> some View {
    content.overlay {
      if !m.result.isEmpty {
        let ok = m.result == "双向连接已确认"
        let timeout = m.result.hasPrefix("未收到")
        let tint = classic ? colors[colors.indices.contains(accent) ? accent : 0] : Journal.ink
        ZStack {
          Color.black.opacity(0.22).ignoresSafeArea().onTapGesture { m.result = "" }
          VStack(spacing: 16) {
            HStack(spacing: 12) {
              Image(systemName: ok ? "checkmark" : timeout ? "icloud.slash" : "info.circle")
                .font(.title3).foregroundStyle(tint).frame(width: 42, height: 42)
                .background(classic ? tint.opacity(0.12) : ok ? Journal.lime : Journal.orange,
                            in: RoundedRectangle(cornerRadius: 14))
              VStack(alignment: .leading, spacing: 5) {
                Text(ok ? "连接正常" : timeout ? "等待确认超时" : "操作提示").font(.headline)
                Text(m.result).font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
              }.frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack {
              Button { m.result = "" } label: { Text("知道了").frame(maxWidth: .infinity, minHeight: 44).contentShape(Capsule()) }
                .background(tint.opacity(0.09), in: Capsule())
              if timeout, let d = m.desk {
                Button { m.result = ""; m.requestSnapshot(for: d.id) } label: {
                  Text("刷新状态").frame(maxWidth: .infinity, minHeight: 44).contentShape(Capsule())
                }
                  .background(classic ? tint : Journal.lime, in: Capsule())
                  .foregroundStyle(classic ? Color.white : Journal.ink)
              }
            }.buttonStyle(.plain).font(.subheadline.weight(.medium))
          }.foregroundStyle(classic ? Color.primary : Journal.ink)
            .padding(18).frame(maxWidth: 354)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 26))
            .padding(.horizontal, 22).accessibilityAddTraits(.isModal)
        }.transition(.opacity)
      }
    }.animation(.easeOut(duration: 0.18), value: m.result.isEmpty)
  }
}

struct PeripheralRows: View {
  let desk: Desk
  let v: MacVitals
  let classic: Bool
  @AppStorage private var preferredMouse: String
  init(desk: Desk, v: MacVitals, classic: Bool) {
    self.desk = desk
    self.v = v
    self.classic = classic
    _preferredMouse = AppStorage(wrappedValue: "", "preferredModel." + desk.id.uuidString + ".mouse-")
  }
  private func digits(_ style: Font.TextStyle) -> Font { .system(style).monospacedDigit() }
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
      }.foregroundStyle(classic ? Color.accentColor : Journal.ink).frame(width: 40, height: 40).accessibilityHidden(true)
        .background(classic ? Color.accentColor.opacity(0.1) : kind == "logitechKeyboard" ? Color(red: 1, green: 0.89, blue: 0.79)
                       : Color(red: 0.88, green: 0.96, blue: 0.82), in: RoundedRectangle(cornerRadius: 12))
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
        ProgressView(value: Double(level), total: 100).frame(width: 55).accessibilityHidden(true)
      } else if let mv = charge?.millivolts {
        Text(String(format: "%.2f V", Double(mv) / 1000)).font(digits(.subheadline))
      } else {
        Text("暂无读数").font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: true, vertical: false)
      }
    }.frame(minHeight: 48).accessibilityElement(children: ambiguous || selectable ? .contain : .combine)
  }
  var body: some View {
    VStack(spacing: 5) {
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
    }
  }
}
