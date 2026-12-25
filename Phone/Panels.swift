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
    DeviceJournal(m: m, d: d, blocked: blocked) { settingDetail(.wake).tint(tint) }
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
  @ViewBuilder private var reminderControls: some View {
    if let minutes = mac.sitMinutes, let away = mac.awayUnlockAlert, let low = mac.lowBatteryAlert {
      let sit = HStack {
        Label("久坐提醒", systemImage: "figure.stand")
        Spacer()
        Picker("久坐提醒", selection: Binding(get: { minutes }, set: { m.send(.sitMinutes($0), to: d.id) })) {
          Text("关闭").tag(0)
          ForEach([60, 90, 120], id: \.self) { Text("\($0) 分钟").tag($0) }
        }.labelsHidden().pickerStyle(.menu)
      }.font(.subheadline).disabled(blocked)
      let alert = control("离座后解锁提醒", "lock.trianglebadge.exclamationmark", away, Request.Kind.awayUnlockAlert)
      let battery = control("外设电量低于 20%", "battery.25percent", low, Request.Kind.lowBatteryAlert)
      if classic { sit; alert; battery } else {
        sit.settingRow(.peach)
        alert.settingRow(.lilac)
        battery.settingRow(.green)
      }
      if minutes > 0 || away || low {
        Text(minutes > 0 ? "由 Mac 检测，离座后重新计时。" : "由 Mac 检测并发送提醒。").font(.footnote).foregroundStyle(.secondary)
          .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 6)
      }
    }
  }
  @ViewBuilder private func sensorExtras(_ r: Rules) -> some View {
    if mac.timedPause == true {
      let pause = Menu {
        if mac.pauseUntil != nil {
          Button("立即恢复") { m.send(.pauseMinutes(0), to: d.id) }
        }
        ForEach([15,30,60], id: \.self) { minutes in
          Button("暂停 \(minutes) 分钟") { m.send(.pauseMinutes(minutes), to: d.id) }
        }
      } label: {
        HStack {
          Label("临时暂停", systemImage: "pause.circle")
          Spacer()
          Text(mac.pauseUntil.map { china($0) + " 恢复" } ?? (r.active ? "选择时长" : "已停用"))
          Image(systemName: "chevron.up.chevron.down").font(.caption)
        }.contentShape(Rectangle())
      }.disabled(blocked || (!r.active && mac.pauseUntil == nil)).font(.subheadline)
      if classic { pause } else { pause.settingRow(.peach) }
    }
    if let a = mac.advice {
      let tip = VStack(alignment: .leading, spacing: 5) {
        Label("近 7 天校准建议", systemImage: "waveform.path.ecg").font(.subheadline.weight(.medium))
        if let wake = a.wake, let far = a.far {
          Text("亮屏 \(wake) · 离开 \(far) dBm").monospacedDigit()
          Text("可在 Mac「信号校准」中确认应用。").foregroundStyle(.secondary)
        } else {
          Text(a.samples == 0 ? "等待采集有效信号" : "已采集 \(a.days) 天 · \(a.samples) 个样本，等待更多有效数据").foregroundStyle(.secondary)
        }
      }.font(.footnote).frame(maxWidth: .infinity, alignment: .leading).padding(12)
        .background(tint.opacity(0.08), in: RoundedRectangle(cornerRadius: 16)).padding(.vertical, 8)
      tip
    }
  }
  @ViewBuilder private func returnMode(_ rules: Rules) -> some View {
    if let smart = mac.smartReturn {
      let row = HStack {
        Label("回座解锁", systemImage: "bolt.shield")
        Spacer()
        Picker("回座解锁", selection: Binding(
          get: { smart }, set: { m.send(.smartReturn($0), to: d.id) }
        )) {
          Text("标准").tag(false)
          Text("智能加速").tag(true)
        }.labelsHidden().pickerStyle(.segmented).frame(width: 158)
      }.disabled(blocked || !rules.wake)
      if classic { row.font(.subheadline) } else { row.settingRow(.lilac) }
      if smart {
        Text(!mac.firmware.isEmpty && mac.firmware.compare("1.5.6", options: .numeric) != .orderedAscending
          ? "亮屏后短时提高采样频率，仍需连续达标。"
          : "需连接固件 1.5.6 或以上的 C3 才可提高采样频率。")
          .font(.footnote).foregroundStyle(.secondary)
      }
    } else {
      Text("更新至 Mac 1.8.6 并同步后可选择回座解锁模式。").font(.footnote).foregroundStyle(.secondary)
    }
  }
  @ViewBuilder private func relockSettings(_ rules: Rules) -> some View {
    if let on = mac.awayRelock, let minutes = mac.awayIdleMinutes {
      VStack(alignment: .leading, spacing: classic ? 10 : 0) {
        let toggle = control("离座期间重新锁定", "lock.rotation", on, Request.Kind.awayRelock)
        if classic { toggle } else { toggle.settingRow(.green) }
        if on {
          let duration = HStack {
            Label("空闲时长", systemImage: "timer")
            Spacer()
            Picker("空闲时长", selection: Binding(
              get: { minutes }, set: { m.send(.awayIdleMinutes($0), to: d.id) }
            )) {
              ForEach(1...60, id: \.self) { Text("\($0) 分钟").tag($0) }
            }.labelsHidden().pickerStyle(.menu)
          }.disabled(blocked).font(.subheadline)
          if classic { duration } else { duration.settingRow(.sky) }
          Text("离座后 Mac 被解锁，空闲满设定时长再锁定。系统屏幕共享断开后重新计时。")
            .font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            .padding(.leading, classic ? 0 : 48).padding(.vertical, 4)
        }
      }.disabled(!rules.lock).animation(motion, value: on)
    } else {
      Text("更新至 Mac 1.8.9 并同步后，可设置离座期间重新锁定。").font(.footnote).foregroundStyle(.secondary)
    }
  }

  @ViewBuilder private func departureControls(_ rules: Rules, delay: Int) -> some View {
    if let seconds = mac.lossSeconds, let sleep = mac.sleepAfterLock {
      let timing = HStack {
        Label("弱信号消失确认", systemImage: "antenna.radiowaves.left.and.right.slash")
        Spacer()
        Picker("弱信号消失确认", selection: Binding(
          get: { seconds }, set: { m.send(.lossSeconds($0), to: d.id) }
        )) {
          Text("3 秒").tag(3)
          Text("6 秒").tag(6)
        }.labelsHidden().pickerStyle(.segmented).frame(width: 128)
      }.disabled(blocked || !rules.lock || delay > 20)
      let display = control("自动锁定后熄屏", "moon", sleep, Request.Kind.sleepAfterLock)
        .disabled(!rules.lock)
      if classic { timing.font(.subheadline) } else { timing.settingRow(.sky) }
      if delay > 20 {
        Text("离开延迟超过 20 秒，按原延迟锁屏。").font(.footnote).foregroundStyle(.secondary)
      }
      if let enabled = mac.ignoreWeakRebound {
        let filter = control("忽略单次弱信号回升", "waveform", enabled, Request.Kind.ignoreWeakRebound)
          .disabled(!rules.lock || delay > 20)
        if classic { filter } else { filter.settingRow(.sky) }
      } else {
        Text("更新至 Mac 1.8.7 并同步后可设置弱信号回升过滤。").font(.footnote).foregroundStyle(.secondary)
      }
      if classic { display } else { display.settingRow(.lilac) }
      relockSettings(rules)
    } else {
      Text("更新至 Mac 1.8.5 并同步后，可设置弱信号确认和锁定后熄屏。")
        .font(.footnote).foregroundStyle(.secondary)
    }
  }
  private var themeNames: [String] { ["松绿", "靛紫", "海蓝", "暖橙", "玫瑰"] }
  private func themeChoice(_ index: Int) -> some View {
    let color = themeColors[index]
    let chosen = index == themeIndex
    return Button {
      withAnimation(motion) { accent = index }
    } label: {
      Circle().fill(color).frame(width: 44, height: 44)
        .overlay {
          if chosen {
            Circle().stroke(color, lineWidth: 2).frame(width: 50, height: 50)
            Image(systemName: "checkmark").font(.system(size: 12, weight: .semibold))
              .foregroundStyle(Color.white)
          }
        }
        .frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
    }.buttonStyle(Press()).accessibilityLabel(themeNames[index])
      .accessibilityAddTraits(chosen ? .isSelected : [])
  }
  private var phoneVersion: String {
    let info = Bundle.main.infoDictionary
    return (info?["CFBundleShortVersionString"] as? String ?? "—")
      + " (" + (info?["CFBundleVersion"] as? String ?? "—") + ")"
  }
  private var noticeMode: String {
    if mac.bark && mac.ready { return m.native ? "原生 + Bark" : "Bark" }
    return m.native ? "原生" : "已关闭"
  }
  private var wakeMode: String {
    guard let r = mac.rules else { return "等待同步" }
    return !r.wake ? "已关闭" : r.quick ? "提前亮屏" : "标准亮屏"
  }
  private var delayLabel: String {
    guard let r = mac.rules else { return "等待同步" }
    return r.lock ? mac.delay.map { "\($0) 秒" } ?? "已开启" : "已关闭"
  }
  private var securityStatus: String {
    paired ? "已授权" : d.challenge == nil ? "等待同步" : "未授权"
  }
  private func openSetting(_ route: SettingsRoute) {
    if route.isSecurity { securityEditor = d.plan }
    settingsRoute = route
  }
  private func preference(_ route: SettingsRoute, _ value: String) -> some View {
    Button { openSetting(route) } label: {
      SettingLink(icon: route.icon, hue: route.hue, name: route.rawValue, value: value)
    }.buttonStyle(Press()).matchedTransitionSource(id: route, in: settingsZoom)
  }
  var settings: some View {
    VStack(spacing: 0) {
      Button { openSetting(.banner) } label: {
        SettingBanner(d.name, "Face ID", "远程解锁与安全设置   ›", .lilac, "JournalGear")
      }.buttonStyle(Press()).matchedTransitionSource(id: SettingsRoute.banner, in: settingsZoom)
        .padding(.bottom, 18)
      if mac.rules != nil {
        preference(.leave, delayLabel)
        preference(.wake, wakeMode)
        preference(.security, securityStatus)
      }
      preference(.live, active ? "已开启" : "已关闭")
      preference(.notices, noticeMode)
      preference(.appearance, "彩色手账")
      syncTransport
      preference(.about, phoneVersion)
    }.sheet(item: $settingsRoute, onDismiss: { securityEditor = nil }) { route in
      settingDetail(route)
        .tint(tint)
        .navigationTransition(.zoom(sourceID: route, in: settingsZoom))
        .onChange(of: d.id) { settingsRoute = nil }
        .onChange(of: tab) { if tab != 3 { settingsRoute = nil } }
    }
    .sensoryFeedback(.selection, trigger: settingsRoute) { _, next in haptics && next != nil }
  }
  private var syncTransport: some View {
    let dates = m.channelDates(for: d.id)
    let check = m.checks[d.id]
    let running = check?.running == true
    return DisclosureGroup {
      VStack(spacing: 10) {
        VStack(spacing: 0) {
          syncDate(.lan, "wifi", Journal.mint, dates.local)
          Divider().padding(.leading, 46)
          syncDate(.office, "network", Journal.orange, dates.office,
                   empty: m.hasOffice(d.id) ? "未检测" : "待配置")
          Divider().padding(.leading, 46)
          syncDate(.cloud, "icloud", Journal.sky, dates.cloud)
        }.padding(.horizontal, 12)
          .background(classic ? Color(uiColor: .tertiarySystemGroupedBackground) : Journal.ink.opacity(0.035),
                      in: RoundedRectangle(cornerRadius: 18))
        Button { m.checkChannels(d.id) } label: {
          HStack(spacing: 6) {
            Text("自动切换").frame(maxWidth: .infinity, alignment: .leading)
            Label(running ? "检测中…" : "检测连接", systemImage: "arrow.left.arrow.right")
              .labelStyle(.titleAndIcon).font(.subheadline.weight(.semibold))
            Text(check.map { "上次 " + china($0.query.date) } ?? "未检测")
              .monospacedDigit().frame(maxWidth: .infinity, alignment: .trailing)
          }.font(.caption.weight(.medium)).lineLimit(1).minimumScaleFactor(0.8)
            .padding(.horizontal, 16).frame(maxWidth: .infinity, minHeight: 46)
            .background((classic ? tint.opacity(0.1) : Journal.mint), in: Capsule())
        }.buttonStyle(Press()).foregroundStyle(classic ? tint : Journal.ink)
          .disabled(running || (check?.elapsed ?? 15000) < 15000 || m.authenticating || d.readOnly != false || m.pending != nil)
      }.padding(.vertical, 10)
    } label: {
      HStack {
        Label("同步方式", systemImage: "arrow.triangle.2.circlepath")
        Spacer(minLength: 6)
        Text(m.transport(for: d)).font(.footnote.weight(.medium))
          .foregroundStyle(d.recent ? Color.secondary : .orange)
      }.frame(minHeight: classic ? 52 : 60)
    }.tint(classic ? tint : SettingHue.deep).modifier(SyncRowStyle(classic: classic))
  }
  private func syncDate(_ route: Monitor.Channel, _ icon: String, _ color: Color, _ stamp: Date?,
                        empty: String = "未检测") -> some View {
    let selected = m.transport(for: d) == route.rawValue
    let check = m.checks[d.id]
    let result = (check?.elapsed ?? 0) < 120000 ? check?.results[route] : nil
    let status: String
    let delay: String
    switch result {
    case .testing: (status, delay) = ("检测中", "…")
    case .timeout: (status, delay) = (route == .cloud ? "回执超时" : "连接超时", "—")
    case .unconfigured: (status, delay) = ("待配置", "—")
    case .success(let ms):
      (status, delay) = (selected ? "使用中" : "可用备用",
        ms >= 1000 ? String(format: "%.2f 秒", Double(ms) / 1000) : "\(ms) ms")
    case nil: (status, delay) = (selected ? "使用中" : empty, "—")
    }
    return HStack(spacing: 10) {
      Image(systemName: icon).font(.system(size: 15, weight: .medium))
        .foregroundStyle(classic ? tint : Journal.ink)
        .frame(width: 32, height: 32)
        .background(classic ? tint.opacity(0.10) : color, in: RoundedRectangle(cornerRadius: 11))
      VStack(alignment: .leading, spacing: 3) {
        Text(route.rawValue).font(.subheadline.weight(.medium))
        Text(stamp.map { china($0, "MM-dd HH:mm:ss") } ?? "暂无快照")
          .font(.caption).foregroundStyle(.secondary).monospacedDigit()
      }
      Spacer(minLength: 2)
      VStack(alignment: .trailing, spacing: 3) {
        Text(status).font(.footnote.weight(.medium))
          .foregroundStyle(result == .timeout ? Color.orange : selected ? (classic ? tint : sea) : Color.secondary)
        Text(delay).font(.caption).monospacedDigit().foregroundStyle(.secondary)
      }
    }.frame(minHeight: 60)
  }
  func settingDetail(_ route: SettingsRoute) -> some View {
    VStack(spacing: 16) {
      ZStack {
        Text(route == .live ? "锁屏与灵动岛" : route.isSecurity ? "Mac 安全" : route.rawValue)
          .font(.headline)
        HStack {
          SettingBack()
          Spacer()
          if m.authenticating || m.pending != nil || m.receipt != nil {
            Label(m.authenticating ? "验证中" : m.pending != nil ? "同步中" : "已确认",
                  systemImage: m.receipt != nil && !m.authenticating ? "checkmark.circle" : "arrow.triangle.2.circlepath")
              .font(.caption).foregroundStyle(tint).transition(.opacity)
          }
        }
      }.padding(.horizontal, 22).padding(.top, 18)
      ScrollView {
        VStack(alignment: .leading, spacing: 0) {
          switch route {
          case .leave: if let r = mac.rules { leavePreferences(r) }
          case .wake: if let r = mac.rules { wakePreferences(r) }
          case .banner, .security: securityPreferences
          case .live: livePreferences
          case .notices: noticePreferences
          case .appearance: appearancePreferences
          case .about:
            SettingBanner("NearDesk · 工位助手", phoneVersion,
                          d.firmware.isEmpty ? "固件未报告" : "C3 固件 v" + d.firmware,
                          .green, "JournalMac")
            AboutNearDesk(desk: d)
          }
        }.padding(.horizontal, 22).padding(.bottom, 20)
      }.scrollBounceBehavior(.basedOnSize)
    }
    .foregroundStyle(SettingHue.ink)
    .font(.subheadline.weight(.medium))
    .animation(motion, value: m.pending?.id)
    .safeAreaInset(edge: .bottom) {
      if !m.result.isEmpty {
        HStack {
          Text(m.result).font(.footnote)
          Spacer()
          Button("好") { m.result = "" }.frame(minWidth: 44, minHeight: 44)
        }.padding(.horizontal, 16).padding(.vertical, 4)
          .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
          .padding(.horizontal, 22)
      }
    }
  }
  private func leavePreferences(_ r: Rules) -> some View {
    Group {
      SettingBanner("自动锁定 Mac", delayLabel, "信号消失后的离开延迟", .peach, "JournalChair")
        .padding(.bottom, 22)
      Toggle(isOn: Binding(
        get: { r.lock },
        set: { on in if on { m.send(.autoLock(true), to: d.id) } else { disableLock = true } }
      )) { Label("自动锁定 Mac", systemImage: "lock") }
      .disabled(blocked).settingRow(.green)
      .confirmationDialog("关闭后离开工位不会自动锁屏", isPresented: $disableLock, titleVisibility: .visible) {
        Button("关闭自动锁屏", role: .destructive) { m.send(.autoLock(false), to: d.id) }
      }
      if let delay = mac.delay, let idle = mac.idle {
        duration("离开延迟", "timer", delay, 10, kind: Request.Kind.delay).settingRow(.sky)
        duration("键鼠空闲", "keyboard", idle, 5, kind: Request.Kind.idle).settingRow(.lilac)
        departureControls(r, delay: delay)
      }
      Text("短暂离座").font(.headline).padding(.top, 34).padding(.bottom, 15)
      HStack(spacing: 0) {
        ForEach([0, 60, 120, 180, 300], id: \.self) { v in
          Button {
            if v != mac.grace { m.send(.grace(v), to: d.id) }
          } label: {
            Text(v == 0 ? "关闭" : "\(v/60) 分").lineLimit(1).minimumScaleFactor(0.8)
              .frame(maxWidth: .infinity, minHeight: 44)
              .foregroundStyle(v == mac.grace ? Color.white : SettingHue.deep)
              .background {
                if v == mac.grace {
                  Capsule().fill(SettingHue.deep).matchedGeometryEffect(id: "grace", in: settingsZoom)
                }
              }.contentShape(Capsule())
          }.buttonStyle(Press()).disabled(blocked)
            .accessibilityAddTraits(v == mac.grace ? .isSelected : [])
        }
      }.padding(4).background(SettingHue.fog.fill, in: Capsule()).animation(motion, value: mac.grace)
      Text("持续收到附近弱信号时延后锁屏。信号持续变弱并消失时加快锁屏。")
        .font(.footnote).foregroundStyle(.secondary).padding(.top, 18)
    }
  }
  private func wakePreferences(_ r: Rules) -> some View {
    VStack(alignment: .leading, spacing: 0) {
      SettingBanner(r.quick ? "靠近自动亮屏" : wakeMode, r.quick ? wakeMode : "\(r.level) dBm",
                    r.quick ? "强信号或短时多次靠近" : "连续 \(r.count) 次达到阈值",
                    .sun, "JournalChair").padding(.bottom, 22)
      control("靠近自动亮屏", "sun.max", r.wake, Request.Kind.wake).settingRow(.green)
      control("提前亮屏", "bolt.fill", r.quick, Request.Kind.quick).disabled(!r.wake).settingRow(.sun)
      returnMode(r)
      if !r.quick {
        Text("标准亮屏条件").font(.headline).padding(.top, 28).padding(.bottom, 8)
        Button { editing = true } label: {
          VStack(spacing: 0) {
            SettingLink(icon: "antenna.radiowaves.left.and.right", hue: .sky, name: "亮屏阈值", value: "\(r.level) dBm")
            SettingLink(icon: "checkmark", hue: .lilac, name: "确认次数", value: "连续 \(r.count) 次")
          }
        }.buttonStyle(Press()).disabled(blocked || !r.wake)
      }
      line("cellularbars", "靠近 / 离开", "\(r.near) / \(r.far) dBm").settingRow(.peach)
      line("sensor", "工位感知", r.active ? "运行中" : "已暂停").settingRow(.green)
      sensorExtras(r)
    }.sheet(isPresented: $editing) {
      WakeEditor(r: r) { level, count in m.send(.wakeRule(level, count), to: d.id) }
        .presentationDetents([.medium, .large]).presentationDragIndicator(.visible)
    }
  }
  @ViewBuilder private var securityPreferences: some View {
    SettingBanner("Face ID   ·   " + securityStatus, d.name, "安全设置仅在验证通过后保存",
                  .lilac, "JournalGear").padding(.bottom, 20)
    if !paired && d.challenge != nil {
      if d.trustedPhone != nil {
        line("person.badge.key", "手机授权", FaceApproval.diagnosis(d.id)).settingRow(.sun)
        Button("刷新授权",systemImage:"arrow.clockwise") { refresh() }.settingRow(.sky)
      } else {
        let code = FaceApproval.pendingCode(d)
        let hasKey = FaceApproval.fingerprint(d.id) != nil
        if let code {
          LabeledContent("本次核对码") { Text(code).monospacedDigit() }.settingRow(.sky)
        }
        Button { m.authorize(d, request: nil) } label: {
          Label(m.authenticating ? "正在验证…" : (hasKey ? "重新申请访问" : "申请此 Mac 的访问权限"),
                systemImage: "faceid")
            .frame(maxWidth: .infinity, minHeight: 54)
            .foregroundStyle(SettingHue.deep).background(SettingHue.fog.fill, in: Capsule())
        }.buttonStyle(Press()).disabled(blocked).padding(.vertical, 12)
      }
    }
    if let original = securityEditor ?? d.plan {
      SecurityEditor(
        original: original, ready: paired,
        disabled: blocked || d.plan?.revision != original.revision
      ) { next in
        guard d.plan?.revision == next.revision, paired, !blocked else { return }
        m.send(.security(next), to: d.id)
      }
    } else {
      Text("请等待 Mac 1.7.3 或更新版本同步安全设置").foregroundStyle(.secondary)
    }
  }
  private var livePreferences: some View {
    let lock = d.secure ? "已锁定" : "未锁定"
    return VStack(spacing: 24) {
      VStack(spacing: 28) {
        HStack {
          Image(systemName: "desktopcomputer").foregroundStyle(SettingHue.green.fill)
          Spacer()
          Text(lock).font(.caption).foregroundStyle(.white)
        }.padding(.horizontal, 18).frame(width: 202, height: 40).background(.black, in: Capsule())
        TimelineView(.everyMinute) { context in
          Text(china(context.date)).font(.system(size: 52)).monospacedDigit()
            .minimumScaleFactor(0.6).lineLimit(1)
        }
        HStack(spacing: 16) {
          Image("JournalMac").resizable().scaledToFit().frame(width: 80).accessibilityHidden(true)
          VStack(alignment: .leading, spacing: 9) {
            Text(d.name).font(.headline)
            Text(lock + (d.lit ? "   ·   已亮屏" : "   ·   已熄屏"))
            Text("更新于 " + china(d.stamp)).font(.caption).foregroundStyle(.secondary)
          }
          Spacer()
        }.padding(18).background(.white.opacity(0.58), in: RoundedRectangle(cornerRadius: 22))
      }.padding(16).background(SettingHue.sky.fill, in: RoundedRectangle(cornerRadius: 28))
        .foregroundStyle(SettingHue.deep)
      Toggle(isOn: Binding(get: { active }, set: { _ in toggleLive() })) {
        Label("实时活动", systemImage: "capsule.tophalf.filled")
      }.disabled(!active && !d.recent).settingRow(.sky)
    }
  }
  private var noticePreferences: some View {
    VStack(spacing: 0) {
      SettingBanner("iPhone 通知", noticeMode, "原生通知与 Bark 可同时使用", .peach, "JournalGear")
        .padding(.bottom, 22)
      Toggle(isOn: Binding(get: { m.native }, set: { on in Task { await m.notifications(on) } })) {
        Label("原生通知", systemImage: "bell")
      }.disabled(m.syncing).settingRow(.sky)
      reminderControls
      control("Bark 推送", "paperplane", mac.bark, Request.Kind.bark).disabled(!mac.ready).settingRow(.green)
      if mac.bark && mac.ready, let w = mac.pushWake, let s = mac.pushSleep {
        control("亮屏通知", "sun.max", w, Request.Kind.pushWake).settingRow(.sun)
        control("熄屏通知", "moon", s, Request.Kind.pushSleep).settingRow(.lilac)
      }
      HStack(spacing: 14) {
        Image("JournalMac").resizable().scaledToFit().frame(width: 68).accessibilityHidden(true)
        VStack(alignment: .leading, spacing: 9) {
          Text(d.name + (d.lit ? " · 屏幕亮起" : " · 屏幕熄灭"))
          Text("示例 · " + china(d.stamp, "MM 月 dd 日 HH:mm:ss")).font(.caption).foregroundStyle(.secondary)
        }
        Spacer()
      }.padding(16).foregroundStyle(SettingHue.deep).background(SettingHue.fog.fill, in: RoundedRectangle(cornerRadius: 24)).padding(.top, 38)
    }
  }
  private var iconSwitch: some View {
    Toggle(isOn: $iconMotion) { Label("图标动画", systemImage: "sparkles") }
  }
  private var stylePicker: some View {
    HStack {
      Label("界面风格", systemImage: "rectangle.3.group")
      Spacer()
      Picker("界面风格", selection: $classic) {
        Text("彩色手账").tag(false)
        Text("经典卡片").tag(true)
      }.labelsHidden().pickerStyle(.segmented).frame(maxWidth: 210)
    }
  }
  private var appearancePreferences: some View {
    VStack(alignment: .leading, spacing: 0) {
      SettingBanner("当前外观", "彩色手账", appearance == 1 ? "浅色" : appearance == 2 ? "深色" : "跟随系统",
                    .lilac, "JournalGear").padding(.bottom, 22)
      HStack {
        Label("外观", systemImage: "circle.lefthalf.filled")
        Spacer()
        Picker("外观", selection: $appearance) {
          Text("跟随系统").tag(0)
          Text("浅色").tag(1)
          Text("深色").tag(2)
        }.labelsHidden().pickerStyle(.menu)
      }.settingRow(.sky)
      stylePicker.settingRow(.green)
      Text("主题色").font(.headline).padding(.top, 36)
      HStack(spacing: 0) {
        ForEach(themeColors.indices, id: \.self) { i in themeChoice(i) }
      }.padding(.vertical, 26)
      iconSwitch.settingRow(.lilac)
      Toggle(isOn: $haptics) { Label("触感反馈", systemImage: "hand.tap") }.settingRow(.peach)
    }
  }
}
enum SettingsRoute: String, Identifiable {
  case banner = "Face ID", leave = "离开工位", wake = "回到工位", security = "Mac 安全"
  case live = "实时活动", notices = "通知", appearance = "外观与交互", about = "关于 NearDesk"
  var id: Self { self }
  var isSecurity: Bool { self == .banner || self == .security }
  fileprivate var hue: SettingHue {
    switch self {
    case .leave, .notices: return .peach
    case .wake: return .sun
    case .security: return .green
    case .live: return .sky
    case .appearance, .banner: return .lilac
    case .about: return .fog
    }
  }
  fileprivate var icon: String {
    switch self {
    case .banner: return "faceid"
    case .leave: return "figure.walk"
    case .wake: return "sun.max"
    case .security: return "shield"
    case .live: return "iphone"
    case .notices: return "bell"
    case .appearance: return "paintpalette"
    case .about: return "info.circle"
    }
  }
}

