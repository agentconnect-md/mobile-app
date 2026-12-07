import Flutter
import QuickLook
import UIKit
import WebKit
import webview_flutter_wkwebview

/// The native half of the artifact web view on iOS (agentconnect mobile-artifacts.md §4.3), channel
/// "agentconnect/artifact-host", the same calls as Android's ArtifactHost.kt. The bridge is a
/// WKScriptMessageHandlerWithReply named `acArtifactHost` in the page world; WebKit exposes it to every
/// frame, so each message is answered only when it comes from the main frame on the console origin,
/// and refused otherwise. Messages and replies are not logged (signed URLs are bearer links).
///
/// `ACArtifactWebHost` (Info.plist, from AC_ARTIFACT_WEB_HOST in Environment.xcconfig) picks the iOS
/// path: `webview` shows pages and Office files in the host page; `browser` keeps the web view off, so
/// pages open in SFSafariViewController and Office files in QuickLook. Service workers run only in a web view
/// limited to Info.plist `WKAppBoundDomains` (agentconnect #4633 phase 0), so Dart opens another server's
/// artifacts in the browser; `appBoundDomains` tells it which domains the build lists.
final class ArtifactHost: NSObject, FlutterPlugin, QLPreviewControllerDataSource,
  QLPreviewControllerDelegate
{
  private let registrar: FlutterPluginRegistrar
  private let channel: FlutterMethodChannel
  private var attached: [Int64: Bridge] = [:]
  private var preview: (url: URL, done: FlutterResult)?

  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: "agentconnect/artifact-host", binaryMessenger: registrar.messenger())
    let instance = ArtifactHost(registrar: registrar, channel: channel)
    registrar.addMethodCallDelegate(instance, channel: channel)
  }

  private init(registrar: FlutterPluginRegistrar, channel: FlutterMethodChannel) {
    self.registrar = registrar
    self.channel = channel
  }

  static var webViewEnabled: Bool {
    let v = (Bundle.main.object(forInfoDictionaryKey: "ACArtifactWebHost") as? String) ?? ""
    return v.trimmingCharacters(in: .whitespaces).lowercased() != "browser"
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any] ?? [:]
    switch call.method {
    case "mode":
      result(Self.webViewEnabled ? "webview" : "browser")
    case "appBoundDomains":
      result(Bundle.main.object(forInfoDictionaryKey: "WKAppBoundDomains") as? [String] ?? [])
    case "attach":
      guard let id = (args["id"] as? NSNumber)?.int64Value,
        let origin = (args["origin"] as? String).flatMap(Bridge.origin(of:))
      else {
        result("failed")
        return
      }
      result(attach(id: id, origin: origin, debug: args["debug"] as? Bool ?? false))
    case "detach":
      if let id = (args["id"] as? NSNumber)?.int64Value, let b = attached.removeValue(forKey: id) {
        b.detach()
      }
      result(nil)
    case "clearData":
      WKWebsiteDataStore.default().removeData(
        ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast
      ) { result(nil) }
    case "protectCache":
      guard let path = args["path"] as? String else {
        result(false)
        return
      }
      result(Self.protectCache(URL(fileURLWithPath: path, isDirectory: true)))
    case "quickLook":
      guard let path = args["path"] as? String else {
        result(false)
        return
      }
      quickLook(URL(fileURLWithPath: path), result: result)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  /// The saved artifacts folder: out of backups, and encrypted while the device is locked except files open then.
  private static func protectCache(_ dir: URL) -> Bool {
    var url = dir
    var values = URLResourceValues()
    values.isExcludedFromBackup = true
    do {
      try url.setResourceValues(values)
      try FileManager.default.setAttributes(
        [.protectionKey: FileProtectionType.completeUnlessOpen], ofItemAtPath: dir.path)
      return true
    } catch {
      return false
    }
  }

  private func attach(id: Int64, origin: String, debug: Bool) -> String {
    guard Self.webViewEnabled else { return "unsupported" }
    guard
      let webView = FWFWebViewFlutterWKWebViewExternalAPI.webView(
        forIdentifier: id, withPluginRegistrar: registrar)
    else { return "failed" }
    attached.removeValue(forKey: id)?.detach()
    // Remote inspection only in debug builds.
    webView.isInspectable = debug && Self.debugBuild
    // Pinch belongs to the page (canvases, decks), not to zooming the host page.
    webView.scrollView.pinchGestureRecognizer?.isEnabled = false
    let bridge = Bridge(id: id, origin: origin, webView: webView, channel: channel)
    webView.configuration.userContentController.addScriptMessageHandler(
      bridge, contentWorld: .page, name: Bridge.name)
    attached[id] = bridge
    return "ok"
  }

  private static var debugBuild: Bool {
    #if DEBUG
      return true
    #else
      return false
    #endif
  }

  // MARK: QuickLook (Office files' "Open in system preview"; the main path where the web view is off)

  private func quickLook(_ url: URL, result: @escaping FlutterResult) {
    guard preview == nil, FileManager.default.fileExists(atPath: url.path),
      let top = Self.topController(registrar.viewController)
    else {
      result(false)
      return
    }
    // Readable only while the device is unlocked; Dart deletes it once the preview closes.
    try? FileManager.default.setAttributes(
      [.protectionKey: FileProtectionType.complete], ofItemAtPath: url.path)
    preview = (url, result)
    let ql = QLPreviewController()
    ql.dataSource = self
    ql.delegate = self
    top.present(ql, animated: true)
  }

  private static func topController(_ root: UIViewController?) -> UIViewController? {
    var c = root ?? UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
      .flatMap(\.windows).first(where: \.isKeyWindow)?.rootViewController
    while let p = c?.presentedViewController { c = p }
    return c
  }

  func numberOfPreviewItems(in controller: QLPreviewController) -> Int { preview == nil ? 0 : 1 }

  func previewController(_ controller: QLPreviewController, previewItemAt index: Int)
    -> QLPreviewItem
  {
    (preview?.url ?? URL(fileURLWithPath: "/")) as NSURL
  }

  func previewController(_ controller: QLPreviewController, editingModeFor previewItem: QLPreviewItem)
    -> QLPreviewItemEditingMode
  { .disabled }

  func previewControllerDidDismiss(_ controller: QLPreviewController) {
    preview?.done(true)
    preview = nil
  }
}

