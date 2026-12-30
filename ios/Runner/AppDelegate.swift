import AuthenticationServices
import Flutter
import UIKit
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // Before launching finishes, so a tap that launched the app is delivered too.
    Notifier.shared.start()
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  // Server push (Push.swift). Handled here rather than through a plugin: a
  // clear can wake the app in the back before any engine is running.

  override func application(
    _ application: UIApplication,
    didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data
  ) {
    Push.shared.registered(deviceToken)
  }

  override func application(
    _ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error
  ) {
    Push.shared.failed()
  }

  override func application(
    _ application: UIApplication, didReceiveRemoteNotification userInfo: [AnyHashable: Any],
    fetchCompletionHandler completionHandler: @escaping (UIBackgroundFetchResult) -> Void
  ) {
    Push.shared.received(userInfo, done: completionHandler)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "AgentConnectNative") {
      NativeBridge.register(with: registrar)
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "AgentConnectArtifactHost") {
      ArtifactHost.register(with: registrar)
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "AgentConnectPlayback") {
      Playback.register(with: registrar)
    }
  }
}

/// A shake reaches the window when no view handles it (it does not travel on to
/// the app delegate). It opens the developer menu in packages that have one
/// (`AC_DEBUG_MENU`); elsewhere `shake()` does nothing.
extension UIWindow {
  open override func motionEnded(_ motion: UIEvent.EventSubtype, with event: UIEvent?) {
    if motion == .motionShake { NativeBridge.shared?.shake() }
    super.motionEnded(motion, with: event)
  }
}

