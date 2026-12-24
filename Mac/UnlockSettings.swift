import ApplicationServices
import SwiftUI

struct UnlockSettings: View {
  @Environment(\.deskTheme) private var theme
  @Environment(\.colorScheme) private var scheme
  @ObservedObject var access = ReturnAccess.shared
  @State var setup = false
  @State var confirm = false
  @State var remove = false
  @State private var editEnd = false
  @State private var editingTimes = false
  @State private var listDates = false
  @State private var editingDate = false
  private var hours: WorkHours { access.hours }
  private let weekdays = [2, 3, 4, 5, 6, 7, 1]
  private let names = ["日", "一", "二", "三", "四", "五", "六"]
  var body: some View {
    DeskPage {
      DeskCard(tone:Paper.lime) {
        Toggle(
          "回到工位自动解锁",
          isOn: Binding(
            get: { access.enabled },
            set: { v in
              if !v {
                access.setEnabled(false)
              } else if !access.configured || !AXIsProcessTrusted() {
                setup = true
              } else {
                access.setEnabled(true)
              }
            }))
        Text("只在 NearDesk 自动锁屏后尝试。手动锁屏、重启或断线后需手动解锁。").foregroundStyle(.secondary)
        if !access.note.isEmpty { Text(access.note).foregroundStyle(.secondary) }
      }
      DeskCard(tone:Paper.sky) {
        Toggle(
          "限制日期和时间 · 北京时间",
          isOn: Binding(
            get: { hours.restricted },
            set: { if $0 { access.hours.restricted = true } else { confirm = true } }))
        if hours.restricted {
          HStack {
            HStack(spacing: 12) {
              Button {
                editEnd = false
                editingTimes = true
              } label: {
                endpoint("开始", hours.start, "sunrise")
              }
              Image(systemName: "arrow.right").foregroundStyle(.secondary)
              Button {
                editEnd = true
                editingTimes = true
              } label: {
                endpoint("结束", hours.end, "sunset")
              }
            }.contentShape(Rectangle())
          }.buttonStyle(DeskPress())
            .popover(isPresented: $editingTimes) {
              TimeEditor(start: hours.start, end: hours.end, isEnd: editEnd) { start, end in
                var updated = hours
                updated.start = start
                updated.end = end
                access.hours = updated
              }
            }
          if hours.start >= hours.end { Text("时段无效，请重新选择。").foregroundStyle(.orange) }
          VStack(alignment: .leading, spacing: 9) {
            HStack {
              Text("重复日期")
              Spacer()
              DeskSegments(
                title: "重复日期", values: [false, true],
                selection: Binding(get: { hours.weekly == true }, set: { access.hours.weekly = $0 })
              ) { $0 ? "每周自选" : "法定工作日" }.frame(width: 378)
            }
            if hours.weekly == true {
              HStack {
                ForEach(weekdays, id: \.self) { i in
                  let selected = hours.selectedDays.contains(i)
                  Button {
                    var days = hours.selectedDays
                    if selected { days.remove(i) } else { days.insert(i) }
                    access.hours.weekdays = days
                  } label: {
                    Text("周" + names[i - 1]).frame(maxWidth: .infinity, minHeight: 30)
                      .foregroundStyle(selected ? Color.white : Color.primary)
                      .background(
                        selected ? theme.gradient[0] : Color.secondary.opacity(0.1),
                        in: RoundedRectangle(cornerRadius: 8))
                  }.buttonStyle(DeskPress()).accessibilityValue(selected ? "已选" : "未选")
                }
              }
              Text("只按所选星期重复，节假日和调休也按星期执行。").foregroundStyle(.secondary)
            } else {
              Text("按中国大陆放假安排，跳过节假日，包含周末补班。").foregroundStyle(.secondary)
            }
          }.padding(.vertical, 3)
          HStack {
            Label("特殊日期", systemImage: "calendar")
            Text("优先于重复日期，沿用上方时段").font(.callout).foregroundStyle(.secondary)
            Spacer()
            if let count = hours.exceptions?.count, count > 0 {
              Button("已设置 \(count) 天") { listDates = true }.popover(isPresented: $listDates) {
                ScrollView {
                  VStack(spacing: 10) {
                    ForEach((hours.exceptions ?? [:]).keys.sorted(), id: \.self) { key in
                      HStack {
                        Text(key).monospacedDigit()
                        Text(hours.exceptions?[key] == true ? "时段内允许" : "仅手动").foregroundStyle(
                          .secondary)
                        Spacer()
                        Button("恢复默认") { exception(key, nil) }
                      }
                    }
                  }.padding()
                }.frame(width: 360, height: min(290, CGFloat(count * 38 + 36)))
              }
            }
            Button("选择日期…") { editingDate = true }
              .popover(isPresented: $editingDate) {
                ExceptionEditor(hours: hours, apply: exception)
              }
          }
        } else {
          Text("所有日期和时间限制已暂停，包括特殊日期。").foregroundStyle(.orange)
        }
        TimelineView(.periodic(from: Date(), by: 15)) { c in
          LabeledContent(
            "2026–2027 年有效 · 其他年份仅手动",
            value: hours.allows(c.date) ? "当前符合计划" : "当前仅手动解锁")
        }.font(.callout).foregroundStyle(.secondary)
      }
      DeskCard(tone:Paper.peach) {
        HStack {
          Label(access.configured ? "凭据已存入本机钥匙串" : "未设置登录凭据", systemImage: "key")
          Spacer()
          if access.configured { Button("移除") { remove = true } }
          Button(access.configured ? "重新设置…" : "设置并启用…") { setup = true }
        }
        Text("手机靠近不等于本人在场。自动解锁还需要启用离开锁屏和靠近亮屏。").foregroundStyle(.secondary)
      }
    }
    .sheet(isPresented: $setup) { LocalSetup(access: access) }
    .alert("暂停日期和时间限制？", isPresented: $confirm) {
      Button("取消", role: .cancel) {}
      Button("允许全天", role: .destructive) { access.hours.restricted = false }
    } message: {
      Text("已收录年份的夜间、节假日和设为仅手动的特殊日期也可自动解锁。")
    }
    .alert("关闭自动解锁并移除本机凭据？", isPresented: $remove) {
      Button("取消", role: .cancel) {}
      Button("移除", role: .destructive) { access.forget() }
    }
  }
  private func exception(_ key: String, _ value: Bool?) {
    var items = hours.exceptions ?? [:]
    items[key] = value
    access.hours.exceptions = items
    editingDate = false
  }
  private func endpoint(_ title: String, _ n: Int, _ icon: String) -> some View {
    HStack {
      Image(systemName: icon).foregroundStyle(theme.accent(scheme))
      Text(title).foregroundStyle(.secondary)
      Spacer()
      Text(WorkHours.label(n)).font(.system(size: 21, weight: .medium, design: .rounded))
        .monospacedDigit()
      Image(systemName: "chevron.down").font(.caption).foregroundStyle(.secondary)
    }.padding(.horizontal, 14).frame(height: 46)
      .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
  }
}
struct LocalSetup: View {
  @ObservedObject var access: ReturnAccess
  @Environment(\.dismiss) var dismiss
  private var permissionName: String {
    if #available(macOS 27, *) { return "系统与App保护覆盖" }
    return "辅助功能"
  }
  @State var trusted = AXIsProcessTrusted()
  @State var value = ""
  @State var repeatValue = ""
  @State var error = ""
  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      Label("设置自动解锁", systemImage: "lock.shield").font(.title2.bold())
      Text("仅向当前 Mac 的系统登录密码框提交一次。手机被他人拿到或留在附近也可能触发解锁。").fixedSize(
        horizontal: false, vertical: true)
      if !trusted {
        Text("在系统设置的「隐私与安全 → \(permissionName)」中允许 NearDesk 控制这台 Mac。")
        HStack {
          Button("打开权限设置 ↗") {
            error = ""
            let pane =
              "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
            guard let url = URL(string: pane), NSWorkspace.shared.open(url) else {
              error = "无法直接打开，请按上方路径进入系统设置。"
              return
            }
          }.buttonStyle(.borderedProminent)
          Button("在访达中显示 NearDesk") {
            NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
          }
        }
        Text("找不到 NearDesk？点权限列表下方的「＋」添加，或从访达拖入。授权后切回此窗口。")
          .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      } else {
        SecureField("本机登录密码", text: $value)
        SecureField("再次输入", text: $repeatValue)
        Text("仅存本机钥匙串，不同步到 iCloud、GitHub 或 C3。").font(.callout).foregroundStyle(.secondary)
      }
      if !error.isEmpty { Text(error).foregroundStyle(.red) }
      HStack {
        Spacer()
        Button("取消") {
          value = ""
          repeatValue = ""
          dismiss()
        }.keyboardShortcut(.cancelAction)
        if trusted {
          Button("保存并启用") {
            guard value == repeatValue else {
              error = "两次输入不一致"
              return
            }
            let ok = access.save(value)
            value = ""
            repeatValue = ""
            if ok { dismiss() } else { error = "保存失败，请检查本机钥匙串和权限。" }
          }.disabled(value.isEmpty || repeatValue.isEmpty).buttonStyle(.borderedProminent)
        } else {
          Button("检查权限") {
            trusted = AXIsProcessTrusted()
            error = trusted ? "" : "尚未获得权限，请确认 NearDesk 旁的开关已打开。"
          }
        }
      }
    }.padding(24).frame(width: 450).onReceive(
      NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)
    ) { _ in
      trusted = AXIsProcessTrusted()
      if trusted { error = "" }
    }
  }
}

