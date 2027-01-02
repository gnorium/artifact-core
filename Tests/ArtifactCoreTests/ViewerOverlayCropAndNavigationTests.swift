import XCTest

@testable import ArtifactCore

/// Unit tests covering drawn-service pane identity, restored interactive crops,
/// zoomed Parse-over-Parse overlay transforms, vertical writing-mode diff pairing,
/// multi-host deferred health scheduling, region edit abort snapshots, and
/// page-turn arrow key filtering.
final class ViewerOverlayCropAndNavigationTests: XCTestCase {

  // MARK: - Drawn service ID resolution (`parseFollowsFrame`)

  func testDrawnServiceIDPrefersPreservedDrawnAttributeOverMutatedServiceAttribute() {
    // Original SSR pane before `parseFollowsFrame` mutates `data-service-id`.
    XCTAssertEqual(
      ArtifactPaneMatcher.drawnServiceID(drawnAttribute: nil, serviceAttribute: "https://iiif.example/p1"),
      "https://iiif.example/p1"
    )
    // After `parseFollowsFrame` sets `data-drawn-service-id` and updates `data-service-id`
    // (or even if `data-service-id` were empty), readers recover the drawn service ID.
    XCTAssertEqual(
      ArtifactPaneMatcher.drawnServiceID(
        drawnAttribute: "https://iiif.example/p1",
        serviceAttribute: "https://iiif.example/p2"
      ),
      "https://iiif.example/p1"
    )
    XCTAssertEqual(
      ArtifactPaneMatcher.drawnServiceID(drawnAttribute: "https://iiif.example/p1", serviceAttribute: ""),
      "https://iiif.example/p1"
    )
    // Preserves explicit empty drawn service ID when the pane was drawn without one.
    XCTAssertEqual(
      ArtifactPaneMatcher.drawnServiceID(drawnAttribute: "", serviceAttribute: "https://iiif.example/p2"),
      ""
    )
    XCTAssertEqual(
      ArtifactPaneMatcher.drawnServiceID(drawnAttribute: nil, serviceAttribute: nil),
      ""
    )
  }

  // MARK: - Restored interactive crop state

  func testSetCommittedPopulatesInteractiveCropStateForDragClearAndKeyboard() {
    var state = CropInteractionState()

    // Invalid bounds or degenerate frame dimensions are rejected cleanly.
    XCTAssertFalse(
      state.setCommitted(normalizedX: -1, y: 0, width: 100, height: 100, frameWidth: 2000, frameHeight: 1000))
    XCTAssertFalse(
      state.setCommitted(normalizedX: 900, y: 0, width: 101, height: 100, frameWidth: 2000, frameHeight: 1000))
    XCTAssertFalse(
      state.setCommitted(normalizedX: 100, y: 100, width: 200, height: 200, frameWidth: 0, frameHeight: 1000))
    XCTAssertFalse(state.hasCommittedCrop)
    XCTAssertEqual(state.box, .zero)

    // Valid normalized 0-1000 coordinates populate image pixels and mark committed.
    XCTAssertTrue(
      state.setCommitted(normalizedX: 100, y: 200, width: 300, height: 400, frameWidth: 2000, frameHeight: 1000))
    let expected = CropInteractionState.Rect(x: 200, y: 200, width: 600, height: 400)
    XCTAssertEqual(state.box, expected)
    XCTAssertTrue(state.hasCommittedCrop)
    XCTAssertFalse(state.isDragging)

    // Keyboard resize operates directly on the restored committed box.
    state.resizeByKey(dx: 20, dy: -10, minStepX: 20, minStepY: 10, frameWidth: 2000, frameHeight: 1000)
    let resized = CropInteractionState.Rect(x: 200, y: 200, width: 620, height: 390)
    XCTAssertEqual(state.box, resized)

    // Aborting a drag (window blur) restores the restored crop rather than clearing it.
    state.beginDrag(kind: .move, startX: 300, startY: 300, anchorX: 200, anchorY: 200)
    state.updateDrag(pointX: 500, pointY: 450, frameWidth: 2000, frameHeight: 1000)
    XCTAssertEqual(state.abortDrag(), .restored(resized))
    XCTAssertEqual(state.box, resized)
    XCTAssertTrue(state.hasCommittedCrop)

    // Single click outside the restored crop emits a clear event to the host.
    state.beginDrag(kind: .draw, startX: 1500, startY: 800, anchorX: 1500, anchorY: 800)
    XCTAssertEqual(state.finishDrag(zoom: 1.0), .clear(emitClear: true))
    XCTAssertEqual(state.box, .zero)
    XCTAssertFalse(state.hasCommittedCrop)
  }

