import SwiftUI

let folder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(
  "Library/Application Support/TouchFishOpen")
func save(_ snap: Snapshot) throws -> URL {
  try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
  let url = folder.appendingPathComponent(
    "第一层-\(Int(Date().timeIntervalSince1970))-\(UUID().uuidString.prefix(4)).json")
  try JSONEncoder().encode(snap).write(to: url, options: .atomic)
  return url
}
func latestBackup() -> Snapshot? {
  if let data = UserDefaults.standard.data(forKey: "TouchFishVerified"),
    let snap = try? JSONDecoder().decode(Snapshot.self, from: data), snap.bindings.count == 8,
    snap.bindings.allSatisfy({ $0.mode == 2 ? $0.bytes.count == 1 : $0.bytes.count == 8 })
  {
    return snap
  }
  guard
    let list = try? FileManager.default.contentsOfDirectory(
      at: folder, includingPropertiesForKeys: nil)
  else { return nil }
  for f in list.filter({ $0.pathExtension == "json" && $0.lastPathComponent.hasPrefix("第一层-") })
    .sorted(by: { $0.lastPathComponent > $1.lastPathComponent })
  {
    if let data = try? Data(contentsOf: f),
      let b = try? JSONDecoder().decode(Snapshot.self, from: data),
      b.bindings.count == 8,
      b.bindings.allSatisfy({ $0.mode == 2 ? $0.bytes.count == 1 : $0.bytes.count == 8 })
    {
      return b
    }
  }
  return nil
}
struct Panel: View {
  @Environment(\.journalStyle) private var journal
  @Environment(\.deskTheme) private var theme
  @Environment(\.colorScheme) private var scheme
  @ObservedObject var local = Remaps.shared
  @Environment(\.accessibilityReduceMotion) var reduceMotion
  @State var hovered: Int?
  @State var offline: Snapshot?
  @State var page = 0
  @State var snap: Snapshot?
  @State var busy = false
  @State var status = "请用 USB 连接键盘"
  @State var selected = 0
  @State var code: UInt8 = 41
  @State var flags: UInt8 = 0
  @State var special = false
  @State var action: UInt8 = 10
  @State var confirm = false
  @State var undo: BindingData?
  @ObservedObject var link = KeyboardLink.shared
  func updateLink() {
    guard !busy else { return }
    if link.state == "USB 已连接" {
      refresh()
    } else {
      snap = nil
      undo = nil
      offline = latestBackup()
      status = offline == nil ? "首次使用请通过 USB 读取键位" : "基础键位来自 USB 备份"
      if let offline { choose(selected, local.effective(offline.bindings[selected])) }
    }
  }
  var proposed: BindingData {
    special
      ? BindingData(mode: 2, bytes: [action])
      : BindingData(mode: 1, bytes: [flags, 0, code, 0, 0, 0, 0, 0])
  }
  func choose(_ k: Int, _ v: BindingData) {
    selected = k
    special = v.mode == 2
    action = special && media[v.bytes[0]] != nil ? v.bytes[0] : 10
    flags = v.mode == 1 ? v.bytes[0] & 15 : 0
    code = v.mode == 1 && (4..<names.count).contains(Int(v.bytes[2])) ? v.bytes[2] : 41
  }
  func refresh(_ next: BindingData? = nil) {
    busy = true
    let k = selected
    let previous = snap
    status = next == nil ? "正在读取键盘…" : "正在备份并校验…"
    DispatchQueue.global().async {
      do {
        let board = try Board()
        let current = try board.snapshot()
        var result = current
        if let next, let previous {
          guard current.bindings == previous.bindings, current.version == previous.version else {
            throw Issue("配置已变化，请重新读取")
          }
          _ = try save(current)
          try board.change(k, current.bindings[k], next)
          result = try board.snapshot()
          var expected = current.bindings
          expected[k] = next
          guard result.bindings == expected else { throw Issue("回读不符，请检查备份") }
        }
        let checked = result
        DispatchQueue.main.async {
          offline = nil
          guard link.state == "USB 已连接" else {
            busy = false
            updateLink()
            return
          }
          snap = checked
          if let data = try? JSONEncoder().encode(checked) {
            UserDefaults.standard.set(data, forKey: "TouchFishVerified")
          }
          choose(k, checked.bindings[k])
          undo = next == nil ? nil : current.bindings[k]
          status = next == nil ? "已读取第一层 · 8 个动作" : "已备份并校验全部 8 个动作"
          busy = false
        }
      } catch {
        DispatchQueue.main.async {
          snap = nil
          offline = latestBackup()
          status = error.localizedDescription + (offline == nil ? "" : " · 显示上次备份")
          busy = false
        }
      }
    }
  }
  var online: Bool { link.state == "蓝牙已连接" }
  var keys: Snapshot? { snap ?? offline }
  func key(_ k: Int) -> BindingData? {
    guard let b = keys?.bindings[k] else { return nil }
    return snap == nil && online ? local.effective(b) : b
  }
  var header: some View {
    HStack(spacing: 12) {
      Image(systemName: "keyboard").font(.system(size: 23, weight: .medium)).foregroundStyle(
        theme.accent(scheme)
      )
      .frame(width: 46, height: 46).background(
        theme.accent(scheme).opacity(0.1), in: RoundedRectangle(cornerRadius: 14))
      VStack(alignment: .leading, spacing: 4) {
        Text("TouchFish III").font(.system(size: 21, weight: .semibold))
        HStack(spacing: 7) {
          Circle().fill(link.state.hasSuffix("已连接") ? Color.green : Color.secondary).frame(
            width: 7, height: 7)
          Text(link.state)
          if let v = keys?.version { Text("·  " + v) }
        }.font(.callout).foregroundStyle(.secondary)
      }
      Spacer()
      DeskSegments(title: "配件设置", values: [0, 1], selection: $page) { $0 == 0 ? "键位" : "无线诊断" }
        .frame(width: 180)
      Button {
        link.poll()
        if link.state == "USB 已连接" { refresh() }
      } label: {
        Image(systemName: "arrow.clockwise").frame(width: 22, height: 25)
      }.buttonStyle(.bordered).buttonBorderShape(.circle).disabled(busy).help("重新读取")
    }
  }
  func tile(_ k: Int) -> some View {
    let focus = selected == k
    return Button {
      if let b = key(k) {
        withAnimation(reduceMotion ? nil : .snappy(duration: 0.18)) {
          choose(k, b)
          undo = nil
        }
        local.message = ""
      }
    } label: {
      VStack(spacing: 9) {
        HStack(spacing: 5) {
          if k >= 5 {
            Image(systemName: ["button.programmable", "rotate.left", "rotate.right"][k - 5])
          }
          Text(labels[k]).font(.system(size: 12, weight: .medium))
        }.foregroundStyle(focus ? Color.white.opacity(0.9) : Color.secondary)
        Text(key(k)?.label ?? "—").font(
          .system(size: k < 5 ? 21 : 15, weight: .semibold, design: .rounded)
        ).lineLimit(1).minimumScaleFactor(0.6)
      }.frame(maxWidth: .infinity).frame(height: k < 5 ? 86 : 68)
        .foregroundStyle(focus ? Color.white : Color.primary)
        .background {
          if focus {
            RoundedRectangle(cornerRadius: 14).fill(
              LinearGradient(
                colors: theme.gradient, startPoint: .topLeading, endPoint: .bottomTrailing))
          } else {
            RoundedRectangle(cornerRadius: 14).fill(Color(nsColor: .controlBackgroundColor))
          }
        }.overlay(
          RoundedRectangle(cornerRadius: 14).stroke(
            hovered == k ? theme.accent(scheme).opacity(0.75) : Color.primary.opacity(0.08))
        )
        .shadow(color: .black.opacity(0.09), radius: 1, y: 2)
        .onHover { hovered = $0 ? k : nil }
    }.buttonStyle(DeskPress())
  }
  @ViewBuilder var bluetoothEditor: some View {
    if let base = offline?.bindings[selected], let source = HIDMap.usage(base),
      let current = key(selected)
    {
      let pick =
        base.mode == 1
        ? BindingData(mode: 1, bytes: [base.bytes[0], 0, code, 0, 0, 0, 0, 0])
        : BindingData(mode: 2, bytes: [action])
      let repeated = offline?.bindings.filter { HIDMap.usage($0) == source }.count != 1
      HStack {
        Text(labels[selected]).font(.headline)
        Text(current.label).foregroundStyle(.secondary)
        Image(systemName: "arrow.right").foregroundStyle(.tertiary)
        Text(pick.label).font(.headline).foregroundStyle(theme.accent(scheme))
        Spacer()
        Label("仅此 Mac", systemImage: "macmini").font(.callout.weight(.medium)).foregroundStyle(
          .secondary)
      }
      Divider()
      HStack {
        if base.mode == 1 {
          Text("主键")
          Picker("主键", selection: $code) {
            ForEach(4..<names.count, id: \.self) { i in Text(names[i]).tag(UInt8(i)) }
          }.labelsHidden().frame(width: 144)
        } else {
          Text("媒体键")
          Picker("媒体键", selection: $action) {
            ForEach(media.keys.sorted(), id: \.self) { v in Text(media[v]!).tag(v) }
          }.labelsHidden().frame(width: 144)
        }
        Spacer()
        if local.saved[source] != nil {
          Button("还原") {
            var map = local.saved
            map[source] = nil
            local.apply(map)
            choose(selected, base)
          }
        }
        Button("应用到 Mac") {
          if let dest = HIDMap.usage(pick) {
            var map = local.saved
            map[source] = source == dest ? nil : dest
            local.apply(map)
          }
        }.buttonStyle(.borderedProminent).disabled(repeated || pick == current || local.busy)
      }
      Divider()
      Text(
        repeated
          ? "该主键被多个动作共用，请连接 USB 分别设置。"
          : base.mode == 1
            ? "原始输出为 " + base.label + "。保留原修饰键，蓝牙重连后重新应用。" : "原始输出为 " + base.label + "。只对这把蓝牙键盘生效。"
      ).font(.callout).foregroundStyle(.secondary)
    } else {
      Text("请先连接 USB 读取这把键盘的当前设置。")
    }
  }
  var editor: some View {
    VStack(alignment: .leading, spacing: 16) {
      VStack(spacing: 11) {
        HStack(spacing: 10) { ForEach(0..<5, id: \.self) { tile($0) } }
        HStack(spacing: 10) { ForEach(5..<8, id: \.self) { tile($0) } }
      }.padding(14).background(
        journal ? Paper.sky : Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 22))
      VStack(alignment: .leading, spacing: 14) {
        if snap != nil {
          HStack {
            DeskSegments(title: "按键类型", values: [false, true], selection: $special) {
              $0 ? "媒体键" : "快捷键"
            }.frame(width: 160)
            Spacer()
            if special {
              Picker("功能", selection: $action) {
                ForEach(media.keys.sorted(), id: \.self) { v in Text(media[v]!).tag(v) }
              }.frame(width: 200)
            } else {
              ForEach(0..<4, id: \.self) { i in
                let mask = UInt8(1 << i)
                Toggle(
                  mods[i], isOn: Binding(get: { flags & mask != 0 }, set: { _ in flags ^= mask })
                )
                .toggleStyle(.button)
              }
              Picker("主键", selection: $code) {
                ForEach(4..<names.count, id: \.self) { i in Text(names[i]).tag(UInt8(i)) }
              }.labelsHidden().frame(width: 105)
            }
          }
          Divider()
          HStack {
            Text("\(labels[selected])   →   \(proposed.label)").font(.headline)
            Spacer()
            if let undo { Button("载入上次值") { choose(selected, undo) } }
            Button("写入此键") { confirm = true }.buttonStyle(.borderedProminent)
              .disabled(
                snap?.bindings[selected] == proposed
                  || ![1, 2].contains(snap?.bindings[selected].mode ?? 0))
          }
          Text("每次仅修改一个动作。写入前自动备份，完成后重新读取核对。").foregroundStyle(.secondary)
        } else if online {
          bluetoothEditor
        } else {
          Label("等待键盘连接", systemImage: "keyboard").font(.headline)
          Text("按一下键盘唤醒蓝牙，或插入 USB 数据线修改板载设置。").foregroundStyle(.secondary)
        }
      }.padding(18).frame(maxWidth: .infinity, alignment: .leading).background(
        journal ? Paper.soft : Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 18)
      ).overlay(RoundedRectangle(cornerRadius: 18).stroke(Color.secondary.opacity(0.14)))
    }.disabled(busy || local.busy)
      .alert("将\(labels[selected])改为 \(proposed.label)？", isPresented: $confirm) {
        Button("取消", role: .cancel) {}
        Button("确认写入") { refresh(proposed) }
      } message: {
        Text("会覆盖键盘第一层该位置的原动作。")
      }
  }
  var wireless: some View {
    VStack(alignment: .leading, spacing: 14) {
      HStack {
        Label(link.state, systemImage: "antenna.radiowaves.left.and.right").font(.title3.bold())
        Spacer()
        Toggle("后台记录连接变化", isOn: $link.monitor).toggleStyle(.switch)
      }
      Text(
        snap?.sleepMinutes.map { $0 == 0 ? "已关闭休眠" : "休眠时间  \($0) 分钟" } ?? "未读取到休眠时长，无法确认键盘是否支持设置。")
      Text("打开记录后拔掉 USB，切换到蓝牙。闲置后按一次旋钮，观察连接是否恢复。记录只反映 macOS 识别到的键盘状态，不采集输入内容。").foregroundStyle(
        .secondary
      ).fixedSize(horizontal: false, vertical: true)
      List(link.events, id: \.self) { row in Text(row).monospacedDigit() }.frame(height: 152)
      Text("启用后每 2 秒检测一次，最近 80 条记录保存在本机。").font(.caption).foregroundStyle(.secondary)
    }
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 18) {
      header
      Group {
        if page == 0 { editor } else { wireless }
      }.id(page).transition(.opacity).frame(
        maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading
      ).animation(reduceMotion ? nil : .smooth(duration: 0.18), value: page)
      Divider()
      HStack {
        if busy { ProgressView().controlSize(.small) }
        Text(online && !local.message.isEmpty ? local.message : status).foregroundStyle(.secondary)
        if online && !local.saved.isEmpty {
          Button("清除本机映射") {
            local.apply([:])
            if let offline { choose(selected, offline.bindings[selected]) }
          }.disabled(local.busy)
        }
        Spacer()
        Button(snap == nil ? "查看备份" : "备份并显示") {
          if let snap {
            do {
              let f = try save(snap)
              NSWorkspace.shared.activateFileViewerSelecting([f])
            } catch { status = error.localizedDescription }
          } else if !NSWorkspace.shared.open(folder) {
            status = "还没有本地备份"
          }
        }.disabled(busy)
      }
    }.padding(.horizontal, 24).padding(.vertical, 20).frame(width: 745, height: 658).onAppear {
      link.visible = true
      link.start()
      updateLink()
    }.onDisappear {
      link.visible = false
      link.start()
    }.onChange(of: link.state) { old, new in if old != "检测中" { updateLink() } }
  }
}
