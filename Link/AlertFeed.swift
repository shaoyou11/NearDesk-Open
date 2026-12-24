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
  }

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

  func fetch(_ packet: Packet, reply: @escaping (Desk) -> Void) {
    let endpoint = NWEndpoint.service(name: name, type: Self.type, domain: "local.", interface: nil)
    let c = NWConnection(to: endpoint, using: .tcp)
    c.start(queue: .main)
    receive(c, context: packet.query.id.uuidString) { (desk: Desk) in
      c.cancel()
      guard packet.query.answered(by: desk) else { return }
      reply(desk)
    }
    send(packet, over: c, context: "request")
  }
}
