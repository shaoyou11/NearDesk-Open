import CryptoKit
import SwiftUI

enum Paper {
  static func color(_ light: Int, _ dark: Int) -> Color {
    Color(
      nsColor: NSColor(name: nil) { appearance in
        let hex = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
        return NSColor(
          srgbRed: CGFloat(hex >> 16) / 255, green: CGFloat((hex >> 8) & 255) / 255,
          blue: CGFloat(hex & 255) / 255, alpha: 1)
      })
  }
  static let ink = color(0x142E26, 0xE7F4EF)
  static let base = color(0xFFFFFF, 0x171D1B)
  static let soft = color(0xF4F7F6, 0x242E2A)
  static let green = color(0x176E50, 0xB1EFCF)
  static let selected = color(0xD6F4C1, 0x254533)
  static let lime = color(0xC5EEA8, 0x254533)
  static let peach = color(0xFFD2B4, 0x50372B)
  static let sky = color(0xC4E4FF, 0x203D55)
  static let violet = color(0xE4DAFF, 0x37314C)
}

extension Preferences {
  var machine: String {
    #if DESK_LINK
      MacRelay.shared.machineName
    #else
      Host.current().localizedName ?? "Mac"
    #endif
  }
}

struct StylePicker: View {
  let machine: String
  @Binding var journal: Bool
  var body: some View {
    HStack(spacing: 14) {
      ForEach([true, false], id: \.self) { colored in
        Button {
          journal = colored
        } label: {
          VStack(spacing: 8) {
            HStack {
              Text(colored ? "彩色手账" : "经典卡片").font(.headline)
              Spacer()
              Image(systemName: colored == journal ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(colored == journal ? Paper.green : .secondary)
            }
            HStack {
              VStack(alignment: .leading, spacing: 3) {
                Text(machine).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                Text("2:30").font(.system(size: 25, weight: .medium))
              }
              Spacer()
              if colored {
                Image("JournalMac").resizable().scaledToFit().frame(width: 78)
              } else {
                Image(systemName: "desktopcomputer").font(.largeTitle).foregroundStyle(Paper.green)
              }
            }.padding(.horizontal, 16).frame(height: 64)
              .background(colored ? Paper.lime : Paper.base, in: RoundedRectangle(cornerRadius: 12))
          }.padding(15).background(
            colored && journal ? Paper.lime.opacity(0.32) : Paper.soft,
            in: RoundedRectangle(cornerRadius: 17)
          )
          .overlay(
            RoundedRectangle(cornerRadius: 17).stroke(
              Paper.green, lineWidth: colored == journal ? 1.5 : 0))
        }.buttonStyle(DeskPress()).accessibilityLabel(colored ? "彩色手账" : "经典卡片")
          .accessibilityValue(colored == journal ? "已选" : "未选")
      }
    }
  }
}

struct DeskHero: View {
  @ObservedObject var p: Preferences
  let day: DeskDay
  var compact = false
  @State private var info = false
  var body: some View {
    let start = day.current
    let minutes = Int((start.map { day.end.timeIntervalSince($0) } ?? day.total) / 60)
    HStack(spacing: 6) {
      VStack(alignment: .leading, spacing: 6) {
        HStack {
          Text(p.machine).font(.system(size: compact ? 14 : 17, weight: .semibold)).lineLimit(1)
          if !compact {
            Text(p.state).font(.callout).padding(.horizontal, 10).padding(.vertical, 4)
              .background(Paper.base.opacity(0.42), in: Capsule())
          }
        }
        Text(String(format: "%d:%02d", minutes / 60, minutes % 60))
          .font(.system(size: compact ? 34 : 46, weight: .medium)).monospacedDigit()
          .contentTransition(.numericText())
        Text(
          start.map { "连续在座 · " + AttendanceCard.clock.string(from: $0) + " 起" } ?? "今日累计 · "
            + p.state
        )
        .foregroundStyle(Paper.green).lineLimit(1)
        if !compact {
          let dim = CGDisplayIsAsleep(CGMainDisplayID()) != 0
          let secure = locked()
          HStack(spacing: 20) {
            Label(dim ? "已熄屏" : "已亮屏", systemImage: dim ? "moon" : "sun.max")
            Label(secure ? "已锁定" : "未锁定", systemImage: secure ? "lock" : "lock.open")
            Label(p.mode < 0 ? "C3 离线" : "C3 在线", systemImage: "cpu")
          }.padding(.top, 4)
        }
      }
      Spacer(minLength: 0)
      if compact {
        artwork
      } else {
        Button {
          info = true
        } label: {
          VStack(spacing: 2) {
            artwork
            HStack {
              Text("运行状态")
              Image(systemName: "chevron.right")
            }.font(.callout)
              .padding(.horizontal, 12).padding(.vertical, 4).background(
                Paper.base.opacity(0.5), in: Capsule())
          }.frame(width: 216)
        }.buttonStyle(DeskPress()).popover(isPresented: $info) { MachineStatus(p: p) }
      }
    }.padding(.horizontal, compact ? 14 : 22).frame(height: compact ? 124 : 170)
      .background(Paper.lime, in: RoundedRectangle(cornerRadius: 21))
  }
  @ViewBuilder var artwork: some View {
    if p.machine.contains("mini") {
      Image("JournalMac").resizable().scaledToFit().frame(height: compact ? 88 : 120)
    } else {
      Image(systemName: "desktopcomputer").font(.system(size: compact ? 46 : 70)).frame(
        height: compact ? 88 : 120)
    }
  }
}

struct MachineStatus: View {
  let p: Preferences
  var body: some View {
    TimelineView(.periodic(from: .now, by: 5)) { _ in
      let system = ProcessInfo.processInfo
      VStack(alignment: .leading, spacing: 12) {
        Text(p.machine).font(.title2.bold())
        Text(system.operatingSystemVersionString).foregroundStyle(.secondary)
        Divider()
        LabeledContent("处理器", value: "\(system.activeProcessorCount) 核")
        LabeledContent("内存", value: "\(system.physicalMemory >> 30) GB")
        LabeledContent("开机时长", value: DeskDay.duration(system.systemUptime))
        #if DESK_LINK
          if let v = MacRelay.shared.localVitals {
            Divider()
            if let cpu = v.cpu { LabeledContent("CPU", value: String(format: "%.0f%%", cpu)) }
            if let gpu = v.gpu { LabeledContent("GPU", value: String(format: "%.0f%%", gpu)) }
            if let temp = v.pmu { LabeledContent("PMU 温度", value: String(format: "%.1f °C", temp)) }
            if let free = v.available {
              LabeledContent(
                "磁盘可用", value: ByteCountFormatter.string(fromByteCount: free, countStyle: .file))
            }
            forEachBattery(v)
            Text("采样于 " + AttendanceCard.clock.string(from: v.sampled)).foregroundStyle(.secondary)
          }
        #endif
      }.monospacedDigit().frame(width: 290).padding(20)
    }
  }
  private func forEachBattery(_ v: MacVitals) -> some View {
    ForEach(v.batteries ?? []) { b in
      if let level = b.percent {
        LabeledContent(
          b.model ?? (b.isKeyboard ? "键盘" : "鼠标"),
          value: "\(level)% · " + AttendanceCard.clock.string(from: b.sampled))
      }
    }
  }
}

extension Notification.Name {
  static let deskGeneral = Notification.Name("NearDesk.ShowGeneral")
}

struct MenuOverview: View {
  enum Target { case general, history, quit, pair }
  @ObservedObject var p: Preferences
  let action: (Target) -> Void

