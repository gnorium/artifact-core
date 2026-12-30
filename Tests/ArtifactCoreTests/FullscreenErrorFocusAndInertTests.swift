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
