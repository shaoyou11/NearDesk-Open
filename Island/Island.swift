import ActivityKit
import SwiftUI
import WidgetKit

@main struct BundleWidgets: WidgetBundle {
  var body: some Widget {
    LiveDesk()
    DeskWidget()
  }
}
struct LiveDesk: Widget {
  var body: some WidgetConfiguration {
    ActivityConfiguration(for: Pulse.self) { c in
      HStack(spacing: 14) {
        Image(systemName: c.isStale ? "icloud.slash" : c.state.symbol).font(.title2)
          .foregroundStyle(.mint)
          .frame(width: 48, height: 48).background(.mint.opacity(0.14), in: Circle())
        VStack(alignment: .leading, spacing: 5) {
          Text(c.attributes.name).font(.headline)
          Text(c.isStale ? "快照过期 · 点按刷新" : c.state.label).font(.subheadline)
        }
        Spacer()
        VStack(alignment: .trailing) {
          Text(c.state.stamp, style: .time).monospacedDigit()
          Text("更新于").font(.caption2).opacity(0.65)
        }
      }.padding().foregroundStyle(.white).activityBackgroundTint(
        Color(red: 0.05, green: 0.12, blue: 0.16)
      )
      .widgetURL(route(c.attributes.id))
    } dynamicIsland: { c in
      DynamicIsland {
        DynamicIslandExpandedRegion(.leading) {
          Label(c.attributes.name, systemImage: "macmini").font(.headline)
        }
        DynamicIslandExpandedRegion(.trailing) {
          Text(c.state.stamp, style: .time).foregroundStyle(.secondary)
        }
        DynamicIslandExpandedRegion(.bottom) {
          HStack {
            Label(
              c.isStale ? "待刷新" : c.state.label,
              systemImage: c.isStale ? "icloud.slash" : c.state.symbol
            ).foregroundStyle(.mint)
            Spacer()
            Link(
              destination: route(c.attributes.id, c.state.locked || c.isStale ? "home" : "lock")!
            ) {
              Text(c.state.locked || c.isStale ? "查看" : "锁定…").font(.subheadline.bold()).padding(
                .horizontal, 14
              ).padding(.vertical, 7).background(.white.opacity(0.15), in: Capsule())
            }
          }.padding(.horizontal, 6)
        }
      } compactLeading: {
        Image(systemName: "macmini").foregroundStyle(.mint)
      } compactTrailing: {
        Image(systemName: c.isStale ? "icloud.slash" : c.state.symbol).foregroundStyle(.mint)
      } minimal: {
        Image(systemName: c.isStale ? "icloud.slash" : c.state.symbol).foregroundStyle(.mint)
      }
      .widgetURL(route(c.attributes.id)).keylineTint(.mint)
    }
  }
}
struct DeskEntry: TimelineEntry {
  let date: Date
  let desk: Desk?
}
struct Provider: TimelineProvider {
  func placeholder(in context: Context) -> DeskEntry { DeskEntry(date: Date(), desk: nil) }
  func getSnapshot(in context: Context, completion: @escaping (DeskEntry) -> Void) {
    completion(entry())
  }
  func entry() -> DeskEntry {
    let ds = Sync.cloud.dictionaryRepresentation.keys.filter { $0.hasPrefix("desk.") }.compactMap {
      Sync.read($0) as Desk?
    }
    let selected = Sync.cloud.string(forKey: "widgetDesk")
    return DeskEntry(
      date: Date(),
      desk: ds.first { $0.id.uuidString == selected } ?? (ds.count == 1 ? ds.first : nil))
  }
  func getTimeline(in context: Context, completion: @escaping (Timeline<DeskEntry>) -> Void) {
    Sync.cloud.synchronize()
    let current = entry()
    var entries = [current]
    if let d = current.desk, d.recent {
      entries.append(DeskEntry(date: d.stamp.addingTimeInterval(151), desk: d))
    }
    completion(Timeline(entries: entries, policy: .after(Date().addingTimeInterval(900))))
  }
}
struct DeskWidget: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: "DeskStatus", provider: Provider()) { entry in
      WidgetFace(entry: entry).containerBackground(.fill.tertiary, for: .widget)
    }.configurationDisplayName("工位快照").description("查看最近一次同步，点按打开 NearDesk。")
      .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryCircular, .accessoryInline])
  }
}
struct WidgetFace: View {
  let entry: DeskEntry
  @Environment(\.widgetFamily) var family
  var body: some View {
    let d = entry.desk
    let fresh = d.map { $0.recent && entry.date.timeIntervalSince($0.stamp) < 150 } ?? false
    let symbol =
      fresh ? (d?.secure == true ? "lock.fill" : "lock.open.fill") : "arrow.clockwise.icloud"
    let label = fresh ? (d?.secure == true ? "已锁定" : "未锁定") : "待刷新"
    Group {
      if family == .systemSmall || family == .systemMedium {
        let classic = Sync.cloud.bool(forKey: "widgetClassic")
        HStack(spacing: 12) {
          VStack(alignment: .leading, spacing: 5) {
            Text(d?.name ?? "NearDesk").font(.subheadline.bold()).lineLimit(1)
            Text("今日在座").font(.caption).foregroundStyle(.secondary)
            Text(d.map { SecurityPlan.key($0.stamp) == SecurityPlan.key(entry.date)
              ? DeskDay.duration(DeskDay($0, now: entry.date).total) : "—" } ?? "—")
              .font(.title3.bold()).monospacedDigit().lineLimit(1).minimumScaleFactor(0.65)
            Label(label, systemImage: symbol).font(.caption.weight(.medium))
            if let d { Text(d.stamp, style: .time).font(.caption2).foregroundStyle(.secondary) }
          }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
          if family == .systemMedium {
            let items = d?.vitals?.batteries ?? []
            VStack(spacing: 6) {
              ForEach([true, false], id: \.self) { mouse in
                let preferred = d.flatMap { Sync.cloud.string(forKey: "widgetMouse." + $0.id.uuidString) } ?? "MX Vertical"
                let readings = items.filter { mouse ? $0.isMouse : $0.isKeyboard }
                let match = readings.filter { mouse && !preferred.isEmpty && $0.model == preferred }
                let item = (match.isEmpty ? readings : match).max { $0.sampled < $1.sampled }
                VStack(alignment: .leading, spacing: 3) {
                  Label(item?.model ?? (mouse ? "鼠标" : "键盘"), systemImage: mouse ? "computermouse" : "keyboard")
                    .font(.caption).lineLimit(1).minimumScaleFactor(0.75)
                  HStack(spacing: 4) {
                    Text(item?.percent.map { "\($0)%" } ?? "—").font(.headline.monospacedDigit())
                    if let item, !fresh || item.lastKnown == true { Text("上次").font(.caption2) }
                  }
                }.padding(7).frame(maxWidth: .infinity, alignment: .leading)
                  .background(classic ? Color.secondary.opacity(0.09) : (mouse ? Color.blue : Color.orange).opacity(0.18),
                    in: RoundedRectangle(cornerRadius: 13))
              }
            }.frame(maxWidth: .infinity)
          }
        }.padding(classic ? 0 : 8)
          .background(classic ? Color.clear : Color.green.opacity(0.15), in: RoundedRectangle(cornerRadius: 18))
      } else if family == .accessoryCircular {
        ZStack {
          AccessoryWidgetBackground()
          Image(systemName: symbol).font(.title2)
        }
      } else if family == .accessoryInline {
        Label("Mac · " + label, systemImage: symbol)
      } else {
        VStack(alignment: .leading) {
          Label(d?.name ?? "NearDesk", systemImage: symbol).font(.headline)
          HStack {
            Text(label)
            if let d { Text(d.stamp, style: .time) }
          }.font(.caption)
        }
      }
    }.widgetURL(route(d?.id)).privacySensitive()
  }
}
