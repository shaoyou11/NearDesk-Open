import CryptoKit
import LocalAuthentication
import UIKit

enum FaceApproval {
  enum Failure: Error { case unavailable, changed }
  static func keyTag(_ id: UUID) -> String { "phoneSigning.v1." + id.uuidString }
  static func stored(_ id: UUID) -> Data? { UserDefaults.standard.data(forKey: keyTag(id)) }
  static func fingerprint(_ id: UUID) -> String? {
    guard let blob = stored(id),
      let key = try? SecureEnclave.P256.Signing.PrivateKey(dataRepresentation: blob)
    else { return nil }
    return PhoneProof.fingerprint(key.publicKey.x963Representation)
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
    if let blob = stored(desk.id), request != nil {
      key = try .init(dataRepresentation: blob, authenticationContext: context)
      guard PhoneProof.fingerprint(key.publicKey.x963Representation) == desk.trustedPhone else {
        throw Failure.changed
      }
    } else {
      guard request == nil,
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
      UserDefaults.standard.set(key.dataRepresentation, forKey: keyTag(desk.id))
      Sync.put(publicKey, "pair." + desk.id.uuidString)
      Sync.cloud.synchronize()
      return nil
    }
    r.date = Date()
    r.challenge = desk.challenge
    r.proof = try key.signature(for: r.signedMessage()).derRepresentation
    return r
  }
}
