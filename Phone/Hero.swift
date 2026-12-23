import Charts
import SwiftUI

let sea = Color(red: 0.0, green: 0.49, blue: 0.45)
let navy = Color(red: 0.07, green: 0.13, blue: 0.20)
let mist = Color(red: 0.945, green: 0.957, blue: 0.964)
struct Press: ButtonStyle {
  @Environment(\.accessibilityReduceMotion) var quiet
  func makeBody(configuration: Configuration) -> some View {
    configuration.label.scaleEffect(quiet || !configuration.isPressed ? 1 : 0.976)
      .opacity(configuration.isPressed ? 0.76 : 1)
      .animation(quiet ? nil : .snappy(duration: 0.18), value: configuration.isPressed)
  }
}
extension View {
  func slab(_ padding: CGFloat = 16) -> some View {
    self.padding(padding).frame(maxWidth: .infinity, alignment: .leading)
      .background(
        Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 23))
  }
}
struct Badge: View {
  let icon: String
  var hue: Color = sea
  var body: some View {
    Image(systemName: icon).font(.system(size: 15, weight: .semibold)).foregroundStyle(hue)
      .frame(width: 34, height: 34).background(
        hue.opacity(0.11), in: RoundedRectangle(cornerRadius: 11))
  }
}
struct SignalPlot: View {
  let d: Desk
  var expanded = false
  @Environment(\.accessibilityReduceMotion) private var quiet
  @State var cursor: Date?
  var points: [Reading] { d.hardware?.points ?? [] }
  var nearest: Reading? {
    guard let cursor else { return nil }
    return points.min {
      abs($0.id.timeIntervalSince(cursor)) < abs($1.id.timeIntervalSince(cursor))
    }
  }
  var body: some View {
    let top = d.stamp
    let level = d.rules?.level ?? -65
    let mark = nearest
    VStack(alignment: .leading, spacing: 8) {
      HStack(alignment: .firstTextBaseline) {
        Text("蓝牙信号").font(.headline)
        Spacer()
        if let mark { Text(china(mark.id, "HH:mm:ss")).font(.caption).foregroundStyle(.secondary) }
        Text((mark?.value ?? d.signal).map { "\($0)" } ?? "—").font(
          .system(size: 24, weight: .bold, design: .rounded)
        ).monospacedDigit().contentTransition(.numericText())
          .animation(
            quiet || expanded || cursor != nil ? nil : .easeOut(duration: 0.25), value: d.signal)
        Text("dBm").font(.caption).foregroundStyle(.secondary)
      }
      if points.isEmpty {
        Label("暂无最近一分钟的采样", systemImage: "waveform.path").font(.subheadline).foregroundStyle(
          .secondary
        ).frame(height: 60)
      } else {
        Chart {
          ForEach(points) { pt in
            AreaMark(
              x: .value("采样", pt.id), yStart: .value("底部", -110), yEnd: .value("信号", pt.value)
            )
            .foregroundStyle(
              LinearGradient(
                colors: [sea.opacity(0.3), sea.opacity(0.01)], startPoint: .top, endPoint: .bottom))
            LineMark(x: .value("时间", pt.id), y: .value("信号", pt.value)).lineStyle(
              StrokeStyle(lineWidth: 2, lineJoin: .round)
            ).foregroundStyle(sea)
          }
          if d.rules != nil && (!expanded || (d.rules?.quick == false && d.rules?.wake == true)) {
            RuleMark(y: .value("亮屏", level)).foregroundStyle(.blue.opacity(0.65)).lineStyle(
              StrokeStyle(lineWidth: 1, dash: [4, 4]))
          }
          if let far = d.rules?.far {
            RuleMark(y: .value("离开", far)).foregroundStyle(.orange).lineStyle(
              StrokeStyle(lineWidth: 1, dash: [4, 4]))
          }
          if let p = mark ?? points.last {
            if mark != nil {
              RuleMark(x: .value("选中", p.id)).foregroundStyle(.secondary.opacity(0.55))
            }
            PointMark(x: .value("时间", p.id), y: .value("信号", p.value)).foregroundStyle(sea)
              .symbolSize(52)
          }
        }.chartXScale(domain: top.addingTimeInterval(-60)...top).chartYScale(domain: -110 ... -25)
          .chartXAxis(.hidden).chartYAxis {
            AxisMarks(values: [-100, -75, -50, -25]) { _ in
              AxisGridLine()
              AxisValueLabel()
            }
          }
          .frame(height: expanded ? 148 : 76).chartXSelection(value: $cursor)
          .animation(
            quiet || expanded || cursor != nil ? nil : .easeInOut(duration: 0.3), value: top)
        HStack {
          Text("最近 60 秒")
          Spacer()
          if let r = d.rules {
            if r.wake && !r.quick {
              Text("亮屏 \(r.level)").foregroundStyle(.blue)
            } else if !expanded {
              Text("标准亮屏 \(r.level)").foregroundStyle(.blue)
            }
            Text("离开 \(r.far)").foregroundStyle(.orange)
          }
        }.font(.caption.monospacedDigit()).foregroundStyle(.secondary)
      }
    }.slab()
  }
}
struct EventRow: View {
  let event: Moment
  let last: Bool
  var compact = false
  var body: some View {
    let hue: Color =
      event.icon.contains("sun") ? .orange : event.icon.contains("lock") ? .indigo : sea
    HStack(spacing: 12) {
      ZStack(alignment: .bottom) {
        if !last && !compact {
          Rectangle().fill(hue.opacity(0.25)).frame(width: 1, height: 25).offset(y: 12)
        }
        Image(systemName: event.icon).font(.system(size: 13, weight: .semibold)).foregroundStyle(
          hue
        ).frame(width: 28, height: 28).background(
          Color(uiColor: .secondarySystemGroupedBackground), in: Circle()
        ).padding(.vertical, compact ? 5 : 8)
      }
      Text(event.title).font(.subheadline.weight(.medium))
      Spacer()
      Text(china(event.date, "HH:mm:ss")).font(.footnote.monospacedDigit()).foregroundStyle(
        .secondary)
    }.overlay(alignment: .bottom) { if compact && !last { Divider().padding(.leading, 40) } }
  }
}
struct DeskDay {
  struct Span: Identifiable {
    let start, end: Date
    let seated: Bool
    var id: Date { start }
  }
  let start, end: Date
  var spans = [Span]()
  var current: Date?
  var lastAway: Span? { spans.last { !$0.seated && $0.end < end } }

