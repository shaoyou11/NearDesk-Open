import SwiftUI

extension EnvironmentValues {
  @Entry var journalStyle = false
}
extension Notification.Name {
  static let deskHistory = Notification.Name("NearDesk.ShowHistory")
}
struct DeskPress: ButtonStyle {
  @Environment(\.accessibilityReduceMotion) var reduced
  func makeBody(configuration: Configuration) -> some View {
    configuration.label.scaleEffect(configuration.isPressed && !reduced ? 0.969 : 1)
      .opacity(configuration.isPressed ? 0.73 : 1)
      .animation(reduced ? nil : .snappy(duration: 0.16), value: configuration.isPressed)
  }
}
struct DeskPage<Content: View>: View {
  @ViewBuilder var content: Content
  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 14) { content }
        .padding(.horizontal, 22).padding(.vertical, 15)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .toggleStyle(DeskToggle())
    }.frame(maxWidth: .infinity, maxHeight: .infinity)
  }
}
struct DeskToggle: ToggleStyle {
  func makeBody(configuration: Configuration) -> some View {
    HStack(spacing: 10) {
      configuration.label
      Spacer(minLength: 4)
      Toggle(isOn: configuration.$isOn) { configuration.label }.labelsHidden().toggleStyle(.switch)
    }.frame(minHeight: 25)
  }
}
struct DeskCard<Content: View>: View {
  @Environment(\.journalStyle) private var journal
  let tone: Color
  let title: String
  let content: Content
  init(_ title: String = "", tone: Color = Paper.soft, @ViewBuilder content: () -> Content) {
    self.tone = tone
    self.title = title
    self.content = content()
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      if !title.isEmpty {
        if journal,
          let symbol = [
            "离开工位": "figure.walk.departure", "回到工位": "figure.walk.arrival",
            "信号阈值": "slider.horizontal.3", "在座校准": "scope", "当前屏幕": "display",
            "多屏排列": "rectangle.3.group",
            "屏幕事件": "sun.max", "设备与连接": "key", "信号源": "cable.connector", "外观": "paintpalette",
            "iPhone 联动": "iphone", "后台运行": "power",
          ][title]
        {
          Label(title, systemImage: symbol).font(.headline)
        } else {
          Text(title).font(.headline)
        }
      }
      content
    }.padding(.horizontal, 16).padding(.vertical, 13)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(
        journal ? tone : Color(nsColor: .controlBackgroundColor).opacity(0.83),
        in: RoundedRectangle(cornerRadius: 16)
      )
      .overlay(
        RoundedRectangle(cornerRadius: 16).strokeBorder(Color.primary.opacity(journal ? 0 : 0.06)))
  }
}
struct GeneralLabel: View {
  @Environment(\.deskTheme) private var theme
  @Environment(\.colorScheme) private var scheme
  let icon: String
  let title: String

  var body: some View {
    HStack(spacing: 9) {
      Image(systemName: icon).frame(width: 20).foregroundStyle(theme.accent(scheme))
      Text(title)
    }.frame(minHeight: 25)
  }
}
struct DeskBadge: View {
  @Environment(\.deskTheme) var theme
  @Environment(\.colorScheme) var scheme
  let symbol: String
  var body: some View {
    Image(systemName: symbol).font(.system(size: 19, weight: .medium)).foregroundStyle(
      theme.accent(scheme)
    )
    .frame(width: 40, height: 40).background(
      theme.accent(scheme).opacity(0.11), in: RoundedRectangle(cornerRadius: 12))
  }
}
struct DeskValue: View {
  let title: String
  let icon: String
  @Binding var value: Int
  let range: ClosedRange<Int>
  var step = 1
  var unit = ""
  @Environment(\.accessibilityReduceMotion) var reduced
  @Environment(\.deskTheme) var theme
  @Environment(\.colorScheme) var scheme
  private func adjust(_ sign: Int) -> some View {
    let off = sign < 0 ? value <= range.lowerBound : value >= range.upperBound
    return Button {
      value = min(range.upperBound, max(range.lowerBound, value + sign * step))
    } label: {
      Image(systemName: sign < 0 ? "minus" : "plus").font(.system(size: 11, weight: .semibold))
        .foregroundStyle(off ? Color.secondary.opacity(0.45) : theme.accent(scheme))
        .frame(width: 26, height: 26).background(theme.accent(scheme).opacity(0.09), in: Circle())
    }.buttonStyle(DeskPress()).disabled(off).accessibilityLabel((sign < 0 ? "减少" : "增加") + title)
  }
  var body: some View {
    HStack(spacing: 12) {
      Image(systemName: icon).frame(width: 20).foregroundStyle(theme.accent(scheme))
      Text(title).frame(width: 86, alignment: .leading)
      Slider(
        value: Binding(
          get: { Double(value) },
          set: { next in
            let snapped =
              range.lowerBound + Int(((next - Double(range.lowerBound)) / Double(step)).rounded())
              * step
            if snapped != value { value = min(range.upperBound, max(range.lowerBound, snapped)) }
          }),
        in: Double(range.lowerBound)...Double(range.upperBound)
      ) { Text(title) }.labelsHidden()
      adjust(-1)
      Text("\(value)" + unit).monospacedDigit().fontWeight(.medium).frame(width: 72)
        .contentTransition(.numericText(value: Double(value))).animation(
          reduced ? nil : .smooth(duration: 0.16), value: value)
      adjust(1)
    }.frame(height: 32)
  }
}