private struct SettingBack: View {
  @Environment(\.dismiss) private var dismiss
  var body: some View {
    Button { dismiss() } label: {
      Image(systemName: "arrow.left").frame(width: 44, height: 44)
        .foregroundStyle(SettingHue.deep).background(SettingHue.fog.fill, in: Circle())
    }.buttonStyle(Press()).accessibilityLabel("返回")
  }
}

enum SettingHue: Int {
  case peach = 0xFFD1B7, sky = 0xC4E4FF, sun = 0xFFE8AF, green = 0xDCF6C9
  case lilac = 0xE1DCFF, fog = 0xF3F6F4
  var fill: Color {
    Color(red: Double(rawValue >> 16) / 255, green: Double((rawValue >> 8) & 255) / 255,
          blue: Double(rawValue & 255) / 255)
  }
  static let deep = Color(red: 0.063, green: 0.153, blue: 0.122)
  static let ink = Color(uiColor: UIColor { traits in
    traits.userInterfaceStyle == .dark ? UIColor.white : UIColor(red: 0.063, green: 0.153, blue: 0.122, alpha: 1)
  })
}
private struct SettingBanner: View {
  let title: String, value: String, note: String, hue: SettingHue, asset: String
  init(_ title: String, _ value: String, _ note: String, _ hue: SettingHue, _ asset: String) {
    self.title = title; self.value = value; self.note = note; self.hue = hue; self.asset = asset
  }
  var body: some View {
    HStack(spacing: 0) {
      VStack(alignment: .leading, spacing: 19) {
        Text(title).font(.subheadline.weight(.medium))
        Text(value).font(.system(size: 25, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.54)
          .contentTransition(.numericText())
        Text(note).font(.footnote)
      }.frame(maxWidth: .infinity, alignment: .leading)
      Image(asset).resizable().scaledToFit().frame(maxWidth: 130, maxHeight: 124)
        .modifier(StickerArrival())
        .accessibilityHidden(true)
    }.padding(20).frame(minHeight: 164)
      .background(hue == .green ? Color(red: 0.77, green: 0.94, blue: 0.66) : hue.fill, in: RoundedRectangle(cornerRadius: 28))
      .foregroundStyle(SettingHue.deep)
  }
}
private struct SyncRowStyle: ViewModifier {
  let classic: Bool
  @ViewBuilder func body(content: Content) -> some View {
    if classic { content }
    else { content.font(.subheadline).foregroundStyle(SettingHue.ink).settingRow(.sky) }
  }
}
private struct SettingLink: View {
  let icon: String, hue: SettingHue, name: String, value: String
  var body: some View {
    HStack(spacing: 8) {
      Label(name, systemImage: icon).layoutPriority(1)
      Spacer(minLength: 2)
      Text(value).font(.footnote.weight(.medium)).foregroundStyle(.secondary)
      Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
    }.foregroundStyle(SettingHue.ink).font(.subheadline).settingRow(hue)
  }
}
private struct PreferenceLabel: LabelStyle {
  let hue: SettingHue
  func makeBody(configuration: Configuration) -> some View {
    HStack(spacing: 13) {
      configuration.icon.foregroundStyle(SettingHue.deep).frame(width: 36, height: 36)
        .background(hue.fill, in: RoundedRectangle(cornerRadius: 11))
      configuration.title.font(.subheadline.weight(.medium))
    }
  }
}
extension View {
  func settingRow(_ hue: SettingHue) -> some View {
    self.labelStyle(PreferenceLabel(hue: hue)).frame(minHeight: 64)
      .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
      .overlay(alignment: .bottom) { Divider().opacity(0.56).padding(.leading, 49) }
  }
}
struct HardwareSlider: View {
  let name: String, actual: Int, limit: Int
  let commit: (Int) -> Void
  @State private var draft: Double?
  var body: some View {
    VStack(spacing: 7) {
      HStack {
        Label(name, systemImage: name == "亮度" ? "sun.max" : name == "对比度" ? "circle.lefthalf.filled" : "speaker.wave.2")
        Spacer()
        Text("\(Int(draft ?? Double(actual)))").monospacedDigit().contentTransition(.numericText())
      }.font(.subheadline)
      Slider(
        value: Binding(get: { draft ?? Double(actual) }, set: { draft = $0 }),
        in: 0...Double(limit), step: 1
      ) { editing in
        if !editing, let value = draft {
          draft = nil
          if Int(value) != actual { commit(Int(value)) }
        }
      }
      .accessibilityLabel(name)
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
        Text("标准亮屏").font(.title3.weight(.semibold))
        Spacer()
        Button("取消") { dismiss() }
      }
      Text("\(Int(level)) dBm").font(.system(size: 26, weight: .semibold, design: .rounded))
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
  let desk: Desk
  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      Text("使用帮助").font(.headline).padding(.top, 38).padding(.bottom, 12)
      DisclosureGroup {
        Text("在 iPhone「设置 → Mac 安全」申请访问并验证 Face ID。在 Mac 的 NearDesk「通用 → iPhone 联动」核对最新核对码，一致后允许。")
        Text("撤销后，点「重新申请访问」生成新码。如果 Mac 仍在等待，请先刷新，再用最新核对码确认。无需重新配对 C3。")
        Text("授权不匹配时先刷新。确认需要更换授权后，在 Mac 撤销旧授权，再从这台 iPhone 发起申请。")
      } label: { Label("首次授权与重新授权", systemImage: "iphone") }.settingRow(.green)
      DisclosureGroup {
        Text("远程解锁和保存安全设置都需要验证 Face ID。登录凭据只保存在 Mac。解锁时段同时限制靠近自动解锁和远程解锁。")
        Text("按北京时间执行。特殊日期优先于重复规则，法定工作日含调休补班，未知年份仅支持手动解锁。")
      } label: { Label("Face ID 与解锁时段", systemImage: "lock") }.settingRow(.lilac)
      DisclosureGroup {
        Text("标准亮屏要求 6 秒内连续达到设定阈值。数值越接近 0，路过时越不容易触发。提前亮屏允许强信号或短时间多次靠近先点亮屏幕。")
        if let r = desk.rules {
          Text("亮屏设置不改变解锁条件。确认回座仍需连续 \(max(3, r.hits)) 次达到 \(max(-62, r.near)) dBm。")
        }
      } label: { Label("亮屏与回座", systemImage: "chair") }.settingRow(.peach)
      DisclosureGroup {
        Text("点按工位页面的 Mac 图标查看运行状态。Mac 约每 45 秒采样，常规每 2 分钟同步。离座锁定并熄屏后每 30 分钟同步，重要变化会立即请求同步。点刷新可向 Mac 请求新快照，送达时间受 iCloud 影响。")
        Text("CPU 和网络速率取约 1 秒的采样值。上下行速率为有线与无线网卡的合计。PMU 温度是电源管理芯片传感器的平均值。系统热状态由 macOS 提供。")
      } label: { Label("Mac 运行状态与采样", systemImage: "cpu") }.settingRow(.sky)
      DisclosureGroup {
        Text("锁屏和灵动岛随 NearDesk 同步显示 Mac 锁定和亮屏状态，数据过期会提示刷新。")
        Text("原生通知在 App 运行并同步时触发。Bark 由 Mac 独立发送。")
      } label: { Label("实时活动与通知", systemImage: "bell") }.settingRow(.sun)
    }
  }
}