private struct TimeEditor: View {
  @Environment(\.deskTheme) private var theme
  @Environment(\.colorScheme) private var scheme
  @Environment(\.dismiss) private var dismiss
  @State var start: Int
  @State var end: Int
  @State var isEnd: Bool
  let apply: (Int, Int) -> Void
  private var n: Int { isEnd ? end : start }
  private func select(_ value: Int) {
    if isEnd { end = value } else { start = value }
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      DeskSegments(title: "时段", values: [false, true], selection: $isEnd) {
        $0 ? "结束  " + WorkHours.label(end) : "开始  " + WorkHours.label(start)
      }
      Text("小时").foregroundStyle(.secondary)
      grid(true)
      HStack {
        Text("分钟").foregroundStyle(.secondary)
        Spacer()
        Stepper(
          "精调  \(n % 60) 分",
          value: Binding(
            get: { n % 60 },
            set: { select(n / 60 * 60 + $0) }), in: 0...59
        )
        .fixedSize().monospacedDigit()
      }
      grid(false)
      Divider()
      HStack {
        if start >= end { Text("结束须晚于开始").foregroundStyle(.orange) }
        Spacer()
        Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
        Button("完成") {
          apply(start, end)
          dismiss()
        }
        .keyboardShortcut(.defaultAction).disabled(start >= end)
      }
    }.padding(18).frame(width: 332)
  }
  private func grid(_ hour: Bool) -> some View {
    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 6)) {
      ForEach(0..<(hour ? 24 : 12), id: \.self) { i in
        let value = hour ? i : i * 5
        let selected = value == (hour ? n / 60 : n % 60)
        Button {
          select(hour ? value * 60 + n % 60 : n / 60 * 60 + value)
        } label: {
          Text(String(format: "%02d", value)).monospacedDigit()
            .frame(maxWidth: .infinity, minHeight: 27)
            .foregroundStyle(selected ? Color.white : Color.primary)
            .background(
              selected ? theme.gradient[0] : Color.secondary.opacity(0.1),
              in: RoundedRectangle(cornerRadius: 6))
        }.buttonStyle(DeskPress())
      }
    }
  }
}

