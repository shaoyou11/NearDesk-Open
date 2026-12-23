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
          if d.rules?.quick == false && d.rules?.wake == true {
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
          .frame(height: expanded ? 148 : 86).chartXSelection(value: $cursor)
        HStack {
          Text("最近 60 秒")
          Spacer()
          if let r = d.rules {
            if r.wake && !r.quick { Text("亮屏 \(r.level)").foregroundStyle(.blue) }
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
  var body: some View {
    let hue: Color =
      event.icon.contains("sun") ? .orange : event.icon.contains("lock") ? .indigo : sea
    HStack(spacing: 12) {
      ZStack(alignment: .bottom) {
        if !last { Rectangle().fill(hue.opacity(0.25)).frame(width: 1, height: 25).offset(y: 12) }
        Image(systemName: event.icon).font(.system(size: 13, weight: .semibold)).foregroundStyle(
          hue
        ).frame(width: 28, height: 28).background(
          Color(uiColor: .secondarySystemGroupedBackground), in: Circle()
        ).padding(.vertical, 8)
      }
      Text(event.title).font(.subheadline.weight(.medium))
      Spacer()
      Text(china(event.date, "HH:mm:ss")).font(.footnote.monospacedDigit()).foregroundStyle(
        .secondary)
    }
  }
}