private struct DeviceJournal<Wake: View>: View {
  @AppStorage("iconMotion") private var iconMotion = true
  let wake: () -> Wake
  @ObservedObject var m: Monitor
  let d: Desk
  let blocked: Bool
  @AppStorage("haptics") private var haptics = true
  @Environment(\.accessibilityReduceMotion) private var quiet
  @Namespace private var zoom
  @State private var route: Route?
  @State private var selection: Reading?
  @State private var editingWake = false
  @State private var showOther = false
  private enum Route: String, Identifiable {
    case chip, chipRow, signal, mac, screen
    var id: String { rawValue }
  }

  init(m: Monitor, d: Desk, blocked: Bool, @ViewBuilder wake: @escaping () -> Wake) {
    self.wake = wake
    self.m = m
    self.d = d
    self.blocked = blocked
  }

  private var sample: [Int] { d.hardware?.sample ?? [] }
  private var connection: String { !d.recent ? "历史快照" : d.connected ? "已连接" : "已离线" }
  private var scanning: String {
    guard sample.count == 6 else { return "等待上报" }
    return sample[1] == 1 && sample[4] < 12000 && d.connected ? "扫描中" : "扫描暂停"
  }
  private var firmware: String { d.firmware.isEmpty ? "固件未报告" : "v" + d.firmware }
  private var historical: Bool { !d.recent || !d.connected || d.signal == nil }
  private var signalValue: String {
    let value = historical ? d.hardware?.points.last?.value : d.signal
    return value.map { "\($0) dBm" } ?? "—"
  }
  private var brightness: String {
    guard d.lit else { return "已熄屏" }
    guard let h = d.hardware, let raw = h.controls[16], let high = h.maxima[16], high > 0 else { return "硬件调节" }
    return "亮度 \(Int((100 * Double(raw) / Double(high)).rounded()))%"
  }

