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
  var opensDetail = false
  @State private var showingDetail = false
  var expanded = false
  var journal = false
  var onSelect: ((Reading?) -> Void)? = nil
  var lineColor: Color { journal ? Color(uiColor: .systemBlue) : sea }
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
        if opensDetail {
          Button { showingDetail = true } label: {
            HStack(spacing: 4) {
              Text("蓝牙信号").font(.headline)
              Image(systemName: "chevron.right").font(.caption)
            }.frame(minHeight: 44)
          }.buttonStyle(Press()).sheet(isPresented: $showingDetail) {
            SignalDetails(d: d, journal: false)
          }
        } else {
          Text(journal && !expanded ? (historical ? "历史采样" : "最近 60 秒") : "蓝牙信号").font(.headline)
        }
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
                colors: [lineColor.opacity(0.3), lineColor.opacity(0.01)], startPoint: .top, endPoint: .bottom))
            LineMark(x: .value("时间", pt.id), y: .value("信号", pt.value)).lineStyle(
              StrokeStyle(lineWidth: 2, lineJoin: .round)
            ).foregroundStyle(lineColor)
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
            PointMark(x: .value("时间", p.id), y: .value("信号", p.value)).foregroundStyle(lineColor)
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
          Text(historical ? "上段 · " + china(top, "MM-dd HH:mm:ss") : journal && !expanded ? china(top,"HH:mm:ss") : "最近 60 秒")
            .minimumScaleFactor(0.8).lineLimit(1)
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
    }.padding(16).frame(maxWidth: .infinity)
      .background(journal ? Journal.sky : Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 25))
      .onChange(of: cursor) { _, _ in onSelect?(nearest) }
  }
}
struct EventRow: View {
  let event: Moment
  let last: Bool
  var compact = false
  var dense = false
  var extraHeight: CGFloat = 0
  static let denseHeight: CGFloat = 44
  private var symbol: (String, Color) {
    switch event.title {
    case "已离开", "离开工位": return ("figure.walk.departure", Journal.orange)
    case "在工位", "确认在座", "回到工位": return ("dot.radiowaves.left.and.right", Journal.sky)
    default: break
    }
    switch event.icon {
    case "moon.fill", "moon": return ("moon", Journal.lavender)
    case "sun.max.fill", "sun.max": return ("sun.max", Journal.orange)
    case "lock.fill", "lock": return ("lock", Journal.lavender)
    case "lock.open.fill", "lock.open": return ("lock.open", Journal.mint)
    default: return (event.icon, Journal.sky)
    }
  }
  var body: some View {
    let (code, fill) = symbol
    HStack(spacing: 12) {
      Image(systemName: code).font(.system(size: 15, weight: .medium))
        .frame(width: 36, height: 36).background(fill, in: RoundedRectangle(cornerRadius: 12))
      Text(event.title).font(.subheadline.weight(.medium))
      Spacer(minLength: 4)
      Text(china(event.date, "HH:mm:ss")).font(.footnote.monospacedDigit()).foregroundStyle(.secondary)
    }.frame(minHeight: (dense ? Self.denseHeight : (compact ? 53 : 55)) + extraHeight).contentShape(Rectangle())
      .overlay(alignment: .bottom) { if !last { Divider().padding(.leading, 48).opacity(0.55) } }
  }
}

enum Journal {
  static func paper(_ light: Int, _ dark: Int) -> Color {
    Color(uiColor: UIColor { trait in
      let c = trait.userInterfaceStyle == .dark ? dark : light
      return UIColor(red: CGFloat(c >> 16)/255, green: CGFloat((c >> 8) & 255)/255,
                     blue: CGFloat(c & 255)/255, alpha: 1)
    })
  }
  static let lime = paper(0xC2EFA6,0x214330)
  static let mint = paper(0xDDF7CA,0x244931)
  static let sky = paper(0xC3E3FF,0x193A58)
  static let orange = paper(0xFFD0B4,0x593527)
  static let lavender = paper(0xE2DBFF,0x3D325C)
  static let ink = paper(0x10271F,0xF0F9F3)
}

