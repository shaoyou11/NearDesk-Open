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
      .supportedFamilies([.accessoryRectangular, .accessoryCircular, .accessoryInline])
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
      if family == .accessoryCircular {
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