  // MARK: - Region edit drag abort snapshot

  func testRegionEditDragSnapshotPreservesCropAndRegionGeometry() {
    let crop = CropInteractionState.Rect(x: 120, y: 240, width: 360, height: 180)
    let region = CropInteractionState.Rect(x: 100, y: 200, width: 300, height: 150)
    let snapshot = RegionEditDragSnapshot(crop: crop, region: region)
    XCTAssertEqual(snapshot.crop, crop)
    XCTAssertEqual(snapshot.region, region)
  }

  // MARK: - Zoom-compensated typed Parse-over-Parse overlay transforms

  func testOverlayTranslateCompensatesForElementZoomAndScreenScale() {
    // At zoom 2.0 on a 1.0 screen scale, a +100 screen-px shift needs translate3d(50px, ...)
    // because CSS `zoom: 2` multiplies `transform: translate*` lengths by 2.
    let initial = ArtifactComparison.overlayTranslateOffset(
      deltaScreenX: 100, deltaScreenY: -60,
      screenScaleX: 1.0, screenScaleY: 1.0,
      elementZoom: 2.0
    )
    XCTAssertEqual(initial.x, 50.0, accuracy: 1e-9)
    XCTAssertEqual(initial.y, -30.0, accuracy: 1e-9)

    // Scrolling the proposed pane by (+40, +20) CSS px shifts a zoom=2 target by (-20, -10)
    // pre-zoom translate px so its rendered visual shift is (-40, -20) CSS px.
    let scrolled = ArtifactComparison.overlayScrollTranslate(
      originX: initial.x, originY: initial.y,
      scrollDeltaX: 40, scrollDeltaY: 20,
      elementZoom: 2.0
    )
    XCTAssertEqual(scrolled.x, 30.0, accuracy: 1e-9)
    XCTAssertEqual(scrolled.y, -40.0, accuracy: 1e-9)
    XCTAssertEqual((scrolled.x - initial.x) * 2.0, -40.0, accuracy: 1e-9)
    XCTAssertEqual((scrolled.y - initial.y) * 2.0, -20.0, accuracy: 1e-9)

    // Non-1.0 zoom < 1.0 with non-1.0 screenScale also compensates cleanly.
    let zoomedOut = ArtifactComparison.overlayTranslateOffset(
      deltaScreenX: 30, deltaScreenY: 45,
      screenScaleX: 1.5, screenScaleY: 1.5,
      elementZoom: 0.5
    )
    XCTAssertEqual(zoomedOut.x, 40.0, accuracy: 1e-9)
    XCTAssertEqual(zoomedOut.y, 60.0, accuracy: 1e-9)

    // Non-zoomed scaleBox (elementZoom == 1.0) applies 1:1 scroll delta.
    let unzoomed = ArtifactComparison.overlayScrollTranslate(
      originX: 10, originY: -5,
      scrollDeltaX: 25, scrollDeltaY: 15,
      elementZoom: 1.0
    )
    XCTAssertEqual(unzoomed.x, -15.0, accuracy: 1e-9)
    XCTAssertEqual(unzoomed.y, -20.0, accuracy: 1e-9)

    // Non-positive or non-finite zoom safely falls back to 1.0.
    let safeFallback = ArtifactComparison.overlayScrollTranslate(
      originX: 10, originY: 20,
      scrollDeltaX: 4, scrollDeltaY: 6,
      elementZoom: 0
    )
    XCTAssertEqual(safeFallback.x, 6.0, accuracy: 1e-9)
    XCTAssertEqual(safeFallback.y, 14.0, accuracy: 1e-9)
  }

  // MARK: - Vertical writing-mode (`vertical-rl` / `vertical-lr`) Parse-over-Parse diff pairing

