import Foundation
import ServiceManagement
import SwiftUI

struct Options: Codable, Equatable {
  var lock = true, wake = true, enabled = true
  var delay = 20, idle = 15, near = -68, far = -79, hits = 3
  var symbol = "自动"
  var lossConfirmation: Int?
  var sleepAfterLock: Bool?
  var awayRelock: Bool?
  var awayIdleMinutes: Int?
  var relocks: Bool { awayRelock ?? true }
  var relockMinutes: Int { min(60, max(1, awayIdleMinutes ?? 5)) }
  var resumeAt: Date?
  var ignoreWeakRebound: Bool?
  var filtersRebound: Bool { ignoreWeakRebound ?? true }
  var lossSeconds: Int { lossConfirmation == 6 ? 6 : 3 }
  var sleepsOnDeparture: Bool { sleepAfterLock ?? true }
  var nearbySeconds: Int?
  var nearby: Int { nearbySeconds ?? 180 }
  var wakeRSSI: Int?
  var wakeCount: Int?
  var displayLevel: Int { wakeRSSI ?? max(near, -65) }
  var displayCount: Int { min(3, max(1, wakeCount ?? 2)) }
  var earlyWake: Bool?
  var smartReturn: Bool?
  var smart: Bool { smartReturn ?? false }
  var quick: Bool { earlyWake ?? false }
}
struct SignalPoint: Identifiable {
  let id = Date()
  let value: Int
}
struct Entry: Codable, Identifiable {
  var id = UUID(), date = Date()
  var text: String
}
final class Preferences: ObservableObject {
  static let defaults = UserDefaults.standard
  @Published var options =
    (try? JSONDecoder().decode(Options.self, from: defaults.data(forKey: "rules") ?? Data()))
    ?? Options()
  {
    didSet {
      guard options != oldValue else { return }
      if options.enabled { options.resumeAt = nil }
      Self.defaults.set(try? JSONEncoder().encode(options), forKey: "rules")
      changed?(oldValue)
    }
  }
  var pauseUntil: Date? { options.enabled ? nil : options.resumeAt }
  func pauseFor(_ minutes: Int) {
    guard [0, 15, 30, 60].contains(minutes), options.enabled || pauseUntil != nil else { return }
    var next = options
    next.resumeAt = minutes == 0 ? nil : Date().addingTimeInterval(Double(minutes * 60))
    next.enabled = minutes == 0
    options = next
  }
  func resumeIfDue(_ now: Date) {
    if let due = pauseUntil, due <= now { pauseFor(0) }
  }
  @Published var entries =
    (try? JSONDecoder().decode([Entry].self, from: defaults.data(forKey: "events") ?? Data())) ?? []
  @Published var state = "等待连接"
  var live = false
  var detail = "等待 C3"
  @Published var mode = -1
  var points = [SignalPoint]()
  // Separate history for the phone. Never feed old readings into calibration.
  var lastTrace = [SignalPoint]()
  @Published var startup = SMAppService.mainApp.status == .enabled
  @Published var startupMessage = ""
  @Published var testing = false
  var changed: ((Options) -> Void)?, pair: (() -> Void)?, test: (() -> Void)?
  @Published var telemetry = [Int]()
  @Published var firmware = ""
  var supportsBurst: Bool {
    !firmware.isEmpty && firmware.compare("1.5.6", options: .numeric) != .orderedAscending
  }
  var latestSample = [Int]()
  var counter = -1
  func log(_ text: String) {
    entries.insert(Entry(text: text), at: 0)
    entries = Array(entries.prefix(200))
    Self.defaults.set(try? JSONEncoder().encode(entries), forKey: "events")
  }
  func record(_ data: [Int]) {
    if mode != data[0] { mode = data[0] }
    if let first = points.first, Date().timeIntervalSince(first.id) > 60 {
      points.removeAll { Date().timeIntervalSince($0.id) > 60 }
    }
    if mode == 2, data[1] == 1, data[5] != counter, data[3] < 5000, (-110 ... -1).contains(data[2])
    {
      let point = SignalPoint(value: data[2])
      points.append(point)
      if let previous = lastTrace.last, point.id.timeIntervalSince(previous.id) > 10 {
        lastTrace.removeAll()
      }
      lastTrace.removeAll { point.id.timeIntervalSince($0.id) > 60 }
      lastTrace.append(point)
    }
    counter = data[5]
  }
  var suggested: Int? {
    let a = points.filter { Date().timeIntervalSince($0.id) < 30 }.map(\.value).sorted()
    guard a.count >= 10 else { return nil }
    return min(-50, max(-75, a[a.count / 2] - 12))
  }
  func login(_ on: Bool) {
    do {
      if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
      startupMessage =
        SMAppService.mainApp.status == .requiresApproval ? "请在系统设置的登录项中允许 NearDesk。" : ""
    } catch { startupMessage = error.localizedDescription }
    startup = SMAppService.mainApp.status == .enabled
  }
}
