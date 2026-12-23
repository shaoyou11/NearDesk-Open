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
  @State private var folded = false
  @State private var showSecurity = false
  @State var securityEditor: SecurityPlan?
  @State var filter = 0
  @State var refreshed = 0
  @State var editing = false
  @State var disableLock = false
  @State var panel: Int?
  @Namespace var selector
  @AppStorage("accent") var accent = 0
  @AppStorage("appearance") var appearance = 0
  @AppStorage("haptics") var haptics = true
  @Environment(\.accessibilityReduceMotion) var quiet
  @Environment(\.colorScheme) var scheme
  var tint: Color { [sea, Color.indigo, .blue, .orange, .pink][min(4, max(0, accent))] }
  var paired: Bool {
    if let trusted = d.trustedPhone { return trusted == FaceApproval.fingerprint(d.id) }
    return false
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
    pages.confirmationDialog(
      "锁定 " + d.name + "？本次不会靠近自动解锁。",
      isPresented: lockPrompt, titleVisibility: .visible, presenting: target
    ) { (id: UUID) in
      Button("立即锁定", role: .destructive) { if !blocked && !d.secure { m.send(.lock, to: id) } }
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
    .onChange(of: tab) { folded = false }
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
  func page<C: View>(_ title: String, _ index: Int, @ViewBuilder content: @escaping () -> C) -> some View {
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
              Button {
                refresh()
              } label: {
                Image(systemName: "arrow.clockwise").symbolEffect(.rotate, value: refreshed).frame(
                  width: 42, height: 42
                ).background(.background, in: Circle())
              }.accessibilityLabel("同步快照")
            }
          }.frame(minHeight: 44)
          if m.pending != nil {
            HStack {
              ProgressView()
              Text("等待 Mac 确认").font(.subheadline)
            }.slab(12)
          }
          if !d.recent {
            Label("上次更新 " + china(d.stamp, "MM-dd HH:mm") + " · 等待同步", systemImage: "icloud.slash")
              .font(.footnote).foregroundStyle(.orange)
          }
          content()
        }.padding(.horizontal, 18).padding(.top, 10).padding(.bottom, 98)
      }.background(scheme == .dark ? Color.black : mist).refreshable { refresh() }
        .toolbar(.hidden, for: .tabBar)
        .modifier(DockScroll(visible: tab == index, folded: $folded))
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
          Image(systemName: "macmini.fill").font(.system(size: 30, weight: .medium))
            .foregroundStyle(tint).frame(width: 58, height: 58)
            .background(tint.opacity(0.11), in: RoundedRectangle(cornerRadius: 18))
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
            } else {
              m.send(.faceUnlock, to: d.id)
            }
          } label: {
            Label(
              d.secure ? (paired ? "Face ID 解锁 Mac" : "设置 Face ID 解锁") : "锁定 Mac",
              systemImage: d.secure ? "faceid" : "lock"
            )
            .frame(maxWidth: .infinity, minHeight: 48).foregroundStyle(.white)
            .background(scheme == .dark ? tint : navy, in: RoundedRectangle(cornerRadius: 16))
          }.disabled(blocked || (d.secure && paired && d.phoneReady != true))
        }.font(.subheadline.bold()).buttonStyle(Press())
        if d.secure && paired && d.phoneReady != true {
          Text(d.rules?.allowed == false ? "当前时段须在 Mac 输入密码" : "请检查 Mac 上的登录凭据和辅助功能权限")
            .font(.footnote).foregroundStyle(.secondary)
        }
      }.slab()
      SignalPlot(d: d)
      HStack {
        Text("最近动态").font(.headline)
        Spacer()
        Button {
          filter = 0
          tab = 2
        } label: {
          HStack(spacing: 4) {
            Text("查看全部")
            Image(systemName: "chevron.right").font(.caption)
          }
        }.font(.subheadline)
      }.padding(.horizontal, 3)
      rows(Array(d.events.prefix(4)))
    }
  }
  func metric(_ icon: String, _ title: String) -> some View {
    Label(title, systemImage: icon).font(.subheadline.weight(.medium)).lineLimit(1)
      .minimumScaleFactor(0.8).frame(maxWidth: .infinity).contentTransition(.symbolEffect(.replace))
  }
  func rows(_ list: [Moment]) -> some View {
    VStack(spacing: 0) {
      if list.isEmpty { Text("暂无记录").foregroundStyle(.secondary) }
      ForEach(list) { e in EventRow(event: e, last: list.last?.id == e.id) }
    }.padding(.horizontal, 6).slab(8)
  }
  var history: some View {
    let list = d.events.filter { e in
      filter == 0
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
        Text("\(list.count) 条").font(.caption).foregroundStyle(.secondary).contentTransition(
          .numericText())
      }
      if list.isEmpty { ContentUnavailableView("暂无相关动态", systemImage: "clock") }
      ForEach(groups.keys.sorted { groups[$0]!.first!.date > groups[$1]!.first!.date }, id: \.self)
      { day in
        Text(day + "  ·  北京时间").font(.caption.weight(.medium)).foregroundStyle(.secondary)
        rows(groups[day] ?? [])
      }
    }
  }
}