/// Which frame the bridge answers: the main frame, only on the console origin of the account whose artifact is open
/// (set per web view at attach; never any other app-bound host). Mirrored and tested in Dart as `acceptsHostFrame`.
enum HostFrameRule {
  /// `port` is WKSecurityOrigin's (0 for the scheme's default); `origin` is `https://host[:port]`.
  static func accepts(isMainFrame: Bool, scheme: String, host: String, port: Int, origin: String) -> Bool {
    guard isMainFrame, scheme.lowercased() == "https", !host.isEmpty else { return false }
    let p = port == 0 || port == 443 ? "" : ":\(port)"
    return "https://\(host.lowercased())\(p)" == origin
  }
}

/// One web view's bridge: answers the host page's own top level only.
private final class Bridge: NSObject, WKScriptMessageHandlerWithReply {
  static let name = "acArtifactHost"
  static let maxMessage = 1024 * 1024

  let id: Int64
  let origin: String
  weak var webView: WKWebView?
  weak var channel: FlutterMethodChannel?
  private var live = true

  init(id: Int64, origin: String, webView: WKWebView, channel: FlutterMethodChannel) {
    self.id = id
    self.origin = origin
    self.webView = webView
    self.channel = channel
  }

  /// `https://host[:port]` of an https origin, or nil.
  static func origin(of raw: String) -> String? {
    guard let u = URLComponents(string: raw), u.scheme?.lowercased() == "https",
      let host = u.host?.lowercased(), !host.isEmpty
    else { return nil }
    return u.port == nil || u.port == 443 ? "https://\(host)" : "https://\(host):\(u.port!)"
  }

  private func fromHost(_ frame: WKFrameInfo) -> Bool {
    let o = frame.securityOrigin
    return HostFrameRule.accepts(
      isMainFrame: frame.isMainFrame, scheme: o.protocol, host: o.host, port: o.port, origin: origin)
  }

  func userContentController(
    _ userContentController: WKUserContentController, didReceive message: WKScriptMessage,
    replyHandler: @escaping (Any?, String?) -> Void
  ) {
    // Checked on every message: the artifact's frames see this handler too.
    guard live, message.webView === webView, fromHost(message.frameInfo) else {
      replyHandler(nil, "refused")
      return
    }
    guard JSONSerialization.isValidJSONObject(message.body),
      let data = try? JSONSerialization.data(withJSONObject: message.body),
      data.count <= Self.maxMessage, let text = String(data: data, encoding: .utf8),
      let channel
    else {
      replyHandler(nil, nil)
      return
    }
    channel.invokeMethod("message", arguments: ["id": NSNumber(value: id), "data": text]) {
      [weak self] answer in
      guard self?.live == true, let s = answer as? String, let d = s.data(using: .utf8),
        let reply = try? JSONSerialization.jsonObject(with: d)
      else {
        replyHandler(nil, nil)
        return
      }
      replyHandler(reply, nil)
    }
  }

  func detach() {
    live = false
    webView?.configuration.userContentController.removeScriptMessageHandler(
      forName: Self.name, contentWorld: .page)
  }
}