  func testVerticalRLDiffPairingUsesLogicalColumnXEvenWithoutBaseline() throws {
    // Three right-to-left vertical columns with identical physical top/bottom (100...400)
    // and nil baselines: col0 at X=300..320, col1 at X=200..220, col2 at X=100..120.
    // Proposed drops col1, keeping col0 and col2.
    let prev = [
      StructureRow(left: 300, top: 100, right: 320, bottom: 400, em: 16, baseline: nil),
      StructureRow(left: 200, top: 100, right: 220, bottom: 400, em: 16, baseline: nil),
      StructureRow(left: 100, top: 100, right: 120, bottom: 400, em: 16, baseline: nil),
    ]
    let prop = [
      StructureRow(left: 300, top: 100, right: 320, bottom: 400, em: 16, baseline: nil),
      StructureRow(left: 100, top: 100, right: 120, bottom: 400, em: 16, baseline: nil),
    ]

    let matches = try XCTUnwrap(
      ArtifactComparison.pairRows(edition: prop, scan: prev, leading: 24, axis: .verticalRL)
    )
    var pairs: [(Int, Int)] = []
    var missing: [Int] = []
    var extra: [Int] = []
    for match in matches {
      switch match {
      case .pair(let e, let s, _): pairs.append((e, s))
      case .missing(let s): missing.append(s)
      case .extra(let e): extra.append(e)
      }
    }
    XCTAssertEqual(pairs.count, 2)
    XCTAssertEqual(pairs[0].0, 0)
    XCTAssertEqual(pairs[0].1, 0)
    XCTAssertEqual(pairs[1].0, 1)
    XCTAssertEqual(pairs[1].1, 2)
    XCTAssertEqual(missing, [1], "Middle vertical-rl column must be marked missing instead of pairing unrelated columns")
    XCTAssertTrue(extra.isEmpty)
  }

  func testVerticalLRDiffPairingUsesLogicalColumnXEvenWithoutBaseline() throws {
    // Three left-to-right vertical columns with identical physical top/bottom (100...400)
    // and nil baselines: col0 at X=100..120, col1 at X=200..220, col2 at X=300..320.
    // Proposed inserts a column at X=200..220.
    let prev = [
      StructureRow(left: 100, top: 100, right: 120, bottom: 400, em: 16, baseline: nil),
      StructureRow(left: 300, top: 100, right: 320, bottom: 400, em: 16, baseline: nil),
    ]
    let prop = [
      StructureRow(left: 100, top: 100, right: 120, bottom: 400, em: 16, baseline: nil),
      StructureRow(left: 200, top: 100, right: 220, bottom: 400, em: 16, baseline: nil),
      StructureRow(left: 300, top: 100, right: 320, bottom: 400, em: 16, baseline: nil),
    ]

    let matches = try XCTUnwrap(
      ArtifactComparison.pairRows(edition: prop, scan: prev, leading: 24, axis: .verticalLR)
    )
    var pairs: [(Int, Int)] = []
    var extra: [Int] = []
    for match in matches {
      switch match {
      case .pair(let e, let s, _): pairs.append((e, s))
      case .extra(let e): extra.append(e)
      case .missing: XCTFail("Unexpected missing column")
      }
    }
    XCTAssertEqual(pairs.count, 2)
    XCTAssertEqual(pairs[0].0, 0)
    XCTAssertEqual(pairs[0].1, 0)
    XCTAssertEqual(pairs[1].0, 2)
    XCTAssertEqual(pairs[1].1, 1)
    XCTAssertEqual(extra, [1])
  }

  // MARK: - Multi-host deferred archived-copy scheduling