  private func banner(_ label: String, _ main: String, _ caption: String) -> some View {
    HStack(spacing: 4) {
      VStack(alignment: .leading, spacing: 15) {
        Text(label).font(.subheadline.weight(.medium))
        Text(main).font(.system(size: 25, weight: .semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.65)
          .contentTransition(quiet ? .identity : .numericText())
          .animation(quiet ? nil : .snappy(duration: 0.24), value: main)
        Text(caption).font(.footnote).opacity(0.8).padding(.top, 5)
      }.layoutPriority(1)
      Spacer(minLength: 0)
      Image("JournalChip").resizable().scaledToFit().frame(maxWidth: 123, maxHeight: 125).modifier(StickerArrival())
        .accessibilityHidden(true)
    }
    .padding(.horizontal, 20).padding(.vertical, 17).frame(maxWidth: .infinity, minHeight: 164)
    .foregroundStyle(ink).background(ice, in: RoundedRectangle(cornerRadius: 26))
    .accessibilityElement(children: .combine)
  }

  private let ink = Color(red: 0.06, green: 0.15, blue: 0.12)
  private let ice = Color(red: 0.77, green: 0.89, blue: 1)
  private let green = Color(red: 0.87, green: 0.97, blue: 0.79)
  private let purple = Color(red: 0.88, green: 0.86, blue: 1)
  private let orange = Color(red: 1, green: 0.82, blue: 0.71)

  private func row(_ icon: String, _ color: Color, _ title: String, _ value: String, link: Bool = false) -> some View {
    HStack(spacing: 12) {
      Image(systemName: icon).font(.system(size: 15, weight: .medium)).frame(width: 36, height: 36)
        .foregroundStyle(ink).background(color, in: RoundedRectangle(cornerRadius: 12))
      HStack(spacing: 5) {
        Text(title).font(.subheadline.weight(.medium))
        Spacer(minLength: 1)
        Text(value).font(.footnote).monospacedDigit().foregroundStyle(.secondary)
          .multilineTextAlignment(.trailing)
        if link { Image(systemName: "chevron.right").font(.caption2.weight(.semibold)).foregroundStyle(.secondary) }
      }
      .padding(.vertical, 9).frame(minHeight: 55)
      .overlay(alignment: .bottom) { Rectangle().fill(Color.secondary.opacity(0.15)).frame(height: 0.5) }
    }.contentShape(Rectangle()).accessibilityElement(children: .combine)
  }
  private func link(_ to: Route, _ icon: String, _ color: Color, _ title: String, _ value: String) -> some View {
    Button { route = to } label: { row(icon, color, title, value, link: true) }
      .buttonStyle(Press()).matchedTransitionSource(id: to, in: zoom)
  }
  private func primary(_ title: String) -> some View {
    Text(title).font(.subheadline.weight(.medium)).frame(maxWidth: .infinity, minHeight: 52)
      .background(ink, in: Capsule()).foregroundStyle(.white)
      .overlay(Capsule().stroke(.white.opacity(0.17)))
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      Button { route = .chip } label: {
        banner("ESP32-C3   ·   " + connection, signalValue,
               (historical ? "上次信号" : "蓝牙" + scanning) + "   ·   " + firmware + "  ›")
      }.buttonStyle(Press()).matchedTransitionSource(id: Route.chip, in: zoom)
      Button { route = .signal } label: {
        VStack(spacing: 12) {
          HStack {
            Text("蓝牙信号").font(.headline)
            Spacer()
            Text("查看详情  ›").font(.footnote).foregroundStyle(.tint)
          }
          SignalPlot(d: d, journal: true).allowsHitTesting(false)
        }.contentShape(Rectangle())
      }.buttonStyle(Press()).matchedTransitionSource(id: Route.signal, in: zoom).padding(.top, 22)
      Text("我的设备").font(.headline).padding(.top, 24).padding(.bottom, 6)
      link(.mac, "desktopcomputer", green, d.name, "运行状态")
      if let h = d.hardware {
        link(.screen, "display", purple, h.screen.isEmpty ? "显示器" : h.screen, brightness)
      }
      link(.chipRow, "cpu", ice, "ESP32-C3", "设备详情")
      if let v = d.vitals {
        PeripheralRows(desk: d, v: v, classic: false).padding(.vertical, 5)
        Divider().padding(.leading, 48)
      } else {
        row("computermouse", orange, "外设电量", "暂无快照")
      }
      if let h = d.hardware {
        Button {
          withAnimation(quiet ? nil : .snappy(duration: 0.28)) { showOther.toggle() }
        } label: {
          HStack(spacing: 12) {
            Image(systemName: "info.circle").font(.system(size: 16, weight: .medium))
              .foregroundStyle(ink).frame(width: 36, height: 36)
              .background(green, in: RoundedRectangle(cornerRadius: 12))
            Text("其他信息").font(.subheadline.weight(.medium))
            Spacer()
            Text(showOther ? "收起" : "展开").font(.footnote).foregroundStyle(.secondary)
            Image(systemName: "chevron.right").font(.caption2.weight(.semibold))
              .foregroundStyle(.secondary).rotationEffect(.degrees(showOther ? 90 : 0))
          }.frame(minHeight: 55).contentShape(Rectangle())
        }.buttonStyle(Press())
        if showOther {
          VStack(spacing: 0) {
            row("macmini", green, "NearDesk", h.version)
            if let r = d.rules { row("power", ice, "登录时启动", r.startup ? "已开启" : "已关闭") }
          }.transition(.opacity.combined(with: .offset(y: quiet ? 0 : -6)))
        }
      }
    }
    .sensoryFeedback(.selection, trigger: route) { _, next in haptics && next != nil }
    .onChange(of: d.id) { route = nil }
    .sheet(item: $route, onDismiss: { selection = nil }) { destination in
      Group {
        if destination == .mac {
          MachineSheet(desk: d)
        } else {
          NavigationStack {
            Group {
              switch destination {
              case .signal: signalDetail
              case .screen: displayDetail
              default: chipDetail
              }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
              ToolbarItem(placement: .topBarLeading) {
                Button { route = nil } label: { Image(systemName: "arrow.left") }.accessibilityLabel("返回")
              }
            }
          }
        }
      }
      .navigationTransition(.zoom(sourceID: destination, in: zoom))
    }
  }

