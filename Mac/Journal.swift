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
                .foregroundStyle(colored == journal ? Color.accentColor : .secondary)
            }
            HStack {
              VStack(alignment: .leading, spacing: 3) {
                Text("NearDesk").font(.caption)
                Text("2:30").font(.title2.weight(.medium))
              }
              Spacer()
              if colored {
                Image("JournalMac").resizable().scaledToFit().frame(width: 78)
              } else {
                Image(systemName: "desktopcomputer").font(.largeTitle).foregroundStyle(.tint)
              }
            }.padding(.horizontal, 16).frame(height: 64)
              .background(colored ? Paper.lime : Paper.base, in: RoundedRectangle(cornerRadius: 12))
          }.padding(12).background(Paper.soft, in: RoundedRectangle(cornerRadius: 17))
            .overlay(
              RoundedRectangle(cornerRadius: 17).stroke(
                .tint, lineWidth: colored == journal ? 1.5 : 0))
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

struct MenuOverview: View {
  let p: Preferences
  var body: some View {
    TimelineView(.everyMinute) { _ in
      let day = DeskDay(p.attendanceSnapshot())
      VStack(spacing: 8) {
        DeskHero(p: p, day: day, compact: true)
        HStack {
          Text("今日累计 " + DeskDay.duration(day.total))
          Spacer()
          Text("离开 \(day.spans.filter { !$0.seated }.count) 次")
        }.padding(10).background(Paper.soft, in: RoundedRectangle(cornerRadius: 12))
      }.foregroundStyle(Paper.ink).padding(8).frame(width: 326)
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
                Text(p.detail).font(.callout).monospacedDigit().lineLimit(1)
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
        AttendanceCard(p: p, date: nil)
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
            Text(String(calendar.component(.day, from: d))).font(.headline)
            Circle().frame(width: 4, height: 4).opacity(marks.contains(SecurityPlan.key(d)) ? 1 : 0)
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
    }.padding(8).background(Paper.soft, in: RoundedRectangle(cornerRadius: 16))
  }
}