  func testSoonestChangeAcrossPrimaryAndDeferredHostsPreventsStarvation() {
    let probingPrimary = HostHealth(name: "probing.example")
    // Open breaker on probingPrimary (coolDown 5000ms), then start an active probe
    // after cooldown expires so `probingPrimary.gate(.whole)` is `.closed` AND
    // `probingPrimary.nextChange(now:)` is `nil`.
    for _ in 0..<5 {
      probingPrimary.began(.whole, probe: false)
      _ = probingPrimary.finished(.whole, outcome: .failed(after: 5_000), probe: false, now: 1_000)
    }
    XCTAssertEqual(probingPrimary.gate(.whole, now: 6_000), .probe)
    probingPrimary.began(.whole, probe: true)
    XCTAssertEqual(probingPrimary.gate(.whole, now: 6_000), .closed)
    XCTAssertNil(probingPrimary.nextChange(now: 6_000))

    // Second observed host `hostA` is cooling down until t = 8_000.
    let hostA = HostHealth(name: "fast-recover.example")
    for _ in 0..<5 {
      hostA.began(.whole, probe: false)
      _ = hostA.finished(.whole, outcome: .failed(after: 2_000), probe: false, now: 6_000)
    }
    XCTAssertEqual(hostA.gate(.whole, now: 6_000), .closed)
    XCTAssertEqual(hostA.nextChange(now: 6_000), 8_000)

    // Third observed host `hostB` has a much longer cooldown until t = 36_000.
    let hostB = HostHealth(name: "slow-recover.example")
    for _ in 0..<5 {
      hostB.began(.whole, probe: false)
      _ = hostB.finished(.whole, outcome: .failed(after: 30_000), probe: false, now: 6_000)
    }
    XCTAssertEqual(hostB.nextChange(now: 6_000), 36_000)

    // Even when primary is probing (`nextChange == nil`), `soonestChange` returns hostA's 8_000.
    XCTAssertEqual(
      HostHealth.soonestChange(primary: probingPrimary, additional: [hostB, hostA], now: 6_000),
      8_000
    )

    // Even when primary has a slower cooldown (`hostB` = 36_000), `soonestChange` picks `hostA` (8_000).
    XCTAssertEqual(
      HostHealth.soonestChange(primary: hostB, additional: [hostA], now: 6_000),
      8_000
    )

    // Verify ArchiveCopyQueue wakes and switches to hostA when the scheduled timer fires at t = 8_000.
    let hosts: [String: HostHealth] = [
      "https://probing.example/img.jpg": probingPrimary,
      "https://fast-recover.example/img.jpg": hostA,
      "https://slow-recover.example/img.jpg": hostB,
    ]
    var queue = ArchiveCopyQueue([
      "https://fast-recover.example/img.jpg",
      "https://probing.example/img.jpg",
      "https://slow-recover.example/img.jpg",
    ])
    let selected = queue.next(
      now: 6_000,
      gate: { url, t in hosts[url]!.gate(.whole, now: t) },
      nextChange: { url, t in hosts[url]!.nextChange(now: t) }
    )
    guard case .deferred(let chosen, let observed) = selected else {
      return XCTFail("Expected .deferred when all hosts are closed, got \(selected)")
    }
    XCTAssertEqual(chosen, "https://probing.example/img.jpg")
    let additionalHosts = observed.filter { $0 != chosen }.map { hosts[$0]! }
    let wakeAt = HostHealth.soonestChange(primary: hosts[chosen], additional: additionalHosts, now: 6_000)
    XCTAssertEqual(wakeAt, 8_000)

    // At wakeAt (8_000), probingPrimary is still closed, but hostA is now eligible to probe.
    XCTAssertEqual(hosts[chosen]!.gate(.whole, now: 8_000), .closed)
    XCTAssertTrue(
      queue.hasEligibleDeferred(now: 8_000, gate: { url, t in hosts[url]!.gate(.whole, now: t) })
    )
    queue.requeue(chosen)
    let recovered = queue.next(
      now: 8_000,
      gate: { url, t in hosts[url]!.gate(.whole, now: t) },
      nextChange: { url, t in hosts[url]!.nextChange(now: t) }
    )
    XCTAssertEqual(recovered, .immediate("https://fast-recover.example/img.jpg"))
  }

  // MARK: - Page-turn arrow key filtering (`Shift+Arrow`, selections, focused pane descendants)

