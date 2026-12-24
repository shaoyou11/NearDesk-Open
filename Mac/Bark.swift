import LocalAuthentication
import Security
import SwiftUI

private final class NoRedirect: NSObject, URLSessionTaskDelegate {
  func urlSession(
    _ session: URLSession, task: URLSessionTask,
    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
    completionHandler: @escaping (URLRequest?) -> Void
  ) { completionHandler(nil) }
}

final class Bark: ObservableObject {
  static let shared = Bark()
  private let defaults = UserDefaults.standard
  private let session = URLSession(
    configuration: .ephemeral, delegate: NoRedirect(), delegateQueue: nil)
  @Published var enabled = UserDefaults.standard.bool(forKey: "barkEnabled") {
    didSet { defaults.set(enabled, forKey: "barkEnabled") }
  }
  @Published var wake = UserDefaults.standard.object(forKey: "barkWake") as? Bool ?? true {
    didSet { defaults.set(wake, forKey: "barkWake") }
  }
  @Published var sleep = UserDefaults.standard.object(forKey: "barkSleep") as? Bool ?? true {
    didSet { defaults.set(sleep, forKey: "barkSleep") }
  }
  @Published var configured = UserDefaults.standard.bool(forKey: "barkReady")
  @Published var result = ""
  private var lastState: Bool?
  private var query: [String: Any] {
    [
      kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "com.example.NearDesk.Open.Bark",
      kSecAttrAccount as String: "device", kSecAttrSynchronizable as String: false,
    ]
  }
  func save(_ input: String) {
    let key = input.trimmingCharacters(in: .whitespacesAndNewlines)
    guard key.range(of: "^[a-zA-Z0-9_-]{8,128}$", options: .regularExpression) != nil else {
      result = "请只输入设备密钥"
      return
    }
    let data = [kSecValueData as String: Data(key.utf8)]
    var code = SecItemUpdate(query as CFDictionary, data as CFDictionary)
    if code == errSecItemNotFound {
      code = SecItemAdd(query.merging(data) { $1 } as CFDictionary, nil)
    }
    guard code == errSecSuccess else {
      result = "钥匙串保存失败"
      return
    }
    configured = true
    defaults.set(true, forKey: "barkReady")
    enabled = true
    result = "已保存到本机钥匙串"
  }
  func remove() {
    let code = SecItemDelete(query as CFDictionary)
    if code == errSecSuccess || code == errSecItemNotFound {
      configured = false
      enabled = false
      defaults.set(false, forKey: "barkReady")
      result = "已移除"
    } else {
      result = "移除失败"
    }
  }
  private var previousEvent: Date?
  func event(_ lit: Bool) {
    guard lastState != lit else { return }
    let now = Date()
    let elapsed = previousEvent.map { now.timeIntervalSince($0) }
    lastState = lit
    previousEvent = now
    guard enabled, lit ? wake : sleep else { return }
    send(ScreenNotice(lit: lit, date: now, elapsed: elapsed))
  }
  func send(_ notice: ScreenNotice) {
    guard configured else { return }
    var q = query
    q[kSecReturnData as String] = true
    let context = LAContext()
    context.interactionNotAllowed = true
    q[kSecUseAuthenticationContext as String] = context
    var item: CFTypeRef?
    guard SecItemCopyMatching(q as CFDictionary, &item) == errSecSuccess, let data = item as? Data,
      let key = String(data: data, encoding: .utf8)
    else {
      result = "无法读取本机钥匙串"
      return
    }
    var request = URLRequest(url: URL(string: "https://api.day.app/push")!, timeoutInterval: 10)
    request.httpMethod = "POST"
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    request.httpBody = try? JSONEncoder().encode([
      "device_key": key, "title": notice.title, "body": notice.body, "group": "NearDesk",
    ])
    result = "正在发送…"
    session.dataTask(with: request) { data, response, _ in
      let json = (try? JSONSerialization.jsonObject(with: data ?? Data())) as? [String: Any]
      let ok = (response as? HTTPURLResponse)?.statusCode == 200 && json?["code"] as? Int == 200
      DispatchQueue.main.async {
        self.result = ok ? "Bark 已接收 · " + notice.title + " · " + notice.time : "发送失败，请检查设备密钥或网络"
      }
    }.resume()
  }
}

struct BarkSettings: View {
  @ObservedObject private var bark = Bark.shared
  @State private var key = ""
  @State private var editing = false
  @State private var removing = false
  @Environment(\.accessibilityReduceMotion) var reduced
  var body: some View {
    DeskPage {
      DeskCard(tone:Paper.lime) {
        HStack(spacing: 12) {
          DeskBadge(symbol: "iphone.radiowaves.left.and.right")
          VStack(alignment: .leading, spacing: 4) {
            Text("发送到 iPhone").font(.headline)
            Text(bark.configured ? (bark.enabled ? "已开启 · Bark 官方服务器" : "推送已暂停") : "尚未设置设备密钥")
              .foregroundStyle(.secondary)
          }
          Spacer()
          Toggle("发送到 iPhone", isOn: $bark.enabled).labelsHidden().toggleStyle(.switch).disabled(
            !bark.configured)
        }
      }
      DeskCard("屏幕事件", tone:Paper.peach) {
        Toggle(isOn: $bark.wake) { Label("显示器亮屏", systemImage: "sun.max") }
        Divider()
        Toggle(isOn: $bark.sleep) { Label("显示器熄屏", systemImage: "moon") }
      }.disabled(!bark.enabled)
      DeskCard("设备与连接", tone:Paper.sky) {
        if bark.configured {
          HStack {
            Label("密钥已保存到本机钥匙串", systemImage: "key")
            Spacer()
            Button(editing ? "取消" : "更换密钥") {
              key = ""
              editing.toggle()
            }
            Button("移除", role: .destructive) { removing = true }
          }
        }
        if !bark.configured || editing {
          HStack {
            SecureField("Bark 设备密钥", text: $key).accessibilityIdentifier("bark-device-key")
              .textFieldStyle(.roundedBorder)
            Button("保存并开启") {
              bark.save(key)
              key = ""
              editing = false
            }.disabled(key.isEmpty)
          }
        }
        if bark.configured {
          Divider()
          HStack {
            Text(bark.result.isEmpty ? "通过蜂窝网络或 Wi-Fi 接收" : bark.result).font(.callout)
              .foregroundStyle(.secondary)
            Spacer()
            Button("发送测试", systemImage: "paperplane") { bark.send(ScreenNotice(lit: nil)) }
              .disabled(
                bark.result == "正在发送…"
              ).buttonStyle(.borderedProminent)
          }
        }
      }
      Label("推送屏幕状态、北京时间和上一次状态持续时长。Mac 离线或休眠时，通知可能无法送达。", systemImage: "info.circle").font(.callout)
        .foregroundStyle(.secondary).padding(.leading, 6)
    }.animation(reduced ? nil : .smooth(duration: 0.18), value: editing)
      .alert("移除本机 Bark 密钥并关闭通知？", isPresented: $removing) {
        Button("取消", role: .cancel) {}
        Button("移除", role: .destructive) {
          bark.remove()
          editing = false
          key = ""
        }
      }
  }
}