private struct ExceptionEditor: View {
  @Environment(\.deskTheme) private var theme
  @Environment(\.dismiss) private var dismiss
  let hours: WorkHours
  let apply: (String, Bool?) -> Void
  @State private var date = Date()
  @State private var choice: Bool?
  private let cal = WorkHours.calendar
  private var key: String { WorkHours.key(date) }
  private var first: Date { cal.dateInterval(of: .month, for: date)!.start }
  private var offset: Int { (cal.component(.weekday, from: first) + 5) % 7 }
  private func select(_ value: Date) {
    date = value
    choice = hours.exceptions?[WorkHours.key(value)]
  }
  private func arrow(_ step: Int) -> some View {
    let next = cal.date(byAdding: .month, value: step, to: date)!
    return Button {
      select(next)
    } label: {
      Image(systemName: step < 0 ? "chevron.left" : "chevron.right")
        .frame(width: 14, height: 16)
    }.accessibilityLabel(step < 0 ? "上个月" : "下个月")
      .disabled(hours.day(next) == .unknown && hours.day(date) != .unknown)
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        Text(
          "\(cal.component(.year, from: date), format: .number.grouping(.never)) 年 \(cal.component(.month, from: date)) 月"
        )
        .font(.headline).monospacedDigit()
        Spacer()
        arrow(-1)
        Button("今天") { select(Date()) }
        arrow(1)
      }
      LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 7), spacing: 6)
      {
        ForEach(["一", "二", "三", "四", "五", "六", "日"], id: \.self) { name in
          Text(name).font(.caption).foregroundStyle(.secondary).padding(.bottom, 2)
        }
        ForEach(0..<42, id: \.self) { i in
          let day = cal.date(byAdding: .day, value: i - offset, to: first)!
          cell(day)
        }
      }
      Divider()
      HStack {
        Text(key).monospacedDigit().fontWeight(.medium)
        Spacer()
        Text(
          hours.day(date) == .unknown
            ? "年份未收录" : (hours.scheduled(date) ? "当前 · 时段内允许" : "当前 · 仅手动")
        )
        .font(.callout).foregroundStyle(.secondary)
      }
      DeskSegments(title: "当天规则", values: [nil, false, true], selection: $choice) {
        switch $0 {
        case nil: return "跟随计划"
        case false?: return "仅手动"
        case true?: return "时段内允许"
        }
      }.disabled(hours.day(date) == .unknown)
      Divider()
      HStack {
        Label("已有单独设置", systemImage: "circle.fill").font(.caption).foregroundStyle(.secondary)
        Spacer()
        Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
        Button("完成") { apply(key, choice) }.keyboardShortcut(.defaultAction)
          .disabled(hours.day(date) == .unknown || choice == hours.exceptions?[key])
      }
    }.padding(18).frame(width: 332).onAppear { select(date) }
  }
  private func cell(_ day: Date) -> some View {
    let selected = cal.isDate(day, inSameDayAs: date)
    let current = cal.isDate(day, equalTo: date, toGranularity: .month)
    let marked = hours.exceptions?[WorkHours.key(day)] != nil
    let shape = RoundedRectangle(cornerRadius: 6)
    return Button {
      select(day)
    } label: {
      Text(String(cal.component(.day, from: day))).monospacedDigit()
        .frame(maxWidth: .infinity, minHeight: 29)
        .foregroundStyle(selected ? Color.white : current ? Color.primary : Color.secondary)
        .background(
          selected ? theme.gradient[0] : Color.secondary.opacity(current ? 0.1 : 0), in: shape
        )
        .overlay {
          if cal.isDateInToday(day) { shape.strokeBorder(theme.gradient[0], lineWidth: 1.5) }
        }
        .overlay(alignment: .bottom) {
          if marked {
            Circle().fill(selected ? Color.white : Color.secondary).frame(width: 4, height: 4)
              .padding(.bottom, 2)
          }
        }.contentShape(Rectangle())
    }.buttonStyle(DeskPress()).disabled(hours.day(day) == .unknown)
      .accessibilityLabel(WorkHours.key(day) + (marked ? "，已有单独设置" : ""))
      .accessibilityValue(selected ? "已选" : "未选")
  }
}