  func testPageTurnKeyRejectsShiftSelectionFocusedDescendantsAndExpandedSelection() {
    // Plain ArrowLeft/ArrowRight with neutral focus is accepted.
    XCTAssertTrue(
      ArtifactPageInput.shouldHandlePageTurnKey(
        key: "ArrowLeft", metaKey: false, ctrlKey: false, altKey: false, shiftKey: false,
        inEditableControl: false, targetIsPane: false, targetInsidePane: false,
        targetIsInteractiveInPane: false, hasExpandedSelectionInPane: false
      )
    )
    XCTAssertTrue(
      ArtifactPageInput.shouldHandlePageTurnKey(
        key: "ArrowRight", metaKey: false, ctrlKey: false, altKey: false, shiftKey: false,
        inEditableControl: false, targetIsPane: false, targetInsidePane: false,
        targetIsInteractiveInPane: false, hasExpandedSelectionInPane: false
      )
    )

    // Shift+Arrow selection extension must never turn the page.
    XCTAssertFalse(
      ArtifactPageInput.shouldHandlePageTurnKey(
        key: "ArrowLeft", metaKey: false, ctrlKey: false, altKey: false, shiftKey: true,
        inEditableControl: false, targetIsPane: false, targetInsidePane: false,
        targetIsInteractiveInPane: false, hasExpandedSelectionInPane: false
      )
    )
    XCTAssertFalse(
      ArtifactPageInput.shouldHandlePageTurnKey(
        key: "ArrowRight", metaKey: false, ctrlKey: false, altKey: false, shiftKey: true,
        inEditableControl: false, targetIsPane: false, targetInsidePane: false,
        targetIsInteractiveInPane: false, hasExpandedSelectionInPane: false
      )
    )

    // Focused interactive or read-only code descendant inside `.artifact-markup` /
    // `.artifact-compare-parse` (e.g. `.tei-word[role="button"]`, `.code-code`) must not turn pages.
    XCTAssertFalse(
      ArtifactPageInput.shouldHandlePageTurnKey(
        key: "ArrowRight", metaKey: false, ctrlKey: false, altKey: false, shiftKey: false,
        inEditableControl: false, targetIsPane: false, targetInsidePane: true,
        targetIsInteractiveInPane: true, hasExpandedSelectionInPane: false
      )
    )

    // Active non-collapsed text selection inside a parse/compare pane must not turn pages
    // even when keydown targets `document.body`.
    XCTAssertFalse(
      ArtifactPageInput.shouldHandlePageTurnKey(
        key: "ArrowLeft", metaKey: false, ctrlKey: false, altKey: false, shiftKey: false,
        inEditableControl: false, targetIsPane: false, targetInsidePane: false,
        targetIsInteractiveInPane: false, hasExpandedSelectionInPane: true
      )
    )

    // Pane-self focus, editable controls, Meta/Ctrl/Alt modifiers, and non-horizontal arrows are rejected.
    XCTAssertFalse(
      ArtifactPageInput.shouldHandlePageTurnKey(
        key: "ArrowLeft", metaKey: false, ctrlKey: false, altKey: false, shiftKey: false,
        inEditableControl: false, targetIsPane: true, targetInsidePane: true,
        targetIsInteractiveInPane: false, hasExpandedSelectionInPane: false
      )
    )
    XCTAssertFalse(
      ArtifactPageInput.shouldHandlePageTurnKey(
        key: "ArrowLeft", metaKey: false, ctrlKey: false, altKey: false, shiftKey: false,
        inEditableControl: true, targetIsPane: false, targetInsidePane: true,
        targetIsInteractiveInPane: true, hasExpandedSelectionInPane: false
      )
    )
    XCTAssertFalse(
      ArtifactPageInput.shouldHandlePageTurnKey(
        key: "ArrowUp", metaKey: false, ctrlKey: false, altKey: false, shiftKey: false,
        inEditableControl: false, targetIsPane: false, targetInsidePane: false,
        targetIsInteractiveInPane: false, hasExpandedSelectionInPane: false
      )
    )
  }

  // MARK: - Deep-link repeated service resolution, manifest recovery & pager queueing

  func testInitialDeepLinkResolvesMatchingOccurrenceOfRepeatedImageService() throws {
    let services = ["https://iiif.example/A", "https://iiif.example/B", "https://iiif.example/A"]

    // Deep link to canvas index 2 with repeated service A must open index 2, not index 0.
    var nav = ArtifactNavigationState(
      startService: "https://iiif.example/A", startOccurrence: nil, startCanvas: 2, savedIndex: 0)
    let opened = try XCTUnwrap(
      nav.resolveOpen(in: services, authoritative: true, manifestSettled: true, parseFollowsFrame: false))
    XCTAssertEqual(opened.index, 2)
    XCTAssertTrue(opened.persist)

    // When the manifest reorders so index 2 no longer holds service A, fall back to service lookup.
    var reordered = ArtifactNavigationState(
      startService: "https://iiif.example/A", startOccurrence: nil, startCanvas: 2, savedIndex: 0)
    let shifted = try XCTUnwrap(
      reordered.resolveOpen(
        in: ["https://iiif.example/B", "https://iiif.example/A", "https://iiif.example/C"],
        authoritative: true, manifestSettled: true, parseFollowsFrame: false))
    XCTAssertEqual(shifted.index, 1)

    // When no start service or canvas is provided, fall back to the saved index clamped to bounds.
    var fromSaved = ArtifactNavigationState(savedIndex: 1)
    let restored = try XCTUnwrap(
      fromSaved.resolveOpen(in: services, authoritative: true, manifestSettled: true, parseFollowsFrame: false))
    XCTAssertEqual(restored.index, 1)
  }