  private var chipDetail: some View {
    let t = d.hardware?.telemetry ?? []
    let clock = t.count == 6 ? String(format: "%02d:%02d:%02d", t[0] / 3600, t[0] / 60 % 60, t[0] % 60) : "—"
    return ScrollView {
      VStack(alignment: .leading, spacing: 0) {
        banner((d.firmware.isEmpty ? firmware : "固件 " + firmware) + "  ·  " + connection,
               clock, "运行时长   ·   " + ((d.hardware?.mode ?? -1) >= 0 ? "USB 115200" : "USB 离线"))
        HStack {
          Text("运行信息").font(.headline)
          Spacer()
          Text(china(d.stamp, d.recent ? "HH:mm:ss" : "MM-dd HH:mm:ss") + " 采样")
            .font(.footnote).foregroundStyle(.tint).monospacedDigit()
        }.padding(.top, 24).padding(.bottom, 10)
        if t.count == 6 {
          row("cpu", ice, "处理器", "\(t[4]) MHz · Rev \(t[5])")
          row("internaldrive", ice, "闪存", "\(t[3]/1_048_576) MB")
          row("memorychip", ice, "可用内存", "\(t[1]/1024) KB")
          row("gauge.with.dots.needle.33percent", ice, "最低可用内存", "\(t[2]/1024) KB")
        } else {
          Text("等待 C3 上报运行数据").font(.footnote).foregroundStyle(.secondary)
        }
        if sample.count == 6 {
          row("iphone", green, "绑定的 iPhone", sample[0] == 2 ? "已绑定" : "未绑定")
          row("antenna.radiowaves.left.and.right", green, "蓝牙扫描", scanning)
          row("dot.radiowaves.left.and.right", green, "收到广播", "\(sample[5]) 次")
          row("clock", green, "最近广播", sample[3] > 3_600_000 ? "暂无" : "\(sample[2]) dBm · 采样前 \(sample[3]) ms")
        }
        NavigationLink { signalDetail } label: { primary("查看信号变化") }.buttonStyle(Press()).padding(.top, 22)
      }.padding(20)
    }.navigationTitle("ESP32-C3")
  }