struct C3Details: View {
  @ObservedObject var p: Preferences
  private func stat(_ title: String, value: String) -> some View {
    HStack {
      Text(title).foregroundStyle(.secondary)
      Spacer()
      Text(value).fontWeight(.medium)
    }
  }
  var body: some View {
    TimelineView(.periodic(from: Date(), by: 1)) { _ in
      VStack(alignment: .leading, spacing: 10) {
        HStack {
          DeskBadge(symbol: "cpu")
          VStack(alignment: .leading) {
            Text("ESP32-C3").font(.headline)
            Text(p.mode < 0 ? "USB 离线" : "USB · 115200 波特").foregroundStyle(.secondary)
          }
        }
        Divider()
        stat("固件版本", value: p.firmware.isEmpty ? "未报告" : "v" + p.firmware)
        let a = p.telemetry
        if a.count == 6 {
          stat(
            "运行时长", value: String(format: "%02d:%02d:%02d", a[0] / 3600, a[0] / 60 % 60, a[0] % 60))
          stat("处理器", value: "\(a[4]) MHz · Rev \(a[5])")
          stat("闪存", value: "\(a[3]/1_048_576) MB")
          stat("可用堆内存", value: "\(a[1]/1024) KB · 最低 \(a[2]/1024) KB")
        }
        let b = p.latestSample
        if p.mode >= 0 && b.count == 6 {
          Divider()
          stat("iPhone", value: p.mode == 2 ? "已绑定" : "等待绑定")
          stat("蓝牙扫描", value: b[1] == 1 && b[4] < 12000 ? "运行中" : "暂停")
          stat("最近手机信号", value: b[3] > 3_600_000 ? "暂无" : "\(b[2]) dBm · \(b[3]/1000) 秒前")
          stat("本次运行收到广播", value: "\(b[5]) 次")
        }
      }.monospacedDigit().padding(18).frame(width: 344)
    }
  }
}

struct DeskChoices: View {
  @Environment(\.deskTheme) private var theme
  @Environment(\.colorScheme) private var scheme
  let title: String
  let icon: String
  let values: [Int]
  @Binding var selection: Int
  let label: (Int) -> String
  var body: some View {
    HStack(spacing: 12) {
      Image(systemName: icon).frame(width: 20).foregroundStyle(theme.accent(scheme))
      Text(title)
      Spacer(minLength: 0)
      DeskSegments(title: title, values: values, selection: $selection, label: label).frame(
        width: 378)
    }
  }
}

struct DeskSegments<Value: Hashable>: View {
  let title: String
  let values: [Value]
  @Binding var selection: Value
  let label: (Value) -> String
  @Environment(\.deskTheme) private var theme
  @Environment(\.accessibilityReduceMotion) private var reduced
  @Environment(\.journalStyle) private var journal
  @Namespace private var highlight

  var body: some View {
    HStack(spacing: 2) {
      ForEach(values, id: \.self) { option in
        let active = option == selection
        Button {
          guard !active else { return }
          withAnimation(reduced ? nil : .snappy(duration: 0.2)) { selection = option }
        } label: {
          Text(label(option)).monospacedDigit().fontWeight(active ? .semibold : .regular)
            .foregroundStyle(
              journal ? (active ? Paper.green : Paper.ink) : (active ? Color.white : Color.primary)
            )
            .frame(maxWidth: .infinity, minHeight: 28)
            .contentShape(Rectangle())
        }.buttonStyle(DeskPress())
          .background {
            if active {
              RoundedRectangle(cornerRadius: 8)
                .fill(
                  LinearGradient(
                    colors: journal ? [Paper.base, Paper.base] : theme.gradient,
                    startPoint: .leading, endPoint: .trailing)
                )
                .matchedGeometryEffect(id: "selected", in: highlight)
            }
          }.accessibilityAddTraits(active ? .isSelected : [])
      }
    }.padding(3)
      .background(Color.secondary.opacity(0.1), in: RoundedRectangle(cornerRadius: 11))
      .animation(reduced ? nil : .snappy(duration: 0.2), value: selection)
      .accessibilityElement(children: .contain).accessibilityLabel(title)
  }
}
