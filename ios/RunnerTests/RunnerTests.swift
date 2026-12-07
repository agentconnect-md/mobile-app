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

}
