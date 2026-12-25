import CryptoKit
import Foundation

@main enum LinkChecks {
  static func main() throws {
    let midnight = ISO8601DateFormatter().date(from: "2026-12-23T00:00:00+08:00")!
    func at(_ t: Double) -> Date { midnight.addingTimeInterval(t) }
    func mark(_ t: Double, _ title: String) -> Moment { Moment(date: at(t), title: title, icon: "") }
    precondition(mark(0, "在工位").activityTitle == "回到工位")
    precondition(mark(0, "已离开").activityTitle == "离开工位")
    precondition(mark(0, "Mac 已锁定").activityTitle == "Mac 已锁定")
    var sample = Desk()
    var preview = DeskDay(sample)
    preview.spans = []
    for count in 0...8 {
      precondition(preview.recentSpans.count == min(5, count))
      precondition(preview.recentSpans.map(\.start) == (0..<count).reversed().prefix(5).map { at(Double($0)) })
      preview.spans.append(.init(start: at(Double(count)), end: at(Double(count + 1)), seated: count.isMultiple(of: 2)))
    }
    let stamp = at(0)
    for (resting, interval) in [(false, 120.0), (true, 1800.0)] {
      precondition(!SnapshotSchedule.due(after: stamp, at: at(interval - 1), resting: resting, changed: false))
      precondition(SnapshotSchedule.due(after: stamp, at: at(interval), resting: resting, changed: false))
      precondition(SnapshotSchedule.due(after: stamp, at: at(1), resting: resting, changed: true))
    }
    let refresh = SnapshotQuery(target: sample.id, date: stamp)
    var schedule = SnapshotSchedule()
    precondition(schedule.accept(refresh, for: UUID(), at: stamp) == nil)
    precondition(schedule.accept(refresh, for: sample.id, at: at(61)) == nil)
    precondition(schedule.accept(refresh, for: sample.id, at: stamp) == refresh.id)
    precondition(schedule.accept(refresh, for: sample.id, at: at(16)) == nil)
    let second = SnapshotQuery(target: sample.id, date: at(1))
    precondition(schedule.accept(second, for: sample.id, at: at(10)) == nil)
    precondition(schedule.accept(second, for: sample.id, at: at(16)) == second.id)
    sample.receipt = refresh.id
    precondition(!refresh.answered(by: sample))
    sample.refreshReceipt = second.id
    precondition(second.answered(by: sample) && sample.receipt == refresh.id)
    sample.stamp = Date().addingTimeInterval(-151)
    precondition(!second.answered(by: sample) && !sample.recent)
    sample.refreshReceipt = nil
    let legacyBytes = try JSONEncoder().encode(sample)
    let oldSnapshot = try JSONDecoder().decode(Desk.self, from: legacyBytes)
    precondition(oldSnapshot.restingSync == nil && oldSnapshot.refreshReceipt == nil)
    var history = Desk()
    history.stamp = at(600)
    history.events = [mark(500,"在工位"), mark(300,"已暂停"), mark(250,"在工位"),
                      mark(225,"在工位"), mark(200,"已离开"), mark(-300,"在工位")]
    precondition(DeskDay(history, on: at(-1), now: at(600)).total == 300)
    let today = DeskDay(history, now: at(600))
    precondition(today.total == 375 && today.current == at(500))
    history.events.insert(mark(590,"C3 离线 · 自动暂停"), at: 0)
    history.connected = false
    let offline = DeskDay(history, now: at(600))
    precondition(offline.total == 365 && offline.current == nil)
    precondition(DeskDay(history, now: at(86401)).total == 0)
    let mouse = AccessoryCharge(id: "mouse-1", type: "logitech", percent: 72, millivolts: nil, sampled: at(1))
    let keys = AccessoryCharge(id: "keyboard-2", type: "logitechKeyboard", percent: 45, millivolts: nil, sampled: at(2))
    let unavailable = AccessoryCharge(id: keys.id, type: keys.type, percent: nil, millivolts: nil, sampled: at(3))
    let voltage = AccessoryCharge(id: keys.id, type: keys.type, percent: nil, millivolts: 3850, sampled: at(4))
    let saved = try JSONEncoder().encode([mouse, keys])
    let restored = try JSONDecoder().decode([AccessoryCharge].self, from: saved)
    let stale = AccessoryCharge.merged(restored + [unavailable, voltage], at: at(172800))
    precondition(stale.count == 2 && stale.first?.percent == 45 && stale.first?.sampled == at(2))
    let fresh = AccessoryCharge(id: mouse.id, type: mouse.type, percent: 0, millivolts: nil, sampled: at(172801))
    let resumed = AccessoryCharge.merged([fresh] + stale, at: at(172802))
    precondition(resumed.last?.percent == 0 && resumed.first?.sampled == at(2))
    precondition(AccessoryCharge.merged([unavailable], at: at(10)).isEmpty)
    var desk = Desk()
    desk.readOnly = true
    desk.sampledAt = desk.stamp
    desk.events = [Moment(title: "已锁定", icon: "lock.fill")]
    let encoded = try JSONEncoder().encode(desk)
    let snapshot = try JSONDecoder().decode(Desk.self, from: encoded)
    precondition(snapshot.events == desk.events && snapshot.id == desk.id && snapshot.recent)
    precondition(snapshot.readOnly == true && snapshot.sampledAt == desk.stamp)
    precondition(snapshot.vitals == nil)
    desk.vitals = MacVitals(sampled: desk.stamp, cpu: 20, gpu: nil, cores: 10,
      memoryUsed: 1234, memoryTotal: 8192, available: nil, capacity: nil, incoming: 0,
      outgoing: 125, pmu: nil, thermal: 0, uptime: 3600, system: "macOS")
    let legacy = try JSONDecoder().decode(Desk.self, from: JSONEncoder().encode(desk))
    precondition(legacy.vitals?.batteries == nil)
    desk.vitals?.batteries = [
      AccessoryCharge(id: "mouse", type: "mouse", percent: 0, millivolts: nil, sampled: at(1)),
      AccessoryCharge(id: "mouse-1", type: "logitech", percent: nil, millivolts: 3850, sampled: at(2))
    ]
    let metrics = try JSONDecoder().decode(Desk.self, from: JSONEncoder().encode(desk)).vitals
    precondition(metrics?.batteries?.first?.percent == 0)
    precondition(metrics?.batteries?.last?.millivolts == 3850)
    precondition(metrics?.batteries?.last?.percent == nil)
    precondition(metrics?.cpu == 20 && metrics?.gpu == nil && metrics?.outgoing == 125)
    desk.stamp = Date().addingTimeInterval(-151)
    precondition(!desk.recent)
    var request = Request(target: desk.id, kind: .lock)
    precondition(request.valid)
    request.date = Date().addingTimeInterval(-61)
    precondition(!request.valid)
    request.date = Date().addingTimeInterval(10)
    precondition(!request.valid)
    for action in [Request.Kind.lock, .grace(120), .bark(true)] {
      let item = Request(target: desk.id, kind: action)
      let reply = try JSONDecoder().decode(Request.self, from: JSONEncoder().encode(item))
      precondition(item.id == reply.id && reply.target == desk.id)
    }
    let past = Date.distantPast
    func accepts(_ r: Request) -> Bool { r.accepted(by: desk.id, since: past, previous: past) }
    for kind in [Request.Kind.grace(90), .awayIdleMinutes(0), .awayIdleMinutes(61), .pauseMinutes(1), .pauseMinutes(-1), .sitMinutes(30), .lossSeconds(0), .lossSeconds(4), .lossSeconds(7), .idle(4), .idle(301), .delay(5), .delay(11), .delay(305)] {
      precondition(!accepts(Request(target: desk.id, kind: kind)))
    }
    for kind in [
      Request.Kind.grace(0), .grace(120), .delay(10), .delay(300), .idle(5), .idle(300), .check,
      .bark(false), .pushWake(true), .pushSleep(false), .lock,
    ] {
      let r = Request(target: desk.id, kind: kind)
      precondition(accepts(r))
      precondition(!r.accepted(by: UUID(), since: past, previous: past))
      precondition(!r.accepted(by: desk.id, since: past, previous: r.date))
      precondition(!r.accepted(by: desk.id, since: r.date, previous: past))
    }
    for kind in [Request.Kind.lossSeconds(3), .awayRelock(true), .awayRelock(false), .awayIdleMinutes(1), .awayIdleMinutes(60), .sitMinutes(0), .sitMinutes(90), .awayUnlockAlert(true), .lowBatteryAlert(true), .pauseMinutes(15), .lossSeconds(6), .sleepAfterLock(false), .sleepAfterLock(true), .smartReturn(false), .smartReturn(true), .ignoreWeakRebound(false), .ignoreWeakRebound(true)] {
      let original = Request(target: desk.id, kind: kind)
      let request = try JSONDecoder().decode(Request.self, from: JSONEncoder().encode(original))
      var snapshot = desk
      snapshot.receipt = original.id
      precondition(accepts(request) && !request.confirmed(by: snapshot))
      switch kind {
      case .lossSeconds(let value): snapshot.lossSeconds = value
      case .sleepAfterLock(let value): snapshot.sleepAfterLock = value
      case .ignoreWeakRebound(let value): snapshot.ignoreWeakRebound = value
      case .smartReturn(let value): snapshot.smartReturn = value
      case .awayRelock(let on):
        precondition(kind.protected)
        snapshot.awayRelock = on
      case .awayIdleMinutes(let v):
        precondition(kind.protected)
        snapshot.awayIdleMinutes = v
      case .sitMinutes(let v): snapshot.sitMinutes = v
      case .lowBatteryAlert(let v): snapshot.lowBatteryAlert = v
      case .awayUnlockAlert(let v):
        precondition(kind.protected)
        snapshot.awayUnlockAlert = v
      case .pauseMinutes(let m):
        precondition(kind.protected)
        snapshot.pauseUntil = request.date.addingTimeInterval(Double(m * 60))
        snapshot.rules = Rules(active: false, lock: true, wake: true, quick: false, level: -65, count: 2, hits: 3, near: -68, far: -79, startup: false, unlock: true, allowed: true, schedule: "")
      default: preconditionFailure()
      }
      let response = try JSONDecoder().decode(Desk.self, from: JSONEncoder().encode(snapshot))
      precondition(request.confirmed(by: response))
      snapshot.receipt = UUID()
      precondition(!request.confirmed(by: snapshot))
    }
    let lock = Request(target: desk.id, kind: .lock)
    desk.receipt = lock.id
    precondition(!lock.confirmed(by: desk))
    desk.secure = true
    precondition(lock.confirmed(by: desk))
    desk.rejection = "失败"
    precondition(!lock.confirmed(by: desk))
    desk.rejection = nil
    let change = Request(target: desk.id, kind: .delay(45))
    desk.receipt = change.id
    precondition(!change.confirmed(by: desk))
    desk.delay = 45
    precondition(change.confirmed(by: desk))
    let signer = P256.Signing.PrivateKey()
    let pinned = signer.publicKey.x963Representation
    let nonce = UUID()
    let plan = SecurityPlan(
      revision: UUID(), enabled: true, restricted: true, start: 480, end: 1020,
      weekly: true, days: [2, 3, 4, 5, 6], overrides: ["2026-12-24": false, "2027-01-04": true])
    precondition(plan.valid)
    var bad = plan
    bad.start = bad.end
    precondition(!bad.valid)
    bad = plan
    bad.days = []
    precondition(!bad.valid)
    bad = plan
    bad.overrides["2026-02-30"] = true
    precondition(!bad.valid)
    bad = plan
    bad.overrides["2028-01-01"] = true
    precondition(!bad.valid)
    var reply = Desk()
    let edit = Request(target: reply.id, kind: .security(plan))
    reply.receipt = edit.id
    reply.plan = plan
    reply.plan?.revision = UUID()
    precondition(edit.confirmed(by: reply))
    reply.plan?.start = 525
    precondition(!edit.confirmed(by: reply))
    for kind in [
      Request.Kind.faceUnlock, .faceAutomatic(true), .faceAutomatic(false), .security(plan),
    ] {
      var r = Request(target: desk.id, kind: kind, challenge: nonce)
      precondition(!PhoneProof.verify(r, key: pinned, challenge: nonce))
      r.proof = try signer.signature(for: r.signedMessage()).derRepresentation
      let decoded = try JSONDecoder().decode(Request.self, from: JSONEncoder().encode(r))
      precondition(PhoneProof.verify(decoded, key: pinned, challenge: nonce))
      precondition(!PhoneProof.verify(decoded, key: nil, challenge: nonce))
      precondition(
        !PhoneProof.verify(
          decoded, key: P256.Signing.PrivateKey().publicKey.x963Representation, challenge: nonce))
      precondition(!PhoneProof.verify(decoded, key: pinned, challenge: UUID()))
      r.target = UUID()
      precondition(!PhoneProof.verify(r, key: pinned, challenge: nonce))
      r = decoded
      r.kind = .wake(true)
      precondition(!PhoneProof.verify(r, key: pinned, challenge: nonce))
      r = decoded
      r.kind =
        kind.approvalText == Request.Kind.faceUnlock.approvalText
        ? .faceAutomatic(true) : .faceUnlock
      precondition(!PhoneProof.verify(r, key: pinned, challenge: nonce))
      r = decoded
      r.date = Date().addingTimeInterval(-26)
      r.proof = try signer.signature(for: r.signedMessage()).derRepresentation
      precondition(!PhoneProof.verify(r, key: pinned, challenge: nonce))
    }
    print("PhoneLink OK")
  }
}
