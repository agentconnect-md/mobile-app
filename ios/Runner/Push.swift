import Flutter
import UIKit
import UserNotifications

/// Server push through APNs (agentconnect design `docs/designs/mobile-push.md`).
/// Dart registers the token with each account's server (`lib/core/push/push.dart`);
/// this side gets the token and judges what arrives. The Android counterpart is
/// `Push.kt`.
///
/// - An alert is an ordinary APNs alert. In the back iOS shows it from the
///   localization keys in `Localizable.strings` (`PUSH_*`); its collapse id and
///   thread id are `conv:<sessionId>`, the identifier of the app's local notices,
///   so it replaces one about the same conversation (`req:<requestId>` for a
///   capability request). In front it reaches
///   [shouldPresent], which drops it when that conversation is open, notifications
///   are off here, or its organization did not register.
/// - A clear is a background push (`content-available`) whose `ac.clear` lists
///   the tags to remove; `ac.badge` is that organization's count.
/// - A farewell is a clear with `ac.signedOut`: the organization was signed out
///   on the server, so all of its notifications and its badge share go.
///
/// Nothing here logs a token, a title or a name.
final class Push {
  static let shared = Push()

  private let defaults = UserDefaults.standard
  private static let enabledKey = "agentconnect.push.enabled"
  private static let orgsKey = "agentconnect.push.orgs"
  private static let badgesKey = "agentconnect.push.badges"
  private static let registeredAtKey = "agentconnect.push.registeredAt"

  /// Token requests waiting for the system's answer.
  private var waiting: [FlutterResult] = []
  /// Which request the pending timeout belongs to.
  private var attempt = 0
  private var lastToken: String?

  /// Calls into Dart while the app runs (set by the bridge).
  var toDart: ((String, Any?) -> Void)?

  /// The conversation open in front: its tags, of the organization [readingOrg].
  var readingOrg: String?
  var readingTags: Set<String> = []

  /// `sandbox` or `production`: the APNs environment this build's tokens belong
  /// to. Debug builds run from Xcode carry a development profile; TestFlight and
  /// App Store builds carry a distribution one, or none at all once Apple
  /// re-signs them, which is production too.
  static let apnsEnvironment: String = {
    #if targetEnvironment(simulator)
      return "sandbox"
    #else
      guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
        let data = try? Data(contentsOf: url),
        let start = data.range(of: Data("<?xml".utf8)),
        let end = data.range(of: Data("</plist>".utf8)), start.lowerBound < end.upperBound,
        let plist = try? PropertyListSerialization.propertyList(
          from: data.subdata(in: start.lowerBound..<end.upperBound), format: nil)
          as? [String: Any],
        let entitlements = plist["Entitlements"] as? [String: Any],
        let aps = entitlements["aps-environment"] as? String
      else { return "production" }
      return aps == "development" ? "sandbox" : "production"
    #endif
  }()

  // MARK: Token

  /// Registers for remote notifications and answers the device for Dart's
  /// `PushDevice`, or nil when the system gave no token (a build without the
  /// push entitlement, no network, a simulator that can't).
  func token(_ result: @escaping FlutterResult) {
    waiting.append(result)
    guard waiting.count == 1 else { return }
    attempt += 1
    let this = attempt
    UIApplication.shared.registerForRemoteNotifications()
    DispatchQueue.main.asyncAfter(deadline: .now() + 30) { [weak self] in
      if self?.attempt == this { self?.answer(nil) }
    }
  }

  func registered(_ deviceToken: Data) {
    let hex = deviceToken.map { String(format: "%02x", $0) }.joined()
    let changed = lastToken != nil && lastToken != hex
    lastToken = hex
    if waiting.isEmpty {
      // iOS issued a new token on its own: Dart registers it again.
      if changed { toDart?("pushToken", nil) }
      return
    }
    answer(hex)
  }

  func failed() { answer(nil) }

  private func answer(_ token: String?) {
    attempt += 1
    let results = waiting
    waiting = []
    guard !results.isEmpty else { return }
    let value: Any? =
      token.map {
        [
          "provider": "apns",
          "platform": "ios",
          "appId": Bundle.main.bundleIdentifier ?? "",
          "token": $0,
          "appVersion": Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString")
            as? String ?? "",
          "apnsEnvironment": Self.apnsEnvironment,
        ]
      }
    for r in results { r(value) }
  }

  // MARK: State from Dart (kept for a push that arrives with no Dart running)

  func setState(enabled: Bool, orgs: [String]) {
    // When each organization joined the set: a farewell from before then ends an earlier sign-in.
    var since = registeredAt
    let now = Date().timeIntervalSince1970
    for org in Set(orgs).subtracting(self.orgs) { since[org] = now }
    defaults.set(since.filter { orgs.contains($0.key) }, forKey: Self.registeredAtKey)
    defaults.set(enabled, forKey: Self.enabledKey)
    defaults.set(orgs, forKey: Self.orgsKey)
  }

  private var registeredAt: [String: Double] {
    (defaults.dictionary(forKey: Self.registeredAtKey) as? [String: Double]) ?? [:]
  }

  /// Each organization's count as its server last gave it (`/me/attention`).
  func setBadges(_ counts: [String: Int]) {
    var b = badges
    for (org, n) in counts { b[org] = max(0, n) }
    defaults.set(b, forKey: Self.badgesKey)
  }

