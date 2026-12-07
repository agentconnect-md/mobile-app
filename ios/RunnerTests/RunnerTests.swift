import Flutter
import UIKit
import XCTest

@testable import Runner

class RunnerTests: XCTestCase {

  // The artifact bridge answers the console's main frame only (same rule as macOS, mirrored in Dart).
  func testHostFrameRule() {
    let console = "https://console.example.test"
    func accepts(_ main: Bool, _ scheme: String, _ host: String, _ port: Int, _ origin: String = console) -> Bool {
      HostFrameRule.accepts(isMainFrame: main, scheme: scheme, host: host, port: port, origin: origin)
    }
    XCTAssertTrue(accepts(true, "https", "console.example.test", 0))
    XCTAssertTrue(accepts(true, "HTTPS", "Console.Example.Test", 443))
    XCTAssertTrue(accepts(true, "https", "console.example.test", 8443, "https://console.example.test:8443"))
    XCTAssertFalse(accepts(false, "https", "console.example.test", 0))
    XCTAssertFalse(accepts(true, "https", "a1r2.content.example.test", 0))
    // Another console the build lists as app-bound is still not this web view's console.
    XCTAssertFalse(accepts(true, "https", "other-console.example.test", 0))
    XCTAssertFalse(accepts(true, "http", "console.example.test", 0))
    XCTAssertFalse(accepts(true, "https", "console.example.test", 8443))
    XCTAssertFalse(accepts(true, "https", "", 0))
  }

  // A clear names capability requests (`req:`) as it names conversations; each tag is kept as sent.
  func testClearTags() {
    XCTAssertEqual(Push.tags(["req:r-1", "conv:s-1"]), ["req:r-1", "conv:s-1"])
    XCTAssertEqual(Push.tags("[\"req:r-1\"]"), ["req:r-1"])
    XCTAssertEqual(Push.tags("req:r-1, conv:s-1"), ["req:r-1", "conv:s-1"])
  }

  // A farewell (agentconnect mobile-devices-qr-login.md §7.3): `signedOut` as APNs or a relay may spell it, and its `at`.
  func testFarewellFields() {
    XCTAssertTrue(Push.signedOut(["signedOut": true]))
    XCTAssertTrue(Push.signedOut(["signedOut": NSNumber(value: 1)]))
    XCTAssertTrue(Push.signedOut(["signedOut": "1"]))
    XCTAssertFalse(Push.signedOut(["clear": []]))
    XCTAssertNotNil(Push.date("2026-12-07T10:00:00.000Z"))
    XCTAssertNotNil(Push.date("2026-12-07T10:00:00Z"))
    XCTAssertNil(Push.date("yesterday"))
  }

  // A farewell older than the organization's registration here ends an earlier sign-in and is ignored whole.
  func testFarewellIgnoredAfterSigningInAgain() {
    let org = "org-farewell-test"
    let iso = ISO8601DateFormatter()
    func farewell(_ at: Date) -> [AnyHashable: Any] {
      ["ac": ["v": 1, "orgId": org, "clear": [String](), "badge": 0, "signedOut": true, "at": iso.string(from: at)]]
    }
    func receive(_ info: [AnyHashable: Any]) -> UIBackgroundFetchResult? {
      let done = expectation(description: "handled")
      var result: UIBackgroundFetchResult?
      Push.shared.received(info) {
        result = $0
        done.fulfill()
      }
      wait(for: [done], timeout: 10)
      return result
    }
    Push.shared.setState(enabled: true, orgs: [org])
    defer { Push.shared.setState(enabled: false, orgs: []) }
    // Revoked an hour before this registration: stale.
    XCTAssertEqual(receive(farewell(Date().addingTimeInterval(-3600))), .noData)
    XCTAssertTrue((UserDefaults.standard.stringArray(forKey: "agentconnect.push.orgs") ?? []).contains(org))
    // Revoked after it: the organization leaves the registered set.
    XCTAssertEqual(receive(farewell(Date().addingTimeInterval(3600))), .newData)
    XCTAssertFalse((UserDefaults.standard.stringArray(forKey: "agentconnect.push.orgs") ?? []).contains(org))
  }

}
