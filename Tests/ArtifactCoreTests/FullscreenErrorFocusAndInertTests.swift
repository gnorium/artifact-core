import DOMBuilder
import HTMLBuilder
import WebTypes
import XCTest

@testable import ArtifactCore

/// Unit tests covering fullscreen error hosting, comparison inertness, and focus styling:
/// - top-layer owned `.artifact-error-host` inside `.artifact-view`
/// - `inert` passive `.artifact-compare-frame` and `FrameInteractivity` gating
/// - unclipped dual-tone inset `.frame-viewport:focus-visible` with zero `box-shadow`
final class FullscreenErrorFocusAndInertTests: XCTestCase {
  func testTemporaryInertnessDoesNotDisableFrameGesturesPermanently() {
    let passive = FrameInteractivity.permanentlyPassive(requested: false, comparison: false)
    XCTAssertFalse(passive)
    XCTAssertNil(FrameInteractivity.viewportTabIndex(
      passive: passive, locked: false, active: true, inPassiveContainer: true))
    XCTAssertEqual(FrameInteractivity.viewportTabIndex(
      passive: passive, locked: false, active: true, inPassiveContainer: false), "0")
    XCTAssertFalse(FrameInteractivity.isInteractive(
      passive: passive, locked: false, active: false, inPassiveContainer: false))
    XCTAssertTrue(FrameInteractivity.permanentlyPassive(requested: false, comparison: true))
    XCTAssertTrue(FrameInteractivity.permanentlyPassive(requested: true, comparison: false))
  }

  func testFocusTrapFiltersEverySelectorBranch() {
    XCTAssertFalse(FrameInteractivity.canTab(disabled: true, hidden: false, tabIndex: "0"))
    XCTAssertFalse(FrameInteractivity.canTab(disabled: false, hidden: true, tabIndex: nil))
    XCTAssertFalse(FrameInteractivity.canTab(disabled: false, hidden: false, tabIndex: "-1"))
    XCTAssertFalse(FrameInteractivity.canTab(disabled: false, hidden: false, tabIndex: " -2 "))
    XCTAssertTrue(FrameInteractivity.canTab(disabled: false, hidden: false, tabIndex: nil))
    XCTAssertTrue(FrameInteractivity.canTab(disabled: false, hidden: false, tabIndex: "0"))
  }

  func testStaleAndDuplicateRefusalsCannotCreateFullscreenPlaceholders() {
    var transition = ArtifactFullscreenTransition()
    let old = transition.beginRequest()
    let latest = transition.beginRequest()
    XCTAssertFalse(transition.takeFallback(old, granted: false, fullscreen: false))
    XCTAssertTrue(transition.takeFallback(latest, granted: false, fullscreen: false))
    XCTAssertFalse(transition.takeFallback(latest, granted: false, fullscreen: false))
    let granted = transition.beginRequest()
    XCTAssertFalse(transition.takeFallback(granted, granted: false, fullscreen: true))
    let detached = transition.beginRequest()
    transition.invalidateRequest()
    XCTAssertFalse(transition.takeFallback(detached, granted: false, fullscreen: false))
  }

  func testFullscreenSettlementConsumesBothRegionsTogetherEvenWithoutAnimation() {
    var transition = ArtifactFullscreenTransition()
    transition.primary = ViewerZoom.Region(centerX: 0.2, centerY: 0.3, scale: 2, maxScale: 4)
    transition.comparison = ViewerZoom.Region(centerX: 0.7, centerY: 0.6, scale: 3, maxScale: 5)
    let regions = transition.takeRegions()
    XCTAssertEqual(regions.primary?.centerX, 0.2)
    XCTAssertEqual(regions.comparison?.scale, 3)
    XCTAssertNil(transition.primary)
    XCTAssertNil(transition.comparison)
  }

  func testFullscreenSettlementSyncsParseToPostClampFrameWhilePreservingParseGestures() {
    let region = ViewerZoom.Region(centerX: 0.35, centerY: 0.42, scale: 2.0, maxScale: 2.0)
    XCTAssertEqual(
      ArtifactFullscreenTransition.settlementSync(
        syncs: true, parsePanning: false, pendingParseMatch: false, frameRegion: region),
      .syncParseToFrame(region))
    XCTAssertEqual(
      ArtifactFullscreenTransition.settlementSync(
        syncs: true, parsePanning: true, pendingParseMatch: false, frameRegion: region),
      .preserveParseGesture)
    XCTAssertEqual(
      ArtifactFullscreenTransition.settlementSync(
        syncs: true, parsePanning: false, pendingParseMatch: true, frameRegion: region),
      .preserveParseGesture)
    XCTAssertEqual(
      ArtifactFullscreenTransition.settlementSync(
        syncs: false, parsePanning: false, pendingParseMatch: false, frameRegion: region),
      .none)
    XCTAssertEqual(
      ArtifactFullscreenTransition.settlementSync(
        syncs: true, parsePanning: false, pendingParseMatch: false, frameRegion: nil),
      .none)
  }

