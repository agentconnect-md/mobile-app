import Cocoa
import FlutterMacOS
import Quartz
import WebKit
import webview_flutter_wkwebview

/// The Mac side of channel "agentconnect/artifact-host" (see ios/Runner/ArtifactHost.swift): the host
/// page's bridge as a WKScriptMessageHandlerWithReply answered for the console origin's main frame only,
/// clearing the web view's data, and a QuickLook window for Office files. The Mac always uses the web view.
final class ArtifactHost: NSObject, FlutterPlugin, NSWindowDelegate {
  private let registry: FlutterPluginRegistry
  private let channel: FlutterMethodChannel
  private var attached: [Int64: Bridge] = [:]
  private var preview: (window: NSWindow, done: FlutterResult)?

  /// The registry is the window's FlutterViewController (the plugin registrar can't look plugins up on the Mac).
  static func register(with registrar: FlutterPluginRegistrar, registry: FlutterPluginRegistry) {
    let channel = FlutterMethodChannel(
      name: "agentconnect/artifact-host", binaryMessenger: registrar.messenger)
    let instance = ArtifactHost(registry: registry, channel: channel)
    registrar.addMethodCallDelegate(instance, channel: channel)
  }

  static func register(with registrar: FlutterPluginRegistrar) {}

  private init(registry: FlutterPluginRegistry, channel: FlutterMethodChannel) {
    self.registry = registry
    self.channel = channel
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any] ?? [:]
    switch call.method {
    case "mode":
      result("webview")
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
      // Out of Time Machine backups; the Mac has no per-file protection classes.
      guard let path = args["path"] as? String else {
        result(false)
        return
      }
      var url = URL(fileURLWithPath: path, isDirectory: true)
      var values = URLResourceValues()
      values.isExcludedFromBackup = true
      result((try? url.setResourceValues(values)) != nil)
    case "quickLook":
      guard let path = args["path"] as? String else {
        result(false)
        return
      }
      quickLook(URL(fileURLWithPath: path), title: args["title"] as? String, result: result)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func attach(id: Int64, origin: String, debug: Bool) -> String {
    guard
      let webView = FWFWebViewFlutterWKWebViewExternalAPI.webView(
        forIdentifier: id, withPluginRegistry: registry)
    else { return "failed" }
    attached.removeValue(forKey: id)?.detach()
    if #available(macOS 13.3, *) {
      #if DEBUG
        webView.isInspectable = debug
      #else
        webView.isInspectable = false
      #endif
    }
    let bridge = Bridge(id: id, origin: origin, webView: webView, channel: channel)
    webView.configuration.userContentController.addScriptMessageHandler(
      bridge, contentWorld: .page, name: Bridge.name)
    attached[id] = bridge
    return "ok"
  }

  // MARK: QuickLook ("Open in system preview"), in a window of its own; the file goes when it closes.

  private func quickLook(_ url: URL, title: String?, result: @escaping FlutterResult) {
    guard preview == nil, FileManager.default.fileExists(atPath: url.path),
      let view = QLPreviewView(frame: NSRect(x: 0, y: 0, width: 900, height: 680), style: .normal)
    else {
      result(false)
      return
    }
    view.previewItem = url as NSURL
    let window = NSWindow(
      contentRect: view.frame, styleMask: [.titled, .closable, .resizable, .miniaturizable],
      backing: .buffered, defer: false)
    window.title = title ?? url.lastPathComponent
    window.contentView = view
    window.isReleasedWhenClosed = false
    window.delegate = self
    window.center()
    preview = (window, result)
    window.makeKeyAndOrderFront(nil)
  }

  func windowWillClose(_ notification: Notification) {
    guard let p = preview, notification.object as? NSWindow === p.window else { return }
    (p.window.contentView as? QLPreviewView)?.close()
    preview = nil
    p.done(true)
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