  private func line<T: View>(_ icon: String, _ label: String, @ViewBuilder end: () -> T)
    -> some View
  {
    HStack(spacing: 12) {
      Image(systemName: icon).font(.system(size: 16, weight: .medium)).foregroundStyle(Paper.green)
        .frame(width: 22, height: 22)
      Text(label).font(.system(size: 14, weight: .medium))
      Spacer()
      end()
    }.padding(.horizontal, 10).frame(height: 40).contentShape(Rectangle())
  }
  var body: some View {
    TimelineView(.periodic(from: .now, by: 1)) { _ in
      let day = DeskDay(p.attendanceSnapshot())
      VStack(spacing: 0) {
        HStack {
          Text("NearDesk").font(.system(size: 19, weight: .semibold))
          Spacer()
          Button {
            action(.general)
          } label: {
            Image(systemName: "gearshape").font(.system(size: 18, weight: .medium)).frame(
              width: 28, height: 28)
          }.accessibilityLabel("通用设置")
        }.padding(.horizontal, 5).frame(height: 42)
        DeskHero(p: p, day: day, compact: true).padding(.vertical, 9)
        HStack {
          VStack(alignment: .leading, spacing: 3) {
            Text("今日累计").foregroundStyle(.secondary).font(.system(size: 12))
            Text(DeskDay.duration(day.total)).font(.system(size: 16, weight: .medium))
          }
          Spacer()
          Text("离开 \(day.spans.filter { !$0.seated }.count) 次")
        }.padding(.horizontal, 14).frame(height: 66).background(
          Paper.soft, in: RoundedRectangle(cornerRadius: 13)
        )
        .padding(.bottom, 8)
        line("dot.radiowaves.left.and.right", "蓝牙信号") {
          Text(
            p.mode < 0
              ? "C3 离线"
              : p.detail.components(separatedBy: " · ").first!.replacingOccurrences(
                of: "信号 ", with: "")
          )
          .foregroundStyle(.secondary).monospacedDigit().help(p.detail)
        }
        line("desktopcomputer", "工位感知") {
          Toggle("工位感知", isOn: $p.options.enabled).labelsHidden().toggleStyle(.switch).tint(
            Paper.green)
        }
        line("pause.circle", "临时暂停") {
          Menu {
            ForEach([15, 30, 60], id: \.self) { minutes in
              Button("\(minutes) 分钟") { p.pauseFor(minutes) }
            }
            if p.pauseUntil != nil {
              Divider()
              Button("立即恢复") { p.pauseFor(0) }
            }
          } label: {
            if let until = p.pauseUntil {
              Text("至 " + AttendanceCard.clock.string(from: until)).monospacedDigit()
            } else {
              Text("选择时长")
            }
          }.fixedSize().disabled(!p.options.enabled && p.pauseUntil == nil)
        }
        if p.mode == 0 {
          Button {
            action(.pair)
          } label: {
            line("iphone", "开启 3 分钟配对") { Image(systemName: "chevron.right") }
          }
        }
        Button {
          action(.history)
        } label: {
          line("clock.arrow.circlepath", "运行记录") { Image(systemName: "chevron.right") }
        }
        Divider().padding(.horizontal, 8)
        Button {
          action(.quit)
        } label: {
          line("power", "退出 NearDesk") { EmptyView() }
        }
      }.buttonStyle(.plain).foregroundStyle(Paper.ink).padding(13).frame(width: 326).background(
        Paper.base)
    }
  }
}

private struct JournalTrack: View {
  let day: DeskDay
  var body: some View {
    let duration = max(1, day.end.timeIntervalSince(day.start))
    VStack(spacing: 14) {
      GeometryReader { g in
        ZStack(alignment: .leading) {
          Capsule().fill(Paper.ink.opacity(0.10))
          ForEach(day.spans.filter(\.seated)) { span in
            Capsule().fill(Paper.green).frame(
              width: g.size.width * span.end.timeIntervalSince(span.start) / duration
            )
            .offset(x: g.size.width * span.start.timeIntervalSince(day.start) / duration)
          }
        }
      }.frame(height: 11)
      HStack {
        ForEach(0..<5, id: \.self) { i in
          if i > 0 { Spacer() }
          let tick = day.start.addingTimeInterval(duration * Double(i) / 4)
          Text(
            i == 4 && SecurityPlan.key(tick) != SecurityPlan.key(day.start)
              ? "24:00" : AttendanceCard.clock.string(from: tick))
        }
      }.font(.system(size: 12)).monospacedDigit().foregroundStyle(.secondary).padding(.top, -6)
    }
  }
}

struct JournalHome: View {
  @ObservedObject var p: Preferences
  @Binding var tab: Int
  @State private var details = false
  @State private var signal = false
  private static let clock: DateFormatter = {
    let f = DateFormatter()
    f.timeZone = TimeZone(identifier: "Asia/Shanghai")
    f.dateFormat = "HH:mm:ss"
    return f
  }()
  var body: some View {
    TimelineView(.everyMinute) { _ in
      let day = DeskDay(p.attendanceSnapshot())
      VStack(alignment: .leading, spacing: 14) {
        DeskHero(p: p, day: day)
        HStack(spacing: 16) {
          Button {
            details = true
          } label: {
            VStack(alignment: .leading, spacing: 9) {
              Text("今日在座").font(.headline)
              Text(DeskDay.duration(day.total)).font(.system(size: 22, weight: .medium))
              Text("离开 \(day.spans.filter { !$0.seated }.count) 次").foregroundStyle(.secondary)
              Spacer()
              Text("查看明细  ›").foregroundStyle(Paper.green)
            }.padding(18).frame(maxWidth: .infinity, alignment: .leading)
              .overlay(alignment: .trailing) {
                Image("JournalChair").resizable().scaledToFit().frame(width: 116).padding(
                  .trailing, 12)
              }
              .background(Paper.peach, in: RoundedRectangle(cornerRadius: 20))
          }.buttonStyle(DeskPress()).popover(isPresented: $details) { DayDetails(day: day) }
          Button {
            signal = true
          } label: {
            VStack(spacing: 6) {
              HStack {
                Text("蓝牙信号").font(.headline)
                Spacer()
                Text(p.detail.components(separatedBy: " · ").first ?? p.detail).help(p.detail).font(.callout).monospacedDigit().lineLimit(1)
              }
              if p.points.isEmpty {
                Label("等待蓝牙采样", systemImage: "waveform").foregroundStyle(.secondary).frame(
                  height: 80)
              } else {
                SignalStrip(points: p.points, near: p.options.near, far: p.options.far).frame(
                  height: 80)
              }
              HStack {
                Text("最近 60 秒")
                Spacer()
                Text("靠近 \(p.options.near)   离开 \(p.options.far)")
              }.font(.caption)
            }.padding(.horizontal, 16).frame(maxWidth: .infinity, maxHeight: .infinity)
              .background(Paper.sky, in: RoundedRectangle(cornerRadius: 20))
          }.buttonStyle(DeskPress()).popover(isPresented: $signal) {
            VStack {
              Text(p.detail)
              SignalStrip(points: p.points, near: p.options.near, far: p.options.far).frame(
                width: 460, height: 160)
              Button("信号校准") {
                signal = false
                tab = 2
              }
            }.padding()
          }
        }.frame(height: 152)
        VStack(spacing: 10) {
          HStack {
            Text("今日轨迹").font(.headline)
            Spacer()
            if let last = day.spans.last(where: { !$0.seated }) {
              Text("上次离开 " + AttendanceCard.clock.string(from: last.start) + " – "
                + (last.end == day.end ? "现在" : AttendanceCard.clock.string(from: last.end)))
                .foregroundStyle(.secondary).monospacedDigit()
            }
          }
          JournalTrack(day: day)
        }.padding(.horizontal, 16).padding(.vertical, 12)
          .background(Paper.soft, in: RoundedRectangle(cornerRadius: 18))
        HStack {
          Text("最近事件").font(.headline)
          Spacer()
          Button("全部记录  ›") { tab = 5 }.buttonStyle(.plain).foregroundStyle(Paper.green)
        }
        HStack(spacing: 14) {
          ForEach(p.entries.prefix(2)) { e in
            HStack {
              Image(systemName: EventKind(e.text).symbol).foregroundStyle(Paper.green)
              Text(e.text).lineLimit(1).help(e.text)
              Spacer()
              Text(e.date, formatter: Self.clock).monospacedDigit().foregroundStyle(.secondary)
            }.padding(12).frame(maxWidth: .infinity).background(
              Paper.soft, in: RoundedRectangle(cornerRadius: 13))
          }
          if p.entries.isEmpty { Text("暂无记录").foregroundStyle(.secondary) }
        }
      }
    }
  }
}

enum EventKind: String, CaseIterable {
  case all = "全部"
  case seat = "进出"
  case lock = "锁屏"
  case screen = "屏幕"
  case system = "系统"
  init(_ text: String) {
    if text.contains("在座") || text.contains("回到工位") || text.contains("确认离开") {
      self = .seat
    } else if text.contains("锁") {
      self = .lock
    } else if text.contains("屏") || text.contains("显示器") {
      self = .screen
    } else {
      self = .system
    }
  }
  var symbol: String {
    switch self {
    case .seat: return "figure.walk"
    case .lock: return "lock"
    case .screen: return "sun.max"
    default: return "gearshape"
    }
  }
  var color: Color {
    switch self {
    case .seat: return Paper.sky
    case .lock: return Paper.lime
    case .screen: return Paper.peach
    default: return Paper.violet
    }
  }
}

struct WeekPicker: View {
  @Binding var date: Date?
  let entries: [Entry]
  private var calendar: Calendar {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(identifier: "Asia/Shanghai")!
    cal.firstWeekday = 2
    return cal
  }
  var body: some View {
    let focus = date ?? Date()
    let first = calendar.dateInterval(of: .weekOfYear, for: focus)!.start
    let marks = Set(entries.map { SecurityPlan.key($0.date) })
    HStack {
      Button {
        date = focus.addingTimeInterval(-604800)
      } label: {
        Image(systemName: "chevron.left")
      }
      .accessibilityLabel("上一周")
      ForEach(0..<7, id: \.self) { i in
        let d = first.addingTimeInterval(Double(i) * 86400)
        let selected = calendar.isDate(focus, inSameDayAs: d)
        Button {
          date = d
        } label: {
          VStack(spacing: 1) {
            Text(["一", "二", "三", "四", "五", "六", "日"][i]).font(.caption)
            Text(String(calendar.component(.day, from: d))).font(
              .system(size: 19, weight: .semibold))
            Circle().fill(selected ? Paper.lime : Paper.green).frame(width: 5, height: 5).opacity(
              marks.contains(SecurityPlan.key(d)) ? 1 : 0)
          }.padding(.vertical, 6).frame(maxWidth: .infinity)
            .foregroundStyle(selected ? Paper.base : Paper.ink)
            .background(selected ? Paper.green : Paper.base, in: RoundedRectangle(cornerRadius: 12))
        }.buttonStyle(DeskPress()).disabled(d > Date()).accessibilityLabel(SecurityPlan.key(d))
      }
      Button {
        date = min(Date(), focus.addingTimeInterval(604800))
      } label: {
        Image(systemName: "chevron.right")
      }
      .disabled(first.addingTimeInterval(604800) > Date()).accessibilityLabel("下一周")
    }.buttonStyle(.plain).padding(12).background(Paper.soft, in: RoundedRectangle(cornerRadius: 16))
  }
}

struct JournalRecords: View {
  @ObservedObject var p: Preferences
  @Binding var date: Date?
  @Binding var filter: EventKind
  @State private var picker = false
  @State private var details = false
  static func format(_ format: String) -> DateFormatter {
    let f = DateFormatter()
    f.timeZone = TimeZone(identifier: "Asia/Shanghai")
    f.dateFormat = format
    return f
  }
  static let month = format("yyyy 年 M 月")
  static let day = format("M 月 d 日")
  static let clock = format("HH:mm:ss")
  static let full = format("MM-dd HH:mm:ss")
  var calendar: some View {
    VStack(spacing: 0) {
      HStack(spacing: 14) {
        Button {
          picker.toggle()
        } label: {
          HStack {
            Text(date ?? Date(), formatter: Self.month).font(.system(size: 17, weight: .semibold))
            Image(systemName: "chevron.down")
          }
        }.popover(isPresented: $picker) {
          VStack {
            DatePicker(
              "查看日期",
              selection: Binding(
                get: { date ?? Date() },
                set: {
                  date = $0
                  picker = false
                }), in: ...Date(), displayedComponents: .date
            )
            .datePickerStyle(.graphical).environment(\.locale, Locale(identifier: "zh_CN"))
            .environment(\.timeZone, TimeZone(identifier: "Asia/Shanghai")!)
            Button("全部日期") {
              date = nil
              picker = false
            }.buttonStyle(.bordered)
          }.padding()
        }
        Text("北京时间").foregroundStyle(.secondary)
        Spacer()
        Button("今天") { date = Date() }.foregroundStyle(Paper.green).padding(.horizontal, 15).frame(
          height: 28
        ).background(Paper.base, in: Capsule())
      }.padding(.horizontal, 17).padding(.top, 10)
      WeekPicker(date: $date, entries: p.entries)
    }.buttonStyle(.plain).background(Paper.soft, in: RoundedRectangle(cornerRadius: 18))
  }
  func summary(_ day: DeskDay) -> some View {
    let away = day.spans.filter { !$0.seated }
    let elapsed = away.reduce(0.0) { $0 + $1.end.timeIntervalSince($1.start) }
    return VStack(spacing: 14) {
      HStack(alignment: .center, spacing: 24) {
        VStack(alignment: .leading, spacing: 3) {
          Text("累计在座").font(.system(size: 14, weight: .medium))
          Text(DeskDay.duration(day.total)).font(.system(size: 23, weight: .medium))
            .monospacedDigit()
        }
        Text("离开 \(away.count) 次    ·    共 " + DeskDay.duration(elapsed)).foregroundStyle(
          Paper.green)
        Spacer()
        Button("分段明细  ›") { details = true }.buttonStyle(.plain).foregroundStyle(Paper.green)
          .padding(.horizontal, 16).frame(height: 32).background(Paper.base, in: Capsule())
          .popover(isPresented: $details) { DayDetails(day: day) }
      }
      JournalTrack(day: day)
    }.padding(.horizontal, 20).padding(.vertical, 15).background(
      Paper.color(0xEAF9DF, 0x254533), in: RoundedRectangle(cornerRadius: 18))
  }
  func row(_ entry: Entry) -> some View {
    let kind = EventKind(entry.text)
    let unlocked = entry.text.contains("解除锁定") || entry.text.contains("解锁")
    let away = entry.text.contains("离开")
    let dim = entry.text.contains("关闭") || entry.text.contains("熄")
    let pair: (String, Color) =
      switch kind {
      case .lock: unlocked ? ("lock.open", Paper.lime) : ("lock", Paper.violet)
      case .seat: away ? ("figure.walk", Paper.peach) : ("dot.radiowaves.left.and.right", Paper.sky)
      case .screen: dim ? ("moon", Paper.sky) : ("sun.max", Paper.peach)
      default: (kind.symbol, kind.color)
      }
    let names = [
      "已确认系统锁屏": "Mac 已锁定", "已确认系统解除锁定": "Mac 已解锁", "系统报告显示器开启": "屏幕亮起", "系统报告显示器已关闭": "屏幕熄灭",
      "确认离开": "离开工位",
    ]
    return HStack(spacing: 14) {
      Image(systemName: pair.0).font(.system(size: 16, weight: .medium)).frame(
        width: 33, height: 33
      ).background(pair.1, in: RoundedRectangle(cornerRadius: 11))
      HStack {
        Text(names[entry.text] ?? entry.text).help(entry.text)
        TimingBadge(entry: entry)
        Spacer()
        Text(entry.date, formatter: date == nil ? Self.full : Self.clock).monospacedDigit()
          .foregroundStyle(.secondary).help(SettingsView.format.string(from: entry.date))
      }.frame(minHeight: 46).overlay(alignment: .bottom) { Rectangle().fill(Paper.ink.opacity(0.09)).frame(height: 1) }
    }.font(.system(size: 14, weight: .medium))
  }
  var body: some View {
    let key = date.map(SecurityPlan.key)
    let entries = p.entries.filter {
      (key == nil || SecurityPlan.key($0.date) == key)
        && (filter == .all || EventKind($0.text) == filter)
    }
    return VStack(spacing: 14) {
      calendar
      if let date {
        TimelineView(.everyMinute) { _ in summary(DeskDay(p.attendanceSnapshot(), on: date)) }
      }
      HStack(spacing: 10) {
        ForEach(EventKind.allCases, id: \.self) { kind in
          Button {
            filter = kind
          } label: {
            Text(kind.rawValue).frame(width: 66, height: 30).foregroundStyle(
              kind == filter ? Paper.green : Paper.ink.opacity(0.68)
            )
            .background(kind == filter ? Paper.selected : Paper.soft, in: Capsule())
          }.buttonStyle(DeskPress())
        }
        Spacer()
        Text(date.map { Self.day.string(from: $0) } ?? "全部日期").foregroundStyle(.secondary)
      }.font(.system(size: 14, weight: .medium))
      ScrollView {
        LazyVStack(spacing: 0) {
          ForEach(entries) { row($0) }
          if entries.isEmpty { Text("暂无符合条件的记录").foregroundStyle(.secondary).padding() }
        }
      }.frame(maxHeight: .infinity)
    }.padding(.horizontal, 27).padding(.top, 16).padding(.bottom, 12)
  }
}

struct MacRelease: Decodable {
  struct Asset: Decodable {
    let id: Int
    let name: String
    let digest: String?
  }
  let tag_name: String
  let draft, prerelease: Bool
  let assets: [Asset]