  func testFindHighlightsPayloadGatesProjectionToMatchingTeiPageNodeID() {
    let payload = ArtifactFindHighlightsPayload.parse("102|2:4 2:5,3:1|2:4 2:5")
    XCTAssertEqual(payload.pageNodeID, 102)
    XCTAssertEqual(payload.allGroups, [["2:4", "2:5"], ["3:1"]])
    XCTAssertEqual(payload.currentGroup, ["2:4", "2:5"])
    XCTAssertTrue(payload.appliesTo(activePageNodeID: 102))
    XCTAssertFalse(payload.appliesTo(activePageNodeID: 101))
    XCTAssertFalse(payload.appliesTo(activePageNodeID: -1))

    let passiveOnly = ArtifactFindHighlightsPayload.parse("102|2:4|")
    XCTAssertEqual(passiveOnly.pageNodeID, 102)
    XCTAssertEqual(passiveOnly.allGroups, [["2:4"]])
    XCTAssertEqual(passiveOnly.currentGroup, [])
    XCTAssertTrue(passiveOnly.appliesTo(activePageNodeID: 102))

    XCTAssertEqual(ArtifactFindHighlightsPayload.parse(""), .empty)
    XCTAssertEqual(ArtifactFindHighlightsPayload.parse("2:4|2:4"), .empty)
    XCTAssertEqual(ArtifactFindHighlightsPayload.parse("-1|2:4|2:4"), .empty)
  }

  private func elements(in node: DOM.Node) -> [DOM.Element] {
    guard let element = node as? DOM.Element else { return [] }
    return [element] + element.children.flatMap { elements(in: $0) }
  }

  private func classes(_ element: DOM.Element) -> [Substring] {
    element.attributes.first { $0.0 == "class" }.map { $0.1.split(separator: " ") } ?? []
  }

  private func attribute(_ name: String, of element: DOM.Element) -> String? {
    element.attributes.first { $0.0 == name }?.1
  }

  private func buildArtifact(compareSwitch: Bool = true) -> (node: DOM.Node, css: String) {
    var built: DOM.Node?
    let sheets = HTMLGlobalStyle.collecting {
      built = ArtifactView(
        manifestURL: "/testaments/manifest?url=x",
        rawSwitch: true,
        canvasSwitch: true,
        compareSwitch: compareSwitch
      ) {
        div { "Page" }.data("service-id", "https://h/i1")
      } canvas: {
        FrameView(serviceID: "https://h/i1", active: true)
      } compareParse: {
        div { "Before" }.data("service-id", "https://h/i1")
      }.build()
    }.currentStyleSheets()
    return (built!, sheets.map(\.css).joined(separator: "\n"))
  }

  // MARK: - Owned top-layer error host inside `.artifact-view`

  func testArtifactErrorHostIsOwnedInsideArtifactViewAndStyledAsDescendant() throws {
    let (node, css) = buildArtifact(compareSwitch: true)
    let root = try XCTUnwrap(node as? DOM.Element)
    XCTAssertTrue(classes(root).contains("artifact-view"))

    let directChildren = root.children.compactMap { $0 as? DOM.Element }
    let hostIndex = try XCTUnwrap(
      directChildren.firstIndex { classes($0).contains("artifact-error-host") },
      ".artifact-error-host must be a direct child inside .artifact-view")
    let footerIndex = try XCTUnwrap(
      directChildren.firstIndex { classes($0).contains("artifact-footer") })
    XCTAssertLessThan(hostIndex, footerIndex, ".artifact-error-host should sit inside .artifact-view before .artifact-footer")
    XCTAssertTrue(directChildren[hostIndex].children.isEmpty, ".artifact-error-host starts empty on SSR")

    let rules = css.components(separatedBy: "}")
    let hostRule = try XCTUnwrap(rules.first { $0.contains(".artifact-view .artifact-error-host {") })
    XCTAssertTrue(hostRule.contains("flex-shrink: 0"))
    let emptyRule = try XCTUnwrap(rules.first { $0.contains(".artifact-view .artifact-error-host:empty {") })
    XCTAssertTrue(emptyRule.contains("display: none"))
    let alertRule = try XCTUnwrap(rules.first { $0.contains(".artifact-view .artifact-error-alert {") })
    XCTAssertTrue(alertRule.contains("margin: 0"))
    XCTAssertFalse(css.contains("+ .artifact-error-alert"), "alert must never be styled as an external sibling")
  }

