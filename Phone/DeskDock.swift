import SwiftUI

struct DockScroll: ViewModifier {
  let visible: Bool
  @Binding var folded: Bool
  @State private var anchor: Int?
  @State private var dragging = false
  @Environment(\.accessibilityVoiceOverEnabled) private var spoken
  func body(content: Content) -> some View {
    content.onScrollGeometryChange(for: Int.self) { g in
      let limit = max(
        0,
        g.contentSize.height + g.contentInsets.top + g.contentInsets.bottom - g.containerSize.height
      )
      return Int(min(limit, max(0, g.contentOffset.y + g.contentInsets.top)))
    } action: { old, y in
      guard visible, dragging, !spoken else { return }
      let start = anchor ?? old
      if folded {
        anchor = max(start, old, y)
        if y < old && (max(start, old) - y >= 10 || y == 0) {
          folded = false
          anchor = y
        }
      } else {
        anchor = min(start, old, y)
        if y - min(start, old) >= 24 {
          folded = true
          anchor = y
        }
      }
    }
    .onScrollPhaseChange { _, phase in
      dragging = phase == .interacting
      if !dragging { anchor = nil }
    }
    .onChange(of: visible) { _, _ in
      anchor = nil
      dragging = false
    }
    .onChange(of: folded) { _, _ in anchor = nil }
  }
}

struct DeskDock: View {
  @Binding var tab: Int
  @Binding var folded: Bool
  let tint: Color
  @Namespace private var selection
  @Environment(\.accessibilityReduceMotion) private var quiet
  @Environment(\.accessibilityReduceTransparency) private var solid
  @Environment(\.accessibilityVoiceOverEnabled) private var spoken
  @State private var replay = 0
  private let titles = ["工位", "设备", "动态", "设置"]
  private var compact: Bool { folded && !spoken }
  private var spring: Animation? { quiet ? nil : .spring(duration: 0.38, bounce: 0.14) }
  var body: some View {
    HStack(spacing: 0) {
      ForEach(titles.indices, id: \.self) { i in
        let selected = tab == i
        Button {
          if compact {
            folded = false
          } else {
            tab = i
            replay += 1
          }
        } label: {
          VStack(spacing: 3) {
            DockMark(index: i, selected: selected, tint: tint, replay: replay)
              .frame(width: 24, height: 24)
            if !compact {
              Text(titles[i]).font(.caption2.weight(selected ? .bold : .medium))
                .lineLimit(1).minimumScaleFactor(0.7)
            }
          }
          .frame(maxWidth: .infinity).frame(height: 52).contentShape(Capsule())
          .background {
            if selected && !compact {
              Capsule().fill(.primary.opacity(0.08)).matchedGeometryEffect(
                id: "lens", in: selection)
            }
          }
        }
        .buttonStyle(Press()).foregroundStyle(Color.primary).accessibilityLabel(
          compact ? "展开导航，当前为" + titles[i] : titles[i]
        )
        .accessibilityAddTraits(selected ? .isSelected : [])
        .frame(width: compact ? (selected ? 52 : 0) : nil)
        .opacity(compact && !selected ? 0 : 1).clipped()
        .allowsHitTesting(!compact || selected).accessibilityHidden(compact && !selected)
      }
    }
    .foregroundStyle(Color.primary).padding(5)
    .frame(maxWidth: compact ? 62 : 358)
    .background { if solid { Capsule().fill(Color(uiColor: .secondarySystemGroupedBackground)) } }
    .modifier(DockMaterial())
    .frame(maxWidth: 358, alignment: .trailing)
    .animation(spring, value: compact)
    .animation(spring, value: tab)
  }
}

private struct DockMaterial: ViewModifier {
  @ViewBuilder func body(content: Content) -> some View {
    if #available(iOS 26, *) {
      content.glassEffect(.regular.interactive(), in: .capsule)
    } else {
      content.background(.regularMaterial, in: Capsule()).shadow(
        color: .black.opacity(0.1), radius: 8)
    }
  }
}

private struct DockMark: View {
  let index: Int
  let selected: Bool
  let tint: Color
  let replay: Int
  @Environment(\.accessibilityReduceMotion) private var quiet
  @Environment(\.colorScheme) private var scheme
  private var face: Color { scheme == .dark ? .black : .white }
  private var accent: Color { selected ? tint : face }
  var body: some View {
    let animate = selected && !quiet
    return mark.keyframeAnimator(
      initialValue: CGFloat(1), trigger: selected && !quiet ? replay : -1
    ) { view, t in
      view.scaleEffect(!animate ? 1 : 1 + 0.1 * sin(.pi * t))
        .rotationEffect(.degrees(index == 3 && animate ? 90 * Double(t - 1) : 0))
    } keyframes: { _ in
      MoveKeyframe(0)
      CubicKeyframe(1, duration: 0.44)
    }
  }
  @ViewBuilder private var mark: some View {
    ZStack {
      switch index {
      case 0:
        RoundedRectangle(cornerRadius: 5).frame(width: 23, height: 17)
        Capsule().fill(face).frame(width: 9, height: 2).offset(x: -4)
        Circle().fill(accent).frame(width: 4, height: 4).offset(x: 7)
          .symbolPulse(selected && !quiet, replay)
      case 1:
        ForEach(0..<4, id: \.self) { n in
          RoundedRectangle(cornerRadius: 3).fill(n == 0 && selected ? tint : Color.primary)
            .frame(width: 9, height: 9).offset(x: n % 2 == 0 ? -5.5 : 5.5, y: n < 2 ? -5.5 : 5.5)
            .rotationEffect(.degrees(selected && !quiet ? 90 : 0))
            .animation(
              quiet ? nil : .snappy(duration: 0.32).delay(0.025 * Double(n)), value: selected)
        }
      case 2:
        Circle().padding(1)
        Capsule().fill(face).frame(width: 2, height: 7).offset(y: -3).rotationEffect(.degrees(-60))
        Capsule().fill(accent).frame(width: 2.5, height: 9).offset(y: -4)
          .rotationEffect(.degrees(selected ? 50 : quiet ? 50 : -310))
          .animation(quiet ? nil : .smooth(duration: 0.48), value: selected)
      default:
        Image(systemName: "gearshape.fill").font(.system(size: 23, weight: .bold))
        Circle().frame(width: 11, height: 11)
        Capsule().fill(accent).frame(width: 2.5, height: 8).offset(y: -4).rotationEffect(
          .degrees(46))
      }
    }
  }
}
extension View {
  fileprivate func symbolPulse(_ enabled: Bool, _ count: Int) -> some View {
    keyframeAnimator(initialValue: CGFloat(1), trigger: enabled ? count : -1) { v, scale in
      v.scaleEffect(enabled ? scale : 1)
    } keyframes: { _ in
      CubicKeyframe(1.8, duration: 0.16)
      CubicKeyframe(1, duration: 0.23)
    }
  }
}