/// Build environment (from the xcconfig via Info.plist), the system sign-in sheet
/// (ASWebAuthenticationSession with an https callback) and the custom-scheme
/// fallback callback. Never logs URLs: they carry the authorization code.
final class NativeBridge: NSObject, FlutterPlugin, FlutterSceneLifeCycleDelegate,
  ASWebAuthenticationPresentationContextProviding
{
  private var session: ASWebAuthenticationSession?
  private var pending: FlutterResult?
  private var channel: FlutterMethodChannel?
  /// A console link the app was launched with, until Dart asks for it.
  private var initialLink: String?
  private var linksReady = false
  /// A notification tapped before Dart was listening, until it asks for it.
  private var initialOpen: [String: Any]?
  private var dartReady = false
  /// The bridge of the app's one engine, for the window's shake.
  private(set) static weak var shared: NativeBridge?

  static func register(with registrar: FlutterPluginRegistrar) {
    let instance = NativeBridge()
    shared = instance
    let channel = FlutterMethodChannel(
      name: "agentconnect/native", binaryMessenger: registrar.messenger())
    instance.channel = channel
    registrar.addMethodCallDelegate(instance, channel: channel)
    registrar.addApplicationDelegate(instance)
    registrar.addSceneDelegate(instance)
    Notifier.shared.onOpen = { [weak instance] target in instance?.open(target) }
    if let early = Notifier.shared.takeEarly() { instance.open(early) }
    Push.shared.toDart = { [weak instance] method, args in
      instance?.channel?.invokeMethod(method, arguments: args)
    }
  }

  /// A notification was tapped: Dart opens that conversation (`OpenTarget.from`:
  /// `kind` and `id` for a local one, `push` with the server's `ac` for a push).
  private func open(_ target: [String: Any]) {
    if dartReady {
      channel?.invokeMethod("open", arguments: target)
    } else {
      initialOpen = target
    }
  }

  private static func plist(_ key: String) -> String {
    (Bundle.main.object(forInfoDictionaryKey: key) as? String)?
      .trimmingCharacters(in: .whitespaces) ?? ""
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "env":
      result([
        "name": Self.plist("ACEnvName"),
        "apiBase": Self.plist("ACApiBase"),
        "callbackHost": Self.plist("ACCallbackHost"),
        "callbackPath": Self.plist("ACCallbackPath"),
        "urlScheme": Self.plist("ACURLScheme"),
        "debugMenu": Self.debugMenu ? "YES" : "NO",
        "altName": Self.plist("ACAltEnvName"),
        "altApiHost": Self.plist("ACAltApiHost"),
        "altApiPath": Self.plist("ACAltApiPath"),
        "altCallbackHost": Self.plist("ACAltCallbackHost"),
        "altUrlScheme": Self.plist("ACAltURLScheme"),
      ])
    case "timeZone":
      result(TimeZone.current.identifier)
    case "debugTab":
      // `xcrun simctl launch <udid> <bundle> -acDebugTab 2`; only read by debug builds.
      result(UserDefaults.standard.object(forKey: "acDebugTab") as? String)
    case "initialLink":
      linksReady = true
      result(initialLink)
      initialLink = nil
    case "debugOpen":
      result(UserDefaults.standard.object(forKey: "acDebugOpen") as? String)
    case "authenticate":
      guard let args = call.arguments as? [String: Any],
        let raw = args["url"] as? String, let url = URL(string: raw),
        let host = args["host"] as? String, let path = args["path"] as? String
      else {
        result(FlutterError(code: "FAILED", message: "bad arguments", details: nil))
        return
      }
      authenticate(
        url: url, host: host, path: path, scheme: args["scheme"] as? String, result: result)
    case "cancel":
      finish(nil, error: FlutterError(code: "CANCELED", message: nil, details: nil))
      result(nil)
    case "initialOpen":
      dartReady = true
      result(initialOpen)
      initialOpen = nil
    case "notifyStatus":
      Notifier.shared.status(result)
    case "notifyRequest":
      Notifier.shared.request(result)
    case "notify":
      guard let args = call.arguments as? [String: Any], let id = args["id"] as? String,
        let title = args["title"] as? String
      else {
        result(FlutterError(code: "FAILED", message: "bad arguments", details: nil))
        return
      }
      Notifier.shared.post(
        id: id, title: title, body: args["body"] as? String ?? "",
        kind: args["kind"] as? String ?? "", target: args["target"] as? String ?? "",
        group: args["group"] as? String)
      result(nil)
    case "notifyClear":
      Notifier.shared.clear(call.arguments as? [String] ?? [])
      result(nil)
    case "notifyBadge":
      Notifier.shared.setBadge((call.arguments as? NSNumber)?.intValue ?? 0)
      result(nil)
    case "notifyClearOrg":
      if let org = call.arguments as? String { Push.shared.removeDelivered(of: org) }
      result(nil)
    case "notifySettings":
      if let url = URL(string: UIApplication.openNotificationSettingsURLString) {
        UIApplication.shared.open(url)
      }
      result(nil)
    case "pushSupported":
      result(true)
    case "pushToken":
      Push.shared.token(result)
    case "pushState":
      let args = call.arguments as? [String: Any]
      Push.shared.setState(
        enabled: args?["enabled"] as? Bool ?? false, orgs: args?["orgs"] as? [String] ?? [])
      result(nil)
    case "pushReading":
      let args = call.arguments as? [String: Any]
      Push.shared.readingOrg = args?["org"] as? String
      Push.shared.readingTags = Set(args?["tags"] as? [String] ?? [])
      result(nil)
    case "pushBadges":
      Push.shared.setBadges(
        ((call.arguments as? [String: Any]) ?? [:]).compactMapValues { ($0 as? NSNumber)?.intValue })
      result(nil)
    case "appSettings":
      // This app's page in Settings, where camera access is switched back on.
      if let url = URL(string: UIApplication.openSettingsURLString) {
        UIApplication.shared.open(url)
      }
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  /// The package has the developer menu (xcconfig `AC_DEBUG_MENU`).
  private static var debugMenu: Bool { plist("ACDebugMenu").uppercased() == "YES" }

  /// The window saw a shake. Only packages with the developer menu tell Dart.
  func shake() {
    if Self.debugMenu { channel?.invokeMethod("shake", arguments: nil) }
  }

  /// [scheme] is the server's fallback scheme; nil or empty means this package's own.
  private func authenticate(
    url: URL, host: String, path: String, scheme requested: String?,
    result: @escaping FlutterResult
  ) {
    if pending != nil {
      finish(nil, error: FlutterError(code: "CANCELED", message: nil, details: nil))
    }
    pending = result
    // `.https` needs the host's AASA to list this app (webcredentials); without
    // it iOS closes the sheet at once. Until then, complete on the fallback scheme
    // the callback page opens. Only this package's own callback host is in the
    // app's Associated Domains, so any other server completes on its scheme.
    let ownHost = host.lowercased() == Self.plist("ACCallbackHost").lowercased()
    let useHttps = ownHost && Self.plist("ACHttpsCallback").uppercased() == "YES"
    let own = Self.plist("ACURLScheme")
    let scheme = (requested ?? "").isEmpty ? own : requested!
    let mode: ASWebAuthenticationSession.Callback =
      useHttps || scheme.isEmpty ? .https(host: host, path: path) : .customScheme(scheme)
    let s = ASWebAuthenticationSession(url: url, callback: mode) {
      [weak self] callback, error in
      DispatchQueue.main.async {
        guard let self else { return }
        if let callback {
          self.finish(callback.absoluteString, error: nil)
        } else if let e = error as? ASWebAuthenticationSessionError, e.code == .canceledLogin {
          self.finish(nil, error: FlutterError(code: "CANCELED", message: nil, details: nil))
        } else {
          self.finish(nil, error: FlutterError(code: "FAILED", message: nil, details: nil))
        }
      }
    }
    s.presentationContextProvider = self
    // Not ephemeral: reuse the web console sign-in already in Safari.
    s.prefersEphemeralWebBrowserSession = false
    session = s
    if !s.start() {
      finish(nil, error: FlutterError(code: "FAILED", message: nil, details: nil))
    }
  }

  private func finish(_ url: String?, error: FlutterError?) {
    let r = pending
    pending = nil
    let s = session
    session = nil
    if url != nil || error != nil { s?.cancel() }
    if let url { r?(url) } else if let error { r?(error) }
  }

  /// `<scheme>://oauth/callback?...` from the callback page's "Return to AgentConnect"
  /// button. Hands it to the waiting sign-in (state is checked in Dart).
  private func openCustomScheme(_ url: URL) -> Bool {
    if Self.isQrSchemeLink(url) {
      channel?.invokeMethod("link", arguments: url.absoluteString)
      return true
    }
    let scheme = Self.plist("ACURLScheme")
    guard !scheme.isEmpty, url.scheme?.lowercased() == scheme.lowercased() else { return false }
    if url.host == "oauth", url.path == "/callback" {
      if pending != nil {
        finish(url.absoluteString, error: nil)
      } else {
        channel?.invokeMethod("staleCallback", arguments: nil)
      }
      return true
    }
    channel?.invokeMethod("link", arguments: url.absoluteString)
    return true
  }

  /// `agentconnect://link#…`: a QR sign-in link from the console's fallback page. Every
  /// build takes it on the `agentconnect` scheme, whatever its own callback scheme is.
  private static func isQrSchemeLink(_ url: URL) -> Bool {
    url.scheme?.lowercased() == "agentconnect" && url.host == "link"
  }

  /// A console session page (`https://<console>/<org>/sessions/<id>…`), an artifact page
  /// (`/<org>/artifacts/<id>`), an artifact or folder share, or a QR sign-in link
  /// (`/mobile/link#…`) opened as a universal link, from either console in the app's
  /// Associated Domains. Other console pages (the sign-in callback among them) are left alone.
  private static func consoleLink(_ activity: NSUserActivity) -> String? {
    let hosts = [plist("ACCallbackHost"), plist("ACAltCallbackHost")].filter { !$0.isEmpty }
      .map { $0.lowercased() }
    guard activity.activityType == NSUserActivityTypeBrowsingWeb, let url = activity.webpageURL,
      url.scheme == "https", let host = url.host?.lowercased(), hosts.contains(host)
    else { return nil }
    if url.path == "/mobile/link" { return url.absoluteString }
    let segs = url.pathComponents.filter { $0 != "/" && !$0.isEmpty }
    let page = segs.count == 3 && (segs[1] == "sessions" || segs[1] == "artifacts")
    let share = segs.count == 2 && segs[0] == "share"
    let folderShare = URLComponents(url: url, resolvingAgainstBaseURL: false)?
      .percentEncodedPath.hasPrefix("/share/folders/") ?? false
    return page || share || folderShare ? url.absoluteString : nil
  }

  func scene(
    _ scene: UIScene, willConnectTo session: UISceneSession,
    options connectionOptions: UIScene.ConnectionOptions?
  ) -> Bool {
    // Launched from a link: kept until Dart is ready to ask for it.
    for a in connectionOptions?.userActivities ?? [] {
      if let link = Self.consoleLink(a) { initialLink = link }
    }
    for c in connectionOptions?.urlContexts ?? [] where Self.isQrSchemeLink(c.url) {
      initialLink = c.url.absoluteString
    }
    return false
  }

  func scene(_ scene: UIScene, continue userActivity: NSUserActivity) -> Bool {
    guard let link = Self.consoleLink(userActivity) else { return false }
    if linksReady {
      channel?.invokeMethod("link", arguments: link)
    } else {
      initialLink = link
    }
    return true
  }

  func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) -> Bool {
    var handled = false
    for c in URLContexts where openCustomScheme(c.url) { handled = true }
    return handled
  }

  func application(
    _ app: UIApplication, open url: URL, options: [UIApplication.OpenURLOptionsKey: Any] = [:]
  ) -> Bool {
    openCustomScheme(url)
  }

  func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    for s in scenes {
      if let w = s.windows.first(where: { $0.isKeyWindow }) { return w }
    }
    if let s = scenes.first { return s.windows.first ?? ASPresentationAnchor(windowScene: s) }
    return ASPresentationAnchor()
  }
}

