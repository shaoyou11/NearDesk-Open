import ActivityKit
import Foundation

struct Pulse: ActivityAttributes {
  let id: UUID
  let name: String
  struct ContentState: Codable, Hashable {
    let stamp: Date
    let locked: Bool
    let lit: Bool
    let signal: Int?
    let pending: Bool
    var symbol: String { pending ? "hourglass" : locked ? "lock.fill" : "lock.open.fill" }
    var label: String {
      pending ? "等待 Mac 确认" : (locked ? "已锁定" : "未锁定") + (lit ? " · 亮屏" : " · 熄屏")
    }
  }
}
func route(_ id: UUID?, _ path: String = "home") -> URL? {
  URL(string: "neardesk-open://" + path + "/" + (id?.uuidString ?? ""))
}
