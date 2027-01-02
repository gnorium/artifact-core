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
    XCTAssertFalse(FrameInteractivity.canTab(disabled: false, hidden: false, tabIndex: "0", visibility: "hidden"))
    XCTAssertFalse(FrameInteractivity.canTab(disabled: false, hidden: false, tabIndex: nil, visibility: "collapse"))
    XCTAssertTrue(FrameInteractivity.canTab(disabled: false, hidden: false, tabIndex: nil))
    XCTAssertTrue(FrameInteractivity.canTab(disabled: false, hidden: false, tabIndex: "0"))
    XCTAssertTrue(ArtifactTabFocus.isTabStop(tabIndex: nil, visibility: "visible"))
    XCTAssertTrue(ArtifactTabFocus.isTabStop(tabIndex: "0", visibility: "visible"))
    XCTAssertFalse(ArtifactTabFocus.isTabStop(tabIndex: "-1", visibility: "visible"))
    XCTAssertFalse(ArtifactTabFocus.isTabStop(tabIndex: "0", visibility: "hidden"))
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
    transition.primary = ViewerZoom.CapturedRegion(
      frameID: 1, gestureRevision: 3,
      region: ViewerZoom.Region(centerX: 0.2, centerY: 0.3, scale: 2, maxScale: 4))
    transition.comparison = ViewerZoom.CapturedRegion(
      frameID: 2, gestureRevision: 4,
      region: ViewerZoom.Region(centerX: 0.7, centerY: 0.6, scale: 3, maxScale: 5))
    let regions = transition.takeRegions()
    XCTAssertEqual(regions.primary?.region.centerX, 0.2)
    XCTAssertEqual(regions.comparison?.region.scale, 3)
    XCTAssertNil(transition.primary)
    XCTAssertNil(transition.comparison)
  }

  func testFullscreenSettlementDiscardsStaleCaptureAfterMidTransitionZoomPanAndReversal() throws {
    // 1. Entry at 2x fit -> user zooms back to fit before settlement -> settlement stays at fit.
    var surface = ViewerZoom.Surface()
    surface.frameWidth = 2000
    surface.frameHeight = 1600
    surface.lay(viewportWidth: 500, viewportHeight: 400, fit: 0.25)
    surface.zoom(to: 0.5, aboutX: 180, y: 120)
    let entryCapture = try XCTUnwrap(surface.captureRegion(frameID: 10))
    XCTAssertEqual(entryCapture.region.scale, 2.0, accuracy: 1e-9)

    // User explicitly zooms back to fit mid-animation.
    surface.zoom(to: 0.25, aboutX: 250, y: 200)
    XCTAssertTrue(surface.atFit)
    XCTAssertNil(surface.desiredScale)
    XCTAssertNotEqual(surface.gestureRevision, entryCapture.gestureRevision)

    // Fullscreen settles at 1000x800 (fit = 0.5): stale 2x capture is discarded; stays at fit.
    surface.refitPreservingCapture(entryCapture, frameID: 10, viewportWidth: 1000, viewportHeight: 800, fit: 0.5)
    XCTAssertTrue(surface.atFit)
    XCTAssertNil(surface.desiredScale)
    XCTAssertEqual(surface.zoom, 0.5, accuracy: 1e-9)

    // 2. Entry at 2x fit centered at (0.25, 0.25) -> user pans mid-transition -> settlement keeps new pan.
    surface.lay(viewportWidth: 500, viewportHeight: 400, fit: 0.25)
    surface.show(region: ViewerZoom.Region(centerX: 0.25, centerY: 0.25, scale: 2.0, maxScale: 4.0))
    let panEntryCapture = try XCTUnwrap(surface.captureRegion(frameID: 10))
    surface.pan(by: -500, -400)
    let pannedBeforeSettle = try XCTUnwrap(surface.region)
    XCTAssertGreaterThan(pannedBeforeSettle.centerX, 0.65)
    XCTAssertGreaterThan(pannedBeforeSettle.centerY, 0.65)
    surface.refitPreservingCapture(panEntryCapture, frameID: 10, viewportWidth: 1000, viewportHeight: 800, fit: 0.5)
    let settledPan = try XCTUnwrap(surface.region)
    XCTAssertEqual(settledPan.centerX, pannedBeforeSettle.centerX, accuracy: 1e-3)
    XCTAssertEqual(settledPan.centerY, pannedBeforeSettle.centerY, accuracy: 1e-3)

    // 3. Reversed transition (start entering -> gesture mid-entry -> reverse to exit -> gesture mid-exit).
    var transition = ArtifactFullscreenTransition()
    surface.lay(viewportWidth: 500, viewportHeight: 400, fit: 0.25)
    surface.show(region: ViewerZoom.Region(centerX: 0.25, centerY: 0.25, scale: 2.0, maxScale: 4.0))
    transition.primary = surface.captureRegion(frameID: 10)
    // User pans mid-entry; reversing via `refreshStale` replaces the stale entry capture with the live capture.
    surface.pan(by: -500, -400)
    let afterMidEntryPan = try XCTUnwrap(surface.captureRegion(frameID: 10))
    transition.refreshStale(primary: afterMidEntryPan, comparison: nil)
    XCTAssertEqual(transition.primary?.gestureRevision, afterMidEntryPan.gestureRevision)
    // User then zooms to fit mid-exit; exit settlement discards the now-stale capture and stays at fit.
    surface.zoom(to: 0.25, aboutX: 250, y: 200)
    let exitRegions = transition.takeRegions()
    surface.refitPreservingCapture(exitRegions.primary, frameID: 10, viewportWidth: 500, viewportHeight: 400, fit: 0.25)
    XCTAssertTrue(surface.atFit)
    XCTAssertNil(surface.desiredScale)
  }

  func testConcurrentSiblingFullscreenRefusalsInEitherOrderLeaveOneInteractiveOwnerAndCleanEscape() {
    let viewerA: Int32 = 10
    let viewerB: Int32 = 20

    // Test both refusal delivery orders: A refused first then B, and B refused first then A.
    for aRefusedFirst in [true, false] {
      var coordinator = ArtifactFullscreenCoordinator()
      var inert = FillsWindowInertTracker()
      var activeFallback: [Int32: Bool] = [viewerA: false, viewerB: false]
      var isInert: [Int32: Bool] = [viewerA: false, viewerB: false]

      func enterFallback(_ viewer: Int32) {
        if let previous = coordinator.admitFallback(for: viewer) {
          activeFallback[previous] = false
          for freed in inert.releaseViewer(previous) { isInert[freed] = false }
        }
        activeFallback[viewer] = true
        let sibling = viewer == viewerA ? viewerB : viewerA
        let action = inert.acquire(
          elementID: sibling, viewerID: viewer,
          alreadyInert: isInert[sibling] ?? false,
          hasFillsWindowMarker: isInert[sibling] ?? false)
        if action == .applyInert { isInert[sibling] = true }
      }

      let ticketA = coordinator.beginRequest(for: viewerA)
      let ticketB = coordinator.beginRequest(for: viewerB)

      if aRefusedFirst {
        if coordinator.takeFallback(ticketA, for: viewerA, granted: false, fullscreen: false) {
          enterFallback(viewerA)
        }
        if coordinator.takeFallback(ticketB, for: viewerB, granted: false, fullscreen: false) {
          enterFallback(viewerB)
        }
      } else {
        if coordinator.takeFallback(ticketB, for: viewerB, granted: false, fullscreen: false) {
          enterFallback(viewerB)
        }
        if coordinator.takeFallback(ticketA, for: viewerA, granted: false, fullscreen: false) {
          enterFallback(viewerA)
        }
      }

      // Exactly one active viewer (B), B is NOT inert (interactive focus target), A IS inert.
      XCTAssertEqual(coordinator.activeFallbackViewerID, viewerB)
      XCTAssertEqual(activeFallback[viewerA], false)
      XCTAssertEqual(activeFallback[viewerB], true)
      XCTAssertEqual(isInert[viewerB], false, "Active fullscreen owner must remain interactive")
      XCTAssertEqual(isInert[viewerA], true, "Background sibling must be inert while owner is active")

      // Escape exits B and removes all inert locks completely.
      coordinator.releaseFallback(for: viewerB)
      activeFallback[viewerB] = false
      for freed in inert.releaseViewer(viewerB) { isInert[freed] = false }
      XCTAssertNil(coordinator.activeFallbackViewerID)
      XCTAssertEqual(isInert[viewerA], false)
      XCTAssertEqual(isInert[viewerB], false)
      XCTAssertEqual(inert.activeOwnerCount(for: viewerA), 0)
      XCTAssertEqual(inert.activeOwnerCount(for: viewerB), 0)
    }

    // Sequential fallback takeover synchronously evicts the prior owner's inert locks before admitting the next viewer.
    var seqCoord = ArtifactFullscreenCoordinator()
    var seqInert = FillsWindowInertTracker()
    XCTAssertNil(seqCoord.admitFallback(for: viewerA))
    XCTAssertEqual(
      seqInert.acquire(elementID: viewerB, viewerID: viewerA, alreadyInert: false, hasFillsWindowMarker: false),
      .applyInert)
    let evicted = seqCoord.admitFallback(for: viewerB)
    XCTAssertEqual(evicted, viewerA)
    XCTAssertEqual(seqInert.releaseViewer(viewerA), [viewerB])
    XCTAssertEqual(seqInert.activeOwnerCount(for: viewerB), 0)
    XCTAssertEqual(
      seqInert.acquire(elementID: viewerA, viewerID: viewerB, alreadyInert: false, hasFillsWindowMarker: false),
      .applyInert)
    XCTAssertEqual(seqCoord.didEnterNativeFullscreen(for: viewerA), viewerB)
    XCTAssertEqual(seqInert.releaseViewer(viewerB), [viewerA])
    XCTAssertNil(seqCoord.activeFallbackViewerID)
  }

  func testExternalModalBlocksAllReaderKeyboardCommandsInBothFullscreenModes() {
    let modes: [(fillsWindow: Bool, isRootFullscreen: Bool)] = [
      (false, false),
      (true, false),
      (false, true),
    ]
    for mode in modes {
      for key in ["ArrowLeft", "ArrowRight", "Tab", "Escape"] {
        XCTAssertEqual(
          ArtifactPageInput.readerKeyAction(
            key: key,
            metaKey: false, ctrlKey: false, altKey: false, shiftKey: false,
            fillsWindow: mode.fillsWindow,
            isRootFullscreen: mode.isRootFullscreen,
            hasExternalModal: true,
            documentHasOtherFullscreen: false,
            otherViewerFillsWindow: false,
            inEditableControl: false,
            targetIsPane: false,
            targetInsidePane: false,
            targetIsInteractiveInPane: false,
            hasExpandedSelectionInPane: false),
          .none,
          "External modal must block \(key) in mode fillsWindow=\(mode.fillsWindow) nativeFS=\(mode.isRootFullscreen)")
      }
    }

    // Without an external modal, fillsWindow handles Escape, Tab, and Arrow keys cleanly.
    XCTAssertEqual(
      ArtifactPageInput.readerKeyAction(
        key: "Escape",
        metaKey: false, ctrlKey: false, altKey: false, shiftKey: false,
        fillsWindow: true, isRootFullscreen: false, hasExternalModal: false,
        documentHasOtherFullscreen: false, otherViewerFillsWindow: false,
        inEditableControl: false, targetIsPane: false, targetInsidePane: false,
        targetIsInteractiveInPane: false, hasExpandedSelectionInPane: false),
      .exitFillsWindow)
    XCTAssertEqual(
      ArtifactPageInput.readerKeyAction(
        key: "Tab",
        metaKey: false, ctrlKey: false, altKey: false, shiftKey: false,
        fillsWindow: true, isRootFullscreen: false, hasExternalModal: false,
        documentHasOtherFullscreen: false, otherViewerFillsWindow: false,
        inEditableControl: false, targetIsPane: false, targetInsidePane: false,
        targetIsInteractiveInPane: false, hasExpandedSelectionInPane: false),
      .trapFillsWindowTab)
    XCTAssertEqual(
      ArtifactPageInput.readerKeyAction(
        key: "ArrowRight",
        metaKey: false, ctrlKey: false, altKey: false, shiftKey: false,
        fillsWindow: true, isRootFullscreen: false, hasExternalModal: false,
        documentHasOtherFullscreen: false, otherViewerFillsWindow: false,
        inEditableControl: false, targetIsPane: false, targetInsidePane: false,
        targetIsInteractiveInPane: false, hasExpandedSelectionInPane: false),
      .turnPage(delta: 1))
    XCTAssertEqual(
      ArtifactPageInput.readerKeyAction(
        key: "ArrowLeft",
        metaKey: false, ctrlKey: false, altKey: false, shiftKey: false,
        fillsWindow: false, isRootFullscreen: true, hasExternalModal: false,
        documentHasOtherFullscreen: false, otherViewerFillsWindow: false,
        inEditableControl: false, targetIsPane: false, targetInsidePane: false,
        targetIsInteractiveInPane: false, hasExpandedSelectionInPane: false),
      .turnPage(delta: -1))
  }

  func testFindHighlightStateInvalidatesWhenOriginatingLayerChangesAcrossTranslationOrReplacement() {
    var state = ArtifactFindHighlightState()
    state.apply(detail: "102|2:4 2:5,3:1|2:4 2:5", activeLayerName: "rendering", activeLayerNodeID: 500)
    XCTAssertTrue(state.appliesTo(activePageNodeID: 102, activeLayerName: "rendering", activeLayerNodeID: 500))

    // Switching to translated rendering on the same `.tei-page` (102) rejects and invalidates the source find payload.
    XCTAssertFalse(state.appliesTo(activePageNodeID: 102, activeLayerName: "translated-rendering", activeLayerNodeID: 501))
    state.invalidateIfLayerChanged(activeLayerName: "translated-rendering", activeLayerNodeID: 501)
    XCTAssertEqual(state.payload, .empty)
    XCTAssertFalse(state.appliesTo(activePageNodeID: 102, activeLayerName: "rendering", activeLayerNodeID: 500))

    // Replacing the rendering DOM node in place (same page 102 and layer name, new node ID 502) also invalidates.
    state.apply(detail: "102|1:1|1:1", activeLayerName: "rendering", activeLayerNodeID: 500)
    XCTAssertFalse(state.appliesTo(activePageNodeID: 102, activeLayerName: "rendering", activeLayerNodeID: 502))
    state.invalidateIfLayerChanged(activeLayerName: "rendering", activeLayerNodeID: 502)
    XCTAssertEqual(state.payload, .empty)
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

  // MARK: - Fallback fullscreen inert-ownership transfer for reparented sheets

  func testFillsWindowInertTrackerSuspendsAndRestoresSheetWithoutDisturbingExternalOrPeerLocks() {
    var tracker = FillsWindowInertTracker()
    let glossWrapper: Int32 = 100
    let externalSibling: Int32 = 200
    let viewer1: Int32 = 10
    let viewer2: Int32 = 20

    // 1. Viewer 1 enters fallback fullscreen and acquires inert on the gloss wrapper.
    XCTAssertEqual(
      tracker.acquire(
        elementID: glossWrapper, viewerID: viewer1, alreadyInert: false, hasFillsWindowMarker: false),
      .applyInert)
    XCTAssertEqual(tracker.activeOwnerCount(for: glossWrapper), 1)
    XCTAssertEqual(tracker.suspendedOwnerCount(for: glossWrapper), 0)

    // Externally inert siblings (no fills-window marker) are never claimed or unmarked.
    XCTAssertEqual(
      tracker.acquire(
        elementID: externalSibling, viewerID: viewer1, alreadyInert: true, hasFillsWindowMarker: false),
      .skipExternal)
    XCTAssertEqual(
      tracker.reconcile(
        elementID: externalSibling, activeViewerIDs: [viewer1], hasInert: true, hasFillsWindowMarker: false),
      .noop)

    // 2. Opening a gloss inside viewer 1 suspends viewer 1's lock and lifts inert.
    XCTAssertEqual(
      tracker.reconcile(
        elementID: glossWrapper, activeViewerIDs: [viewer1], hasInert: true, hasFillsWindowMarker: true),
      .removeInert)
    XCTAssertEqual(tracker.activeOwnerCount(for: glossWrapper), 0)
    XCTAssertEqual(tracker.suspendedOwnerCount(for: glossWrapper), 1)

    // 3. Closing the gloss while viewer 1 is still active restores fullscreen-owned inert.
    XCTAssertEqual(
      tracker.reconcile(
        elementID: glossWrapper, activeViewerIDs: [], hasInert: false, hasFillsWindowMarker: false),
      .applyInert)
    XCTAssertEqual(tracker.activeOwnerCount(for: glossWrapper), 1)
    XCTAssertEqual(tracker.suspendedOwnerCount(for: glossWrapper), 0)

    // 4. If viewer 1 exits fullscreen while the gloss is open, closing the gloss later does not re-apply inert.
    XCTAssertEqual(
      tracker.reconcile(
        elementID: glossWrapper, activeViewerIDs: [viewer1], hasInert: true, hasFillsWindowMarker: true),
      .removeInert)
    XCTAssertEqual(tracker.releaseViewer(viewer1), [])
    XCTAssertEqual(tracker.activeOwnerCount(for: glossWrapper), 0)
    XCTAssertEqual(tracker.suspendedOwnerCount(for: glossWrapper), 0)
    XCTAssertEqual(
      tracker.reconcile(
        elementID: glossWrapper, activeViewerIDs: [], hasInert: false, hasFillsWindowMarker: false),
      .noop)

    // 5. Two independent fills-window viewers preserve ref-counted ownership accurately.
    XCTAssertEqual(
      tracker.acquire(
        elementID: glossWrapper, viewerID: viewer1, alreadyInert: false, hasFillsWindowMarker: false),
      .applyInert)
    XCTAssertEqual(
      tracker.acquire(
        elementID: glossWrapper, viewerID: viewer2, alreadyInert: true, hasFillsWindowMarker: true),
      .incrementExisting)
    XCTAssertEqual(tracker.activeOwnerCount(for: glossWrapper), 2)

    // Suspending only viewer 1 leaves viewer 2's lock intact (keeps inert).
    XCTAssertEqual(
      tracker.reconcile(
        elementID: glossWrapper, activeViewerIDs: [viewer1], hasInert: true, hasFillsWindowMarker: true),
      .noop)
    XCTAssertEqual(tracker.activeOwnerCount(for: glossWrapper), 1)
    XCTAssertEqual(tracker.suspendedOwnerCount(for: glossWrapper), 1)

    // Suspending both enclosing viewers lifts inert.
    XCTAssertEqual(
      tracker.reconcile(
        elementID: glossWrapper, activeViewerIDs: [viewer1, viewer2], hasInert: true, hasFillsWindowMarker: true),
      .removeInert)
    XCTAssertEqual(tracker.activeOwnerCount(for: glossWrapper), 0)
    XCTAssertEqual(tracker.suspendedOwnerCount(for: glossWrapper), 2)

    // Viewer 1 exits while gloss is open; closing gloss restores inert only for still-active viewer 2.
    XCTAssertEqual(tracker.releaseViewer(viewer1), [])
    XCTAssertEqual(
      tracker.reconcile(
        elementID: glossWrapper, activeViewerIDs: [], hasInert: false, hasFillsWindowMarker: false),
      .applyInert)
    XCTAssertEqual(tracker.activeOwnerCount(for: glossWrapper), 1)
    XCTAssertEqual(tracker.releaseViewer(viewer2), [glossWrapper])
    XCTAssertEqual(tracker.activeOwnerCount(for: glossWrapper), 0)
  }
}