  private var signalDetail: some View {
    let label = selection.map { china($0.id, "HH:mm:ss") + "    ·    选中采样" }
      ?? (historical ? "上次信号" : "当前信号    ·    " + scanning)
    let binding = sample.count == 6 ? (sample[0] == 2 ? "已绑定 iPhone" : "未绑定 iPhone") : connection
    return ScrollView {
      VStack(alignment: .leading, spacing: 0) {
        banner(label, selection.map { "\($0.value) dBm" } ?? signalValue, "ESP32-C3   ·   " + binding)
        SignalPlot(d: d, expanded: true, journal: true, onSelect: { selection = $0 })
          .padding(.top, 16)
        SignalBreakdown(d: d, journal: true).padding(.top, 16)
        if let r = d.rules {
          let standard = r.wake && !r.quick
          Text("信号阈值").font(.headline).padding(.top, 22).padding(.bottom, 8)
          row("sun.max", Color(red: 1, green: 0.91, blue: 0.68), "亮屏",
              !r.wake ? "关闭" : r.quick ? "提前亮屏" : "\(r.level) dBm · 连续 \(r.count) 次")
          row("chair", orange, "确认回座",
              standard ? "\(max(r.near, -62)) dBm · 连续 \(max(r.hits, 3)) 次" : "\(r.near) dBm · 15 秒内 \(r.hits) 次")
          row("dot.radiowaves.left.and.right", green, "靠近", "\(r.near) dBm")
          row("figure.walk", ice, "离开", "\(r.far) dBm")
          Button { editingWake = true } label: { primary("调整亮屏条件") }
            .buttonStyle(Press()).padding(.top, 22)
            .sheet(isPresented: $editingWake) { wake() }
        }
      }.padding(20)
    }.navigationTitle("蓝牙信号").navigationBarTitleDisplayMode(.inline)
  }