  func testTransientManifestFailurePreservesRequestedTargetAndSavedPositionForMarkupFollowsCanvas() throws {
    // Typed quote on frame 8 (index 7) with markupFollowsCanvas = true.
    var nav = ArtifactNavigationState(startService: "", startCanvas: 7, savedIndex: 2)

    // Even if a provisional 1-pane fallback opens during failure, it must not persist or consume the target.
    let provisional = try XCTUnwrap(
      nav.resolveOpen(in: [""], authoritative: false, manifestSettled: false, parseFollowsFrame: true))
    XCTAssertEqual(provisional.index, 0)
    XCTAssertFalse(provisional.persist)
    XCTAssertEqual(nav.authority, .provisional)

    // Recovering from provisional state must not capture fallback index 0 as an authoritative reload position.
    nav.prepareForAuthoritativeReload(currentFrameIndex: 0, serviceIDs: [""], pagesInitialized: true)

    let manifestServices = (0..<12).map { "https://iiif.example/f\($0)" }
    let recovered = try XCTUnwrap(
      nav.resolveOpen(in: manifestServices, authoritative: true, manifestSettled: true, parseFollowsFrame: true))
    XCTAssertEqual(recovered.index, 7)
    XCTAssertTrue(recovered.persist)

    // Same preservation when opening solely from a saved canvas index (no deep link).
    var savedNav = ArtifactNavigationState(savedIndex: 7)
    let savedProv = try XCTUnwrap(
      savedNav.resolveOpen(in: [""], authoritative: false, manifestSettled: false, parseFollowsFrame: true))
    XCTAssertEqual(savedProv.index, 0)
    XCTAssertFalse(savedProv.persist)
    savedNav.prepareForAuthoritativeReload(currentFrameIndex: 0, serviceIDs: [""], pagesInitialized: true)
    let savedRecovered = try XCTUnwrap(
      savedNav.resolveOpen(in: manifestServices, authoritative: true, manifestSettled: true, parseFollowsFrame: true))
    XCTAssertEqual(savedRecovered.index, 7)
    XCTAssertTrue(savedRecovered.persist)
  }

  func testPagerNavigationQueuesBeforeManifestLoadAndSupersedesPendingProgrammaticTarget() throws {
    // 1. Typing page 12 (index 11) before the initial manifest arrives queues the request instead of dropping it.
    var nav = ArtifactNavigationState(savedIndex: 0)
    let deferred = nav.request(
      ArtifactNavigationTarget(serviceID: "", canvasIndex: 11),
      source: .manual, mismatch: .clampCanvasIndex,
      serviceIDs: [], pagesInitialized: false, manifestPending: true, parseFollowsFrame: false)
    XCTAssertEqual(deferred, .deferUntilReady(displayIndex: 11))
    XCTAssertEqual(nav.displayIndex(currentFrameIndex: 0), 11)

    // When a 20-page manifest arrives, the queued page 12 opens cleanly.
    let twentyPages = (0..<20).map { "https://iiif.example/p\($0)" }
    let resolved = try XCTUnwrap(
      nav.resolveOpen(in: twentyPages, authoritative: true, manifestSettled: true, parseFollowsFrame: false))
    XCTAssertEqual(resolved.index, 11)
    XCTAssertTrue(resolved.persist)

    // 2. Typing past the eventual manifest count clamps once authoritative pages arrive.
    var overshoot = ArtifactNavigationState(savedIndex: 0)
    _ = overshoot.request(
      ArtifactNavigationTarget(serviceID: "", canvasIndex: 99),
      source: .manual, mismatch: .clampCanvasIndex,
      serviceIDs: [], pagesInitialized: false, manifestPending: true, parseFollowsFrame: false)
    let clamped = try XCTUnwrap(
      overshoot.resolveOpen(
        in: ["https://iiif.example/p0", "https://iiif.example/p1", "https://iiif.example/p2"],
        authoritative: true, manifestSettled: true, parseFollowsFrame: false))
    XCTAssertEqual(clamped.index, 2)

    // 3. During a manifest retry with provisional parse panes, a subsequent manual page turn
    // must supersede an earlier pending programmatic navigation target.
    var retrying = ArtifactNavigationState(savedIndex: 0)
    let provisionalPanes = ["https://iiif.example/p0", "https://iiif.example/p1", "https://iiif.example/p2"]
    _ = retrying.resolveOpen(
      in: provisionalPanes, authoritative: false, manifestSettled: false, parseFollowsFrame: false)

    // Programmatic jump to p2 arrives during retry.
    let progAction = retrying.request(
      ArtifactNavigationTarget(serviceID: "https://iiif.example/p2"),
      source: .programmatic, mismatch: .ignore,
      serviceIDs: provisionalPanes, pagesInitialized: true, manifestPending: true, parseFollowsFrame: false)
    XCTAssertEqual(progAction, .deferUntilReady(displayIndex: nil))

    // User manually turns to page 2 (index 1, service p1) before retry completes.
    let manualAction = retrying.request(
      ArtifactNavigationTarget(serviceID: "", canvasIndex: 1),
      source: .manual, mismatch: .clampCanvasIndex,
      serviceIDs: provisionalPanes, pagesInitialized: true, manifestPending: true, parseFollowsFrame: false)
    XCTAssertEqual(manualAction, .loadProvisional(index: 1))

    // When the manifest succeeds, the user's manual page (index 1) wins over the older programmatic p2.
    let recovered = try XCTUnwrap(
      retrying.resolveOpen(in: provisionalPanes, authoritative: true, manifestSettled: true, parseFollowsFrame: false))
    XCTAssertEqual(recovered.index, 1)
    XCTAssertTrue(recovered.persist)
  }

