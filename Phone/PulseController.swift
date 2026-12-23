import ActivityKit
import SwiftUI
import WidgetKit

@MainActor final class PulseController: ObservableObject {
  @Published var running = Activity<Pulse>.activities.first?.attributes.id
  private var last: Pulse.ContentState?
  func state(_ d: Desk, _ pending: Bool) -> ActivityContent<Pulse.ContentState> {
    let s = Pulse.ContentState(
      stamp: d.stamp, locked: d.secure, lit: d.lit, signal: d.signal, pending: pending)
    return ActivityContent(
      state: s,
      staleDate: min(d.stamp.addingTimeInterval(150), Date().addingTimeInterval(pending ? 60 : 150))
    )
  }
  func toggle(_ d: Desk) async throws {
    let stop = running == d.id
    for a in Activity<Pulse>.activities { await a.end(nil, dismissalPolicy: .immediate) }
    running = nil
    last = nil
    if !stop {
      let item = state(d, false)
      let activity = try Activity<Pulse>.request(
        attributes: Pulse(id: d.id, name: d.name), content: item, pushType: nil)
      last = item.state
      running = activity.attributes.id
    }
  }
  func update(_ desks: [Desk], _ request: Request?) {
    let activities = Activity<Pulse>.activities
    if running != activities.first?.attributes.id { running = activities.first?.attributes.id }
    for activity in activities {
      guard let d = desks.first(where: { $0.id == activity.attributes.id }) else {
        Task { await activity.end(nil, dismissalPolicy: .immediate) }
        continue
      }
      let item = state(d, request?.target == d.id)
      if item.state != last {
        last = item.state
        Task { await activity.update(item) }
      }
    }
  }
}