private struct HomeDetailHeader: ViewModifier {
  let title: String
  @Environment(\.dismiss) private var dismiss
  func body(content: Content) -> some View {
    content.navigationTitle(title).navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .topBarLeading) {
          Button { dismiss() } label: { Image(systemName: "arrow.left") }
            .accessibilityLabel("返回")
        }
      }
      .presentationDetents([.large])
  }
}
extension View {
  func homeDetail(_ title: String) -> some View { modifier(HomeDetailHeader(title: title)) }
}

struct StickerArrival: ViewModifier {
  @Environment(\.accessibilityReduceMotion) private var quiet
  @AppStorage("iconMotion") private var enabled = true
  @State private var landed = false
  func body(content: Content) -> some View {
    let resting = landed || quiet || !enabled
    content.rotationEffect(.degrees(resting ? 0 : -11), anchor: .bottom)
      .scaleEffect(resting ? 1 : 0.76, anchor: .bottom)
      .offset(y: resting ? 0 : 9)
      .task {
        guard enabled && !quiet else { landed = true; return }
        do { try await Task.sleep(for: .milliseconds(60)) } catch { return }
        withAnimation(.spring(duration: 0.52, bounce: 0.32)) { landed = true }
      }.onDisappear { landed = false }
  }
}

struct SignalDetails: View {
  let d: Desk
  let journal: Bool
  var body: some View {
    let samples = d.hardware?.points ?? []
    let end = (!d.connected || !d.recent || d.signal == nil) ? (samples.last?.id ?? d.stamp) : d.stamp
    let points = samples.filter { (0...60).contains(end.timeIntervalSince($0.id)) }.sorted { $0.id < $1.id }
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: 16) {
          SignalPlot(d: d, expanded: true, journal: journal)
          if let first = points.first, let last = points.last {
            SignalBreakdown(d: d, journal: journal)
            Text("采样概况").font(.headline)
            VStack(spacing: 14) {
              LabeledContent("采样时段", value: china(first.id, "HH:mm:ss") + " – " + china(last.id, "HH:mm:ss"))
              Divider()
              LabeledContent("信号范围", value: "\(points.map(\.value).min() ?? first.value) 至 \(points.map(\.value).max() ?? last.value) dBm")
              Divider()
              LabeledContent("采样次数", value: "\(points.count) 次")
            }.font(.subheadline.weight(.medium)).monospacedDigit().slab()
            Text("沿折线滑动，查看对应时刻的信号强度。").font(.footnote).foregroundStyle(.secondary)
          }
        }.padding(.horizontal, 20).padding(.vertical, 15)
      }.background(Color(uiColor: journal ? .systemBackground : .systemGroupedBackground))
        .homeDetail("蓝牙信号")
    }
  }
}

