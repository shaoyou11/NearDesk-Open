import AppKit
import CoreGraphics

enum Side: Int { case right, left, below, above }
func place(_ a: CGRect, _ b: CGSize, _ side: Side, _ offset: CGFloat) -> CGRect {
  let h = side.rawValue < 2
  let d = max(1 - (h ? b.height : b.width), min((h ? a.height : a.width) - 1, offset.rounded()))
  let x = h ? (side == .right ? a.maxX : a.minX - b.width) : a.minX + d
  let y = h ? a.minY + d : (side == .below ? a.maxY : a.minY - b.height)
  return CGRect(origin: CGPoint(x: x, y: y), size: b)
}
func valid(_ list: [CGRect]) -> Bool {
  guard !list.isEmpty else { return false }
  var seen: Set<Int> = [0]
  for i in list.indices {
    for j in 0..<i
    where list[i].intersects(list[j]) && list[i].intersection(list[j]).width > 0
      && list[i].intersection(list[j]).height > 0
    { return false }
  }
  for _ in list.indices {
    for i in list.indices where !seen.contains(i) {
      let r = list[i]
      if seen.contains(where: { j in
        let a = list[j]
        return ((r.minX == a.maxX || r.maxX == a.minX) && min(r.maxY, a.maxY) > max(r.minY, a.minY))
          || ((r.minY == a.maxY || r.maxY == a.minY) && min(r.maxX, a.maxX) > max(r.minX, a.minX))
      }) {
        seen.insert(i)
      }
    }
  }
  return seen.count == list.count
}
typealias ID = CGDirectDisplayID
struct Monitor {
  var id: ID
  var label: String
  var rect: CGRect
  var screen: NSScreen
}
func readScreens() -> [Monitor] {
  NSScreen.screens.compactMap { s -> Monitor? in
    guard let n = s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
      return nil
    }
    let id = n.uint32Value
    guard CGDisplayIsInMirrorSet(id) == 0, !CGDisplayBounds(id).isEmpty else { return nil }
    return Monitor(id: id, label: s.localizedName, rect: CGDisplayBounds(id), screen: s)
  }.sorted {
    ($0.id == CGMainDisplayID() ? 0 : 1, $0.id) < ($1.id == CGMainDisplayID() ? 0 : 1, $1.id)
  }
}
func apply(_ items: [Monitor], _ permanent: Bool) -> Bool {
  let current = readScreens()
  guard current.map({ $0.id }) == items.map({ $0.id }), items.first?.id == CGMainDisplayID(),
    valid(items.map { $0.rect }),
    zip(current, items).allSatisfy({ $0.rect.size == $1.rect.size })
  else { return false }
  var c: CGDisplayConfigRef?
  guard CGBeginDisplayConfiguration(&c) == .success, let c = c else { return false }
  for m in items.dropFirst() {
    guard CGConfigureDisplayOrigin(c, m.id, Int32(m.rect.minX), Int32(m.rect.minY)) == .success
    else {
      CGCancelDisplayConfiguration(c)
      return false
    }
  }
  return CGCompleteDisplayConfiguration(c, permanent ? .permanently : .forSession) == .success
}
class MapView: NSView {
  override var isFlipped: Bool { true }
  var rects: [CGRect] = []
  var selected = 1
  override func draw(_ dirtyRect: NSRect) {
    NSColor.quaternaryLabelColor.withAlphaComponent(0.07).setFill()
    NSBezierPath(roundedRect: bounds, xRadius: 14, yRadius: 14).fill()
    let all = rects.reduce(CGRect.null) { $0.union($1) }
    guard !all.isNull else { return }
    let k = min((bounds.width - 56) / all.width, (bounds.height - 50) / all.height)
    for (i, r) in rects.enumerated() {
      let f = CGRect(
        x: bounds.midX + (r.minX - all.midX) * k, y: bounds.midY + (r.minY - all.midY) * k,
        width: r.width * k, height: r.height * k
      ).insetBy(dx: 2, dy: 2)
      let path = NSBezierPath(roundedRect: f, xRadius: 7, yRadius: 7)
      (i == selected ? NSColor.controlAccentColor : NSColor.darkGray).setFill()
      path.fill()
      let str = "\(i+1)" + (i == 0 ? "  主屏" : "")
      let a: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: 15, weight: .medium), .foregroundColor: NSColor.white,
      ]
      let size = str.size(withAttributes: a)
      if size.width < f.width {
        str.draw(
          at: CGPoint(x: f.midX - size.width / 2, y: f.midY - size.height / 2), withAttributes: a)
      }
    }
  }
}
func alignment(_ delta: Int, _ h: Bool) -> String {
  if delta == 0 { return "✓ 对齐" }
  let direction = h ? (delta > 0 ? "↑" : "↓") : (delta > 0 ? "←" : "→")
  return "\(direction) \(abs(delta)) pt"
}
class Guide: NSView {
  var nearStart = false, delta = 0
  func badge() {
    let label = alignment(delta, h)
    let font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .semibold)
    let style: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.white]
    let size = label.size(withAttributes: style)
    let w = ceil(size.width) + 20
    let height: CGFloat = 24
    let x = h ? (nearStart ? 20 : bounds.width - w - 20) : mark - w / 2
    let y = h ? mark - height / 2 : (nearStart ? 36 : bounds.height - height - 36)
    let box = CGRect(
      x: max(8, min(x, bounds.width - w - 8)), y: max(8, min(y, bounds.height - height - 8)),
      width: w, height: height)
    let path = NSBezierPath(roundedRect: box, xRadius: 12, yRadius: 12)
    (delta == 0
      ? NSColor(calibratedRed: 0.01, green: 0.43, blue: 0.25, alpha: 0.98)
      : NSColor(white: 0.08, alpha: 0.95)).setFill()
    path.fill()
    NSColor.white.withAlphaComponent(0.55).setStroke()
    path.stroke()
    label.draw(at: CGPoint(x: box.minX + 10, y: box.midY - size.height / 2), withAttributes: style)
  }
  var h = true, mark: CGFloat = 0, name = "", active = false
  var update: ((CGFloat) -> Void)?
  override var isFlipped: Bool { true }
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
  override func mouseDragged(with e: NSEvent) {
    let p = convert(e.locationInWindow, from: nil)
    update?(h ? p.y : p.x)
  }
  override func draw(_ r: NSRect) {
    let color: NSColor = active ? .systemCyan : .systemRed
    color.setStroke()
    let p = NSBezierPath(rect: bounds.insetBy(dx: 3, dy: 3))
    p.lineWidth = 6
    p.stroke()
    let bar =
      h
      ? CGRect(x: 0, y: mark - 1, width: bounds.width, height: 2)
      : CGRect(x: mark - 1, y: 0, width: 2, height: bounds.height)
    NSColor.black.withAlphaComponent(0.6).setFill()
    bar.insetBy(dx: -1, dy: -1).fill()
    (delta == 0 ? NSColor.systemGreen : color).setFill()
    bar.fill()
    let a: [NSAttributedString.Key: Any] = [
      .font: NSFont.boldSystemFont(ofSize: 21), .foregroundColor: NSColor.white,
      .backgroundColor: NSColor.black,
    ]
    name.draw(
      at: CGPoint(x: bounds.midX - name.size(withAttributes: a).width / 2, y: 55), withAttributes: a
    )
    badge()
  }
}
class LayoutTool: NSObject, NSWindowDelegate {
  static var current: LayoutTool?
  static let shared = LayoutTool()
  var monitor: Any?
  func show() {
    Self.current = self
    if guide == nil { setup() } else if !win.isVisible { refresh() }
    win.makeKeyAndOrderFront(nil)
    NSApp.activate(ignoringOtherApps: true)
  }
  func windowWillClose(_ notification: Notification) {
    hide()
    if timer != nil { cancel() }
  }
  func shutdown() {
    if timer != nil { cancel() }
    hide()
  }
  let win = NSWindow(
    contentRect: NSRect(x: 0, y: 0, width: 600, height: 525),
    styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
  let ref = NSPopUpButton(), target = NSPopUpButton(), side = NSPopUpButton()
  let preview = MapView(), value = NSTextField(labelWithString: ""),
    info = NSTextField(labelWithString: "")
  let slider = NSSlider(), step = NSStepper()
  var screens = [Monitor](), draft = [Monitor](), panels = [NSPanel]()
  var test: NSButton!, guide: NSButton!, reset: NSButton!, reload: NSButton!
  var timer: Timer?, remain = 0, anchor: CGFloat = 0
  var i: Int { ref.indexOfSelectedItem }
  var j: Int { target.indexOfSelectedItem + 1 }
  var h: Bool { side.indexOfSelectedItem < 2 }
  var ok: Bool { screens.count > 1 && i >= 0 && j < screens.count && i != j }
  func put(_ v: NSView, _ x: Int, _ y: Int, _ w: Int, _ height: Int = 28, _ sel: Selector? = nil) {
    v.frame = NSRect(x: x, y: y, width: w, height: height)
    win.contentView!.addSubview(v)
    if let c = v as? NSControl, let s = sel {
      c.target = self
      c.action = s
    }
  }
  func button(_ t: String, _ x: Int, _ y: Int, _ w: Int, _ s: Selector) -> NSButton {
    let b = NSButton(title: t, target: self, action: s)
    put(b, x, y, w, 32)
    return b
  }
  func setup() {
    win.title = "DSPA 屏幕排列校准 1.3"
    win.delegate = self
    win.isReleasedWhenClosed = false
    put(preview, 20, 300, 560, 205)
    for (k, t) in ["参考屏", "移动的副屏", "副屏位置"].enumerated() {
      put(NSTextField(labelWithString: t), 24 + k * 207, 265, k == 2 ? 128 : 190, 20)
    }
    put(ref, 20, 235, 202, 28, #selector(selectScreen))
    put(target, 227, 235, 202, 28, #selector(selectScreen))
    put(side, 434, 235, 145, 28, #selector(direction))
    side.addItems(withTitles: ["右侧", "左侧", "下方", "上方"])
    put(value, 24, 199, 530, 22)
    value.font = .monospacedDigitSystemFont(ofSize: 14, weight: .medium)
    put(slider, 23, 165, 515, 25, #selector(move(_:)))
    put(step, 548, 164, 24, 28, #selector(move(_:)))
    slider.isContinuous = true
    step.valueWraps = false
    guide = button("实屏对齐", 18, 112, 115, #selector(toggle))
    reload = button("重新读取", 465, 112, 116, #selector(refresh))
    info.textColor = .secondaryLabelColor
    info.maximumNumberOfLines = 2
    info.lineBreakMode = .byWordWrapping
    put(info, 24, 60, 550, 44)
    reset = button("还原草稿", 308, 16, 122, #selector(cancel))
    test = button("试用排列", 435, 16, 147, #selector(confirm))
    win.center()
    refresh()
    monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
      guard let tool = self, tool.win.isKeyWindow else { return e }
      if !tool.panels.isEmpty && (tool.h ? [125, 126] : [123, 124]).contains(Int(e.keyCode)) {
        tool.slider.doubleValue += (e.keyCode == 126 || e.keyCode == 123) ? 1 : -1
        tool.move(tool.slider)
        return nil
      }
      if e.keyCode == 53 {
        if tool.timer != nil {
          tool.cancel()
        } else {
          tool.hide()
          tool.draw()
        }
        return nil
      }
      return e
    }
  }
  @objc func refresh() {
    hide()
    screens = readScreens()
    draft = screens
    ref.removeAllItems()
    target.removeAllItems()
    for (idx, m) in screens.enumerated() {
      let t = "\(idx+1) · \(m.label)"
      ref.addItem(withTitle: t)
      if idx > 0 { target.addItem(withTitle: t) }
    }
    selectScreen()
  }
  @objc func selectScreen() {
    hide()
    if i == j && i > 0 { ref.selectItem(at: 0) }
    if ok {
      let a = draft[i].rect
      let b = draft[j].rect
      side.selectItem(at: b.minX >= a.maxX ? 0 : b.maxX <= a.minX ? 1 : b.minY >= a.maxY ? 2 : 3)
    }
    configure()
    draw()
  }
  func configure() {
    guard ok else { return }
    let a = draft[i].rect
    let b = draft[j].rect
    for c in [slider as NSControl, step as NSControl] {
      let lo = Double(1 - (h ? b.height : b.width))
      let hi = Double((h ? a.height : a.width) - 1)
      if let s = c as? NSSlider {
        s.minValue = lo
        s.maxValue = hi
      }
      if let s = c as? NSStepper {
        s.minValue = lo
        s.maxValue = hi
      }
      c.doubleValue = h ? b.minY - a.minY : b.minX - a.minX
    }
  }
  @objc func direction() {
    hide()
    configure()
    move(slider)
  }
  @objc func move(_ c: NSControl) {
    guard ok else { return }
    draft[j].rect = place(
      draft[i].rect, draft[j].rect.size, Side(rawValue: side.indexOfSelectedItem)!, c.doubleValue)
    configure()
    draw()
  }
  func draw() {
    preview.rects = draft.map { $0.rect }
    preview.selected = j
    preview.needsDisplay = true
    for c: NSControl in [ref, target, side, step, slider, guide] {
      c.isEnabled = ok && timer == nil
    }
    reload.isEnabled = timer == nil
    let changed = screens.map { $0.rect } != draft.map { $0.rect }
    let legal = valid(preview.rects)
    test.isEnabled = ok && changed && legal
    reset.isEnabled = changed || !panels.isEmpty
    value.stringValue =
      ok ? (h ? "纵向偏移（向下为正）" : "横向偏移（向右为正）") + "   \(slider.integerValue) pt" : "需要两块或更多独立屏幕"
    info.stringValue =
      !ok
      ? "请连接第二块屏幕并开启扩展显示，再点「重新读取」。"
      : (!legal
        ? "屏幕重叠或断开。请调整位置，确保各屏幕边缘相连。"
        : panels.isEmpty
          ? "用滑块粗调，点上下箭头微调 1 pt。试用后 15 秒内未确认将自动还原。"
          : "拖动副屏线，方向键微调 1 pt。绿色表示当前桌面坐标一致，实际高度请看接缝。Esc 收起。")
    guard ok else { return }
    let refRect = screens[i].rect
    let auxRect = screens[j].rect
    let original = h ? auxRect.minY - refRect.minY : auxRect.minX - refRect.minX
    let delta = Int((original - slider.doubleValue).rounded())
    let span =
      h ? draft[i].rect.height - draft[j].rect.height : draft[i].rect.width - draft[j].rect.width
    let d = slider.doubleValue
    let edge =
      d == 0
      ? (h ? "顶部对齐" : "左边对齐") : d == span ? (h ? "底部对齐" : "右边对齐") : d == span / 2 ? "居中对齐" : ""
    value.stringValue =
      "草稿偏移 \(Int(d)) pt  \(edge)" + (panels.isEmpty ? "" : "    " + alignment(delta, h))
    if !panels.isEmpty {
      let length = h ? draft[i].rect.height : draft[i].rect.width
      let second = h ? draft[j].rect.height : draft[j].rect.width
      anchor = min(max(anchor, max(0, d) + 0.5), min(length, second + d) - 0.5)
      for (n, p) in panels.enumerated() {
        let v = p.contentView as! Guide
        v.delta = delta
        v.nearStart = (side.indexOfSelectedItem % 2 == 0) == (n == 1)
        v.mark = anchor - (n == 0 ? 0 : slider.doubleValue)
        v.needsDisplay = true
      }
    }
  }
  func hide() {
    for p in panels { p.orderOut(nil) }
    panels = []
    guide?.title = "实屏对齐"
    win.level = .normal
  }
  @objc func toggle() {
    if !panels.isEmpty {
      hide()
      draw()
      return
    }
    guard ok else { return }
    let len = h ? draft[i].rect.height : draft[i].rect.width
    let other = h ? draft[j].rect.height : draft[j].rect.width
    anchor = (max(0, slider.doubleValue) + min(len, other + slider.doubleValue)) / 2
    win.level = .floating
    for k in [i, j] {
      let p = NSPanel(
        contentRect: screens[k].screen.frame, styleMask: [.borderless, .nonactivatingPanel],
        backing: .buffered, defer: false)
      p.isOpaque = false
      p.backgroundColor = NSColor.black.withAlphaComponent(0.06)
      p.hasShadow = false
      let v = Guide(frame: p.contentView!.bounds)
      v.h = h
      v.active = k == j
      v.name = k == i ? "  \(k+1)  参考屏  " : "  \(k+1)  移动屏  "
      v.update = { [weak self] pos in
        guard let s = self, s.ok else { return }
        if k == s.i {
          s.anchor = min(
            min(len - 2, other + s.slider.doubleValue - 2),
            max(max(2, s.slider.doubleValue + 2), pos))
          s.draw()
        } else {
          s.slider.doubleValue = s.anchor - min(other - 1, max(1, pos))
          s.move(s.slider)
        }
      }
      p.contentView = v
      p.orderFront(nil)
      panels.append(p)
    }
    guide.title = "收起对齐线"
    win.makeKeyAndOrderFront(nil)
    draw()
  }
  @objc func cancel() {
    let success = timer == nil || apply(screens, false)
    finish()
    info.stringValue = success ? "已还原。" : "屏幕状态已变化，请在系统设置中检查排列。"
  }
  func finish() {
    timer?.invalidate()
    timer = nil
    reset.title = "还原草稿"
    test.title = "试用排列"
    refresh()
  }
  @objc func confirm() {
    if timer != nil {
      if apply(draft, true) {
        finish()
        info.stringValue = "已保存到 macOS 显示器设置。"
      } else {
        cancel()
        info.stringValue = "保存失败，请检查系统显示器设置。"
      }
      return
    }
    hide()
    guard readScreens().map({ $0.rect }) == screens.map({ $0.rect }), apply(draft, false) else {
      refresh()
      info.stringValue = "无法试用排列，请检查连接及镜像设置。"
      return
    }
    remain = 15
    reset.title = "立即还原"
    test.title = "保留排列"
    timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
      guard let s = self else { return }
      s.remain -= 1
      if s.remain <= 0 { s.cancel() } else { s.info.stringValue = "\(s.remain) 秒后自动还原，确认后才会保存。" }
    }
    draw()
    info.stringValue = "15 秒后自动还原，确认后才会保存。"
  }
  func windowDidMiniaturize(_ notification: Notification) {
    hide()
    draw()
  }
}