  static var privateRepo: String? {
    Bundle.main.object(forInfoDictionaryKey: "PrivateMacRepository") as? String
  }
  static var linked: Bool { privateRepo != nil }
  static var repo: String { privateRepo ?? "shaoyou11/NearDesk-Open" }
  static var current: String {
    Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
  }
  var version: String { String(tag_name.dropFirst("mac-v".count)) }

  static func numbers(_ version: String) -> [Int]? {
    let parts = version.split(separator: ".", omittingEmptySubsequences: false)
    let values = parts.compactMap { Int($0) }
    guard parts.count == 3, values.count == 3, values.allSatisfy({ $0 >= 0 }),
      values.map(String.init).joined(separator: ".") == version
    else { return nil }
    return values
  }
  func newer(than current: String) -> Bool {
    guard !draft, !prerelease, tag_name.hasPrefix("mac-v"),
      let local = Self.numbers(current), let remote = Self.numbers(version)
    else { return false }
    return local.lexicographicallyPrecedes(remote)
  }
  var package: Asset? {
    assets.first {
      $0.name == "NearDesk-\(version)-macOS.zip" && $0.digest?.hasPrefix("sha256:") == true
    }
  }
  static func fetch(_ path: String, binary: Bool = false) async throws -> Data {
    let route = "repos/\(repo)/releases" + path
    let accept = binary ? "application/octet-stream" : "application/vnd.github+json"
    if linked {
      // Let the installed GitHub CLI handle private repository authentication.
      return try await Task.detached(priority: .utility) {
        let job = Process()
        guard
          let cli = ["/opt/homebrew/bin/gh", "/usr/local/bin/gh"].first(
            where: FileManager.default.isExecutableFile(atPath:))
        else { throw URLError(.userAuthenticationRequired) }
        job.executableURL = URL(fileURLWithPath: cli)
        job.arguments = ["api", "--hostname", "github.com", "-H", "Accept: " + accept, route]
        job.environment = [
          "HOME": NSHomeDirectory(), "PATH": "/usr/bin:/bin:/opt/homebrew/bin:/usr/local/bin",
          "GH_PROMPT_DISABLED": "1",
        ]
        job.currentDirectoryURL = URL(fileURLWithPath: NSHomeDirectory())
        let pipe = Pipe()
        job.standardOutput = pipe
        job.standardError = FileHandle.nullDevice
        job.standardInput = FileHandle.nullDevice
        try job.run()
        DispatchQueue.global().asyncAfter(deadline: .now() + 60) {
          if job.isRunning { job.terminate() }
        }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        job.waitUntilExit()
        guard job.terminationStatus == 0 else { throw URLError(.cannotLoadFromNetwork) }
        return data
      }.value
    }
    var request = URLRequest(
      url: URL(string: "https://api.github.com/" + route)!,
      cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 40)
    request.setValue(accept, forHTTPHeaderField: "Accept")
    let (data, response) = try await URLSession.shared.data(for: request)
    guard (response as? HTTPURLResponse)?.statusCode == 200 else {
      throw URLError(.badServerResponse)
    }
    return data
  }
  static func latest() async throws -> MacRelease {
    let releases = try JSONDecoder().decode(
      [MacRelease].self, from: try await fetch("?per_page=30"))
    guard
      let item = releases.filter({ $0.newer(than: "0.0.0") }).max(by: { $1.newer(than: $0.version) }
      )
    else { throw URLError(.resourceUnavailable) }
    return item
  }
  func download() async throws -> URL {
    guard newer(than: Self.current), let asset = package,
          let signature = assets.first(where: { $0.name == asset.name + ".sig" })
    else { throw URLError(.badServerResponse) }
    let data = try await Self.fetch("/assets/\(asset.id)", binary: true)
    let signed = try await Self.fetch("/assets/\(signature.id)", binary: true)
    return try await Task.detached(priority: .utility) {
      try prepare(data, signature: signed, installed: Bundle.main.bundleURL)
    }.value
  }

