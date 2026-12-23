import SwiftUI

struct SecurityEditor: View {
  let original: SecurityPlan
  let ready: Bool
  let disabled: Bool
  let save: (SecurityPlan) -> Void
  @State private var draft: SecurityPlan
  @State private var special = Date()
  @State private var confirm = false
  @State private var overridesExpanded = false
  @Environment(\.accessibilityReduceMotion) private var quiet
  @Environment(\.dismiss) private var dismiss
  private let zone = TimeZone(identifier: "Asia/Shanghai")!
  init(original: SecurityPlan, ready: Bool, disabled: Bool, save: @escaping (SecurityPlan) -> Void)
  {
    self.original = original
    self.ready = ready
    self.disabled = disabled
    self.save = save
    _draft = State(initialValue: original)
  }
  private var calendar: Calendar {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = zone
    return c
  }
  private func clock(_ field: WritableKeyPath<SecurityPlan, Int>) -> Binding<Date> {
    Binding {
      calendar.startOfDay(for: Date()).addingTimeInterval(Double(draft[keyPath: field]) * 60)
    } set: { date in
      draft[keyPath: field] =
        calendar.component(.hour, from: date) * 60 + calendar.component(.minute, from: date)
    }
  }
  private func apply() {
    guard canSave else { return }
    save(draft)
    dismiss()
  }
  @AppStorage("classicCards") private var classic = false
  var body: some View {
    if classic { classicForm } else { journalForm }
  }
  private var classicForm: some View {
    NavigationStack {
      Form {
        Section {
          Toggle("靠近自动解锁", systemImage: "lock.open", isOn: $draft.enabled)
          Toggle("限制解锁时段", systemImage: "clock", isOn: $draft.restricted)
        }
        if draft.restricted {
          Section("北京时间") {
            DatePicker("开始", selection: clock(\.start), displayedComponents: .hourAndMinute)
            DatePicker("结束", selection: clock(\.end), displayedComponents: .hourAndMinute)
            if draft.start >= draft.end { Text("结束时间须晚于开始时间").foregroundStyle(.red) }
            Picker("重复", selection: $draft.weekly) {
              Text("法定工作日").tag(false)
              Text("自选星期").tag(true)
            }.pickerStyle(.segmented)
            if draft.weekly {
              HStack(spacing: 3) {
                ForEach([2, 3, 4, 5, 6, 7, 1], id: \.self) { n in
                  let selected = draft.days.contains(n)
                  Button {
                    if selected {
                      draft.days.removeAll { $0 == n }
                    } else {
                      draft.days.append(n)
                      draft.days.sort()
                    }
                  } label: {
                    Text(["日", "一", "二", "三", "四", "五", "六"][n - 1])
                      .frame(maxWidth: .infinity, minHeight: 40)
                      .foregroundStyle(selected ? Color.white : Color.primary)
                      .background(
                        selected ? Color.accentColor : Color.secondary.opacity(0.1), in: Circle())
                  }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
                }
              }
              if draft.days.isEmpty { Text("请至少选择一天").foregroundStyle(.red) }
            }
          }
          Section {
            DatePicker("特殊日期", selection: $special, displayedComponents: .date)
            let key = SecurityPlan.key(special)
            if (2026...2027).contains(calendar.component(.year, from: special)) {
              Picker(
                "日期规则",
                selection: Binding(
                  get: { draft.overrides[key] }, set: { draft.overrides[key] = $0 })
              ) {
                Text("跟随计划").tag(nil as Bool?)
                Text("仅手动").tag(Optional(false))
                Text("时段内允许").tag(Optional(true))
              }.pickerStyle(.segmented)
            } else {
              Text("该年份暂无工作日数据，仅支持手动解锁。").font(.footnote)
            }
            ForEach(draft.overrides.keys.sorted(), id: \.self) { day in
              HStack {
                Text(day).monospacedDigit()
                Spacer()
                Text(draft.overrides[day] == true ? "时段内允许" : "仅手动").foregroundStyle(.secondary)
                Button(role: .destructive) {
                  draft.overrides[day] = nil
                } label: {
                  Image(systemName: "minus.circle").padding(6)
                }.buttonStyle(.borderless).accessibilityLabel("移除 " + day)
              }
            }
          }
        }
        if disabled || !ready {
          Text(!ready ? "需要 Mac 首次授权后才能保存。" : "Mac 状态有变化，请关闭后重新打开。").foregroundStyle(.secondary)
        }
      }
      .environment(\.timeZone, zone).environment(\.locale, Locale(identifier: "zh_CN"))
      .navigationTitle("解锁设置").navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
        ToolbarItem(placement: .confirmationAction) {
          Button {
            if original.restricted && !draft.restricted { confirm = true } else { apply() }
          } label: {
            HStack(spacing: 4) {
              Image(systemName: "faceid")
              Text("保存")
            }
          }
          .disabled(!canSave)
        }
      }
      .alert("允许全天解锁？", isPresented: $confirm) {
        Button("取消", role: .cancel) {}
        Button("继续验证", role: .destructive) { apply() }
      } message: {
        Text("休息日和下班后也可能触发解锁。")
      }
    }
  }
  private var journalForm: some View {
    VStack(alignment: .leading, spacing: 0) {
      Group {
        Toggle("靠近自动解锁", systemImage: "lock.open", isOn: $draft.enabled).settingRow(.green)
        Toggle("限制解锁时段", systemImage: "clock", isOn: $draft.restricted).settingRow(.sun)
        if draft.restricted {
          HStack {
            Text("解锁时段").font(.headline)
            Spacer()
            Text("北京时间").font(.footnote).foregroundStyle(.secondary)
          }.padding(.top, 32).padding(.bottom, 10)
          VStack(spacing: 0) {
            HStack {
              Label("重复", systemImage: "calendar")
              Spacer()
              Picker("重复", selection: $draft.weekly) {
                Text("法定工作日").tag(false)
                Text("自选星期").tag(true)
              }.labelsHidden().pickerStyle(.menu)
            }.settingRow(.lilac)
            if draft.weekly {
              HStack(spacing: 3) {
                ForEach([2, 3, 4, 5, 6, 7, 1], id: \.self) { n in
                  let selected = draft.days.contains(n)
                  Button {
                    if selected {
                      draft.days.removeAll { $0 == n }
                    } else {
                      draft.days.append(n)
                      draft.days.sort()
                    }
                  } label: {
                    Text(["日", "一", "二", "三", "四", "五", "六"][n - 1])
                      .frame(maxWidth: .infinity, minHeight: 40)
                      .foregroundStyle(selected ? Color.white : Color.primary)
                      .background(
                        selected ? Color.accentColor : Color.secondary.opacity(0.1), in: Circle())
                  }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
                }
              }
              if draft.days.isEmpty { Text("请至少选择一天").foregroundStyle(.red) }
            }
            ViewThatFits(in: .horizontal) {
              HStack {
                Label("允许时段", systemImage: "clock").fixedSize()
                Spacer()
                timeFields
              }
              VStack(alignment: .leading) {
                Label("允许时段", systemImage: "clock")
                timeFields
              }.padding(.vertical, 10)
            }.settingRow(.sky)
            if draft.start >= draft.end { Text("结束时间须晚于开始时间").foregroundStyle(.red) }
          }
          DisclosureGroup(isExpanded: $overridesExpanded) {
            DatePicker("选择日期", selection: $special, displayedComponents: .date).padding(.vertical, 8)
            let key = SecurityPlan.key(special)
            if (2026...2027).contains(calendar.component(.year, from: special)) {
              Picker(
                "日期规则",
                selection: Binding(
                  get: { draft.overrides[key] }, set: { draft.overrides[key] = $0 })
              ) {
                Text("跟随计划").tag(nil as Bool?)
                Text("仅手动").tag(Optional(false))
                Text("时段内允许").tag(Optional(true))
              }.pickerStyle(.segmented)
            } else {
              Text("该年份暂无工作日数据，仅支持手动解锁。").font(.footnote)
            }
            ForEach(draft.overrides.keys.sorted(), id: \.self) { day in
              HStack {
                Text(day).monospacedDigit()
                Spacer()
                Text(draft.overrides[day] == true ? "时段内允许" : "仅手动").foregroundStyle(.secondary)
                Button(role: .destructive) {
                  draft.overrides[day] = nil
                } label: {
                  Image(systemName: "minus.circle").padding(6)
                }.buttonStyle(.borderless).accessibilityLabel("移除 " + day)
              }
            }
          } label: {
            HStack {
              Label("特殊日期", systemImage: "calendar.badge.clock")
              Spacer()
              Text(draft.overrides.isEmpty ? "无" : "\(draft.overrides.count) 天").foregroundStyle(.secondary)
            }.frame(minHeight: 60)
          }.settingRow(.peach)
        }
        if disabled || !ready {
          Text(!ready ? "需要 Mac 首次授权后才能保存。" : "Mac 状态有变化，请关闭后重新打开。").foregroundStyle(.secondary)
        }
      }
      .environment(\.timeZone, zone).environment(\.locale, Locale(identifier: "zh_CN"))
      Button {
        if original.restricted && !draft.restricted { confirm = true } else { apply() }
      } label: {
        Text("使用 Face ID 保存").frame(maxWidth: .infinity, minHeight: 54)
          .foregroundStyle(.white)
          .background(SettingHue.deep, in: Capsule())
      }
      .buttonStyle(Press()).opacity(canSave ? 1 : 0.48).disabled(!canSave).padding(.top, 32)
      .alert("允许全天解锁？", isPresented: $confirm) {
        Button("取消", role: .cancel) {}
        Button("继续验证", role: .destructive) { apply() }
      } message: {
        Text("休息日和下班后也可能触发解锁。")
      }
    }.animation(quiet ? nil : .snappy(duration: 0.25), value: draft.restricted)
      .animation(quiet ? nil : .snappy(duration: 0.25), value: draft.weekly)
  }
  private var canSave: Bool {
    ready && !disabled && draft.revision == original.revision && draft != original && draft.valid
  }
  private var timeFields: some View {
    HStack(spacing: 4) {
      DatePicker("开始", selection: clock(\.start), displayedComponents: .hourAndMinute).labelsHidden()
      Text("–")
      DatePicker("结束", selection: clock(\.end), displayedComponents: .hourAndMinute).labelsHidden()
    }.fixedSize()
  }
}