struct JournalSignal: View {
  let d: Desk
  @State private var details = false
  @Namespace private var zoom
  @Environment(\.accessibilityReduceMotion) private var quiet
  var body: some View {
    let points = d.hardware?.points ?? []
    let old = !d.connected || !d.recent || d.signal == nil
    let end = old ? (points.last?.id ?? d.stamp) : d.stamp
    let value = old ? points.last?.value : d.signal
    Button { details = true } label: {
      VStack(alignment: .leading, spacing: 6) {
        Text("蓝牙信号").font(.subheadline.weight(.medium))
        Text(value.map { "\($0) dBm" } ?? "暂无采样").font(.system(.headline, design: .default, weight: .medium))
          .monospacedDigit().contentTransition(.numericText()).animation(quiet ? nil : .snappy, value: value)
        if !points.isEmpty {
          Canvas { ctx, size in
            func y(_ n: Int) -> CGFloat { size.height * min(1,max(0,CGFloat(-25-n)/85)) }
            var path = Path()
            let blue = Journal.paper(0x135DB9,0x83C5FF)
            var start: CGPoint?
            for pt in points {
              let p = CGPoint(x: size.width * (1 + pt.id.timeIntervalSince(end)/60), y: y(pt.value))
              if start == nil { path.move(to: p); start = p } else { path.addLine(to: p) }
            }
            if let a = start, let b = path.currentPoint {
              var area = path
              area.addLine(to: CGPoint(x: b.x, y: size.height))
              area.addLine(to: CGPoint(x: a.x, y: size.height)); area.closeSubpath()
              ctx.fill(area, with: .linearGradient(Gradient(colors: [blue.opacity(0.32), blue.opacity(0)]), startPoint: .zero, endPoint: CGPoint(x: 0,y: size.height)))
              if let r = d.rules {
                for (threshold, color) in [(r.level,blue),(r.far,Color.orange)] {
                  var guide = Path(); guide.move(to: CGPoint(x: 0,y: y(threshold)))
                  guide.addLine(to: CGPoint(x: size.width,y: y(threshold)))
                  ctx.stroke(guide,with: .color(color),style: StrokeStyle(lineWidth: 1,dash:[3,3]))
                }
              }
              ctx.stroke(path,with: .color(blue),style: StrokeStyle(lineWidth: 1.65,lineJoin:.round))
              ctx.fill(Path(ellipseIn: CGRect(x:b.x-3,y:b.y-3,width:6,height:6)),with:.color(blue))
            }
          }.padding(.horizontal,3).frame(height: 52).clipped()
        } else { Spacer(minLength: 12) }
        Text(old ? "上次 · " + china(end,"MM-dd HH:mm") : "最近 60 秒").font(.caption2).foregroundStyle(.secondary)
      }.lineLimit(1).minimumScaleFactor(0.72).padding(15)
        .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
        .background(Journal.sky,in:RoundedRectangle(cornerRadius:25))
    }.buttonStyle(Press()).matchedTransitionSource(id:"signal",in:zoom)
      .sheet(isPresented:$details) {
        SignalDetails(d: d, journal: true).journalZoom("signal", zoom, quiet)
      }
  }
}
extension View {
  @ViewBuilder func journalZoom<T: Hashable>(_ id: T, _ space: Namespace.ID, _ quiet: Bool) -> some View {
    if quiet { self } else { self.navigationTransition(.zoom(sourceID:id,in:space)) }
  }
}
struct TodayCard: View {
  let day: DeskDay
  @State private var details = false
  @Namespace private var zoom
  @Environment(\.accessibilityReduceMotion) private var quiet
  var body: some View {
    Button { details = true } label: {
      VStack(alignment:.leading,spacing:6) {
        Text("今日在座").font(.subheadline.weight(.medium))
        Text(DeskDay.duration(day.total)).font(.system(.headline, design: .default, weight: .medium)).monospacedDigit()
          .lineLimit(1).minimumScaleFactor(0.68).contentTransition(.numericText())
        Text("离开 \(day.departures) 次").font(.caption).foregroundStyle(.secondary)
        Spacer(minLength:12)
        Text("查看详情 ›").font(.caption.weight(.medium))
      }.padding(15).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
        .background(Journal.orange,in:RoundedRectangle(cornerRadius:25))
        .overlay(alignment:.bottomTrailing) {
          Image("JournalChair").resizable().scaledToFit().frame(width:78).padding(3).accessibilityHidden(true)
        }
    }.buttonStyle(Press()).matchedTransitionSource(id:"today",in:zoom)
      .sheet(isPresented:$details) {
        NavigationStack {
          DayDetails(day: day, journal: true)
        }.journalZoom("today",zoom,quiet)
      }
  }

}

