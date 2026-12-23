import CryptoKit
import LocalAuthentication
import UIKit

enum FaceApproval {
  enum Failure: Error { case unavailable, changed, storage }
  static func keyTag(_ id: UUID) -> String { "phoneSigning.v1." + id.uuidString }
  static func stored(_ id: UUID) -> Data? { UserDefaults.standard.data(forKey: keyTag(id)) }
  // Only the device-bound Secure Enclave representation is stored here.
  private static func item(_ id: UUID) -> [String: Any] {
    [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: (Bundle.main.bundleIdentifier ?? "NearDesk") + ".phoneSigning.v1",
      kSecAttrAccount as String: id.uuidString,
      kSecAttrSynchronizable as String: false,
    ]
  }
  private static func save(_ blob: Data, _ id: UUID) {
    var data = item(id)
    data[kSecValueData as String] = blob
    data[kSecAttrAccessible as String] = kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly
    let status = SecItemAdd(data as CFDictionary, nil)
    if status == errSecDuplicateItem {
      guard
        SecItemUpdate(item(id) as CFDictionary, [kSecValueData as String: blob] as CFDictionary)
          == errSecSuccess
      else { return }
    } else if status != errSecSuccess {
      return
    }
    if saved(id) == blob { UserDefaults.standard.removeObject(forKey: keyTag(id)) }
  }
  private static func saved(_ id: UUID) -> Data? {
    var query = item(id)
    query[kSecReturnData as String] = true
    var value: CFTypeRef?
    guard SecItemCopyMatching(query as CFDictionary, &value) == errSecSuccess else { return nil }
    return value as? Data
  }
  private static func fingerprint(of blob: Data) -> String? {
    guard let key = try? SecureEnclave.P256.Signing.PrivateKey(dataRepresentation: blob) else {
      return nil
    }
    return PhoneProof.fingerprint(key.publicKey.x963Representation)
  }
  static func fingerprint(_ id: UUID) -> String? {
    (stored(id) ?? saved(id)).flatMap { fingerprint(of: $0) }
  }
  // A local signing key can outlive revocation. Only show a code for an actual
  // pending request that belongs to this device and this Mac.
  static func pendingCode(_ desk: Desk) -> String? {
    guard desk.trustedPhone == nil, desk.challenge != nil,
      let candidate: Data = Sync.read("pair." + desk.id.uuidString), candidate.count == 65
    else { return nil }
    let digest = PhoneProof.fingerprint(candidate)
    guard fingerprint(desk.id) == digest else { return nil }
    return PhoneProof.code(digest)
  }
  private static func matching(_ desk: Desk) -> Data? {
    guard let expected = desk.trustedPhone else { return nil }
    if let b = saved(desk.id), fingerprint(of: b) == expected { return b }
    if let b = stored(desk.id), fingerprint(of: b) == expected { return b }
    return nil
  }
  static func matches(_ desk: Desk) -> Bool { matching(desk) != nil }
  static func diagnosis(_ id: UUID) -> String {
    if stored(id) == nil && saved(id) == nil { return "无本机记录" }
    if fingerprint(id) == nil { return "暂时无法读取" }
    return "授权不匹配"
  }
  @MainActor static func approve(_ desk: Desk, request: Request?) async throws -> Request? {
    let context = LAContext()
    defer { context.invalidate() }
    context.localizedFallbackTitle = ""
    context.touchIDAuthenticationAllowableReuseDuration = 0
    guard SecureEnclave.isAvailable,
      context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil),
      context.biometryType == .faceID
    else { throw Failure.unavailable }
    let key: SecureEnclave.P256.Signing.PrivateKey
    if request != nil, let blob = matching(desk) {
      key = try .init(dataRepresentation: blob, authenticationContext: context)
      guard PhoneProof.fingerprint(key.publicKey.x963Representation) == desk.trustedPhone else {
        throw Failure.changed
      }
    } else {
      guard request == nil, desk.trustedPhone == nil,
        let acl = SecAccessControlCreateWithFlags(
          nil,
          kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly, [.privateKeyUsage, .biometryCurrentSet],
          nil)
      else { throw Failure.changed }
      key = try .init(accessControl: acl, authenticationContext: context)
    }
    let reason =
      request.map { $0.kind.approvalText + " · " + desk.name } ?? "申请访问 " + desk.name
    guard
      try await context.evaluatePolicy(
        .deviceOwnerAuthenticationWithBiometrics, localizedReason: reason),
      context.biometryType == .faceID, !Task.isCancelled
    else { throw Failure.unavailable }
    guard UIApplication.shared.applicationState != .background else { throw Failure.unavailable }
    guard var r = request else {
      let publicKey = key.publicKey.x963Representation
      _ = try key.signature(for: publicKey)
      // A new, Face ID approved application must not supersede a newer Mac decision.
      guard let latest: Desk = Sync.read("desk." + desk.id.uuidString),
        latest.id == desk.id, latest.recent, latest.readOnly == false,
        latest.trustedPhone == nil, latest.challenge == desk.challenge
      else { throw Failure.changed }
      UserDefaults.standard.set(key.dataRepresentation, forKey: keyTag(desk.id))
      save(key.dataRepresentation, desk.id)
      guard fingerprint(desk.id) == PhoneProof.fingerprint(publicKey) else { throw Failure.storage }
      Sync.put(publicKey, "pair." + desk.id.uuidString)
      Sync.cloud.synchronize()
      return nil
    }
    r.date = Date()
    r.challenge = desk.challenge
    r.proof = try key.signature(for: r.signedMessage()).derRepresentation
    if stored(desk.id) == key.dataRepresentation { save(key.dataRepresentation, desk.id) }
    return r
  }
}
