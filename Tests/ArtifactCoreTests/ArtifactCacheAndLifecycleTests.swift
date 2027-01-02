import XCTest

@testable import ArtifactCore

/// Regression coverage for artifact caching, listener bounds, and observer fallbacks:
/// - Non-2xx HTTP response gates for manifest (`ManifestReads`) and IIIF
///   `info.json` (`ServiceInfo.parseResponse`) caches and host health recording.
/// - Bounded one-shot `FigureListenerBookkeeping` across windowed page
///   eviction cycles.
/// - Immediate fallback execution in `ArtifactNearObserver`
///   (`whenNear`) when `IntersectionObserver` registration returns `< 0`.
final class ArtifactCacheAndLifecycleTests: XCTestCase {
  func testSharedWidthCooldownDoesNotExhaustNewLoadBeforeFirstRequest() {
    var load = ServiceImageLoadState(maxAttemptsPerLoad: 2)
    load.configure(candidateCount: 1)
    XCTAssertEqual(load.nextStep(measured: true, isBad: { _ in true },
      gateClosed: false, nextChangeDelay: 120), .wait(delayMs: 120))
    XCTAssertFalse(load.hasExhausted)
    XCTAssertEqual(load.cooldownRestarts, 0)
    XCTAssertEqual(load.nextStep(measured: true, isBad: { _ in false },
      gateClosed: false, nextChangeDelay: nil), .loadCandidate(index: 0))
    load.recordAttemptStarted()
    XCTAssertFalse(load.recordFailure(.transient))
    XCTAssertEqual(load.nextStep(measured: true, isBad: { _ in true },
      gateClosed: false, nextChangeDelay: 40), .wait(delayMs: 40))
    XCTAssertEqual(load.cooldownRestarts, 1)
  }

  func testFailedWidthOnOneServiceDoesNotExhaustUncachedThumbnailForAnotherServiceOnSameHost() {
    let host = HostHealth(name: "iiif.example")
    let serviceA = "https://iiif.example/iiif/book-a"
    let serviceB = "https://iiif.example/iiif/book-b"

    // Image A fails at width 256 on the shared host.
    let resA = host.beginRequest(.whole, probe: false, now: 100)
    host.finishRequest(resA, outcome: .failed(after: 400), now: 500)
    host.markBad(service: serviceA, width: 256, now: 500, after: 400)
    XCTAssertTrue(host.isBad(service: serviceA, width: 256, now: 550))
    XCTAssertFalse(host.isBad(service: serviceB, width: 256, now: 550))

    // Uncached thumbnail for Image B (`measured: false`, single width 256) attempts immediately.
    let thumbCandidatesB = ServiceImageCandidate.thumbnailCandidates(info: nil, deviceWidth: 256)
    XCTAssertEqual(thumbCandidatesB.count, 1)
    var thumbLoadB = ServiceImageLoadState(maxAttemptsPerLoad: 2)
    thumbLoadB.configure(candidateCount: thumbCandidatesB.count)
    let stepB = thumbLoadB.nextStep(
      measured: false,
      isBad: { idx in
        let c = thumbCandidatesB[idx]
        return host.isBad(service: serviceB, width: c.width, height: c.height, now: 550)
      },
      gateClosed: host.gate(.whole, now: 550) == .closed,
      nextChangeDelay: host.nextChange(now: 550, service: serviceB).map { $0 - 550 })
    XCTAssertEqual(stepB, .loadCandidate(index: 0))
    XCTAssertFalse(thumbLoadB.hasExhausted)

    // Even a fresh unmeasured thumbnail for the SAME service A waits on cooldown
    // rather than immediately exhausting with zero attempts.
    let thumbCandidatesA = ServiceImageCandidate.thumbnailCandidates(info: nil, deviceWidth: 256)
    var thumbLoadA = ServiceImageLoadState(maxAttemptsPerLoad: 2)
    thumbLoadA.configure(candidateCount: thumbCandidatesA.count)
    let stepA = thumbLoadA.nextStep(
      measured: false,
      isBad: { idx in
        let c = thumbCandidatesA[idx]
        return host.isBad(service: serviceA, width: c.width, height: c.height, now: 550)
      },
      gateClosed: host.gate(.whole, now: 550) == .closed,
      nextChangeDelay: host.nextChange(now: 550, service: serviceA).map { $0 - 550 })
    XCTAssertEqual(stepA, .wait(delayMs: 350))
    XCTAssertFalse(thumbLoadA.hasExhausted)
  }