  private var enabled: Bool { defaults.bool(forKey: Self.enabledKey) }
  private var orgs: Set<String> { Set(defaults.stringArray(forKey: Self.orgsKey) ?? []) }
  private var badges: [String: Int] {
    (defaults.dictionary(forKey: Self.badgesKey) as? [String: Int]) ?? [:]
  }

  // MARK: What arrives

  /// The `ac` object of a push from AgentConnect's server, if it is one.
  static func ac(_ userInfo: [AnyHashable: Any]) -> [String: Any]? {
    userInfo["ac"] as? [String: Any]
  }

  /// A push arriving while the app is in front: shown unless it is about the
  /// conversation open there, notifications are not allowed, or its
  /// organization was signed out here (and the DELETE did not get through).
  func shouldPresent(_ notification: UNNotification) -> Bool {
    let content = notification.request.content
    guard let ac = Self.ac(content.userInfo) else { return true }
    toDart?("pushReceived", nil)
    if !enabled { return false }
    let org = ac["orgId"] as? String
    if let org, !orgs.contains(org) { return false }
    if let org, org == readingOrg {
      let ids: Set<String> = [notification.request.identifier, content.threadIdentifier]
      if !ids.isDisjoint(with: readingTags) { return false }
    }
    return true
  }

  /// A background push: a clear removes the delivered notifications it names
  /// and sets the badge to the sum of the organizations' counts.
  func received(_ userInfo: [AnyHashable: Any], done: @escaping (UIBackgroundFetchResult) -> Void) {
    guard let ac = Self.ac(userInfo), let raw = ac["clear"] else { return done(.noData) }
    toDart?("pushReceived", nil)
    let tags = Self.tags(raw)
    let org = ac["orgId"] as? String
    if Self.signedOut(ac), let org {
      // Registered again after the revocation: this farewell ends an earlier sign-in.
      if let at = Self.date(ac["at"]), let since = registeredAt[org], since > at.timeIntervalSince1970 {
        return done(.noData)
      }
      return farewell(org, tags: tags, done: done)
    }
    // The badge only for an organization still registered here with
    // notifications allowed: a late clear must not bring back a badge that was
    // removed when notifications were blocked or the org signed out.
    var total: Int?
    let registered = orgs
    if enabled, let org, registered.contains(org), let n = Self.int(ac["badge"]) {
      setBadges([org: n])
      total = badges.filter { registered.contains($0.key) }.values.reduce(0, +)
    }
    Notifier.shared.clear(tags) {
      guard let total else { return done(.newData) }
      UNUserNotificationCenter.current().setBadgeCount(total) { _ in done(.newData) }
    }
  }

  /// The organization was signed out on the server (agentconnect `mobile-devices-qr-login.md` §7.3):
  /// remove its delivered notifications, stop presenting its pushes and drop its badge share.
  private func farewell(_ org: String, tags: [String], done: @escaping (UIBackgroundFetchResult) -> Void) {
    defaults.set(orgs.subtracting([org]).sorted(), forKey: Self.orgsKey)
    defaults.set(registeredAt.filter { $0.key != org }, forKey: Self.registeredAtKey)
    var b = badges
    b.removeValue(forKey: org)
    defaults.set(b, forKey: Self.badgesKey)
    let registered = orgs
    let total = b.filter { registered.contains($0.key) }.values.reduce(0, +)
    let center = UNUserNotificationCenter.current()
    removeDelivered(of: org, also: tags) {
      center.setBadgeCount(total) { _ in done(.newData) }
    }
  }

  /// Removes the delivered pushes of [org] (and the notifications [also]
  /// names): on a farewell, or when the app finds that sign-in has ended
  /// (the farewell may never come, or come late).
  func removeDelivered(of org: String, also tags: [String] = [], done: (() -> Void)? = nil) {
    UNUserNotificationCenter.current().getDeliveredNotifications { delivered in
      let ofOrg = delivered.filter { (Self.ac($0.request.content.userInfo)?["orgId"] as? String) == org }
        .map { $0.request.identifier }
      Notifier.shared.clear(tags + ofOrg) { done?() }
    }
  }

  static func date(_ v: Any?) -> Date? {
    guard let s = v as? String else { return nil }
    let f = ISO8601DateFormatter()
    f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    return f.date(from: s) ?? ISO8601DateFormatter().date(from: s)
  }

  static func signedOut(_ ac: [String: Any]) -> Bool {
    if let b = ac["signedOut"] as? Bool { return b }
    if let n = ac["signedOut"] as? NSNumber { return n.boolValue }
    if let s = ac["signedOut"] as? String { return s == "1" || s == "true" }
    return false
  }

  /// `clear` as an array of tags, a JSON array string, or tags separated by commas.
  static func tags(_ raw: Any) -> [String] {
    if let list = raw as? [Any] { return list.compactMap { $0 as? String }.filter { !$0.isEmpty } }
    guard let s = (raw as? String)?.trimmingCharacters(in: .whitespaces) else { return [] }
    if s.hasPrefix("["), let data = s.data(using: .utf8),
      let list = try? JSONSerialization.jsonObject(with: data) as? [Any]
    {
      return tags(list)
    }
    return s.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter {
      !$0.isEmpty
    }
  }

  private static func int(_ v: Any?) -> Int? {
    if let n = v as? NSNumber { return n.intValue }
    if let s = v as? String { return Int(s) }
    return nil
  }
}
