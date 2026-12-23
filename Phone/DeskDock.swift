import SwiftUI

struct DockScroll: ViewModifier {
  let visible: Bool
  @Binding var folded: Bool
  var pull: ((CGFloat, Bool) -> Void)?
  var release: (() -> Void)?
  @State private var anchor: Int?
  @State private var dragging = false
  @Environment(\.accessibilityVoiceOverEnabled) private var spoken
  func body(content: Content) -> some View {
    content.onScrollGeometryChange(for: Int.self) { g in
      let limit = max(
        0,
        g.contentSize.height + g.contentInsets.top + g.contentInsets.bottom - g.containerSize.height
      )
      return Int(min(limit, g.contentOffset.y + g.contentInsets.top))
    } action: { previous, offset in
      guard visible else { return }
      if offset < 0 || previous < 0 { pull?(CGFloat(max(0, -offset)), dragging) }
      guard dragging, !spoken else { return }
      let old = max(0, previous)
      let y = max(0, offset)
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
      if visible && dragging && phase != .interacting { release?() }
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
  let classicTint: Color?
  @GestureState(resetTransaction: Transaction(animation: .spring(duration: 0.46, bounce: 0.10)))
  private var drag: CGFloat?
  @State private var barWidth: CGFloat = 348
  @Environment(\.layoutDirection) private var direction
  @Environment(\.accessibilityReduceMotion) private var quiet
  @Environment(\.accessibilityReduceTransparency) private var solid
  @Environment(\.accessibilityVoiceOverEnabled) private var spoken
  @State private var replay = 0
  private let titles = ["工位", "设备", "动态", "设置"]
  private var compact: Bool { folded && !spoken }
  private var spring: Animation? { quiet ? nil : .spring(duration: 0.38, bounce: 0.14) }
  var body: some View {
    let position = drag ?? CGFloat(tab)
    let physical = direction == .rightToLeft ? 3 - position : position
    let width = max(1, barWidth / CGFloat(titles.count))
    return HStack(spacing: 0) {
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
            DockMark(index: i, selected: selected, classicTint: classicTint, replay: replay)
              .frame(width: 24, height: 24)
            if !compact {
              Text(titles[i]).font(.caption2.weight(selected ? .bold : .medium))
                .lineLimit(1).minimumScaleFactor(0.7)
            }
          }
          .frame(maxWidth: .infinity).frame(height: 52).contentShape(Capsule())
        }
        .buttonStyle(Press()).foregroundStyle(classicTint == nil ? Journal.ink : Color.primary).accessibilityLabel(
          compact ? "展开导航，当前为" + titles[i] : titles[i]
        )
        .accessibilityAddTraits(selected ? .isSelected : [])
        .frame(width: compact ? (selected ? 52 : 0) : nil)
        .opacity(compact && !selected ? 0 : 1).clipped()
        .allowsHitTesting(!compact || selected).accessibilityHidden(compact && !selected)
      }
    }
    .foregroundStyle(classicTint == nil ? Journal.ink : Color.primary)
    .onGeometryChange(for: CGFloat.self) {
      $0.size.width
    } action: {
      barWidth = $0
    }
    .modifier(
      DeskLens(
        position: physical, press: drag == nil ? 0 : 1, width: width,
        compact: compact, classic: classicTint != nil, effects: !quiet && !solid)
    )
    .contentShape(Capsule())
    .highPriorityGesture(
      DragGesture(minimumDistance: 4, coordinateSpace: .local)
        .updating($drag) { value, state, _ in
          guard !compact, !spoken, !quiet,
            abs(value.translation.width) > abs(value.translation.height)
          else { return }
          let rtl = direction == .rightToLeft
          let origin =
            (rtl ? barWidth - value.startLocation.x : value.startLocation.x) / width - 0.5
          let start = abs(origin - CGFloat(tab)) < 0.5 ? CGFloat(tab) : origin
          state = min(3, max(0, start + (rtl ? -1 : 1) * value.translation.width / width))
        }.onEnded { value in
          guard !compact, !spoken, abs(value.translation.width) > abs(value.translation.height)
          else { return }
          let x = direction == .rightToLeft ? barWidth - value.location.x : value.location.x
          let destination = min(3, max(0, Int(x / width)))
          if tab != destination {
            tab = destination
            replay += 1
          }
        }, including: compact || spoken ? .subviews : .all
    )
    .padding(5)
    .frame(maxWidth: compact ? 62 : 358)
    .background { if solid { Capsule().fill(Color(uiColor: .secondarySystemGroupedBackground)) } }
    .modifier(DockMaterial())
    .frame(maxWidth: 358, alignment: .trailing)
    .animation(spring, value: compact)
    .animation(quiet ? nil : .smooth(duration: 0.52), value: tab)
  }
}