  func testRetryInvalidatesEarlierWaitersOnSharedInfoRead() {
    var load = ServiceImageLoadState()
    let original = load.generation
    load.invalidateCallbacks()
    XCTAssertFalse(load.accepts(original))
    load.beginExplicitRetry()
    let retry = load.generation
    XCTAssertFalse(load.accepts(original))
    XCTAssertTrue(load.accepts(retry))
    load.configure(candidateCount: 2)
    load.invalidateCallbacks()
    let first = load.generation
    load.recordAttemptStarted()
    XCTAssertFalse(load.recordFailure(.transient))
    load.invalidateCallbacks()
    XCTAssertFalse(load.accepts(first))
    XCTAssertFalse(load.accepts(retry))
    XCTAssertTrue(load.accepts(load.generation))
    load.recordSuccess()
    XCTAssertFalse(load.accepts(load.generation))
  }

  func testUnrelatedHostTransitionsCannotConsumeWholeImageRetry() {
    var load = ServiceImageLoadState(maxAttemptsPerLoad: 2)
    load.configure(candidateCount: 1)
    for _ in 0..<4 {
      XCTAssertEqual(load.nextStep(measured: true, isBad: { _ in false },
        gateClosed: true, nextChangeDelay: nil), .waitForTransition)
    }
    XCTAssertEqual(load.attemptsUsed, 0)
    load.recordAttemptStarted()
    XCTAssertFalse(load.recordFailure(.transient))
    for delay in [100.0, 50.0] {
      XCTAssertEqual(load.nextStep(measured: true, isBad: { _ in true },
        gateClosed: false, nextChangeDelay: delay), .wait(delayMs: delay))
    }
    XCTAssertEqual(load.cooldownRestarts, 1)
    XCTAssertEqual(load.nextStep(measured: true, isBad: { _ in false },
      gateClosed: false, nextChangeDelay: nil), .loadCandidate(index: 0))
    load.recordAttemptStarted()
    XCTAssertTrue(load.recordFailure(.transient))
  }

  // MARK: - Group 1: Manifest non-2xx HTTP response gate

  func testNonSuccessManifestResponseIsRejectedAsUnreadAndNeverCached() {
    let errorBody = #"{"canvases":[],"error":"Temporarily unavailable"}"#
    XCTAssertNil(ArtifactManifest.responsePayload(ok: false, body: errorBody))
    XCTAssertFalse(ArtifactManifest.shouldCacheResponse(ok: false, body: errorBody))

    let parsedError = ArtifactManifest.parse(ArtifactManifest.responsePayload(ok: false, body: errorBody))
    XCTAssertEqual(parsedError.canvasSwitch, .pending)
    XCTAssertTrue(parsedError.unread)
    XCTAssertTrue(parsedError.pages.isEmpty)

    // Even if a proxy/gateway emits valid-looking canvases JSON on a non-2xx status,
    // responsePayload + shouldCacheResponse must refuse to parse or cache it.
    let validLookingBody = #"{"canvases":[{"id":"https://iiif.example/p1","w":800,"h":1200,"l":"p. 1"}]}"#
    XCTAssertNil(ArtifactManifest.responsePayload(ok: false, body: validLookingBody))
    XCTAssertFalse(ArtifactManifest.shouldCacheResponse(ok: false, body: validLookingBody))
    XCTAssertEqual(
      ArtifactManifest.parse(ArtifactManifest.responsePayload(ok: false, body: validLookingBody)).canvasSwitch,
      .pending)
  }

