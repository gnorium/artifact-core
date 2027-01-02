import XCTest

@testable import ArtifactCore

/// Regression coverage for IIIF URL preservation and tile scale fallback:
/// - Query/fragment-preserving IIIF service URL normalization, path
///   joining, and authority host extraction.
/// - Coarser advertised `scaleFactors` fallback when the ideal tile grid
///   exceeds `ServiceInfo.maxVisibleTiles`.
final class IIIFURLAndScaleFallbackTests: XCTestCase {
  func testDensityChangeRefreshesLevelEvenAtUnchangedViewportSize() {
    var display = TilePyramid.DisplayDensity()
    let pyramid = TilePyramid(width: 2000, height: 1200)
    XCTAssertFalse(display.update(1))
    XCTAssertEqual(pyramid.neededWidth(zoom: 0.25, density: display.value), 500)
    XCTAssertTrue(display.update(2))
    XCTAssertEqual(pyramid.neededWidth(zoom: 0.25, density: display.value), 1000)
    XCTAssertFalse(display.update(2))
    XCTAssertTrue(display.update(.infinity))
    XCTAssertEqual(display.value, 1)
  }

  func testGuessedWidthFailureWaitsForDiscoveryBeforePenalizingHost() {
    let provisional = TilePyramid(width: 1000, height: 800)
    XCTAssertTrue(provisional.awaitDiscovery(wholeWidth: 500, readingInfo: true))
    XCTAssertFalse(provisional.awaitDiscovery(wholeWidth: 0, readingInfo: true))
    XCTAssertFalse(provisional.awaitDiscovery(wholeWidth: 500, readingInfo: false))
    let exact = TilePyramid(canvasWidth: 1000, canvasHeight: 800, info:
      ServiceInfo(width: 1000, height: 800, sizes: [500], supportsArbitrarySizes: false))
    XCTAssertFalse(exact.awaitDiscovery(wholeWidth: 500, readingInfo: true))
  }