private struct DeskLens: AnimatableModifier {
  var position: CGFloat
  var press: CGFloat
  let width: CGFloat
  let compact: Bool
  let classic: Bool
  let effects: Bool
  var animatableData: AnimatablePair<CGFloat, CGFloat> {
    get { .init(position, press) }
    set {
      position = newValue.first
      press = newValue.second
    }
  }
  func body(content: Content) -> some View {
    let phase = min(3, max(0, position)) / 3
    let travel = effects ? abs(sin(phase * 3 * .pi)) : 0
    let lift = effects ? min(1, max(travel, press)) : 0
    let lens = CGSize(width: width * (1 + 0.20 * travel), height: 52 + 4 * lift)
    let center = CGPoint(x: (position + 0.5) * width, y: 26)
    return
      content
      .layerEffect(
        ShaderLibrary.deskLens(.float2(center), .float2(lens), .float(Float(lift))),
        maxSampleOffset: CGSize(width: 10, height: 8), isEnabled: !compact && lift > 0.001
      )
      .background {
        if !compact {
          Capsule().fill(classic ? Color.primary.opacity(0.15 + 0.065 * Double(lift)) : Journal.paper(0xD6F4C3, 0x22533D))
            .overlay { Capsule().fill(Color.green.opacity(classic ? 0 : 0.12 * Double(lift))) }
            .overlay { Capsule().strokeBorder(.white.opacity(0.58 * Double(lift)), lineWidth: 1) }
            .frame(width: lens.width, height: lens.height).position(center)
            .allowsHitTesting(false)
        }
      }
  }
}

private struct DockMaterial: ViewModifier {
  @ViewBuilder func body(content: Content) -> some View {
    if #available(iOS 26, *) {
      content.background { Capsule().fill(.clear).glassEffect(.regular, in: .capsule) }
    } else {
      content.background(.regularMaterial, in: Capsule()).shadow(
        color: .black.opacity(0.1), radius: 8)
    }
  }
}

private struct DockMark: View {
  @AppStorage("iconMotion") private var iconMotion = true
  let index: Int
  let selected: Bool
  let classicTint: Color?
  private var tint: Color { classicTint ?? Journal.paper(0x74DFA4, 0x146D4A) }
  private var ink: Color { classicTint != nil ? Color.primary : selected ? Journal.paper(0x217653, 0xB8F4CD) : Journal.ink }
  let replay: Int
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  private var quiet: Bool { reduceMotion || !iconMotion }
  @Environment(\.colorScheme) private var scheme
  private var face: Color { scheme == .dark ? .black : .white }
  private var accent: Color { selected ? tint : face }
  var body: some View {
    let animate = selected && !quiet
    return mark.foregroundStyle(ink).keyframeAnimator(
      initialValue: CGFloat(1), trigger: selected && !quiet ? replay : -1
    ) { view, t in
      view.scaleEffect(!animate ? 1 : 1 + 0.1 * sin(.pi * t))
        .rotationEffect(.degrees(index == 3 && animate ? 360 * Double(t) : 0))
    } keyframes: { _ in
      MoveKeyframe(0)
      CubicKeyframe(1, duration: index == 3 ? 0.58 : 0.44)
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
          RoundedRectangle(cornerRadius: 3).fill(n == 0 && selected ? tint : ink)
            .frame(width: 9, height: 9).offset(x: n % 2 == 0 ? -5.5 : 5.5, y: n < 2 ? -5.5 : 5.5)
            .rotationEffect(.degrees(selected && !quiet ? 90 : 0))
            .animation(
              quiet ? nil : .snappy(duration: 0.32).delay(0.025 * Double(n)), value: selected)
        }
      case 2:
        let spin = selected && !quiet
        Circle().padding(1)
        Capsule().fill(face).frame(width: 2, height: 7).offset(y: -3).rotationEffect(.degrees(-60))
        Capsule().fill(accent).frame(width: 2.5, height: 9).offset(y: -4)
          .keyframeAnimator(initialValue: 360.0, trigger: spin ? replay : -1) { hand, turn in
            hand.rotationEffect(.degrees(50 + (spin ? turn : 0)))
          } keyframes: { _ in
            MoveKeyframe(0.0)
            CubicKeyframe(360.0, duration: 0.56)
          }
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