  private var probeTitle: String {
    if m.pending?.target == d.id, case .probe = m.pending?.kind { return "正在探测…" }
    if m.receipt?.target == d.id, case .probe = m.receipt?.kind { return "探测完成" }
    return d.hardware?.controls.isEmpty == true ? "探测显示器" : "重新探测"
  }
  private var displayDetail: some View {
    ScrollView {
      if let h = d.hardware {
        VStack(alignment: .leading, spacing: 20) {
          VStack(spacing: 13) {
            Image(systemName: "display").font(.system(size: 48)).foregroundStyle(Color.indigo)
              .symbolEffect(.pulse, isActive: iconMotion && !quiet && m.pending?.target == d.id)
            Text(h.screen).font(.title3.weight(.semibold))
            Text(!d.lit ? "屏幕已熄灭" : h.controls.isEmpty ? "点按探测，读取 DDC/CI 硬件参数。" : h.resolution)
              .font(.footnote).opacity(0.8)
          }.foregroundStyle(ink).padding(18).frame(maxWidth: .infinity, minHeight: 190)
            .background(purple, in: RoundedRectangle(cornerRadius: 26))
          if !h.controls.isEmpty {
            Text("硬件调节").font(.headline).padding(.top, 10)
            ForEach([16, 18, 98], id: \.self) { code in
              if let value = h.controls[code], let limit = h.maxima[code], limit > 0 {
                HardwareSlider(
                  name: code == 16 ? "亮度" : code == 18 ? "对比度" : "硬件音量", actual: value, limit: limit
                ) { v in m.send(.panel(code, v), to: d.id) }
                  .tint(.indigo).disabled(blocked || !d.lit)
                  .padding(.horizontal, 16).padding(.vertical, 11)
                  .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 18))
              }
            }
          }
          Button { m.send(.probe, to: d.id) } label: { primary(probeTitle) }
            .buttonStyle(Press()).disabled(blocked || !d.lit)
            .opacity(blocked || !d.lit ? 0.6 : 1)
          if m.pending?.target == d.id {
            Text("等待 Mac 确认").font(.footnote).foregroundStyle(.secondary)
              .frame(maxWidth: .infinity)
          }
        }.padding(20)
      }
    }.navigationTitle("显示器")
      .modifier(DeskFeedback(m: m))

  }
}