  func testSuccessManifestResponseCachesSettledPayloadsAndSkipsPendingOnes() throws {
    let confirmedBody = #"{"canvases":[{"id":"https://iiif.example/p1","w":800,"h":1200,"l":"p. 1"}]}"#
    let confirmedPayload = try XCTUnwrap(ArtifactManifest.responsePayload(ok: true, body: confirmedBody))
    XCTAssertEqual(confirmedPayload, confirmedBody)
    XCTAssertTrue(ArtifactManifest.shouldCacheResponse(ok: true, body: confirmedBody))
    XCTAssertEqual(ArtifactManifest.parse(confirmedPayload).canvasSwitch, .confirmed)

    // Settled 200 empty-canvases response (no unread flag) is permanent `.none` and cacheable.
    let permanentNoneBody = #"{"canvases":[],"error":"The source URL can't be read."}"#
    XCTAssertEqual(ArtifactManifest.responsePayload(ok: true, body: permanentNoneBody), permanentNoneBody)
    XCTAssertTrue(ArtifactManifest.shouldCacheResponse(ok: true, body: permanentNoneBody))
    XCTAssertEqual(ArtifactManifest.parse(permanentNoneBody).canvasSwitch, .none)

    // 200 with `"unread": true` stays pending (retryable) and must NOT be cached.
    let unreadBody = #"{"canvases":[],"error":"The source URL took too long.","unread":true}"#
    XCTAssertEqual(ArtifactManifest.responsePayload(ok: true, body: unreadBody), unreadBody)
    XCTAssertFalse(ArtifactManifest.shouldCacheResponse(ok: true, body: unreadBody))
    XCTAssertEqual(ArtifactManifest.parse(unreadBody).canvasSwitch, .pending)

    // 200 with error-only or empty payload stays pending and must NOT be cached.
    XCTAssertFalse(ArtifactManifest.shouldCacheResponse(ok: true, body: #"{"error":"Network error"}"#))
    XCTAssertFalse(ArtifactManifest.shouldCacheResponse(ok: true, body: ""))
  }

  // MARK: - Group 2: IIIF ServiceInfo non-2xx HTTP response gate

  func testNonSuccessServiceInfoResponseReturnsNilAndNeverCachesOrMarksHostHealthy() {
    let validInfoJSON =
      #"{"width":1000,"height":1500,"tiles":[{"width":512,"scaleFactors":[1,2]}],"extraFormats":["webp"]}"#

    // HTTP 500/503/403 (ok == false) must return nil even with valid IIIF dimensions.
    XCTAssertNil(ServiceInfo.parseResponse(ok: false, body: validInfoJSON))

    // Simulate ImageServices.read completion on non-2xx: cache stays empty and host records `.failed`.
    var cache = ServiceInfoCache()
    let host = HostHealth(name: "iiif.example")
    let base = "https://iiif.example/item/1"
    host.began(.info, probe: false)
    if let parsed = ServiceInfo.parseResponse(ok: false, body: validInfoJSON) {
      cache.set(base, info: parsed)
      host.finished(.info, outcome: .answered(latency: 120), probe: false, now: 1_000)
    } else {
      host.finished(.info, outcome: .failed(after: 120), probe: false, now: 1_000)
    }
    XCTAssertNil(cache.get(base))
    XCTAssertEqual(cache.count, 0)
    XCTAssertNil(host.typical(.info))
  }

  func testSuccessServiceInfoResponseParsesCachesAndRejectsMalformedJSON() throws {
    let validInfoJSON =
      #"{"width":1000,"height":1500,"tiles":[{"width":512,"scaleFactors":[1,2]}],"extraFormats":["webp"]}"#

    let parsed = try XCTUnwrap(ServiceInfo.parseResponse(ok: true, body: validInfoJSON))
    XCTAssertEqual(parsed.width, 1000)
    XCTAssertEqual(parsed.height, 1500)
    XCTAssertEqual(parsed.tileWidth, 512)
    XCTAssertEqual(parsed.scaleFactors, [1, 2])
    XCTAssertEqual(parsed.format, "webp")

    var cache = ServiceInfoCache()
    let host = HostHealth(name: "iiif.example")
    let base = "https://iiif.example/item/1"
    host.began(.info, probe: false)
    cache.set(base, info: parsed)
    host.finished(.info, outcome: .answered(latency: 150), probe: false, now: 2_000)
    XCTAssertEqual(cache.get(base)?.width, 1000)
    XCTAssertEqual(host.typical(.info), 150)

    // 200 with malformed or non-IIIF body still yields nil.
    XCTAssertNil(ServiceInfo.parseResponse(ok: true, body: #"{"error":"not found"}"#))
    XCTAssertNil(ServiceInfo.parseResponse(ok: true, body: ""))
    XCTAssertNil(ServiceInfo.parseResponse(ok: true, body: "<html>503</html>"))
  }

  // MARK: - Group 3: Bounded FigureListenerBookkeeping across eviction cycles

  func testFigureListenerBookkeepingRejectsInvalidHandlesAndRemovesOneShotMatches() {
    var bookkeeping = FigureListenerBookkeeping()

    // Failed addEventListener (-1) or invalid node ID (-1) are ignored.
    XCTAssertFalse(bookkeeping.add(nodeID: 10, handle: -1))
    XCTAssertFalse(bookkeeping.add(nodeID: -1, handle: 1))
    XCTAssertTrue(bookkeeping.isEmpty)

    // Same figure node can carry two distinct handles (measured-on-load + parse-diff-load).
    XCTAssertTrue(bookkeeping.add(nodeID: 10, handle: 100))
    XCTAssertFalse(bookkeeping.add(nodeID: 10, handle: 100))  // duplicate ignored
    XCTAssertTrue(bookkeeping.add(nodeID: 10, handle: 101))
    XCTAssertTrue(bookkeeping.add(nodeID: 11, handle: 102))
    XCTAssertEqual(bookkeeping.count, 3)

    // One-shot load firing on (10, 100) removes only that exact entry.
    XCTAssertTrue(bookkeeping.remove(nodeID: 10, handle: 100))
    XCTAssertFalse(bookkeeping.remove(nodeID: 10, handle: 100))  // idempotent
    XCTAssertEqual(
      bookkeeping.entries,
      [
        FigureListenerBookkeeping.Entry(nodeID: 10, handle: 101),
        FigureListenerBookkeeping.Entry(nodeID: 11, handle: 102),
      ])

    // Draining on detach clears all remaining entries and returns them for cleanup.
    let drained = bookkeeping.removeAll()
    XCTAssertEqual(drained.count, 2)
    XCTAssertTrue(bookkeeping.isEmpty)
  }

  func testFigureListenerBookkeepingStaysBoundedAcrossFiftyPageEvictionCycles() {
    var bookkeeping = FigureListenerBookkeeping()
    var nextNodeID: Int32 = 1
    var nextHandle: Int32 = 1
    // Sliding 3-page mounted window: each page holds 2 lazy figures.
    var mountedWindow: [(page: Int, figures: [(nodeID: Int32, handle: Int32)])] = []
    var totalPruned = 0
    var totalOneShotLoaded = 0

    for page in 0..<50 {
      var pageFigures: [(nodeID: Int32, handle: Int32)] = []
      for _ in 0..<2 {
        let nodeID = nextNodeID
        let handle = nextHandle
        nextNodeID += 1
        nextHandle += 1
        XCTAssertTrue(bookkeeping.add(nodeID: nodeID, handle: handle))
        pageFigures.append((nodeID: nodeID, handle: handle))
      }
      mountedWindow.append((page: page, figures: pageFigures))

      // Simulate the first figure on every even page finishing load (one-shot removal),
      // while other figures stay unloaded until page eviction.
      if page % 2 == 0 {
        let loaded = pageFigures[0]
        XCTAssertTrue(bookkeeping.remove(nodeID: loaded.nodeID, handle: loaded.handle))
        totalOneShotLoaded += 1
      }

      // Evict pages outside the 3-page window and prune disconnected figure listeners.
      if mountedWindow.count > 3 {
        mountedWindow.removeFirst()
      }
      var mountedNodeIDs: Set<Int32> = []
      for mounted in mountedWindow {
        for fig in mounted.figures {
          mountedNodeIDs.insert(fig.nodeID)
        }
      }
      let pruned = bookkeeping.prune { nodeID in mountedNodeIDs.contains(nodeID) }
      totalPruned += pruned.count

      // Bookkeeping must NEVER exceed the number of currently mounted figures (<= 6).
      XCTAssertLessThanOrEqual(bookkeeping.count, 6)
      for entry in bookkeeping.entries {
        XCTAssertTrue(mountedNodeIDs.contains(entry.nodeID))
      }
    }

    // 50 pages * 2 figures = 100 registered; 25 loaded via one-shot, rest pruned or still in last 3 pages.
    XCTAssertEqual(totalOneShotLoaded, 25)
    XCTAssertGreaterThanOrEqual(totalPruned, 69)
    XCTAssertEqual(totalOneShotLoaded + totalPruned + bookkeeping.count, 100)

    // Evicting every remaining page drops bookkeeping to zero.
    let finalPruned = bookkeeping.prune { _ in false }
    XCTAssertEqual(finalPruned.count + totalOneShotLoaded + totalPruned, 100)
    XCTAssertTrue(bookkeeping.isEmpty)
  }

  // MARK: - Group 4: whenNear observer registration failure fallback

  func testNearObserverRunsActionImmediatelyWhenRegistrationFails() {
    var observer = ArtifactNearObserver()
    var unobserved: [Int32] = []
    var ranCount = 0

    let runNow = observer.register(
      isAlreadyNear: false,
      unobserve: { unobserved.append($0) },
      observe: { -1 })
    if runNow { ranCount += 1 }

    XCTAssertTrue(runNow)
    XCTAssertEqual(ranCount, 1)
    XCTAssertEqual(observer.handle, -1)
    XCTAssertTrue(unobserved.isEmpty)

    // Any negative failure code (< 0) also triggers immediate fallback without storing a handle.
    let runNowNegative = observer.register(
      isAlreadyNear: false,
      unobserve: { unobserved.append($0) },
      observe: { -42 })
    XCTAssertTrue(runNowNegative)
    XCTAssertEqual(observer.handle, -1)

    // Stale intersection callbacks cannot fire when no observer handle is active.
    XCTAssertFalse(observer.consumeIntersection(near: true, unobserve: { unobserved.append($0) }))
    XCTAssertTrue(unobserved.isEmpty)
  }

  func testNearObserverLifecycleHandlesAlreadyNearOneShotIntersectionReplacementAndCancel() {
    var observer = ArtifactNearObserver()
    var unobserved: [Int32] = []
    var observeCalls = 0

    // Already near viewport: runs immediately without registering an observer.
    let immediate = observer.register(
      isAlreadyNear: true,
      unobserve: { unobserved.append($0) },
      observe: {
        observeCalls += 1
        return 7
      })
    XCTAssertTrue(immediate)
    XCTAssertEqual(observeCalls, 0)
    XCTAssertEqual(observer.handle, -1)

    // Offscreen with valid handle (including handle 0): waits until intersecting.
    let deferred = observer.register(
      isAlreadyNear: false,
      unobserve: { unobserved.append($0) },
      observe: {
        observeCalls += 1
        return 0
      })
    XCTAssertFalse(deferred)
    XCTAssertEqual(observeCalls, 1)
    XCTAssertEqual(observer.handle, 0)

    // Non-intersecting callback keeps observer active.
    XCTAssertFalse(observer.consumeIntersection(near: false, unobserve: { unobserved.append($0) }))
    XCTAssertEqual(observer.handle, 0)
    XCTAssertTrue(unobserved.isEmpty)

    // First intersecting callback unobserves once and fires once; duplicates are ignored.
    XCTAssertTrue(observer.consumeIntersection(near: true, unobserve: { unobserved.append($0) }))
    XCTAssertEqual(observer.handle, -1)
    XCTAssertEqual(unobserved, [0])
    XCTAssertFalse(observer.consumeIntersection(near: true, unobserve: { unobserved.append($0) }))
    XCTAssertEqual(unobserved, [0])

    // Re-registering replaces an active handle before falling back on failed registration.
    XCTAssertFalse(
      observer.register(isAlreadyNear: false, unobserve: { unobserved.append($0) }, observe: { 9 }))
    XCTAssertEqual(observer.handle, 9)
    XCTAssertTrue(
      observer.register(isAlreadyNear: false, unobserve: { unobserved.append($0) }, observe: { -1 }))
    XCTAssertEqual(unobserved, [0, 9])
    XCTAssertEqual(observer.handle, -1)

    // Detach cancels an active handle cleanly and suppresses later callbacks.
    XCTAssertFalse(
      observer.register(isAlreadyNear: false, unobserve: { unobserved.append($0) }, observe: { 12 }))
    observer.cancel { unobserved.append($0) }
    XCTAssertEqual(observer.handle, -1)
    XCTAssertEqual(unobserved, [0, 9, 12])
    XCTAssertFalse(observer.consumeIntersection(near: true, unobserve: { unobserved.append($0) }))
  }
}