  static func summary(_ events: [Moment]) -> [Moment] {
    var result = [Moment]()
    for event in events {
      if let previous = result.last, previous.title == event.title,
        SecurityPlan.key(previous.date) == SecurityPlan.key(event.date)
      {
        continue
      }
      result.append(event)
      if result.count == 3 { break }
    }
    return result
  }

  init(_ desk: Desk, now: Date = Date()) {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Asia/Shanghai")!
    let midnight = calendar.startOfDay(for: now)
    end = max(midnight, min(desk.stamp, now))
    var began: Date?
    var seated = false
    // Events are newest first. Keep the first confirmation until a real state change.
    for event in desk.events.reversed() where event.date <= end {
      let next: Bool?
      switch event.title {
      case "在工位", "确认在座", "回到工位": next = true
      case "已离开", "离开工位": next = false
      case "已暂停", "C3 离线 · 自动暂停": next = nil
      default: continue
      }
      if let began {
        if next == seated { continue }
        if event.date > max(midnight, began) {
          spans.append(Span(start: max(midnight, began), end: event.date, seated: seated))
        }
      }
      began = next == nil ? nil : event.date
      seated = next ?? false
    }
    if let began, desk.connected, desk.rules?.active != false,
      (seated && desk.state == "在工位") || (!seated && desk.state == "已离开")
    {
      if end > max(began, midnight) {
        spans.append(Span(start: max(began, midnight), end: end, seated: seated))
      }
      if seated && (-5...150).contains(now.timeIntervalSince(desk.stamp)) { current = began }
    }
    start = min(end, spans.first?.start ?? end, midnight.addingTimeInterval(8 * 3600))
  }
}

struct TodayCard: View {
  let day: DeskDay
  @State private var details = false
  var duration: String {
    guard let t = day.current else { return "—" }
    let minutes = Int(day.end.timeIntervalSince(t) / 60)
    if minutes < 1 { return "不足 1 分钟" }
    return minutes < 60 ? "\(minutes) 分钟" : "\(minutes/60) 小时 \(minutes%60) 分"
  }
  var body: some View {
    Button {
      details = true
    } label: {
      VStack(spacing: 9) {
        HStack {
          Text("今日工位").font(.headline)
          Spacer()
          Text("查看详情").font(.subheadline)
          Image(systemName: "chevron.right").font(.caption)
        }
        ViewThatFits(in: .horizontal) {
          HStack {
            elapsed
            Spacer()
            last
          }
          VStack(alignment: .leading) {
            elapsed
            last
          }.frame(maxWidth: .infinity, alignment: .leading)
        }
        if day.spans.isEmpty {
          Text("暂无可确认的在座或离开记录").font(.caption).foregroundStyle(.secondary)
        } else {
          GeometryReader { g in
            let scale = g.size.width / max(1, day.end.timeIntervalSince(day.start))
            ZStack(alignment: .leading) {
              Capsule().fill(.secondary.opacity(0.13))
              ForEach(day.spans) { span in
                RoundedRectangle(cornerRadius: 3)
                  .fill(
                    span.seated
                      ? (span.start == day.current.map { max(day.start, $0) }
                        ? Color.accentColor : sea) : Color.secondary.opacity(0.23)
                  )
                  .frame(width: max(1, scale * span.end.timeIntervalSince(span.start)))
                  .offset(x: scale * span.start.timeIntervalSince(day.start))
              }
            }.clipShape(Capsule())
          }.frame(height: 11).accessibilityHidden(true)
          HStack {
            Text(china(day.start))
            Spacer()
            Text(china(day.start.addingTimeInterval(day.end.timeIntervalSince(day.start) / 2)))
            Spacer()
            Text(china(day.end))
          }.font(.caption.monospacedDigit()).foregroundStyle(.secondary)
        }
      }.slab(14).foregroundStyle(.primary)
    }.buttonStyle(.plain)
      .sheet(isPresented: $details) {
        NavigationStack {
          List {
            Section {
              ForEach(day.spans.reversed()) { span in
                LabeledContent(
                  span.seated ? "在座" : "离开",
                  value: china(span.start, "HH:mm:ss") + " – " + china(span.end, "HH:mm:ss"))
              }
            } footer: {
              Text("按北京时间和已同步的进出记录估算，截至 " + china(day.end, "HH:mm:ss") + "。浅色空白表示缺少记录，暂停期间不计时。")
            }
          }.navigationTitle("今日工位").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("完成") { details = false } }
        }.presentationDetents([.medium, .large])
      }
  }
  var elapsed: some View {
    HStack {
      Text("本次在座").foregroundStyle(.secondary)
      Text(duration).foregroundStyle(sea)
    }
    .font(.subheadline).fixedSize()
  }
  @ViewBuilder var last: some View {
    if let span = day.lastAway {
      Text("上次离开 " + china(span.start) + " – " + china(span.end)).font(.caption).foregroundStyle(
        .secondary
      ).fixedSize()
    }
  }
}