  func testProvisionalPaginationRelativeNavigationUsesDisplayedIndexAndUpdatesPendingTarget() throws {
    // 1. User types page 100 (index 99) while initial manifest is loading.
    var nav = ArtifactNavigationState(savedIndex: 0)
    let queued = nav.request(
      ArtifactNavigationTarget(serviceID: "", canvasIndex: 99),
      source: .manual, mismatch: .clampCanvasIndex,
      serviceIDs: [], pagesInitialized: false, manifestPending: true, parseFollowsFrame: false)
    XCTAssertEqual(queued, .deferUntilReady(displayIndex: 99))
    XCTAssertEqual(nav.displayIndex(currentFrameIndex: 0), 99)

    // 2. Manifest fails transiently and 10 provisional parse pages load, displaying page 10 (index 9)
    //    while keeping index 99 as the pending authoritative manifest target.
    let tenProvisional = (0..<10).map { "https://iiif.example/p\($0)" }
    let opened = try XCTUnwrap(
      nav.resolveOpen(in: tenProvisional, authoritative: false, manifestSettled: false, parseFollowsFrame: false))
    XCTAssertEqual(opened.index, 9)
    XCTAssertFalse(opened.persist)
    XCTAssertEqual(nav.authority, .provisional)

    // Displayed index must reflect the shown provisional page (9), not the unclamped pending target (99).
    XCTAssertEqual(nav.displayIndex(currentFrameIndex: 9), 9)

    // Clicking Previous from provisional page 10 must step to index 8 (page 9), never 99 - 1 = 98.
    let prevTarget = try XCTUnwrap(
      nav.relativeTarget(
        currentFrameIndex: 9, delta: -1, serviceCount: tenProvisional.count,
        manifestPending: true, pagesInitialized: true, parseFollowsFrame: false))
    XCTAssertEqual(prevTarget, 8)
    // Next from provisional last page (index 9 of 10) is out of provisional bounds.
    XCTAssertNil(
      nav.relativeTarget(
        currentFrameIndex: 9, delta: 1, serviceCount: tenProvisional.count,
        manifestPending: true, pagesInitialized: true, parseFollowsFrame: false))

    // Executing Previous loads provisional page 9 immediately and replaces the stale pending target 99.
    let stepBack = nav.request(
      ArtifactNavigationTarget(serviceID: "", canvasIndex: prevTarget),
      source: .manual, mismatch: .clampCanvasIndex,
      serviceIDs: tenProvisional, pagesInitialized: true, manifestPending: true, parseFollowsFrame: false)
    XCTAssertEqual(stepBack, .loadProvisional(index: 8))

    // When a 120-page authoritative manifest later arrives, the user's manual navigation to index 8 wins.
    let authoritativePages = (0..<120).map { "https://iiif.example/p\($0)" }
    let settledAfterManual = try XCTUnwrap(
      nav.resolveOpen(in: authoritativePages, authoritative: true, manifestSettled: true, parseFollowsFrame: false))
    XCTAssertEqual(settledAfterManual.index, 8)
    XCTAssertTrue(settledAfterManual.persist)

    // 3. Conversely, if the user does NOT navigate manually during provisional mode, the authoritative
    //    120-page manifest still honors the pending target (index 99).
    var untouched = ArtifactNavigationState(savedIndex: 0)
    _ = untouched.request(
      ArtifactNavigationTarget(serviceID: "", canvasIndex: 99),
      source: .manual, mismatch: .clampCanvasIndex,
      serviceIDs: [], pagesInitialized: false, manifestPending: true, parseFollowsFrame: false)
    let provUntouched = try XCTUnwrap(
      untouched.resolveOpen(in: tenProvisional, authoritative: false, manifestSettled: false, parseFollowsFrame: false))
    XCTAssertEqual(provUntouched.index, 9)
    let settledUntouched = try XCTUnwrap(
      untouched.resolveOpen(in: authoritativePages, authoritative: true, manifestSettled: true, parseFollowsFrame: false))
    XCTAssertEqual(settledUntouched.index, 99)
    XCTAssertTrue(settledUntouched.persist)
  }

