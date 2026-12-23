import Charts
import SwiftUI

let sea = Color(red: 0.0, green: 0.49, blue: 0.45)
let navy = Color(red: 0.07, green: 0.13, blue: 0.20)
let mist = Color(red: 0.945, green: 0.957, blue: 0.964)

struct DeskPalette {
  var fold = false
  var dark = false
  var paper: Color { dark ? Color(red: 0.105, green: 0.132, blue: 0.091) : Color(red: 0.953, green: 0.949, blue: 0.907) }
  var ink: Color { dark ? Color(red: 0.95, green: 0.95, blue: 0.90) : Color(red: 0.105, green: 0.132, blue: 0.091) }
  var leaf: Color { Color(red: 0.80, green: 0.943, blue: 0.18) }
  var moss: Color { dark ? leaf : Color(red: 0.29, green: 0.37, blue: 0.035) }
  var card: Color {
    if !fold { return Color(uiColor: .secondarySystemGroupedBackground) }
    return dark ? Color(red: 0.16, green: 0.19, blue: 0.13) : Color(red: 0.91, green: 0.91, blue: 0.84)
  }
  var text: Color { fold ? ink : .primary }
  var signal: Color { fold ? moss : sea }
}
extension EnvironmentValues {
  @Entry var deskPalette = DeskPalette()
}
private struct DeskCard: ViewModifier {
  @Environment(\.deskPalette) var palette
  func body(content: Content) -> some View {
    let shape = RoundedRectangle(cornerRadius: 23)
    content.background(palette.card, in: shape)
      .overlay { if palette.fold { shape.strokeBorder(palette.ink.opacity(0.07)) } }
  }
}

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
      .modifier(DeskCard())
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
  @Environment(\.deskPalette) private var palette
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
    let historical = !d.connected || !d.recent || d.signal == nil
    let top = historical ? (points.last?.id ?? d.stamp) : d.stamp
    let level = d.rules?.level ?? -65
    let mark = nearest
    VStack(alignment: .leading, spacing: 8) {
      HStack(alignment: .firstTextBaseline) {
        Text("蓝牙信号").font(.headline)
        Spacer()
        if let mark { Text(china(mark.id, "HH:mm:ss")).font(.caption).foregroundStyle(.secondary) }
        if historical && mark == nil && !points.isEmpty {
          Text("上次").font(.caption).foregroundStyle(.secondary)
        }
        Text((mark?.value ?? (historical ? points.last?.value : d.signal)).map { "\($0)" } ?? "—").font(
          .system(size: 24, weight: .bold, design: .rounded)
        ).monospacedDigit().contentTransition(.numericText())
          .animation(
            quiet || expanded || cursor != nil ? nil : .easeOut(duration: 0.25), value: d.signal)
        Text("dBm").font(.caption).foregroundStyle(.secondary)
      }
      if points.isEmpty {
        Label("暂无蓝牙采样", systemImage: "waveform.path").font(.subheadline).foregroundStyle(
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
                colors: [palette.signal.opacity(0.3), palette.signal.opacity(0.01)], startPoint: .top, endPoint: .bottom))
            LineMark(x: .value("时间", pt.id), y: .value("信号", pt.value)).lineStyle(
              StrokeStyle(lineWidth: 2, lineJoin: .round)
            ).foregroundStyle(palette.signal)
          }
          if d.rules != nil && (!expanded || (d.rules?.quick == false && d.rules?.wake == true)) {
            RuleMark(y: .value("亮屏", level)).foregroundStyle((palette.fold ? palette.ink : Color.blue).opacity(0.65)).lineStyle(
              StrokeStyle(lineWidth: 1, dash: [4, 4]))
          }
          if let far = d.rules?.far {
            RuleMark(y: .value("离开", far)).foregroundStyle(palette.fold ? Color(red: 0.78, green: 0.46, blue: 0.13) : .orange).lineStyle(
              StrokeStyle(lineWidth: 1, dash: [4, 4]))
          }
          if let p = mark ?? points.last {
            if mark != nil {
              RuleMark(x: .value("选中", p.id)).foregroundStyle(.secondary.opacity(0.55))
            }
            PointMark(x: .value("时间", p.id), y: .value("信号", p.value)).foregroundStyle(palette.signal)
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
          Text(historical ? "上段 · " + china(top, "MM-dd HH:mm:ss") : "最近 60 秒")
            .minimumScaleFactor(0.8).lineLimit(1)
          Spacer()
          if let r = d.rules {
            if r.wake && !r.quick {
              Text("亮屏 \(r.level)").foregroundStyle((palette.fold ? palette.ink : Color.blue))
            } else if !expanded {
              Text("标准亮屏 \(r.level)").foregroundStyle((palette.fold ? palette.ink : Color.blue))
            }
            Text("离开 \(r.far)").foregroundStyle(palette.fold ? Color(red: 0.78, green: 0.46, blue: 0.13) : .orange)
          }
        }.font(.caption.monospacedDigit()).foregroundStyle(.secondary)
      }
    }.slab()
  }
}
struct EventRow: View {
  @Environment(\.deskPalette) private var palette
  let event: Moment
  let last: Bool
  var compact = false
  var body: some View {
    let hue: Color =
      palette.fold ? palette.moss : event.icon.contains("sun") ? .orange : event.icon.contains("lock") ? .indigo : sea
    HStack(spacing: 12) {
      ZStack(alignment: .bottom) {
        if !last && !compact {
          Rectangle().fill(hue.opacity(0.25)).frame(width: 1, height: 25).offset(y: 12)
        }
        Image(systemName: event.icon).font(.system(size: 13, weight: .semibold)).foregroundStyle(
          hue
        ).frame(width: 28, height: 28).background(
          palette.card, in: Circle()
        ).padding(.vertical, compact ? 5 : 8)
      }
      Text(event.title).font(.subheadline.weight(.medium))
      Spacer()
      Text(china(event.date, "HH:mm:ss")).font(.footnote.monospacedDigit()).foregroundStyle(
        .secondary)
    }.overlay(alignment: .bottom) { if compact && !last { Divider().padding(.leading, 40) } }
  }
}
struct TodayCard: View {
  @Environment(\.deskPalette) private var palette
  let day: DeskDay
  @State private var details = false
  var duration: String {
    DeskDay.duration(day.current.map { day.end.timeIntervalSince($0) } ?? day.total)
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
                        ? (palette.fold ? palette.moss : Color.accentColor) : (palette.fold ? palette.moss.opacity(0.55) : sea)) : Color.secondary.opacity(0.23)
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
      }.slab(14).foregroundStyle(palette.text)
    }.buttonStyle(.plain)
      .sheet(isPresented: $details) {
        NavigationStack {
          List {
            Section {
              LabeledContent("累计在座", value: DeskDay.duration(day.total))
              ForEach(day.spans.reversed()) { span in
                LabeledContent(
                  span.seated ? "在座" : "离开",
                  value: china(span.start, "HH:mm:ss") + " – " + china(span.end, "HH:mm:ss"))
              }
            } footer: {
              Text("按北京时间和已同步的进出记录估算，截至 " + china(day.end, "HH:mm:ss") + "。浅色空白表示缺少记录，暂停期间不计时。")
            }.listRowBackground(palette.card)
          }.scrollContentBackground(palette.fold ? .hidden : .automatic)
            .background(palette.fold ? palette.paper : .clear).navigationTitle("今日工位").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("完成") { details = false } }
        }.presentationDetents([.medium, .large])
      }
  }
  var elapsed: some View {
    HStack {
      Text(day.current == nil ? "累计在座" : "本次在座").foregroundStyle(.secondary)
      Text(duration).foregroundStyle(palette.signal)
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