  // MARK: - Inert comparison slot & FrameInteractivity gating

  func testCompareFrameCarriesAriaHiddenAndInertAttributes() throws {
    let (node, _) = buildArtifact(compareSwitch: true)
    let compareFrame = try XCTUnwrap(
      elements(in: node).first { classes($0).contains("artifact-compare-frame") },
      "compareSwitch viewer must render .artifact-compare-frame")
    XCTAssertEqual(attribute("aria-hidden", of: compareFrame), "true")
    XCTAssertEqual(attribute("inert", of: compareFrame), "")
  }

  func testSSRFrameViewportDoesNotHardcodeTabIndex() throws {
    let node = FrameView(serviceID: "https://h/i1", active: true).build()
    let viewport = try XCTUnwrap(elements(in: node).first { classes($0).contains("frame-viewport") })
    XCTAssertNil(attribute("tabindex", of: viewport), "tabindex is managed centrally by FrameView.syncInteractivity()")
  }

  func testFrameInteractivityGrantsTabStopOnlyToActiveUnlockedPrimaryFrames() {
    for passive in [false, true] {
      for locked in [false, true] {
        for active in [false, true] {
          for inPassiveContainer in [false, true] {
            let expected = !passive && !locked && active && !inPassiveContainer
            XCTAssertEqual(
              FrameInteractivity.isInteractive(
                passive: passive, locked: locked, active: active, inPassiveContainer: inPassiveContainer),
              expected,
              "passive=\(passive) locked=\(locked) active=\(active) inPassiveContainer=\(inPassiveContainer)")
            XCTAssertEqual(
              FrameInteractivity.viewportTabIndex(
                passive: passive, locked: locked, active: active, inPassiveContainer: inPassiveContainer),
              expected ? "0" : nil,
              "tabindex mismatch for passive=\(passive) locked=\(locked) active=\(active) inPassiveContainer=\(inPassiveContainer)")
          }
        }
      }
    }
  }

  // MARK: - Unclipped dual-tone inset `.frame-viewport:focus-visible` with zero box-shadow

  func testFrameViewportFocusIndicatorIsInsetDualToneWithZeroBoxShadow() throws {
    let (_, artifactCSS) = buildArtifact(compareSwitch: true)
    let frameCSS = HTMLGlobalStyle.collecting {
      _ = FrameView(serviceID: "https://h/i1", active: true).build()
    }.currentStyleSheets().map(\.css).joined(separator: "\n")

    let rules = frameCSS.components(separatedBy: "}")
    let focusRule = try XCTUnwrap(
      rules.first { $0.contains(".frame-view .frame-viewport:focus-visible {") },
      "FrameView must emit an explicit .frame-viewport:focus-visible rule")
    XCTAssertTrue(focusRule.contains("outline: var(--border-width-thick) solid var(--border-color-blue-focus) !important"))
    XCTAssertTrue(focusRule.contains("outline-offset: -2px !important"))

    let afterRule = try XCTUnwrap(
      rules.first { $0.contains(".frame-view .frame-viewport:focus-visible::after {") },
      "FrameView must emit a contrasting ::after inner border for dual-tone visibility")
    XCTAssertTrue(afterRule.contains("content: \"\""))
    XCTAssertTrue(afterRule.contains("position: absolute"))
    XCTAssertTrue(afterRule.contains("inset: 2px"))
    XCTAssertTrue(afterRule.contains("border: var(--border-width-thick) solid var(--color-inverted)"))
    XCTAssertTrue(afterRule.contains("pointer-events: none"))
    XCTAssertTrue(afterRule.contains("z-index: 20"))

    XCTAssertFalse(frameCSS.contains("box-shadow"), "FrameView CSS must never use box-shadow")
    XCTAssertFalse(artifactCSS.contains("box-shadow"), "ArtifactView CSS must never use box-shadow")
  }
}
