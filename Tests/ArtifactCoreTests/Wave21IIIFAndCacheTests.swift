import XCTest

@testable import ArtifactCore

/// Wave 21 WP-21G regression coverage for Audit #26 Findings #16–#20:
/// - #16: Overflow-safe failable `TileURL.bestTile`
/// - #17: Rectangular IIIF tiles (`tileWidth` × `tileHeight`) across `ServiceInfo` and `TilePyramid`
/// - #18: Structural IIIF WebP capability inspection (`extraFormats` & 2.x `profile` objects)
/// - #19: Linear deduplication and precomputed `scaleFactors` / `wholeLadder`
/// - #20: Bounded LRU `ServiceInfoCache` and `HostHealthCache`
final class Wave21IIIFAndCacheTests: XCTestCase {
  let service = "https://iiif.example.org/image/item-1"

  // MARK: - Finding #16: Overflow-safe failable TileURL.bestTile

  func testBestTileValidSquareAndRectangularTilesAndEdgeClipping() throws {
    let square = try XCTUnwrap(
      TileURL.bestTile(
        serviceID: service + "/", tileWidth: 512, scaleFactor: 2, x: 2, y: 0,
        frameWidth: 2346, frameHeight: 3140, format: "webp"))
    XCTAssertEqual(square, service + "/2048,0,298,1024/149,/0/default.webp")

    // Rectangular 512x256 tile: row 1 begins at y = 256 * 2 = 512.
    let rectInterior = try XCTUnwrap(
      TileURL.bestTile(
        serviceID: service, tileWidth: 512, tileHeight: 256, scaleFactor: 2, x: 1, y: 1,
        frameWidth: 2346, frameHeight: 3140))
    XCTAssertEqual(rectInterior, service + "/1024,512,1024,512/512,/0/default.jpg")

    // Bottom-right edge tile on rectangular grid (row 6 at scale 2 starts at y = 3072, clipped to h = 68).
    let rectCorner = try XCTUnwrap(
      TileURL.bestTile(
        serviceID: service, tileWidth: 512, tileHeight: 256, scaleFactor: 2, x: 2, y: 6,
        frameWidth: 2346, frameHeight: 3140))
    XCTAssertEqual(rectCorner, service + "/2048,3072,298,68/149,/0/default.jpg")
  }

  func testBestTileRejectsInvalidInputsAndOutOfBoundsCoordinates() {
    XCTAssertNil(
      TileURL.bestTile(
        serviceID: service, tileWidth: 512, scaleFactor: 0, x: 0, y: 0, frameWidth: 1000, frameHeight: 1000))
    XCTAssertNil(
      TileURL.bestTile(
        serviceID: service, tileWidth: 512, scaleFactor: -2, x: 0, y: 0, frameWidth: 1000, frameHeight: 1000))
    XCTAssertNil(
      TileURL.bestTile(
        serviceID: service, tileWidth: 0, scaleFactor: 1, x: 0, y: 0, frameWidth: 1000, frameHeight: 1000))
    XCTAssertNil(
      TileURL.bestTile(
        serviceID: service, tileWidth: -512, scaleFactor: 1, x: 0, y: 0, frameWidth: 1000, frameHeight: 1000))
    XCTAssertNil(
      TileURL.bestTile(
        serviceID: service, tileWidth: 512, tileHeight: 0, scaleFactor: 1, x: 0, y: 0,
        frameWidth: 1000, frameHeight: 1000))
    XCTAssertNil(
      TileURL.bestTile(
        serviceID: service, tileWidth: 512, tileHeight: -1, scaleFactor: 1, x: 0, y: 0,
        frameWidth: 1000, frameHeight: 1000))
    XCTAssertNil(
      TileURL.bestTile(
        serviceID: service, tileWidth: 512, scaleFactor: 1, x: -1, y: 0, frameWidth: 1000, frameHeight: 1000))
    XCTAssertNil(
      TileURL.bestTile(
        serviceID: service, tileWidth: 512, scaleFactor: 1, x: 0, y: -1, frameWidth: 1000, frameHeight: 1000))
    XCTAssertNil(
      TileURL.bestTile(
        serviceID: service, tileWidth: 512, scaleFactor: 1, x: 0, y: 0, frameWidth: 0, frameHeight: 1000))
    XCTAssertNil(
      TileURL.bestTile(
        serviceID: service, tileWidth: 512, scaleFactor: 1, x: 0, y: 0, frameWidth: 1000, frameHeight: 0))

    // Exact edge and past-edge coordinates must return nil (regionX >= frameWidth or regionY >= frameHeight).
    XCTAssertNil(
      TileURL.bestTile(
        serviceID: service, tileWidth: 512, scaleFactor: 1, x: 2, y: 0, frameWidth: 1024, frameHeight: 1024))
    XCTAssertNil(
      TileURL.bestTile(
        serviceID: service, tileWidth: 512, tileHeight: 256, scaleFactor: 1, x: 0, y: 4,
        frameWidth: 1024, frameHeight: 1024))
    XCTAssertNil(
      TileURL.bestTile(
        serviceID: service, tileWidth: 512, scaleFactor: 2, x: 3, y: 0, frameWidth: 2346, frameHeight: 3140))
  }

