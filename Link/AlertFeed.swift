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
