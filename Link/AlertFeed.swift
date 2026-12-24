#if CLOUD_PUSH
  import CloudKit
  import Foundation

  enum AlertFeed {
    static let db = CKContainer.default().privateCloudDatabase
    #if os(iOS)
      static func subscribe(_ enabled: Bool) async throws {
        let id = "NearDeskScreen"
        if !enabled {
          do { _ = try await db.deleteSubscription(withID: id) } catch let error as CKError
            where error.code == .unknownItem
          {}
          return
        }
        let subscription = CKQuerySubscription(
          recordType: "DeskAlert", predicate: NSPredicate(value: true), subscriptionID: id,
          options: .firesOnRecordCreation)
        let info = CKSubscription.NotificationInfo()
        info.alertLocalizationKey = "%@"
        info.alertLocalizationArgs = ["message"]
        info.soundName = "default"
        subscription.notificationInfo = info
        _ = try await db.save(subscription)
      }
    #else
      static func remind(_ title: String) {
        let record = CKRecord(recordType: "DeskAlert")
        record["message"] = title
        db.save(record) { _, error in
          if error != nil { NSLog("NearDesk 工位提醒同步失败") }
        }
      }
      static func publish(_ name: String, _ lit: Bool) {
        let record = CKRecord(recordType: "DeskAlert")
        let f = DateFormatter()
        f.timeZone = TimeZone(identifier: "Asia/Shanghai")
        f.dateFormat = "MM-dd HH:mm:ss"
        record["message"] = name + (lit ? " · 屏幕亮起 " : " · 屏幕熄灭 ") + f.string(from: Date())
        db.save(record) { saved, error in
          if error != nil { NSLog("NearDesk 原生通知同步失败") }
        }
      }
    #endif
  }
#endif

import Foundation
import CryptoKit
import Network

// Discovery advertises only an opaque service name. The random key stays in
// the shared iCloud store. Requests still go through MacRelay's normal checks.
struct DeskChannel {
  static let type = "_neardesk._tcp"
  static func slot(_ id: UUID) -> String { "lan." + id.uuidString }
  let secret: Data
  var name: String { "ND-" + SHA256.hash(data: secret).prefix(12).map { String(format: "%02x", $0) }.joined() }
  struct Packet: Codable {
    let query: SnapshotQuery
    let command: Request?
    var office: Bool? = nil
  }

  static let port: UInt16 = 49726
  static func officeSlot(_ id: UUID) -> String { "office." + id.uuidString }
  // Only a private IPv4 destination on our dedicated port. Never publish a public interface.
  static func isPrivate(_ host: String) -> Bool {
    guard let address = IPv4Address(host) else { return false }
    let b = Array(address.rawValue)
    return b[0] == 10 || (b[0] == 172 && (16...31).contains(b[1]))
      || (b[0] == 192 && b[1] == 168)
  }
  func officeHost(_ id: UUID) -> String? {
    guard let data: Data = Sync.read(Self.officeSlot(id)),
      let box = try? AES.GCM.SealedBox(combined: data),
      let raw = try? AES.GCM.open(box, using: SymmetricKey(data: secret),
        authenticating: Data(Self.officeSlot(id).utf8)),
      let host = String(data: raw, encoding: .utf8), Self.isPrivate(host) else { return nil }
    return host
  }
  #if os(macOS)
  func publishOffice(_ id: UUID, host: String) {
    let slot = Self.officeSlot(id)
    guard Self.isPrivate(host), officeHost(id) != host,
      let data = try? AES.GCM.seal(Data(host.utf8), using: SymmetricKey(data: secret),
        authenticating: Data(slot.utf8)).combined else { return }
    Sync.put(data, slot)
  }
  #endif

  func send<T: Encodable>(_ item: T, over c: NWConnection, context: String, finish: Bool = false) {
    do {
      let box = try AES.GCM.seal(JSONEncoder().encode(item), using: SymmetricKey(data: secret),
                                 authenticating: Data(context.utf8))
      guard let bytes = box.combined, bytes.count <= 1048576 else { c.cancel(); return }
      var length = UInt32(bytes.count).bigEndian
      let wire = withUnsafeBytes(of: &length) { Data($0) } + bytes
      c.send(content: wire, completion: .contentProcessed { err in
        if finish || err != nil { c.cancel() }
      })
    } catch { c.cancel() }
  }

  func receive<T: Decodable>(_ c: NWConnection, context: String, handler: @escaping (T) -> Void) {
    DispatchQueue.main.asyncAfter(deadline: .now() + 8) { c.cancel() }
    c.receive(minimumIncompleteLength: 4, maximumLength: 4) { head, _, _, error in
      guard error == nil, let head, head.count == 4 else { c.cancel(); return }
      let size = head.reduce(0) { ($0 << 8) | Int($1) }
      guard (28...(context == "request" ? 16384 : 1048576)).contains(size) else { c.cancel(); return }
      c.receive(minimumIncompleteLength: size, maximumLength: size) { data, _, _, error in
        guard error == nil, let data, data.count == size else { c.cancel(); return }
        do {
          let box = try AES.GCM.SealedBox(combined: data)
          let bytes = try AES.GCM.open(box, using: SymmetricKey(data: secret),
                                      authenticating: Data(context.utf8))
          handler(try JSONDecoder().decode(T.self, from: bytes))
        } catch { c.cancel() }
      }
    }
  }

  func fetch(_ packet: Packet, office: String? = nil, officeOnly: Bool = false, reply: @escaping (Desk, Bool, Int) -> Void) {
    var finished = false
    let start = DispatchTime.now()
    func attempt(_ endpoint: NWEndpoint, remote: Bool) {
      let c = NWConnection(to: endpoint, using: .tcp)
      var ended = false
      func advance() {
        guard !ended, !finished else { return }
        ended = true
        c.cancel()
        if !remote, let office, Self.isPrivate(office), let port = NWEndpoint.Port(rawValue: Self.port) {
          attempt(.hostPort(host: NWEndpoint.Host(office), port: port), remote: true)
        }
      }
      c.stateUpdateHandler = { state in
        switch state {
        case .failed, .cancelled: advance()
        default: break
        }
      }
      c.start(queue: .main)
      receive(c, context: packet.query.id.uuidString) { (desk: Desk) in
        guard !ended, !finished, packet.query.answered(by: desk) else { advance(); return }
        finished = true
        c.cancel()
        reply(desk, remote, Int((DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds) / 1_000_000))
      }
      var outbound = packet
      outbound.office = remote
      send(outbound, over: c, context: "request")
      DispatchQueue.main.asyncAfter(deadline: .now() + (remote ? 3.0 : office == nil ? 7.0 : 1.25)) { advance() }
    }
    if officeOnly {
      guard let office, Self.isPrivate(office), let port = NWEndpoint.Port(rawValue: Self.port) else { return }
      attempt(.hostPort(host: NWEndpoint.Host(office), port: port), remote: true)
    } else {
      attempt(.service(name: name, type: Self.type, domain: "local.", interface: nil), remote: false)
    }
  }
}