  func testBestTileHandlesOverflowAndLargeCeilingDivisionWithoutTrapping() throws {
    // scaledW / scaledH multiplication overflow
    XCTAssertNil(
      TileURL.bestTile(
        serviceID: service, tileWidth: 512, scaleFactor: Int.max, x: 0, y: 0,
        frameWidth: 2346, frameHeight: 3140))
    XCTAssertNil(
      TileURL.bestTile(
        serviceID: service, tileWidth: 64, tileHeight: Int.max, scaleFactor: 2, x: 0, y: 0,
        frameWidth: 2346, frameHeight: 3140))
    // regionX / regionY multiplication overflow
    XCTAssertNil(
      TileURL.bestTile(
        serviceID: service, tileWidth: 512, scaleFactor: 2, x: Int.max, y: 0,
        frameWidth: Int.max, frameHeight: Int.max))
    XCTAssertNil(
      TileURL.bestTile(
        serviceID: service, tileWidth: 512, tileHeight: 256, scaleFactor: 2, x: 0, y: Int.max,
        frameWidth: Int.max, frameHeight: Int.max))

    // Overflow-free ceiling division: regionW = Int.max, scaleFactor = 1 -> sizeW = Int.max.
    let fullIntMax = try XCTUnwrap(
      TileURL.bestTile(
        serviceID: service, tileWidth: Int.max, scaleFactor: 1, x: 0, y: 0,
        frameWidth: Int.max, frameHeight: 100))
    XCTAssertEqual(fullIntMax, "\(service)/0,0,\(Int.max),100/\(Int.max),/0/default.jpg")

    // Overflow-free ceiling division: regionW = Int.max, scaleFactor = Int.max -> sizeW = 1.
    let singlePixel = try XCTUnwrap(
      TileURL.bestTile(
        serviceID: service, tileWidth: 1, scaleFactor: Int.max, x: 0, y: 0,
        frameWidth: Int.max, frameHeight: Int.max))
    XCTAssertEqual(singlePixel, "\(service)/0,0,\(Int.max),\(Int.max)/1,/0/default.jpg")
  }

  // MARK: - Finding #17: Rectangular IIIF tiles (tileWidth x tileHeight)