  // MARK: - Single-pass O(N) printed frame label resolution

  func testResolveFrameLabelsComputesPrintedLabelsInOnePassWithRepeatedServices() {
    // 500 canvases with repeated service IDs and incomplete manifest labels:
    // `fetchPanes` must be invoked exactly once and preserve occurrence order.
    let count = 500
    let services = (0..<count).map { "https://iiif.example/s\($0 % 25)" }
    var incompleteManifestLabels = [String](repeating: "p.", count: count)
    incompleteManifestLabels[250] = "—"  // forces fallback to printed labels

    var fetchCount = 0
    let resolved = ArtifactPaneMatcher.resolveFrameLabels(
      serviceIDs: services,
      frameLabels: incompleteManifestLabels,
      manifestURL: "/manifest",
      hostPrintedPage: "",
      windowed: false
    ) {
      fetchCount += 1
      return (0..<count).map { i in
        ArtifactPaneMatcher.PaneLabelEntry(
          identity: ArtifactPaneMatcher.PaneIdentity(
            position: i, serviceID: services[i], pageIndex: nil, occurrence: nil),
          label: "f. \(i + 1)")
      }
    }
    XCTAssertEqual(fetchCount, 1)
    XCTAssertEqual(resolved.count, count)
    XCTAssertEqual(resolved[0], "f. 1")
    XCTAssertEqual(resolved[25], "f. 26")
    XCTAssertEqual(resolved[499], "f. 500")

    // Complete meaningful manifest labels never invoke `fetchPanes` at all.
    var completeFetchCount = 0
    let complete = ArtifactPaneMatcher.resolveFrameLabels(
      serviceIDs: ["a", "b"],
      frameLabels: [" I ", " II "],
      manifestURL: "/manifest",
      hostPrintedPage: "",
      windowed: false
    ) {
      completeFetchCount += 1
      return []
    }
    XCTAssertEqual(completeFetchCount, 0)
    XCTAssertEqual(complete, ["I", "II"])

    // Incomplete printed labels fall back cleanly to 1-based ordinals (or empty for text-only).
    let ordinalFallback = ArtifactPaneMatcher.resolveFrameLabels(
      serviceIDs: ["a", "b"],
      frameLabels: ["", ""],
      manifestURL: "/manifest",
      hostPrintedPage: "",
      windowed: false
    ) {
      [
        ArtifactPaneMatcher.PaneLabelEntry(
          identity: ArtifactPaneMatcher.PaneIdentity(position: 0, serviceID: "a", pageIndex: nil, occurrence: nil),
          label: "p. 1"),
      ]
    }
    XCTAssertEqual(ordinalFallback, ["1", "2"])

    let textOnlyEmpty = ArtifactPaneMatcher.resolveFrameLabels(
      serviceIDs: ["", "#page2"],
      frameLabels: ["", ""],
      manifestURL: "",
      hostPrintedPage: "",
      windowed: false
    ) { [] }
    XCTAssertEqual(textOnlyEmpty, ["", ""])
  }
}
