import DOMBuilder
import HTMLBuilder
import WebTypes
import XCTest

@testable import ArtifactCore

/// The images switch is never offered for an image not confirmed (user,
/// 2026-10-10): drawn hidden, shown once a manifest names an image, kept
/// hidden while it is unread (and asked for again), and for good where it
/// names none.
final class ArtifactManifestTests: XCTestCase {
  func testAManifestThatNamesAnImageConfirmsTheSwitch() {
    let manifest = ArtifactManifest.parse(
      #"{"canvases":[{"h":600,"id":"https://h/i1","l":"p. 1","w":400},{"h":600,"id":"https://h/i2","l":"p. 2","w":400}],"label":"Lear"}"#)
    XCTAssertEqual(manifest.pages.map(\.serviceID), ["https://h/i1", "https://h/i2"])
    XCTAssertEqual(manifest.pages.first?.label, "p. 1")
    XCTAssertFalse(manifest.unread)
    XCTAssertEqual(manifest.canvasSwitch, .confirmed)
  }

  func testAnUnreadManifestKeepsTheSwitchPending() {
    XCTAssertEqual(ArtifactManifest.parse(nil).canvasSwitch, .pending)
    let timedOut = ArtifactManifest.parse(#"{"canvases":[],"error":"The source URL took too long.","unread":true}"#)
    XCTAssertEqual(timedOut.canvasSwitch, .pending)
    XCTAssertEqual(timedOut.error, "The source URL took too long.")
    XCTAssertEqual(ArtifactManifest.retryDelay(after: 0), ArtifactManifest.firstRetryDelay)
    XCTAssertEqual(ArtifactManifest.parse(#"{"error":"Network error"}"#).canvasSwitch, .pending)
    XCTAssertEqual(ArtifactManifest.parse("null").canvasSwitch, .pending)
    XCTAssertEqual(ArtifactManifest.parse("").canvasSwitch, .pending)
    XCTAssertEqual(ArtifactManifest.retryDelay(after: 3), ArtifactManifest.firstRetryDelay * 8)
  }

  /// A page changed at its source whose image that was sent isn't archived
  /// is shown with no image (user, 2026-10-17), its size kept; an archived
  /// copy is shown in place of the service; the rest read their service.
  func testAPageShownBlankKeepsItsSizeAndNamesNoImage() {
    let manifest = ArtifactManifest.parse(
      #"{"canvases":[{"h":600,"id":"https://h/i1","l":"p. 1","w":400},{"blank":true,"h":600,"id":"https://h/i2","l":"p. 2","w":400},{"h":600,"id":"https://h/i3","imgs":["https://web.archive.org/web/20261016154929id_/https://h/i3/full/max/0/default.jpg"],"l":"p. 3","live":false,"w":400}],"label":"Lear"}"#)
    XCTAssertEqual(manifest.pages.map(\.blank), [false, true, false])
    XCTAssertEqual(
      manifest.pages.map(\.images), [[], [], ["https://web.archive.org/web/20261016154929id_/https://h/i3/full/max/0/default.jpg"]])
    XCTAssertEqual(manifest.pages[1].width, 400)
    XCTAssertEqual(manifest.pages[1].height, 600)
    XCTAssertEqual(manifest.canvasSwitch, .confirmed)
  }

  /// A changed page's copies of what was sent, in the order the reader tries
  /// them—archived copies only: Gnorium keeps none of its own—and never its
  /// service where none loads (`"live":false`, user, 2026-10-17); a page
  /// unchanged, or a plain image with no such word, may fall back to its
  /// service.
  func testAChangedPageListsItsCopiesInOrderAndRefusesItsService() {
    let manifest = ArtifactManifest.parse(
      #"{"canvases":[{"h":600,"id":"https://h/i1","imgs":["https://web.archive.org/web/20261016154929id_/https://h/i1/full/max/0/default.jpg","https://web.archive.org/web/20261011000000id_/https://h/i1/full/!1300,1300/0/default.jpg"],"l":"p. 1","live":false,"w":400},{"h":600,"id":"https://h/i2","l":"p. 2","w":400},{"h":600,"id":"/scan","imgs":["/scan.svg"],"w":400}],"label":"Lear"}"#)
    XCTAssertEqual(manifest.pages.map(\.serviceID), ["https://h/i1", "https://h/i2", "/scan"])
    XCTAssertEqual(
      manifest.pages[0].images,
      [
        "https://web.archive.org/web/20261016154929id_/https://h/i1/full/max/0/default.jpg",
        "https://web.archive.org/web/20261011000000id_/https://h/i1/full/!1300,1300/0/default.jpg",
      ])
    XCTAssertEqual(manifest.pages.map(\.live), [false, true, true])
    XCTAssertEqual(manifest.pages[1].images, [])
    XCTAssertEqual(manifest.pages[2].images, ["/scan.svg"])
    XCTAssertEqual(manifest.pages.map(\.blank), [false, false, false])
  }

  func testAManifestThatNamesNoImageDropsTheSwitch() {
    XCTAssertEqual(ArtifactManifest.parse(#"{"canvases":[],"error":"The source URL can't be read."}"#).canvasSwitch, .none)
    XCTAssertEqual(ArtifactManifest.parse(#"{"canvases":[{"h":0,"id":"https://h/i1","l":"","w":0}]}"#).canvasSwitch, .none)
    XCTAssertEqual(ArtifactManifest.parse(#"{"canvases":[{"h":-600,"id":"https://h/i1","l":"p. 1","w":400}]}"#).canvasSwitch, .none)
  }

  func testZeroAndNegativeDimensionsNormalizeToBlankWhilePreservingOrderAndLabels() {
    let manifest = ArtifactManifest.parse(
      #"{"canvases":[{"h":600,"id":"https://h/i1","l":"p. 1","w":400},{"h":600,"id":"https://h/i2","imgs":["https://web.archive.org/web/20261016154929id_/https://h/i2/full/max/0/default.jpg"],"l":"p. 2","live":true,"w":0},{"h":-10,"id":"https://h/i3","l":"p. 3","w":400},{"h":-5,"id":"https://h/i4","l":"p. 4","w":-20},{"h":800,"id":"https://h/i5","l":"p. 5","w":500}]}"#)
    XCTAssertEqual(manifest.canvasSwitch, .confirmed)
    XCTAssertEqual(
      manifest.pages.map(\.serviceID),
      ["https://h/i1", "https://h/i2", "https://h/i3", "https://h/i4", "https://h/i5"])
    XCTAssertEqual(manifest.pages.map(\.label), ["p. 1", "p. 2", "p. 3", "p. 4", "p. 5"])
    XCTAssertEqual(manifest.pages.map(\.width), [400, 0, 0, 0, 500])
    XCTAssertEqual(manifest.pages.map(\.height), [600, 0, 0, 0, 800])
    XCTAssertEqual(manifest.pages.map(\.blank), [false, true, true, true, false])
    XCTAssertEqual(manifest.pages.map(\.live), [true, false, false, false, true])
    XCTAssertEqual(manifest.pages[1].images, [])
  }

  func testMalformedMiddleCanvasPreservesLengthAndKeepsSubsequentPageIndices() {
    let cases: [(name: String, middle: String, expectedServiceID: String, expectedLabel: String)] = [
      (
        "missing width",
        #"{"h":600,"id":"https://h/i2","imgs":["https://web.archive.org/web/20261016154929id_/https://h/i2/full/max/0/default.jpg"],"l":"p. 2","live":true}"#,
        "https://h/i2",
        "p. 2"
      ),
      (
        "missing height",
        #"{"id":"https://h/i2","l":"p. 2","w":400}"#,
        "https://h/i2",
        "p. 2"
      ),
      (
        "missing id",
        #"{"h":600,"l":"p. 2","w":400}"#,
        "",
        "p. 2"
      ),
      (
        "unsafe javascript id",
        #"{"h":600,"id":"javascript:alert(1)","l":"p. 2","w":400}"#,
        "",
        "p. 2"
      ),
      (
        "protocol-relative id",
        #"{"h":600,"id":"//evil.example/scan","l":"p. 2","w":400}"#,
        "",
        "p. 2"
      ),
      (
        "non-object entry",
        "null",
        "",
        ""
      ),
    ]

    for testCase in cases {
      let json =
        #"{"canvases":[{"h":600,"id":"https://h/i1","l":"p. 1","w":400},"#
        + testCase.middle
        + #",{"h":800,"id":"https://h/i3","l":"p. 3","w":500}]}"#
      let manifest = ArtifactManifest.parse(json)
      XCTAssertEqual(manifest.pages.count, 3, testCase.name)
      XCTAssertEqual(manifest.canvasSwitch, .confirmed, testCase.name)

      XCTAssertEqual(manifest.pages[0].serviceID, "https://h/i1", testCase.name)
      XCTAssertEqual(manifest.pages[0].width, 400, testCase.name)
      XCTAssertEqual(manifest.pages[0].height, 600, testCase.name)
      XCTAssertFalse(manifest.pages[0].blank, testCase.name)

      XCTAssertEqual(manifest.pages[1].serviceID, testCase.expectedServiceID, testCase.name)
      XCTAssertEqual(manifest.pages[1].label, testCase.expectedLabel, testCase.name)
      XCTAssertEqual(manifest.pages[1].width, 0, testCase.name)
      XCTAssertEqual(manifest.pages[1].height, 0, testCase.name)
      XCTAssertEqual(manifest.pages[1].images, [], testCase.name)
      XCTAssertFalse(manifest.pages[1].live, testCase.name)
      XCTAssertTrue(manifest.pages[1].blank, testCase.name)

      XCTAssertEqual(manifest.pages[2].serviceID, "https://h/i3", testCase.name)
      XCTAssertEqual(manifest.pages[2].label, "p. 3", testCase.name)
      XCTAssertEqual(manifest.pages[2].width, 500, testCase.name)
      XCTAssertEqual(manifest.pages[2].height, 800, testCase.name)
      XCTAssertFalse(manifest.pages[2].blank, testCase.name)
    }
  }

  func testManifestWithOnlyMalformedCanvasesDropsSwitchWhileKeepingPlaceholders() {
    let manifest = ArtifactManifest.parse(
      #"{"canvases":[{"h":600,"id":"javascript:alert(1)","l":"p. 1","w":400},{"id":"https://h/i2","l":"p. 2","w":400}]}"#)
    XCTAssertEqual(manifest.pages.count, 2)
    XCTAssertEqual(manifest.pages.map(\.serviceID), ["", "https://h/i2"])
    XCTAssertEqual(manifest.pages.map(\.blank), [true, true])
    XCTAssertEqual(manifest.pages.map(\.width), [0, 0])
    XCTAssertEqual(manifest.pages.map(\.height), [0, 0])
    XCTAssertEqual(manifest.canvasSwitch, .none)
  }

  private func elements(in node: DOM.Node) -> [DOM.Element] {
    guard let element = node as? DOM.Element else { return [] }
    return [element] + element.children.flatMap { elements(in: $0) }
  }

  func testBlankOnlyAndNonLiveWithoutCopiesManifestsDoNotConfirmSwitchWhilePreservingDimensions() {
    let blankOnly = ArtifactManifest.parse(
      #"{"canvases":[{"id":"/scan","w":400,"h":600,"l":"p. 1","blank":true}]}"#)
    XCTAssertEqual(blankOnly.pages.count, 1)
    XCTAssertEqual(blankOnly.pages[0].width, 400)
    XCTAssertEqual(blankOnly.pages[0].height, 600)
    XCTAssertEqual(blankOnly.pages[0].label, "p. 1")
    XCTAssertTrue(blankOnly.pages[0].blank)
    XCTAssertFalse(blankOnly.pages[0].isDrawable)
    XCTAssertEqual(blankOnly.canvasSwitch, .none)

    let nonLiveNoCopies = ArtifactManifest.parse(
      #"{"canvases":[{"id":"/scan-1","w":400,"h":600,"l":"p. 1","live":false},{"id":"/scan-2","w":500,"h":700,"l":"p. 2","live":false,"imgs":["javascript:alert(1)"]}]}"#)
    XCTAssertEqual(nonLiveNoCopies.pages.count, 2)
    XCTAssertEqual(nonLiveNoCopies.pages.map(\.width), [400, 500])
    XCTAssertEqual(nonLiveNoCopies.pages.map(\.height), [600, 700])
    XCTAssertEqual(nonLiveNoCopies.pages.map(\.label), ["p. 1", "p. 2"])
    XCTAssertEqual(nonLiveNoCopies.pages.map(\.isDrawable), [false, false])
    XCTAssertEqual(nonLiveNoCopies.canvasSwitch, .none)

    // Mixed manifest with a blank page, a non-live empty page, and a non-live archived copy:
    // preserves order and dimensions for all three while confirming the switch for the drawable copy.
    let mixed = ArtifactManifest.parse(
      #"{"canvases":[{"id":"/s1","w":400,"h":600,"blank":true},{"id":"/s2","w":420,"h":620,"live":false},{"id":"/s3","w":440,"h":640,"live":false,"imgs":["https://archive.example/s3.jpg"]}]}"#)
    XCTAssertEqual(mixed.pages.map(\.width), [400, 420, 440])
    XCTAssertEqual(mixed.pages.map(\.height), [600, 620, 640])
    XCTAssertEqual(mixed.pages.map(\.isDrawable), [false, false, true])
    XCTAssertEqual(mixed.canvasSwitch, .confirmed)
  }

  func testManifestSwitchRecoveryPreservesToggleAcrossUnreadAndMalformedRetries() {
    let validJSON = #"{"canvases":[{"id":"https://h/i1","w":400,"h":600,"l":"p. 1"}]}"#

    // 1. `null` -> valid recovery keeps toggle suspended and then confirms.
    var nullRecovery = ArtifactManifestSwitchState()
    XCTAssertEqual(
      nullRecovery.apply(ArtifactManifest.parse("null")),
      .retryAutomatically(hasError: false))
    XCTAssertTrue(nullRecovery.hasToggleReference)
    XCTAssertEqual(nullRecovery.toggle, .suspended)
    XCTAssertEqual(
      nullRecovery.apply(ArtifactManifest.parse(validJSON)),
      .confirmed(pageCount: 1))
    XCTAssertTrue(nullRecovery.isConfirmed)

    // 2. Empty / whitespace -> valid recovery keeps toggle suspended and then confirms.
    for empty in ["", "   \n\t  "] {
      var whitespaceRecovery = ArtifactManifestSwitchState()
      XCTAssertEqual(
        whitespaceRecovery.apply(ArtifactManifest.parse(empty)),
        .retryAutomatically(hasError: false))
      XCTAssertTrue(whitespaceRecovery.hasToggleReference)
      XCTAssertEqual(whitespaceRecovery.toggle, .suspended)
      XCTAssertEqual(
        whitespaceRecovery.apply(ArtifactManifest.parse(validJSON)),
        .confirmed(pageCount: 1))
      XCTAssertTrue(whitespaceRecovery.isConfirmed)
    }

    // 3. Malformed response -> manual retry -> valid recovery keeps toggle suspended (not dropped).
    var malformedRecovery = ArtifactManifestSwitchState()
    XCTAssertEqual(
      malformedRecovery.apply(ArtifactManifest.parse("<html>500</html>")),
      .showManualRetryError(schemaError: true))
    XCTAssertFalse(malformedRecovery.manifestLoaded)
    XCTAssertFalse(malformedRecovery.manifestPending)
    XCTAssertTrue(malformedRecovery.hasToggleReference)
    XCTAssertEqual(malformedRecovery.toggle, .suspended)
    XCTAssertEqual(
      malformedRecovery.apply(ArtifactManifest.parse(validJSON)),
      .confirmed(pageCount: 1))
    XCTAssertTrue(malformedRecovery.isConfirmed)

    // 4. Settled blank-only manifest without error drops the toggle for good.
    var settledNone = ArtifactManifestSwitchState()
    XCTAssertEqual(
      settledNone.apply(ArtifactManifest.parse(#"{"canvases":[{"id":"/scan","w":400,"h":600,"blank":true}]}"#)),
      .settledNoImages)
    XCTAssertFalse(settledNone.hasToggleReference)
    XCTAssertEqual(settledNone.toggle, .dropped)
  }

  func testTheServerDrawsTheSwitchUnconfirmed() throws {
    let node = ArtifactView(manifestURL: "/testaments/manifest?url=x", canvasSwitch: true) {
      div {}.data("service-id", "https://h/i1")
    } canvas: {
      div {}.data("service-id", "https://h/i1")
    }.build()
    let root = try XCTUnwrap(node as? DOM.Element)
    XCTAssertTrue(root.attributes.contains { $0.0 == "data-canvas-confirmed" && $0.1 == "false" })
    XCTAssertTrue(
      elements(in: node).contains { element in
        element.attributes.contains { $0.0 == "class" && $0.1.split(separator: " ").contains("artifact-canvas-toggle") }
      })
  }
}