  func testServiceInfoParsesRectangularTilesDefaultsOmittedHeightAndRejectsDegenerateHeight() throws {
    let rect = try XCTUnwrap(
      ServiceInfo.parse(
        #"{"width":2346,"height":3140,"tiles":[{"width":512,"height":256,"scaleFactors":[1,2,4]}]}"#))
    XCTAssertEqual(rect.tileWidth, 512)
    XCTAssertEqual(rect.tileHeight, 256)
    XCTAssertEqual(rect.scaleFactors, [1, 2, 4])

    // Omitted height defaults to tileWidth.
    let omittedHeight = try XCTUnwrap(
      ServiceInfo.parse(
        #"{"width":2346,"height":3140,"tiles":[{"width":512,"scaleFactors":[1,2]}]}"#))
    XCTAssertEqual(omittedHeight.tileWidth, 512)
    XCTAssertEqual(omittedHeight.tileHeight, 512)
    XCTAssertEqual(omittedHeight.scaleFactors, [1, 2])

    // Boundary minimumTileWidth (64) is accepted.
    let boundary = try XCTUnwrap(
      ServiceInfo.parse(
        #"{"width":1000,"height":1000,"tiles":[{"width":512,"height":64,"scaleFactors":[1]}]}"#))
    XCTAssertEqual(boundary.tileWidth, 512)
    XCTAssertEqual(boundary.tileHeight, 64)

    // Degenerate or invalid explicit heights reject the tile entry so grids cannot blow up.
    for badHeightJSON in [
      #"{"width":2346,"height":3140,"tiles":[{"width":512,"height":1,"scaleFactors":[1,2]}]}"#,
      #"{"width":2346,"height":3140,"tiles":[{"width":512,"height":63,"scaleFactors":[1,2]}]}"#,
      #"{"width":2346,"height":3140,"tiles":[{"width":512,"height":0,"scaleFactors":[1,2]}]}"#,
      #"{"width":2346,"height":3140,"tiles":[{"width":512,"height":-256,"scaleFactors":[1,2]}]}"#,
      #"{"width":2346,"height":3140,"tiles":[{"width":512,"height":"256","scaleFactors":[1,2]}]}"#,
      #"{"width":2346,"height":3140,"tiles":[{"width":512,"height":null,"scaleFactors":[1,2]}]}"#,
      #"{"width":2346,"height":3140,"tiles":[{"width":1,"height":512,"scaleFactors":[1,2]}]}"#,
    ] {
      let parsed = try XCTUnwrap(ServiceInfo.parse(badHeightJSON))
      XCTAssertNil(parsed.tileWidth, "Expected nil tileWidth for \(badHeightJSON)")
      XCTAssertNil(parsed.tileHeight, "Expected nil tileHeight for \(badHeightJSON)")
      XCTAssertTrue(parsed.scaleFactors.isEmpty, "Expected empty scaleFactors for \(badHeightJSON)")
      let pyramid = TilePyramid(width: parsed.width, height: parsed.height, info: parsed)
      XCTAssertFalse(pyramid.hasTiles)
      XCTAssertEqual(pyramid.tileWidth, 0)
      XCTAssertEqual(pyramid.tileHeight, 0)
      XCTAssertEqual(pyramid.columns(scale: 1), 0)
      XCTAssertEqual(pyramid.rows(scale: 1), 0)
    }
  }

  func testTilePyramidUsesIndependentTileWidthAndTileHeightSpans() throws {
    let info = try XCTUnwrap(
      ServiceInfo.parse(
        #"{"width":2346,"height":3140,"tiles":[{"width":512,"height":256,"scaleFactors":[1,2,4]}]}"#))
    let pyramid = TilePyramid(width: 2346, height: 3140, info: info)
    XCTAssertTrue(pyramid.hasTiles)
    XCTAssertEqual(pyramid.tileWidth, 512)
    XCTAssertEqual(pyramid.tileHeight, 256)

    // Independent column & row counts
    XCTAssertEqual(pyramid.columns(scale: 1), 5)  // ceil(2346 / 512)
    XCTAssertEqual(pyramid.rows(scale: 1), 13)  // ceil(3140 / 256)
    XCTAssertEqual(pyramid.columns(scale: 2), 3)  // ceil(2346 / 1024)
    XCTAssertEqual(pyramid.rows(scale: 2), 7)  // ceil(3140 / 512)

    // Row 1 starts at y = 256, not 512.
    let row1 = pyramid.region(scale: 1, column: 0, row: 1)
    XCTAssertEqual(row1.x, 0)
    XCTAssertEqual(row1.y, 256)
    XCTAssertEqual(row1.width, 512)
    XCTAssertEqual(row1.height, 256)

    // Bottom-right corner clipped cleanly on independent axes.
    let last = pyramid.region(scale: 1, column: 4, row: 12)
    XCTAssertEqual(last.x, 2048)
    XCTAssertEqual(last.y, 3072)
    XCTAssertEqual(last.width, 298)
    XCTAssertEqual(last.height, 68)

    // Scale 2 rectangular tile URL
    XCTAssertEqual(
      pyramid.tileURL(service: service, scale: 2, column: 1, row: 2, format: "jpg"),
      service + "/1024,1024,1024,512/512,/0/default.jpg")

    // Visible tiles use independent horizontal (512) and vertical (256) spans:
    // viewport 1024x512 panned by y = -256 shows columns 0..1 and rows 1..2 (4 tiles).
    let visible = pyramid.visibleTiles(
      scale: 1, panX: 0, panY: -256, zoom: 1, viewportWidth: 1024, viewportHeight: 512)
    XCTAssertEqual(visible.count, 4)
    XCTAssertEqual(Set(visible.map(\.column)), [0, 1])
    XCTAssertEqual(Set(visible.map(\.row)), [1, 2])

    // Tall rectangular tiles (width 256 < height 512)
    let tallInfo = try XCTUnwrap(
      ServiceInfo.parse(
        #"{"width":1000,"height":1200,"tiles":[{"width":256,"height":512,"scaleFactors":[1,2]}]}"#))
    let tall = TilePyramid(width: 1000, height: 1200, info: tallInfo)
    XCTAssertEqual(tall.columns(scale: 1), 4)  // ceil(1000 / 256)
    XCTAssertEqual(tall.rows(scale: 1), 3)  // ceil(1200 / 512)
    let tallRegion = tall.region(scale: 1, column: 1, row: 2)
    XCTAssertEqual(tallRegion.x, 256)
    XCTAssertEqual(tallRegion.y, 1024)
    XCTAssertEqual(tallRegion.width, 256)
    XCTAssertEqual(tallRegion.height, 176)
  }

  // MARK: - Finding #18: Structural IIIF WebP capability inspection

  func testWebPDetectionUsesIIIFStructureOnly() throws {
    // IIIF Image API 3.0: top-level extraFormats
    let v3WebP = try XCTUnwrap(
      ServiceInfo.parse(#"{"width":1000,"height":1000,"extraFormats":["tif","webp","png"]}"#))
    XCTAssertEqual(v3WebP.format, "webp")

    // Escaped JSON string literal inside extraFormats
    let v3Escaped = try XCTUnwrap(
      ServiceInfo.parse(#"{"width":1000,"height":1000,"extraFormats":["\u0077ebp"]}"#))
    XCTAssertEqual(v3Escaped.format, "webp")

    let v3NoWebP = try XCTUnwrap(
      ServiceInfo.parse(#"{"width":1000,"height":1000,"extraFormats":["tif","gif"]}"#))
    XCTAssertEqual(v3NoWebP.format, "jpg")

    // IIIF Image API 2.x: profile array containing object with formats array
    let v2WebP = try XCTUnwrap(
      ServiceInfo.parse(
        #"{"width":1000,"height":1000,"profile":["http://iiif.io/api/image/2/level2.json",{"formats":["jpg","webp"],"qualities":["default"]}]}"#))
    XCTAssertEqual(v2WebP.format, "webp")

    // Multiple objects in profile array
    let v2MultiObj = try XCTUnwrap(
      ServiceInfo.parse(
        #"{"width":1000,"height":1000,"profile":["http://iiif.io/api/image/2/level2.json",{"qualities":["gray"]},{"formats":["png","webp"]}]}"#))
    XCTAssertEqual(v2MultiObj.format, "webp")

    let v2NoWebP = try XCTUnwrap(
      ServiceInfo.parse(
        #"{"width":1000,"height":1000,"profile":["http://iiif.io/api/image/2/level2.json",{"formats":["jpg","png"]}]}"#))
    XCTAssertEqual(v2NoWebP.format, "jpg")

    // False positives: "webp" appearing outside IIIF format capability lists must stay "jpg".
    for nonWebPJSON in [
      #"{"id":"https://example.org/\"webp\"/img","width":1000,"height":1000}"#,
      #"{"attribution":"Prefer \"webp\" where available","width":1000,"height":1000}"#,
      #"{"label":{"en":["\"webp\""]},"width":1000,"height":1000}"#,
      #"{"extraQualities":["webp"],"extraFeatures":["webp"],"width":1000,"height":1000}"#,
      #"{"profile":"webp","width":1000,"height":1000}"#,
      #"{"profile":["http://iiif.io/api/image/2/level2.json","webp"],"width":1000,"height":1000}"#,
      #"{"profile":["http://iiif.io/api/image/2/level2.json",{"qualities":["webp"],"supports":["webp"]}],"width":1000,"height":1000}"#,
      #"{"other":{"formats":["webp"]},"width":1000,"height":1000}"#,
      #"{"extraFormats":"webp","width":1000,"height":1000}"#,
      #"{"extraFormats":["WEBP","webp2","image/webp"],"width":1000,"height":1000}"#,
    ] {
      let parsed = try XCTUnwrap(ServiceInfo.parse(nonWebPJSON))
      XCTAssertEqual(parsed.format, "jpg", "Unexpected webp detection for \(nonWebPJSON)")
    }
  }

  // MARK: - Finding #19: O(k) dedup & precomputed cached scaleFactors / wholeLadder

  func testWholeLadderDeduplicatesManyWidthsLinearlyAndCachesProperties() {
    var manySizes: [Int] = []
    manySizes.reserveCapacity(10_000)
    for i in 0..<10_000 {
      // Mix served duplicates (100..2000) and unserved duplicates (> maxWidth 2500).
      let bucket = i % 5
      switch bucket {
      case 0: manySizes.append(500)
      case 1: manySizes.append(2000)
      case 2: manySizes.append(1000)
      case 3: manySizes.append(4000)
      default: manySizes.append(250)
      }
    }
    let info = ServiceInfo(
      width: 4000, height: 3000, tileWidth: 512, tileHeight: 512,
      scaleFactors: [8, 1, 4, 2, 4, 1, 8, 2],
      sizes: manySizes, maxWidth: 2500, maxHeight: nil, maxArea: nil, format: "jpg")
    let pyramid = TilePyramid(width: 4000, height: 3000, info: info)

    XCTAssertEqual(pyramid.scaleFactors, [1, 2, 4, 8])
    XCTAssertEqual(pyramid.wholeLadder, [2000, 1000, 500, 250])
    // Repeated queries use the cached arrays consistently.
    XCTAssertEqual(pyramid.wholeWidth(atLeast: 900) { _ in false }, 1000)
    XCTAssertEqual(pyramid.wholeWidth(atLeast: 900) { $0 == 1000 }, 2000)
    XCTAssertEqual(pyramid.tileScale(needed: 1000), 4)
  }

  // MARK: - Finding #20: Bounded LRU ServiceInfoCache & HostHealthCache

  private func makeInfo(sizesCount: Int = 0, factorsCount: Int = 0, width: Int = 1000) -> ServiceInfo {
    ServiceInfo(
      width: width, height: 1000, tileWidth: 512, tileHeight: 512,
      scaleFactors: Array(repeating: 1, count: factorsCount),
      sizes: Array(repeating: 500, count: sizesCount),
      maxWidth: nil, maxHeight: nil, maxArea: nil, format: "jpg")
  }

  func testServiceInfoCacheEntryCapLRUEvictionAndRecencyPromotion() {
    XCTAssertEqual(ServiceInfoCache.maxEntries, 128)
    XCTAssertEqual(ServiceInfoCache.maxWeight, 8_192)

    var cache = ServiceInfoCache(maxEntries: 3, maxWeight: 100)
    cache.set("https://a", info: makeInfo(width: 100))
    cache.set("https://b", info: makeInfo(width: 200))
    cache.set("https://c", info: makeInfo(width: 300))
    XCTAssertEqual(cache.count, 3)
    XCTAssertEqual(cache.totalWeight, 3)

    // Promote "https://a" to MRU; "https://b" becomes LRU.
    XCTAssertEqual(cache.get("https://a")?.width, 100)

    // Inserting "https://d" must evict "https://b", retaining "a", "c", "d".
    cache.set("https://d", info: makeInfo(width: 400))
    XCTAssertEqual(cache.count, 3)
    XCTAssertNil(cache.get("https://b"))
    XCTAssertEqual(cache.get("https://a")?.width, 100)
    XCTAssertEqual(cache.get("https://c")?.width, 300)
    XCTAssertEqual(cache.get("https://d")?.width, 400)

    // Default entry cap (128): inserting 140 distinct entries retains the newest 128.
    var full = ServiceInfoCache()
    for i in 0..<140 {
      full.set("https://svc/\(i)", info: makeInfo(width: i + 1))
    }
    XCTAssertEqual(full.count, ServiceInfoCache.maxEntries)
    XCTAssertNil(full.get("https://svc/0"))
    XCTAssertNil(full.get("https://svc/11"))
    XCTAssertEqual(full.get("https://svc/12")?.width, 13)
    XCTAssertEqual(full.get("https://svc/139")?.width, 140)
  }

  func testServiceInfoCacheWeightCapOverwriteAndOversizedEntry() {
    var cache = ServiceInfoCache(maxEntries: 10, maxWeight: 10)
    // Weight = 1 + 3 + 1 = 5
    cache.set("https://a", info: makeInfo(sizesCount: 3, factorsCount: 1, width: 100))
    // Weight = 1 + 2 + 1 = 4 -> totalWeight = 9
    cache.set("https://b", info: makeInfo(sizesCount: 2, factorsCount: 1, width: 200))
    XCTAssertEqual(cache.count, 2)
    XCTAssertEqual(cache.totalWeight, 9)

    // Adding weight 4 evicts "a" (5) -> remaining "b" (4) + "c" (4) = 8 <= 10.
    cache.set("https://c", info: makeInfo(sizesCount: 2, factorsCount: 1, width: 300))
    XCTAssertNil(cache.get("https://a"))
    XCTAssertEqual(cache.count, 2)
    XCTAssertEqual(cache.totalWeight, 8)

    // Overwriting "b" with a heavier entry (weight 8) deduplicates "b" and evicts "c".
    cache.set("https://b", info: makeInfo(sizesCount: 6, factorsCount: 1, width: 250))
    XCTAssertEqual(cache.count, 1)
    XCTAssertEqual(cache.totalWeight, 8)
    XCTAssertEqual(cache.get("https://b")?.width, 250)
    XCTAssertNil(cache.get("https://c"))

    // Single entry exceeding maxWeight (11 > 10) is not cached and does not evict existing entries.
    cache.set("https://huge", info: makeInfo(sizesCount: 10, factorsCount: 0, width: 999))
    XCTAssertNil(cache.get("https://huge"))
    XCTAssertEqual(cache.count, 1)
    XCTAssertEqual(cache.totalWeight, 8)
    XCTAssertEqual(cache.get("https://b")?.width, 250)

    // Overwriting existing key "b" with oversized entry removes stale "b" without caching oversized entry.
    cache.set("https://b", info: makeInfo(sizesCount: 10, factorsCount: 0, width: 999))
    XCTAssertNil(cache.get("https://b"))
    XCTAssertEqual(cache.count, 0)
    XCTAssertEqual(cache.totalWeight, 0)
  }

  func testHostHealthCacheCapsIdleHostsAndPreservesActiveHosts() {
    XCTAssertEqual(HostHealthCache.maxEntries, 64)

    var cache = HostHealthCache(maxEntries: 3)
    let h1 = cache.getOrCreate("h1.example")
    let h2 = cache.getOrCreate("h2.example")
    let h3 = cache.getOrCreate("h3.example")
    XCTAssertEqual(cache.count, 3)

    // Mark h1 in-flight and h2 active via external reading callback.
    h1.began(.tile, probe: false)
    let isActive: (HostHealth) -> Bool = { $0.name == "h2.example" }

    // Inserting h4 must skip active h1 and h2, evicting idle h3 instead.
    let h4 = cache.getOrCreate("h4.example", isActive: isActive)
    XCTAssertEqual(cache.count, 3)
    XCTAssertTrue(cache.getOrCreate("h1.example", isActive: isActive) === h1)
    XCTAssertTrue(cache.getOrCreate("h2.example", isActive: isActive) === h2)
    XCTAssertTrue(cache.getOrCreate("h4.example", isActive: isActive) === h4)
    // h3 was evicted, so asking for it creates a new instance.
    let h3New = cache.getOrCreate("h3.example", isActive: isActive)
    XCTAssertFalse(h3New === h3)

    // When all existing hosts are active, inserting past maxEntries preserves all active hosts.
    h3New.began(.whole, probe: false)
    let h5 = cache.getOrCreate("h5.example", isActive: isActive)
    XCTAssertEqual(cache.count, 4)
    h5.began(.tile, probe: false)
    XCTAssertTrue(cache.getOrCreate("h1.example", isActive: isActive) === h1)
    XCTAssertTrue(cache.getOrCreate("h2.example", isActive: isActive) === h2)
    XCTAssertTrue(cache.getOrCreate("h3.example", isActive: isActive) === h3New)
    XCTAssertTrue(cache.getOrCreate("h5.example", isActive: isActive) === h5)

    // Once active hosts finish, cache drains idle excess entries back to maxEntries.
    h1.finished(.tile, outcome: .answered(latency: 50), probe: false, now: 100)
    h3New.finished(.whole, outcome: .answered(latency: 50), probe: false, now: 100)
    _ = cache.getOrCreate("h5.example", isActive: isActive)
    XCTAssertEqual(cache.count, 3)
    // Oldest idle host (h1) was evicted while h2 (active), h3New, and h5 remained.
    XCTAssertTrue(cache.getOrCreate("h2.example", isActive: isActive) === h2)
    XCTAssertTrue(cache.getOrCreate("h3.example", isActive: isActive) === h3New)
    XCTAssertTrue(cache.getOrCreate("h5.example", isActive: isActive) === h5)
    XCTAssertFalse(cache.getOrCreate("h1.example", isActive: isActive) === h1)

    // Default cap (64) bounds idle hosts across > 64 distinct hosts.
    var full = HostHealthCache()
    var firstHost: HostHealth?
    for i in 0..<80 {
      let host = full.getOrCreate("host-\(i).example")
      if i == 0 { firstHost = host }
    }
    XCTAssertEqual(full.count, HostHealthCache.maxEntries)
    XCTAssertFalse(full.getOrCreate("host-0.example") === firstHost)
  }
}