/// Local notifications, as on the Mac (`macos/Runner/Notifier.swift`): Dart
/// decides what is worth one (it compares successive states of the
/// organization while the app runs) and posts it here; a tap comes back as
/// (kind, target) and opens that conversation. They carry the agent's name and
/// the conversation's title only. Server pushes (Push.swift) share the
/// identifiers (`conv:<sessionId>`), the tap and the removal.
final class Notifier: NSObject, UNUserNotificationCenterDelegate {
  static let shared = Notifier()

  /// A notification was tapped: what `OpenTarget.from` reads in Dart.
  var onOpen: (([String: Any]) -> Void)?
  /// A tap that came before the bridge was set up.
  private var early: [String: Any]?

  private var center: UNUserNotificationCenter { .current() }

  func start() {
    center.delegate = self
  }

  /// "granted", "denied" or "undetermined" (never asked).
  func status(_ result: @escaping FlutterResult) {
    center.getNotificationSettings { settings in
      let value: String =
        switch settings.authorizationStatus {
        case .authorized, .provisional, .ephemeral: "granted"
        case .denied: "denied"
        default: "undetermined"
        }
      DispatchQueue.main.async { result(value) }
    }
  }

  /// Shows the system's permission prompt when it was never answered.
  func request(_ result: @escaping FlutterResult) {
    center.requestAuthorization(options: [.alert, .sound, .badge]) { granted, _ in
      DispatchQueue.main.async { result(granted) }
    }
  }

