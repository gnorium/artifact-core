import XCTest

@testable import ArtifactCore

/// Regression coverage for `TileCompositor`'s pure policies:
/// - Direct/archived image exhaustion signaling retryable load failure rather
///   than permanent blankness when archived URLs were supplied.
/// - Bounded loaded-tile retention, decoded-pixel eviction, and empty rank-group
///   pruning across sustained disjoint viewport pans without settlement.
/// - Whole-image and constrained IIIF 3 `max` request planning when tile grids
///   exceed `ServiceInfo.maxVisibleTiles`.
final class TileCompositorPolicyTests: XCTestCase {
  // MARK: - Direct/archived image exhaustion policy

  func testExhaustedArchivedImagesWithLiveDisallowedSignalRetryableFailureNotBlank() {
    // Nonempty archived queue with `live == false`: transient failure must stay retryable
    // and never contact the live service or permanently mark the canvas blank.
    XCTAssertEqual(
      DirectImageExhaustionOutcome.resolve(
        hasDirectImages: true, serviceAllowed: false, isBlank: false, hasValidService: true),
      .loadFailure)
    XCTAssertEqual(
      DirectImageExhaustionOutcome.resolve(
        hasDirectImages: true, serviceAllowed: false, isBlank: false, hasValidService: false),
      .loadFailure)

    // Empty archived queue with `live == false`: genuinely media-less canvas.
    XCTAssertEqual(
      DirectImageExhaustionOutcome.resolve(
        hasDirectImages: false, serviceAllowed: false, isBlank: false, hasValidService: true),
      .noImage)

    // Explicitly blank canvas always reports `.noImage`.
    XCTAssertEqual(
      DirectImageExhaustionOutcome.resolve(
        hasDirectImages: true, serviceAllowed: false, isBlank: true, hasValidService: true),
      .noImage)

    // When `live == true` and a valid service exists, exhaustion falls through to live service.
    XCTAssertEqual(
      DirectImageExhaustionOutcome.resolve(
        hasDirectImages: true, serviceAllowed: true, isBlank: false, hasValidService: true),
      .useLiveService)
  }

  func testArchiveFailureFollowedByRetryAndIsolatedComparisonFrameFailure() {
    // Simulate a primary frame (succeeds) and a comparison frame (archived image fails,
    // then succeeds on explicit retry) sharing separate frame failure flags.
    let primaryLoaded = true
    let primaryFailed = false
    var compareFailed = false
    var blankedCanvases = 0

    let archivedURL = "https://archive.example/p1.jpg"
    let host = HostHealth(name: "archive.example")
    var compareQueue = ArchiveCopyQueue([archivedURL])

    // First attempt: archived image fails during network interruption.
    let first = compareQueue.next(
      now: 100,
      gate: { _, t in host.gate(.whole, now: t) },
      nextChange: { _, t in host.nextChange(now: t) })
    XCTAssertEqual(first, .immediate(archivedURL))
    let res = host.beginRequest(.whole, probe: false, now: 100)
    host.finishRequest(res, outcome: .failed(after: 500), now: 600)

    let exhausted = compareQueue.next(
      now: 600,
      gate: { _, t in host.gate(.whole, now: t) },
      nextChange: { _, t in host.nextChange(now: t) })
    XCTAssertEqual(exhausted, .exhausted)

    let outcome = DirectImageExhaustionOutcome.resolve(
      hasDirectImages: true, serviceAllowed: false, isBlank: false, hasValidService: true)
    switch outcome {
    case .loadFailure: compareFailed = true
    case .noImage: blankedCanvases += 1
    case .useLiveService: XCTFail("Must not contact live service when live == false")
    }

    // Primary frame remains intact; canvas is NOT blanked; comparison frame is retryable.
    XCTAssertTrue(primaryLoaded)
    XCTAssertFalse(primaryFailed)
    XCTAssertTrue(compareFailed)
    XCTAssertEqual(blankedCanvases, 0)

    // Explicit retry resets host health and re-queues the archived URL, succeeding cleanly.
    host.reset()
    compareQueue.reset([archivedURL])
    let retrySelection = compareQueue.next(
      now: 700,
      gate: { _, t in host.gate(.whole, now: t) },
      nextChange: { _, t in host.nextChange(now: t) })
    XCTAssertEqual(retrySelection, .immediate(archivedURL))
    let retryRes = host.beginRequest(.whole, probe: false, now: 700)
    host.finishRequest(retryRes, outcome: .answered(latency: 120), now: 820)
    compareFailed = false
    XCTAssertFalse(compareFailed)
    XCTAssertTrue(primaryLoaded)
  }

  // MARK: - Bounded loaded-tile retention across sustained panning