struct ClassicEventRow: View {
  static let compactHeight: CGFloat = 38
  let event: Moment
  let last: Bool
  var compact = false
  var extraHeight: CGFloat = 0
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
        ).frame(minHeight: compact ? Self.compactHeight + extraHeight : 44)
      }
      Text(event.title).font(.subheadline.weight(.medium))
      Spacer()
      Text(china(event.date, "HH:mm:ss")).font(.footnote.monospacedDigit()).foregroundStyle(
        .secondary)
    }.overlay(alignment: .bottom) { if compact && !last { Divider().padding(.leading, 40) } }
  }
}
struct ClassicTodayCard: View {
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
          DayDetails(day: day, journal: false)
        }
      }
  }
  var elapsed: some View {
    HStack {
      Text(day.current == nil ? "累计在座" : "本次在座").foregroundStyle(.secondary)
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

private extension DeskDay {
  var arrival: Date? { spans.first(where: { $0.seated })?.start }
  var departures: Int {
    guard let arrival else { return 0 }
    return spans.filter { !$0.seated && $0.start >= arrival }.count
  }
}

private struct DayDetails: View {
  let day: DeskDay
  let journal: Bool
  private var base: Color { Color(uiColor: journal ? .systemBackground : .systemGroupedBackground) }
  private var card: Color { journal ? Journal.ink.opacity(0.045) : Color(uiColor: .secondarySystemGroupedBackground) }
  private func name(_ span: DeskDay.Span) -> String {
    if span.seated { return "在座" }
    return span.end <= (day.arrival ?? day.end) ? "到岗前" : "离开"
  }
  private func stat(_ label: String, _ value: String) -> some View {
    VStack(alignment: .leading, spacing: 5) {
      Text(label).font(.footnote).foregroundStyle(.secondary)
      Text(value).font(.title3.weight(.semibold)).monospacedDigit()
    }.frame(maxWidth: .infinity, alignment: .leading)
  }
  private func row(_ span: DeskDay.Span, compact: Bool) -> some View {
    let label = name(span)
    let interval = china(span.start, "HH:mm:ss") + " – " + china(span.end, "HH:mm:ss")
    let duration = DeskDay.duration(span.end.timeIntervalSince(span.start))
    return HStack(spacing: 9) {
      Circle().fill(span.seated ? sea : label == "到岗前" ? Color.gray : .orange).frame(width: 9, height: 9)
      ViewThatFits(in: .horizontal) {
        if compact {
          HStack(spacing: 9) {
            Text(label).frame(minWidth: 46, alignment: .leading)
            Text(interval).foregroundStyle(.secondary)
            Spacer(minLength: 4)
            Text(duration)
          }.font(.footnote.weight(.medium)).lineLimit(1)
        }
        VStack(alignment: .leading, spacing: 5) {
          HStack {
            Text(label)
            if day.current == span.start {
              Text("进行中").font(.caption).padding(.horizontal, 8).padding(.vertical, 3)
                .background(journal ? Journal.mint : sea.opacity(0.12), in: Capsule())
            }
            Spacer()
            Text(duration)
          }.font(.subheadline.weight(.medium))
          Text(interval).font(.footnote).foregroundStyle(.secondary)
        }
      }.frame(maxWidth: .infinity, alignment: .leading)
    }.monospacedDigit().padding(.vertical, compact ? 12 : 14)
  }
  private var all: some View {
    let groups = Dictionary(grouping: day.spans.reversed()) { (span: DeskDay.Span) in
      let hour = Int(china(span.start, "HH")) ?? 0
      return hour < 12 ? 0 : hour < 18 ? 1 : 2
    }
    return ScrollView {
      LazyVStack(alignment: .leading, spacing: 0) {
        HStack {
          Text("在座 " + DeskDay.duration(day.total)).font(.headline)
          Spacer()
          Text("离开 \(day.departures) 次").font(.subheadline)
        }.padding().background(journal ? Journal.orange : card, in: RoundedRectangle(cornerRadius: 20))
        ForEach(groups.keys.sorted(by: >), id: \.self) { group in
          let items = groups[group] ?? []
          HStack {
            Text(["上午","下午","晚上"][group]).font(.headline)
            Spacer()
            Text("\(items.count) 段").font(.caption).foregroundStyle(.secondary)
          }.padding(.top, 20).padding(.bottom, 5)
          ForEach(items) { span in
            row(span, compact: true)
            Divider()
          }
        }
        Text("按开始时间分组 · 北京时间").font(.footnote).foregroundStyle(.secondary).padding(.top, 15)
      }.padding(18)
    }.background(base).navigationTitle("全部时段").navigationBarTitleDisplayMode(.inline)
  }
  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 16) {
        VStack(alignment: .leading, spacing: 12) {
          HStack {
            VStack(alignment: .leading, spacing: 7) {
              Text("累计在座").font(.subheadline)
              Text(DeskDay.duration(day.total)).font(.title2.weight(.semibold))
              if let current = day.current {
                Text("本次 " + DeskDay.duration(day.end.timeIntervalSince(current)) + " · " + china(current) + " 起").font(.caption)
              }
            }
            Spacer()
            if journal { Image("JournalChair").resizable().scaledToFit().frame(width: 88) }
          }
          timeline
        }.padding(18).background(journal ? Journal.orange : card, in: RoundedRectangle(cornerRadius: 24))
        if !day.spans.isEmpty {
          HStack(spacing: 16) {
            stat("首次到岗", day.arrival.map { china($0) } ?? "—")
            Divider()
            stat("到岗后离开", "\(day.departures) 次")
          }.padding(18).background(card, in: RoundedRectangle(cornerRadius: 20))
          VStack(spacing: 0) {
            HStack {
              Text(day.spans.count > 3 ? "最近时段" : "时段明细").font(.headline)
              Spacer()
              if day.spans.count > 3 {
                NavigationLink { all } label: { Text("查看全部 \(day.spans.count) 段  ›").font(.subheadline.weight(.medium)).frame(minHeight: 44) }
              }
            }.padding(.bottom, 5)
            ForEach(day.spans.suffix(3).reversed()) { span in
              row(span, compact: false)
              Divider().padding(.leading, 18)
            }
          }.padding(journal ? 2 : 15).background(journal ? Color.clear : card, in: RoundedRectangle(cornerRadius: 20))
          Text("截至 " + china(day.end, "HH:mm:ss") + "，按北京时间估算。到岗前不计离开次数，暂停和缺失时段不计入在座时长。")
            .font(.footnote).foregroundStyle(.secondary)
        }
      }.padding(18)
    }.background(base).homeDetail("今日工位")
  }
  @ViewBuilder private var timeline: some View {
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
  }
}