  func post(id: String, title: String, body: String, kind: String, target: String, group: String?) {
    let content = UNMutableNotificationContent()
    content.title = title
    content.body = body
    content.sound = .default
    content.userInfo = ["kind": kind, "target": target]
    if let group { content.threadIdentifier = group }
    center.add(UNNotificationRequest(identifier: id, content: content, trigger: nil)) { _ in }
  }

  /// Removes delivered notifications by identifier, and those whose thread is
  /// one of [ids] (a push's identifier is its collapse id, its thread the tag).
  func clear(_ ids: [String], done: (() -> Void)? = nil) {
    guard !ids.isEmpty else {
      done?()
      return
    }
    center.removeDeliveredNotifications(withIdentifiers: ids)
    let wanted = Set(ids)
    center.getDeliveredNotifications { delivered in
      let more = delivered.filter { wanted.contains($0.request.content.threadIdentifier) }
        .map { $0.request.identifier }
      if !more.isEmpty { self.center.removeDeliveredNotifications(withIdentifiers: more) }
      done?()
    }
  }

  /// The number on the app icon; 0 removes it.
  func setBadge(_ count: Int) {
    center.setBadgeCount(max(0, count)) { _ in }
  }

  /// Also shown while the app is in front: Dart already leaves out the
  /// conversation that is open there, and [Push.shouldPresent] drops a push
  /// about it.
  func userNotificationCenter(
    _ center: UNUserNotificationCenter, willPresent notification: UNNotification,
    withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    let remote = notification.request.trigger is UNPushNotificationTrigger
    if remote && !Push.shared.shouldPresent(notification) {
      completionHandler([])
      return
    }
    completionHandler([.banner, .list, .sound])
  }

  func userNotificationCenter(
    _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
    withCompletionHandler completionHandler: @escaping () -> Void
  ) {
    let info = response.notification.request.content.userInfo
    var target: [String: Any]?
    if let ac = Push.ac(info) {
      target = ["push": ac]
    } else if let kind = info["kind"] as? String, let id = info["target"] as? String {
      target = ["kind": kind, "id": id]
    }
    if response.actionIdentifier == UNNotificationDefaultActionIdentifier, let target {
      DispatchQueue.main.async {
        if let onOpen = self.onOpen { onOpen(target) } else { self.early = target }
      }
    }
    completionHandler()
  }

  /// A tap that came before [onOpen] was set, once.
  func takeEarly() -> [String: Any]? {
    defer { early = nil }
    return early
  }
}
