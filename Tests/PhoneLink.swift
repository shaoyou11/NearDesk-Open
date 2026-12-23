import CryptoKit
import Foundation

@main enum LinkChecks {
  static func main() throws {
    var desk = Desk()
    desk.readOnly = true
    desk.sampledAt = desk.stamp
    desk.events = [Moment(title: "已锁定", icon: "lock.fill")]
    let encoded = try JSONEncoder().encode(desk)
    let snapshot = try JSONDecoder().decode(Desk.self, from: encoded)
    precondition(snapshot.events == desk.events && snapshot.id == desk.id && snapshot.recent)
    precondition(snapshot.readOnly == true && snapshot.sampledAt == desk.stamp)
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
    for kind in [Request.Kind.grace(90), .idle(4), .idle(301), .delay(5), .delay(11), .delay(305)] {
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