  func testLevelZeroWithoutSizesCanLoadNativeV2ButRespectsLimits() throws {
    let info = try XCTUnwrap(ServiceInfo.parse(
      #"{"profile":["http://iiif.io/api/image/2/level0.json"],"width":1200,"height":800}"#))
    let pyramid = TilePyramid(canvasWidth: 600, canvasHeight: 400, info: info)
    XCTAssertTrue(pyramid.canRequestWholeMax)
    XCTAssertEqual(pyramid.wholeMaxPath(format: info.format), "full/full/0/default.jpg")
    let limited = ServiceInfo(width: 1200, height: 800, maxWidth: 600, supportsArbitrarySizes: false)
    XCTAssertFalse(TilePyramid(canvasWidth: 600, canvasHeight: 400, info: limited).canRequestWholeMax)
  }

  func testWidthAndHeightOnlyServiceCanSupplySmallerThanNativeCopy() throws {
    let info = ServiceInfo(version: .v3, width: 3000, height: 2000, maxWidth: 800,
      supportsArbitrarySizes: false, supportsSizeByWh: true)
    let pyramid = TilePyramid(canvasWidth: 1500, canvasHeight: 1000, info: info)
    let size = try XCTUnwrap(pyramid.wholeSizeLadder.first)
    XCTAssertEqual(pyramid.wholePath(size: size, format: "jpg"), "full/750,500/0/default.jpg")
  }

  func testProvisionalCopyCannotMaskAnAdvertisedRequestOfSameWidth() {
    let service = "https://example.org/scan?version=2"
    let provisional = TilePyramid(width: 1000, height: 800)
    let url = provisional.wholeURL(service: service, width: 500, format: "jpg")
    let exact = TilePyramid(canvasWidth: 1000, canvasHeight: 800, info:
      ServiceInfo(version: .v3, width: 1000, height: 800, sizes: [500], supportsArbitrarySizes: false))
    XCTAssertFalse(exact.matchesWholeRequest(service: service, width: 500, url: url))
    XCTAssertTrue(exact.matchesWholeRequest(service: service, width: 500,
      url: exact.wholeURL(service: service, width: 500, format: "jpg")))
    let webp = TilePyramid(canvasWidth: 1000, canvasHeight: 800, info:
      ServiceInfo(width: 1000, height: 800, sizes: [500], format: "webp"))
    XCTAssertFalse(webp.matchesWholeRequest(service: service, width: 500, url: url))
  }

  func testStretchedCanvasChoosesResolutionForBothAxesAndDeviceDensity() {
    let info = ServiceInfo(width: 4000, height: 2000, tileWidth: 512, scaleFactors: [1, 2, 4, 8])
    let pyramid = TilePyramid(canvasWidth: 1000, canvasHeight: 1000, info: info)
    let needed = pyramid.neededWidth(zoom: 0.5, density: 2)
    XCTAssertEqual(needed, 2000)
    XCTAssertEqual(pyramid.tileScale(needed: needed), 2)
    XCTAssertEqual(pyramid.wholeWidth(atLeast: needed, unusable: { _ in false }), 2000)
    XCTAssertEqual(pyramid.neededWidth(zoom: 0.5, density: .nan), 1000)
    XCTAssertEqual(pyramid.neededWidth(zoom: .greatestFiniteMagnitude, density: 2), Int.max)
  }

  // MARK: - Query/fragment-preserving IIIF URLs

  func testInfoURLAndNormalizedServiceBasePreserveQueryAndFragment() {
    let service = "https://img.example/iiif/book?token=t"
    XCTAssertEqual(TileURL.infoURL(from: service), "https://img.example/iiif/book/info.json?token=t")
    XCTAssertEqual(TileURL.normalizedServiceBase(service), "https://img.example/iiif/book?token=t")
    XCTAssertEqual(TilePyramid.base(service), "https://img.example/iiif/book?token=t")

    let withTrailingSlash = "https://img.example/iiif/book/?token=t"
    XCTAssertEqual(TileURL.infoURL(from: withTrailingSlash), "https://img.example/iiif/book/info.json?token=t")
    XCTAssertEqual(TileURL.normalizedServiceBase(withTrailingSlash), "https://img.example/iiif/book?token=t")
    XCTAssertEqual(TilePyramid.base(withTrailingSlash), "https://img.example/iiif/book?token=t")

    let withQueryAndFragment = "https://img.example/iiif/book?a=1&b=2#p1"
    XCTAssertEqual(
      TileURL.infoURL(from: withQueryAndFragment),
      "https://img.example/iiif/book/info.json?a=1&b=2#p1")
    XCTAssertEqual(
      TilePyramid.base("https://img.example/iiif/book/?a=1&b=2#p1"),
      "https://img.example/iiif/book?a=1&b=2#p1")

    // Earliest of '?' or '#' wins: a '?' inside a fragment stays in the fragment.
    let fragmentFirst = "https://img.example/iiif/book/#p1?notquery=1"
    XCTAssertEqual(TileURL.normalizedServiceBase(fragmentFirst), "https://img.example/iiif/book#p1?notquery=1")
    XCTAssertEqual(TileURL.infoURL(from: fragmentFirst), "https://img.example/iiif/book/info.json#p1?notquery=1")

    // Percent-encoded characters in both path and query/fragment stay verbatim without re-encoding.
    let encoded = "https://img.example/iiif/item%2Fpage?sig=abc%2Bdef%3D&exp=99#sec%201"
    XCTAssertEqual(
      TileURL.infoURL(from: encoded),
      "https://img.example/iiif/item%2Fpage/info.json?sig=abc%2Bdef%3D&exp=99#sec%201")

    // Root slash, relative path, scheme-only, host-only with query, and leading slash on suffix.
    XCTAssertEqual(TileURL.normalizedServiceBase("/"), "/")
    XCTAssertEqual(TileURL.normalizedServiceBase("/?token=t"), "/?token=t")
    XCTAssertEqual(TileURL.appendingPath("info.json", to: "/?token=t"), "/info.json?token=t")
    XCTAssertEqual(
      TileURL.appendingPath("/full/512,/0/default.jpg", to: "/iiif/book/?token=t"),
      "/iiif/book/full/512,/0/default.jpg?token=t")
    XCTAssertEqual(
      TileURL.appendingPath("info.json", to: "https://img.example?token=t"),
      "https://img.example/info.json?token=t")
    XCTAssertEqual(TileURL.normalizedServiceBase("https://"), "https://")
  }

  func testTileURLBestTileAndPyramidURLsPlaceSuffixBeforeQueryAndFragment() throws {
    let service = "https://img.example/iiif/book?token=t"
    let withSlashAndFrag = "https://img.example/iiif/book/?a=1&b=2#p1"

    XCTAssertEqual(
      TileURL.url(serviceID: service, region: .full, size: .exact(512, nil), format: "webp"),
      "https://img.example/iiif/book/full/512,/0/default.webp?token=t")
    XCTAssertEqual(
      TileURL.url(
        serviceID: withSlashAndFrag, region: .xywh(0, 0, 512, 512), size: .exact(256, nil)),
      "https://img.example/iiif/book/0,0,512,512/256,/0/default.jpg?a=1&b=2#p1")

    let tile = try XCTUnwrap(
      TileURL.bestTile(
        serviceID: service, tileWidth: 512, scaleFactor: 2, x: 2, y: 0,
        frameWidth: 2346, frameHeight: 3140))
    XCTAssertEqual(tile, "https://img.example/iiif/book/2048,0,298,1024/149,/0/default.jpg?token=t")

    let info = ServiceInfo(
      width: 2346, height: 3140, tileWidth: 512, tileHeight: 512,
      scaleFactors: [1, 2, 4], sizes: [1173],
      maxWidth: nil, maxHeight: nil, maxArea: nil, format: "jpg")
    let pyramid = TilePyramid(width: 2346, height: 3140, info: info)

    XCTAssertEqual(
      pyramid.tileURL(service: service, scale: 2, column: 1, row: 2, format: "jpg"),
      "https://img.example/iiif/book/1024,2048,1024,1024/512,/0/default.jpg?token=t")
    XCTAssertEqual(
      pyramid.tileURL(service: withSlashAndFrag, scale: 2, column: 2, row: 0, format: "webp"),
      "https://img.example/iiif/book/2048,0,298,1024/149,/0/default.webp?a=1&b=2#p1")
    XCTAssertEqual(
      pyramid.wholeURL(service: service, width: 1173, format: "jpg"),
      "https://img.example/iiif/book/full/1173,/0/default.jpg?token=t")
    XCTAssertEqual(
      pyramid.wholeURL(service: withSlashAndFrag, width: 1173, format: "webp"),
      "https://img.example/iiif/book/full/1173,/0/default.webp?a=1&b=2#p1")
  }

  func testImageServiceHostStopsAtSlashQueryOrFragment() {
    XCTAssertEqual(imageServiceHost(of: "https://img.example/iiif/book?token=t"), "img.example")
    XCTAssertEqual(imageServiceHost(of: "https://img.example?token=t"), "img.example")
    XCTAssertEqual(imageServiceHost(of: "https://img.example#frag"), "img.example")
    XCTAssertEqual(imageServiceHost(of: "https://img.example:8443?token=t#frag"), "img.example:8443")
    XCTAssertEqual(imageServiceHost(of: "https://img.example"), "img.example")
    XCTAssertEqual(imageServiceHost(of: "/iiif/book?next=https://other.example"), "")
    XCTAssertEqual(imageServiceHost(of: "/iiif/book"), "")
    XCTAssertEqual(imageServiceHost(of: ""), "")
  }

  // MARK: - Coarser tile scale fallback under maxVisibleTiles cap

  func testFittedVisibleTilesStepsToCoarserScaleWhenIdealExceedsCap() throws {
    let info = ServiceInfo(
      width: 4096, height: 4096, tileWidth: 128, tileHeight: 128,
      scaleFactors: [1, 2, 4], sizes: [],
      maxWidth: 512, maxHeight: nil, maxArea: nil, format: "jpg")
    let pyramid = TilePyramid(width: 4096, height: 4096, info: info)

    // Tile-derived widths (4096, 2048, 1024) all exceed maxWidth (512), so
    // arbitrary-sizing whole-image selection synthesizes the largest legal rung (512).
    XCTAssertEqual(pyramid.wholeLadder.first, 512)
    // Ideal scale is 1, whose 30x17 = 510 visible tiles exceed the 256-tile cap.
    XCTAssertEqual(pyramid.tileScale(needed: 3840), 1)
    XCTAssertTrue(
      pyramid.visibleTiles(
        scale: 1, panX: 0, panY: 0, zoom: 1, viewportWidth: 3840, viewportHeight: 2160
      ).isEmpty)

    // fittedVisibleTiles steps to scale 2 (15x9 = 135 <= 256 tiles), centered first.
    let fitted = try XCTUnwrap(
      pyramid.fittedVisibleTiles(
        needed: 3840, panX: 0, panY: 0, zoom: 1, viewportWidth: 3840, viewportHeight: 2160))
    XCTAssertEqual(fitted.scale, 2)
    XCTAssertEqual(fitted.tiles.count, 135)
    XCTAssertLessThanOrEqual(fitted.tiles.count, ServiceInfo.maxVisibleTiles)
    XCTAssertEqual(fitted.tiles.first?.column, 7)
    XCTAssertEqual(fitted.tiles.first?.row, 4)

    // Verify center-first distance ordering across all 135 tiles.
    let middleX = 3840.0 / 2.0
    let middleY = 2160.0 / 2.0
    var previousDistance = -1.0
    for tile in fitted.tiles {
      XCTAssertTrue((0..<15).contains(tile.column))
      XCTAssertTrue((0..<9).contains(tile.row))
      let box = pyramid.region(scale: fitted.scale, column: tile.column, row: tile.row)
      let dx = Double(box.x) + Double(box.width) / 2.0 - middleX
      let dy = Double(box.y) + Double(box.height) / 2.0 - middleY
      let distance = dx * dx + dy * dy
      XCTAssertGreaterThanOrEqual(distance, previousDistance)
      previousDistance = distance
    }
  }

  func testFittedVisibleTilesStepsMultipleScalesAndPreservesCapWhenNoScaleFits() throws {
    // Multi-step fallback: 8192x8192 with 128px tiles in 7680x4320 viewport:
    // scale 1 -> 60x34 = 2040 (> 256), scale 2 -> 30x17 = 510 (> 256), scale 4 -> 15x9 = 135 (<= 256).
    let multiInfo = ServiceInfo(
      width: 8192, height: 8192, tileWidth: 128, tileHeight: 128,
      scaleFactors: [1, 2, 4, 8], sizes: [],
      maxWidth: 512, maxHeight: nil, maxArea: nil, format: "jpg")
    let multiPyramid = TilePyramid(width: 8192, height: 8192, info: multiInfo)
    let multiFitted = try XCTUnwrap(
      multiPyramid.fittedVisibleTiles(
        needed: 7680, panX: 0, panY: 0, zoom: 1, viewportWidth: 7680, viewportHeight: 4320))
    XCTAssertEqual(multiFitted.scale, 4)
    XCTAssertEqual(multiFitted.tiles.count, 135)

    // Only scale 1 advertised (510 > 256): returns nil and preserves the 256-tile cap.
    let singleScaleInfo = ServiceInfo(
      width: 4096, height: 4096, tileWidth: 128, tileHeight: 128,
      scaleFactors: [1], sizes: [],
      maxWidth: 512, maxHeight: nil, maxArea: nil, format: "jpg")
    let singleScalePyramid = TilePyramid(width: 4096, height: 4096, info: singleScaleInfo)
    XCTAssertNil(
      singleScalePyramid.fittedVisibleTiles(
        needed: 3840, panX: 0, panY: 0, zoom: 1, viewportWidth: 3840, viewportHeight: 2160))

    // When ideal scale already fits within the cap, do not step down to a coarser scale.
    let idealFits = try XCTUnwrap(
      multiPyramid.fittedVisibleTiles(
        needed: 8192, panX: 0, panY: 0, zoom: 1, viewportWidth: 1024, viewportHeight: 1024))
    XCTAssertEqual(idealFits.scale, 1)
    XCTAssertEqual(idealFits.tiles.count, 64)

    // Panned completely off-screen returns nil instead of stepping to a coarser tile.
    let smallInfo = ServiceInfo(
      width: 1000, height: 1000, tileWidth: 512, tileHeight: 512,
      scaleFactors: [1, 2, 4], sizes: [],
      maxWidth: nil, maxHeight: nil, maxArea: nil, format: "jpg")
    let smallPyramid = TilePyramid(width: 1000, height: 1000, info: smallInfo)
    XCTAssertNil(
      smallPyramid.fittedVisibleTiles(
        needed: 1000, panX: -1025, panY: 0, zoom: 1, viewportWidth: 800, viewportHeight: 600))

    // Without advertised tiles, fittedVisibleTiles returns nil.
    let noTiles = TilePyramid(width: 4096, height: 4096)
    XCTAssertNil(
      noTiles.fittedVisibleTiles(
        needed: 3840, panX: 0, panY: 0, zoom: 1, viewportWidth: 3840, viewportHeight: 2160))
  }

  // MARK: - Size-limited IIIF services & whole-image / constrained max fallback

  func testCappedLevel2ServiceSynthesizesLegalWholeImageFallbackForCompositorAndThumbnails() throws {
    let json = """
      {
        "@context": "http://iiif.io/api/image/3/context.json",
        "type": "ImageService3",
        "profile": "level2",
        "width": 4096,
        "height": 4096,
        "maxWidth": 512,
        "tiles": [{"width": 128, "scaleFactors": [1]}]
      }
      """
    let info = try XCTUnwrap(ServiceInfo.parse(json))
    let pyramid = TilePyramid(width: 4096, height: 4096, info: info)

    // Tile grid at scale 1 requires 1024 tiles (> 256 cap), returning nil.
    XCTAssertNil(
      pyramid.fittedVisibleTiles(
        needed: 4096, panX: 0, panY: 0, zoom: 1, viewportWidth: 4096, viewportHeight: 4096))

    // Legal whole-image ladder is synthesized independently of tile scaleFactors.
    XCTAssertEqual(pyramid.wholeLadder.first, 512)
    XCTAssertEqual(pyramid.wholeWidth(atLeast: 4096) { _ in false }, 512)

    // Compositor request planner selects the legal 512px whole-image fallback instead of nothing.
    let plan = CompositorRequestPlan.plan(
      pyramid: pyramid,
      viewportW: 4096, viewportH: 4096,
      panX: 0, panY: 0, zoom: 1, density: 1,
      tileGate: .open, wholeGate: .open,
      unusable: { _, _ in false })
    XCTAssertEqual(plan.mode, .whole(width: 512))
    XCTAssertTrue(plan.degraded)
    XCTAssertEqual(plan.copyWidths.last, 512)

    let opening = CompositorRequestPlan.openingURLs(
      serviceID: "https://img.example/iiif/capped",
      pyramid: pyramid, viewportW: 800, viewportH: 800, density: 1, format: info.format,
      unusable: { _, _ in false })
    XCTAssertEqual(opening.last, "https://img.example/iiif/capped/full/512,/0/default.jpg")

    // Thumbnail and largest candidates produce legal capped requests (never empty).
    let thumb200 = ServiceImageCandidate.thumbnailCandidates(info: info, deviceWidth: 200)
    XCTAssertEqual(thumb200.first?.width, 256)
    XCTAssertEqual(thumb200.first?.path, "full/256,/0/default.jpg")
    let thumb800 = ServiceImageCandidate.thumbnailCandidates(info: info, deviceWidth: 800)
    XCTAssertEqual(thumb800.first?.width, 512)
    XCTAssertEqual(thumb800.first?.path, "full/512,/0/default.jpg")
    let largest = ServiceImageCandidate.largestCandidates(info: info, fallbackWidth: 1000)
    XCTAssertEqual(largest.first?.width, 512)
    XCTAssertEqual(largest.first?.path, "full/512,/0/default.jpg")

    // Portrait maxWidth implicitly constrains height, and maxArea constrains total pixels.
    let portraitInfo = try XCTUnwrap(
      ServiceInfo.parse(
        #"{"@context":"http://iiif.io/api/image/3/context.json","type":"ImageService3","profile":"level2","width":1000,"height":4000,"maxWidth":500,"tiles":[{"width":128,"scaleFactors":[1,2]}]}"#
      ))
    let portraitPyramid = TilePyramid(width: 1000, height: 4000, info: portraitInfo)
    XCTAssertEqual(portraitPyramid.wholeLadder.first, 125)  // 125x500 fits implicit maxHeight 500

    let areaInfo = try XCTUnwrap(
      ServiceInfo.parse(
        #"{"@context":"http://iiif.io/api/image/3/context.json","type":"ImageService3","profile":"level2","width":4000,"height":4000,"maxArea":250000,"tiles":[{"width":128,"scaleFactors":[1,2]}]}"#
      ))
    let areaPyramid = TilePyramid(width: 4000, height: 4000, info: areaInfo)
    XCTAssertEqual(areaPyramid.wholeLadder.first, 500)  // 500x500 == 250,000
  }

  func testCappedLevel0ImageAPI3ServiceUsesConstrainedMaxForCompositorAndThumbnails() throws {
    let json = """
      {
        "@context": "http://iiif.io/api/image/3/context.json",
        "type": "ImageService3",
        "profile": "level0",
        "width": 4096,
        "height": 4096,
        "maxWidth": 512,
        "tiles": [{"width": 128, "scaleFactors": [1]}]
      }
      """
    let info = try XCTUnwrap(ServiceInfo.parse(json))
    let pyramid = TilePyramid(width: 4096, height: 4096, info: info)

    XCTAssertTrue(pyramid.wholeSizeLadder.isEmpty)
    XCTAssertTrue(pyramid.canRequestWholeMax)
    XCTAssertEqual(pyramid.wholeMaxPath(format: info.format), "full/max/0/default.jpg")

    // When the only tile scale exceeds 256 tiles, compositor falls back to constrained `max`.
    let plan = CompositorRequestPlan.plan(
      pyramid: pyramid,
      viewportW: 4096, viewportH: 4096,
      panX: 0, panY: 0, zoom: 1, density: 1,
      tileGate: .open, wholeGate: .open,
      unusable: { _, _ in false })
    XCTAssertEqual(plan.mode, .wholeMax)
    XCTAssertTrue(plan.copyWholeMax)
    XCTAssertTrue(plan.degraded)

    let opening = CompositorRequestPlan.openingURLs(
      serviceID: "https://img.example/iiif/level0",
      pyramid: pyramid, viewportW: 800, viewportH: 800, density: 1, format: info.format,
      unusable: { _, _ in false })
    XCTAssertEqual(opening, ["https://img.example/iiif/level0/full/max/0/default.jpg"])

    // Thumbnail and largest candidates select constrained `max`.
    let thumb = ServiceImageCandidate.thumbnailCandidates(info: info, deviceWidth: 256)
    XCTAssertEqual(thumb, [ServiceImageCandidate(width: 0, height: 0, path: "full/max/0/default.jpg")])
    let largest = ServiceImageCandidate.largestCandidates(info: info, fallbackWidth: 800)
    XCTAssertEqual(largest, [ServiceImageCandidate(width: 0, height: 0, path: "full/max/0/default.jpg")])

    // Malformed max limits still refuse `max` conservatively.
    let badLimit = try XCTUnwrap(
      ServiceInfo.parse(
        #"{"@context":"http://iiif.io/api/image/3/context.json","type":"ImageService3","profile":"level0","width":4096,"height":4096,"maxWidth":0}"#
      ))
    XCTAssertFalse(TilePyramid(width: 4096, height: 4096, info: badLimit).canRequestWholeMax)
  }
}