struct SignalBreakdown: View {
  let d: Desk
  let journal: Bool
  var body: some View {
    let samples = d.hardware?.points ?? []
    let end = (!d.connected || !d.recent || d.signal == nil) ? (samples.last?.id ?? d.stamp) : d.stamp
    let values = samples.filter { (0...60).contains(end.timeIntervalSince($0.id)) }.map(\.value)
    if let r = d.rules, let low = values.min() {
      let wake = r.wake && !r.quick
      let upper = wake ? r.level : r.near
      let high = values.filter { $0 >= upper }.count
      let far = values.filter { $0 < upper && $0 <= r.far }.count
      let counts = [high, values.count - high - far, far]
      let colors: [Color] = [.blue,.orange,.gray]
      let labels = [wake ? "达到亮屏阈值" : "达到靠近阈值", "两条阈值之间", "达到离开阈值"]
      VStack(alignment: .leading, spacing: 12) {
        HStack {
          Text("信号分布").font(.headline)
          Spacer()
          Text("按采样次数").font(.caption).foregroundStyle(.secondary)
        }
        VStack(alignment: .leading, spacing: 12) {
          GeometryReader { g in
            HStack(spacing: 0) {
              ForEach(0..<3, id: \.self) { i in
                colors[i].frame(width: g.size.width * CGFloat(counts[i]) / CGFloat(values.count))
              }
            }.clipShape(Capsule())
          }.frame(height: 10).accessibilityHidden(true)
          ForEach(0..<3, id: \.self) { i in
            HStack {
              Circle().fill(colors[i]).frame(width: 9, height: 9)
              Text(labels[i])
              Spacer()
              Text("\(counts[i]) 次").monospacedDigit()
            }.font(.subheadline.weight(.medium))
          }
          Text("最低 \(low) dBm，" + (far == 0 ? "本段未降至离开阈值。" : "达到阈值的次数不代表离开次数。"))
            .font(.footnote).foregroundStyle(.secondary)
        }.padding(16).background(journal ? Journal.ink.opacity(0.045) : Color(uiColor: .secondarySystemGroupedBackground),
                                 in: RoundedRectangle(cornerRadius: 20))
      }
    }
  }
}