extension Connected {
  var classicDevice: some View {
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
      SignalBreakdown(d: d, journal: false)
      if let h {
        VStack(spacing: 6) {
          line("macmini", d.name, "NearDesk " + h.version)
          line("power", "登录时启动", d.rules?.startup == true ? "已开启" : "已关闭")
        }.slab()
        panelControls(h)
      }
      if let v = d.vitals {
        VStack(alignment: .leading, spacing: 10) {
          Text("外设电量").font(.headline)
          PeripheralRows(desk: d, v: v, classic: true)
        }.slab()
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
  var classicSettings: some View {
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
            departureControls(r, delay: delay)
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
          returnMode(r)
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
          sensorExtras(r)
        }.slab()
          .sheet(isPresented: $editing) {
            WakeEditor(r: r) { level, count in m.send(.wakeRule(level, count), to: d.id) }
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
        reminderControls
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
          Picker("外观", selection: $appearance) {
            Text("跟随系统").tag(0)
            Text("浅色").tag(1)
            Text("深色").tag(2)
          }.labelsHidden().pickerStyle(.segmented).frame(maxWidth: 235)
        }
        stylePicker
        VStack(spacing: 4) {
          HStack {
            Label("主题色", systemImage: "paintpalette")
            Spacer()
            Text(themeNames[themeIndex]).font(.subheadline).foregroundStyle(tint)
          }
          HStack(spacing: 0) {
            ForEach(themeColors.indices, id: \.self) { i in themeChoice(i) }
          }
        }
        Divider()
        iconSwitch
        Toggle(isOn: $haptics) { Label("触感反馈", systemImage: "hand.tap") }
      }.slab()
      VStack(spacing: 0) {
        syncTransport
        Divider().padding(.leading, 31)
        ClassicAboutNearDesk(desk: d)
      }.font(.subheadline).padding(.horizontal, 16).slab(0)
    }.labelStyle(ClassicPreferenceLabel(tint: tint)).font(.subheadline).animation(
      motion, value: m.pending?.id)
  }
}
private struct ClassicPreferenceLabel: LabelStyle {
  let tint: Color
  func makeBody(configuration: Configuration) -> some View {
    HStack(spacing: 10) {
      configuration.icon.foregroundStyle(tint).frame(width: 21)
      configuration.title.font(.subheadline.weight(.medium))
    }
  }
}
private struct ClassicAboutNearDesk: View {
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
            }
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
                Text("点按工位页面的 Mac 图标查看运行状态。Mac 约每 45 秒采样，常规每 2 分钟同步。离座锁定并熄屏后每 30 分钟同步，重要变化会立即请求同步。点刷新可向 Mac 请求新快照，送达时间受 iCloud 影响。")
                Text("CPU 和网络速率取约 1 秒的采样值。上下行速率为有线与无线网卡的合计。PMU 温度是电源管理芯片传感器的平均值。系统热状态由 macOS 提供。")
              }
              DisclosureGroup("实时活动与通知") {
                Text("锁屏和灵动岛随 NearDesk 同步显示 Mac 锁定和亮屏状态，数据过期会提示刷新。")
                Text("原生通知在 App 运行并同步时触发。Bark 由 Mac 独立发送。")
              }
            }
          }.navigationTitle("关于 NearDesk").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("完成") { open = false } }
        }
      }
  }
}