  func prepare(_ data: Data, signature: Data, installed: URL) throws -> URL {
    let fm = FileManager.default
    let hash = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    let key = try Curve25519.Signing.PublicKey(rawRepresentation: Data(base64Encoded: "uuUwHnrzaKCFUK4KcUiwTGfWbqLp1UUl1Dz9/ROix6I=")!)
    guard package?.digest == "sha256:" + hash, key.isValidSignature(signature, for: data),
          installed.pathExtension == "app", let old = Bundle(url: installed),
          let local = old.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
          newer(than: local), fm.isWritableFile(atPath: installed.deletingLastPathComponent().path)
    else { throw URLError(.cannotDecodeRawData) }
    let dir = installed.deletingLastPathComponent().appendingPathComponent(".NearDesk-" + UUID().uuidString)
    try fm.createDirectory(at: dir, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
    let zip = dir.appendingPathComponent("update.zip")
    try data.write(to: zip, options: .withoutOverwriting)
    defer { try? fm.removeItem(at: zip) }
    func check(_ path: String, _ args: [String]) throws {
      let job = Process()
      job.executableURL = URL(fileURLWithPath: path)
      job.arguments = args
      job.standardOutput = FileHandle.nullDevice
      job.standardError = FileHandle.nullDevice
      try job.run()
      job.waitUntilExit()
      guard job.terminationStatus == 0 else { throw URLError(.cannotDecodeContentData) }
    }
    try check("/usr/bin/ditto", ["-x", "-k", zip.path, dir.path])
    let app = dir.appendingPathComponent("NearDesk.app")
    try check("/usr/bin/codesign", ["--verify", "--strict", "--deep", app.path])
    guard let candidate = Bundle(url: app), candidate.bundleIdentifier == old.bundleIdentifier,
      candidate.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String == version,
      (candidate.object(forInfoDictionaryKey: "PrivateMacRepository") as? String)
        == (old.object(forInfoDictionaryKey: "PrivateMacRepository") as? String),
      candidate.executableURL?.lastPathComponent == "NearDesk",
      fm.isExecutableFile(atPath: app.appendingPathComponent("Contents/MacOS/NearDesk").path)
    else { throw URLError(.cannotDecodeContentData) }
    return dir
  }

  // Only the running application exits. Keep its original bundle alongside
  // the staging area so a failed rename or launch can be rolled back.
  static func install(_ dir: URL, installed: URL, pid: Int32) throws {
    let helper = Process()
    helper.executableURL = URL(fileURLWithPath: "/bin/sh")
    helper.arguments = ["-c", """
      set -eu
      app=$1
      dir=$2
      old=$3
      cd "$dir"
      n=0
      while kill -0 "$old" 2>/dev/null; do
        n=$((n+1))
        [ "$n" -lt 150 ] || exit 1
        sleep 0.1
      done
      launch() { /usr/bin/open -g -n "$app" --args --resume-away; }
      /bin/mv "$app" "$dir/previous.backup" || { launch; exit 1; }
      if /bin/mv "$dir/NearDesk.app" "$app"; then
        if launch; then
          sleep 6
          for proc in $(/usr/bin/pgrep -x NearDesk || true); do
            [ "$(/bin/ps -p "$proc" -o comm=)" != "$app/Contents/MacOS/NearDesk" ] || exit 0
          done
          # Never replace an application that could still be running.
          if /usr/bin/pgrep -x NearDesk >/dev/null; then exit 0; fi
        fi
        /bin/mv "$app" "$dir/failed.backup"
      fi
      /bin/mv "$dir/previous.backup" "$app"
      launch
      """, "NearDesk", installed.path, dir.path, String(pid)]
    helper.environment = ["PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "HOME": NSHomeDirectory()]
    helper.standardInput = FileHandle.nullDevice
    helper.standardOutput = FileHandle.nullDevice
    helper.standardError = FileHandle.nullDevice
    try helper.run()
  }
}

@MainActor final class UpdateModel: ObservableObject {
  static let shared = UpdateModel()
  @Published var busy = false
  @Published var message = ""
  @Published var next: MacRelease?
  func run() {
    #if DESK_LINK
    guard MacRelease.linked else {
      message = "自行签名的联动版请从源码更新"
      return
    }
    #endif
    guard !busy else { return }
    busy = true
    Task {
      defer { busy = false }
      do {
        if let next {
          let file = try await next.download()
          try MacRelease.install(file, installed: Bundle.main.bundleURL, pid: ProcessInfo.processInfo.processIdentifier)
          NSApp.terminate(nil)
        } else {
          let latest = try await MacRelease.latest()
          if latest.newer(than: MacRelease.current) {
            guard latest.package != nil else {
              message = "新版安装包暂不可用"
              return
            }
            self.next = latest
            message = "发现新版本"
          } else {
            message = "已是最新版本"
          }
        }
      } catch {
        message =
          next != nil
          ? "更新失败，请检查网络、签名和目录权限" : (MacRelease.linked ? "检查失败，请确认网络和 gh 登录" : "暂无法获取 GitHub 版本")
      }
    }
  }
}
struct UpdateButton: View {
  @ObservedObject private var model = UpdateModel.shared
  var body: some View {
    HStack(spacing: 10) {
      Text(model.busy ? (model.next == nil ? "正在检查…" : "正在下载并校验…") : model.message).font(.callout)
        .foregroundStyle(.secondary)
      Button {
        model.run()
      } label: {
        Label(model.next.map { "安装并重启 · " + $0.version } ?? "检查更新", systemImage: "arrow.down.circle")
          .padding(.horizontal, 14).frame(height: 34).background(Paper.soft, in: Capsule())
      }.buttonStyle(DeskPress()).foregroundStyle(Paper.green).disabled(model.busy)
        .help("当前版本 " + MacRelease.current + " · GitHub Releases")
    }
  }
}

struct TimingBadge: View {
  let entry: Entry
  @State private var expanded = false
  @Environment(\.journalStyle) private var journal
  var body: some View {
    if let timing = SignalTrace.shared.timing(for: entry.text, at: entry.date) {
      let elapsed = String(format: "%.2f 秒", timing.finished.timeIntervalSince(timing.started))
      let unlock = entry.text == "已确认系统解除锁定"
      Button { expanded.toggle() } label: {
        Label(elapsed, systemImage: timing.boosted ? "bolt.fill" : "timer")
          .font(.callout.weight(.medium)).monospacedDigit()
          .foregroundStyle(journal ? Paper.green : Color.accentColor)
          .padding(.horizontal, 9).frame(height: 24)
          .background(journal ? Paper.soft : Color.accentColor.opacity(0.09), in: Capsule())
      }.buttonStyle(DeskPress()).help("查看耗时和触发原因")
        .popover(isPresented: $expanded) {
          VStack(alignment: .leading, spacing: 12) {
            Text(timing.reason).font(.headline)
            LabeledContent(unlock ? "屏幕亮起" : "末次近距信号") {
              Text(timing.started, formatter: SettingsView.format)
            }
            LabeledContent(unlock ? "系统解锁" : "系统锁定") {
              Text(timing.finished, formatter: SettingsView.format)
            }
            Divider()
            LabeledContent(unlock ? "亮屏至解锁" : "信号转弱至锁定（估算）", value: elapsed)
            if timing.boosted {
              Label("智能加速已生效", systemImage: "bolt.fill").foregroundStyle(
                journal ? Paper.green : Color.accentColor)
            }
          }.monospacedDigit().frame(width: 286).padding(17)
        }
    }
  }
}

struct CalibrationAdvice: View {
  @ObservedObject var p: Preferences
  @State private var proposal: DeskAdvice?
  @Environment(\.journalStyle) private var journal
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  var body: some View {
    let advice = SignalTrace.shared.advice(p.options)
    DeskCard(tone: Paper.violet) {
      HStack {
        Label("智能校准", systemImage: "waveform.path.ecg").font(.headline)
        Spacer()
        Text("近 7 天 · 已采集 \(advice.days) 天 · \(advice.samples) 个样本")
          .monospacedDigit().foregroundStyle(.secondary)
      }
      if let wake = advice.wake, let far = advice.far {
        let same = wake == p.options.displayLevel && far == p.options.far
        HStack(spacing: 20) {
          value("标准亮屏", current: p.options.displayLevel, suggested: wake)
          value("离开", current: p.options.far, suggested: far)
          Button(same ? "已采用" : "应用建议") { proposal = advice }.disabled(same)
        }
        Text("仅调整标准亮屏和离开阈值，回座确认条件不变。").font(.callout).foregroundStyle(.secondary)
      } else {
        Text("至少需要 2 天、120 个在座样本和 8 个离座弱信号样本。信号分布重叠时保留原设置。")
          .font(.callout).foregroundStyle(.secondary)
      }
    }
    .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: advice.wake)
    .alert("应用校准建议？", isPresented: Binding(get: { proposal != nil },
      set: { if !$0 { proposal = nil } }), presenting: proposal) { candidate in
      Button("取消", role: .cancel) {}
      Button("应用") {
        let latest = SignalTrace.shared.advice(p.options)
        guard let wake = candidate.wake, let far = candidate.far,
          wake == latest.wake, far == latest.far else { return }
        var updated = p.options
        updated.wakeRSSI = wake
        updated.far = far
        p.options = updated
      }
    } message: { candidate in
      if let wake = candidate.wake, let far = candidate.far {
        Text("标准亮屏调整至 \(wake) dBm，离开调整至 \(far) dBm。")
      }
    }
  }
  private func value(_ name: String, current: Int, suggested: Int) -> some View {
    HStack {
      Text(name)
      Spacer()
      Text("\(current) → \(suggested) dBm").monospacedDigit().fontWeight(.medium)
    }.padding(.horizontal, 10).frame(height: 34)
      .background(journal ? Paper.base.opacity(0.65) : Color.secondary.opacity(0.08),
        in: RoundedRectangle(cornerRadius: 10))
  }
}