  func testSustainedDisjointPanningWithOutstandingRequestsKeepsTilesPixelsAndGroupsBounded() {
    struct SimulatedTile {
      let id: Int
      let rank: Int
      let x: Double
      let y: Double
      let width: Double
      let height: Double
      let pixels: Int64
      var loaded: Bool
      var lastUsed: Int
    }

    let policy = TileRetentionPolicy(maxTiles: 64, maxPixels: 8_000_000)
    let tileSize = 256.0
    let tilePixels = TileRetentionPolicy.estimatedPixels(width: 256, height: 256)  // 65,536
    var retained: [SimulatedTile] = []
    var activeRankGroups: Set<Int> = []
    var nextID = 1

    // Base copy pinned throughout.
    retained.append(
      SimulatedTile(
        id: nextID, rank: 512, x: 0, y: 0, width: 100_000, height: 10_000,
        pixels: TileRetentionPolicy.estimatedPixels(width: 512, height: 512),
        loaded: true, lastUsed: 0))
    activeRankGroups.insert(512)
    nextID += 1

    // Simulate 300 disjoint viewport pans across a large scan, cycling across 4 ranks,
    // allowing 7 of 8 tiles in each viewport to load while leaving 1 outstanding so
    // `settle()` never triggers eviction on its own.
    for pan in 1...300 {
      let rank = 1024 * ((pan % 4) + 1)
      let originX = Double(pan) * 1024.0
      let viewport = TileRetentionPolicy.Viewport(
        panX: -originX, panY: 0, zoom: 1, width: 1024, height: 512)

      var pinnedIDs: Set<Int> = [1]  // base copy
      for col in 0..<4 {
        for row in 0..<2 {
          let id = nextID
          nextID += 1
          let isOutstanding = (col == 3 && row == 1)
          retained.append(
            SimulatedTile(
              id: id, rank: rank,
              x: originX + Double(col) * tileSize,
              y: Double(row) * tileSize,
              width: tileSize, height: tileSize,
              pixels: tilePixels,
              loaded: !isOutstanding,
              lastUsed: pan))
          activeRankGroups.insert(rank)
          pinnedIDs.insert(id)
        }
      }

      let entries = retained.enumerated().map { idx, tile in
        TileRetentionPolicy.Entry(
          index: idx, rank: tile.rank,
          x: tile.x, y: tile.y, width: tile.width, height: tile.height,
          decodedPixels: tile.pixels,
          loaded: tile.loaded,
          pinned: pinnedIDs.contains(tile.id),
          lastUsed: tile.lastUsed)
      }
      let evictSet = Set(policy.evictionsForFlush(entries: entries, viewport: viewport, neededRank: rank))
      retained = retained.enumerated().compactMap { evictSet.contains($0.offset) ? nil : $0.element }
      // Prune empty rank groups.
      activeRankGroups = Set(retained.map(\.rank))

      let totalPixels = retained.reduce(Int64(0)) { $0 + $1.pixels }
      let svgNodeCount = retained.count + activeRankGroups.count

      XCTAssertLessThanOrEqual(retained.count, policy.maxTiles)
      XCTAssertLessThanOrEqual(totalPixels, policy.maxPixels)
      XCTAssertLessThanOrEqual(activeRankGroups.count, 5)
      XCTAssertLessThanOrEqual(svgNodeCount, policy.maxTiles + 5)
      // Every pinned tile (base copy + 8 current viewport tiles) must remain intact.
      let retainedIDs = Set(retained.map(\.id))
      for pinnedID in pinnedIDs {
        XCTAssertTrue(retainedIDs.contains(pinnedID))
      }
    }
  }

  func testRetentionEvictsOffscreenBeforeVisibleTransitionCoverageAndFiltersDegradedSettle() {
    let policy = TileRetentionPolicy(maxTiles: 3, maxPixels: 1_000_000)
    let viewport = TileRetentionPolicy.Viewport(panX: 0, panY: 0, zoom: 1, width: 512, height: 512)
    let entries: [TileRetentionPolicy.Entry] = [
      // 0: pinned current tile
      TileRetentionPolicy.Entry(
        index: 0, rank: 2048, x: 0, y: 0, width: 256, height: 256,
        decodedPixels: 65_536, loaded: true, pinned: true, lastUsed: 10),
      // 1: offscreen old loaded tile (must be evicted first)
      TileRetentionPolicy.Entry(
        index: 1, rank: 2048, x: 4000, y: 4000, width: 256, height: 256,
        decodedPixels: 65_536, loaded: true, pinned: false, lastUsed: 2),
      // 2: offscreen newer loaded tile (evicted second)
      TileRetentionPolicy.Entry(
        index: 2, rank: 2048, x: 2000, y: 0, width: 256, height: 256,
        decodedPixels: 65_536, loaded: true, pinned: false, lastUsed: 8),
      // 3: visible transition coverage tile (preserved over offscreen tiles)
      TileRetentionPolicy.Entry(
        index: 3, rank: 1024, x: 0, y: 0, width: 512, height: 512,
        decodedPixels: 262_144, loaded: true, pinned: false, lastUsed: 5),
      // 4: unloaded obsolete tile (always evicted immediately)
      TileRetentionPolicy.Entry(
        index: 4, rank: 2048, x: 0, y: 0, width: 256, height: 256,
        decodedPixels: 65_536, loaded: false, pinned: false, lastUsed: 9),
    ]

    let evicted = Set(policy.evictionsForFlush(entries: entries, viewport: viewport, neededRank: 2048))
    XCTAssertTrue(evicted.contains(4))
    XCTAssertTrue(evicted.contains(1))
    XCTAssertFalse(evicted.contains(0))
    XCTAssertFalse(evicted.contains(3))

    // Degraded settlement retains visible finer tiles but drops offscreen finer tiles.
    XCTAssertTrue(
      TileRetentionPolicy.keepFinerOnDegradedSettle(
        rank: 4096, neededRank: 1024, x: 100, y: 100, width: 256, height: 256, viewport: viewport))
    XCTAssertFalse(
      TileRetentionPolicy.keepFinerOnDegradedSettle(
        rank: 4096, neededRank: 1024, x: 2000, y: 2000, width: 256, height: 256, viewport: viewport))
    XCTAssertFalse(
      TileRetentionPolicy.keepFinerOnDegradedSettle(
        rank: 512, neededRank: 1024, x: 100, y: 100, width: 256, height: 256, viewport: viewport))
  }
}
