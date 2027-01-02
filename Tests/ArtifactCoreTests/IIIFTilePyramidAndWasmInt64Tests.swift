import DOMBuilder
import EmbeddedSwiftUtilities
import HTMLBuilder
import XCTest

@testable import ArtifactCore

/// Regression coverage for 64-bit IIIF limits, tile pyramids, and vertical-script scrolling:
/// - `parseInt64` / `int64ToString` and 64-bit `maxArea` enforcement +
///   conservative rejection of malformed present limits.
/// - IIIF `maxWidth` without `maxHeight` implicitly constrains height to
///   `maxWidth` (`maxHeight ?? maxWidth`).
/// - IIIF API version detection, complete `(width, height)` size pairs,
///   all tile geometry groups, exact edge-tile API 3 sizing, and `max` fallback.
/// - `ArtifactView` CSS preserves dual-axis scrolling for vertical-script
///   quote/page panes.
final class IIIFTilePyramidAndWasmInt64Tests: XCTestCase {
  // MARK: - Int64 parsing & maxArea limits

  func testParseInt64AndInt64ToStringHandleWasm64Boundaries() {
    XCTAssertEqual(parseInt64("0"), 0)
    XCTAssertEqual(parseInt64("-0"), 0)
    XCTAssertEqual(parseInt64("2500000000"), 2_500_000_000)
    XCTAssertEqual(parseInt64("9223372036854775807"), Int64.max)
    XCTAssertEqual(parseInt64("-9223372036854775808"), Int64.min)
    XCTAssertNil(parseInt64("9223372036854775808"))
    XCTAssertNil(parseInt64("-9223372036854775809"))
    XCTAssertNil(parseInt64(""))
    XCTAssertNil(parseInt64("-"))
    XCTAssertNil(parseInt64("+2500000000"))
    XCTAssertNil(parseInt64(" 2500000000"))
    XCTAssertNil(parseInt64("2500000000.0"))
    XCTAssertNil(parseInt64("25e8"))
    XCTAssertEqual(int64ToString(2_500_000_000), "2500000000")
    XCTAssertEqual(int64ToString(Int64.max), "9223372036854775807")
    XCTAssertEqual(int64ToString(Int64.min), "-9223372036854775808")
  }

  func testMaxAreaAboveInt32MaxConstrains60000x60000Image() throws {
    let json =
      #"{"@context":"http://iiif.io/api/image/3/context.json","type":"ImageService3","profile":"level2","width":60000,"height":60000,"maxArea":2500000000,"sizes":[{"width":60000,"height":60000},{"width":50000,"height":50000},{"width":40000,"height":40000},{"width":2000,"height":2000}]}"#
    let info = try XCTUnwrap(ServiceInfo.parse(json))
    XCTAssertEqual(info.maxArea, 2_500_000_000)
    XCTAssertFalse(info.hasInvalidMaxLimit)

    let pyramid = TilePyramid(width: 60_000, height: 60_000, info: info)
    // 60000^2 = 3.6B > 2.5B; 50000^2 = 2.5B <= 2.5B.
    XCTAssertFalse(pyramid.serves(width: 60_000))
    XCTAssertTrue(pyramid.serves(width: 50_000))
    XCTAssertTrue(pyramid.serves(width: 40_000))
    XCTAssertEqual(pyramid.wholeLadder, [50_000, 40_000, 2_000])
  }

  func testMalformedPresentMaxLimitNeverUnlocksUnlimitedFullResolution() throws {
    for badLimitJSON in [
      #"{"width":60000,"height":60000,"maxArea":"2500000000"}"#,
      #"{"width":60000,"height":60000,"maxArea":0}"#,
      #"{"width":60000,"height":60000,"maxArea":-10}"#,
      #"{"width":60000,"height":60000,"maxArea":null}"#,
      #"{"width":60000,"height":60000,"maxArea":99999999999999999999999999}"#,
      #"{"width":60000,"height":60000,"maxWidth":"500"}"#,
      #"{"width":60000,"height":60000,"maxWidth":0}"#,
      #"{"width":60000,"height":60000,"maxHeight":-1}"#,
      #"{"width":60000,"height":60000,"maxHeight":null,"tiles":[{"width":512,"scaleFactors":[1,2]}]}"#,
    ] {
      let info = try XCTUnwrap(ServiceInfo.parse(badLimitJSON))
      XCTAssertTrue(info.hasInvalidMaxLimit, "Expected hasInvalidMaxLimit for \(badLimitJSON)")
      let pyramid = TilePyramid(width: info.width, height: info.height, info: info)
      XCTAssertFalse(pyramid.serves(width: 60_000), "Must not serve full-res for \(badLimitJSON)")
      XCTAssertFalse(pyramid.serves(width: 500), "Must not serve arbitrary rung for \(badLimitJSON)")
      XCTAssertTrue(pyramid.wholeLadder.isEmpty, "Expected empty ladder for \(badLimitJSON)")
      XCTAssertFalse(pyramid.hasTiles, "Must not serve unbounded tiles for \(badLimitJSON)")
      XCTAssertEqual(pyramid.columns(scale: 1), 0)
    }
  }

  // MARK: - Implicit maxHeight = maxWidth

  func testMaxWidthWithoutMaxHeightConstrainsHeightToMaxWidth() throws {
    let json =
      #"{"@context":"http://iiif.io/api/image/3/context.json","type":"ImageService3","profile":"level2","width":1000,"height":4000,"maxWidth":500,"sizes":[{"width":500,"height":2000},{"width":250,"height":1000},{"width":125,"height":500}]}"#
    let info = try XCTUnwrap(ServiceInfo.parse(json))
    XCTAssertEqual(info.maxWidth, 500)
    XCTAssertNil(info.maxHeight)

    let pyramid = TilePyramid(width: 1_000, height: 4_000, info: info)
    XCTAssertFalse(pyramid.serves(width: 1_000))
    XCTAssertFalse(pyramid.serves(width: 500))  // height = 2000 > 500
    XCTAssertFalse(pyramid.serves(width: 250))  // height = 1000 > 500
    XCTAssertTrue(pyramid.serves(width: 125))  // height = 500 <= 500
    XCTAssertEqual(pyramid.wholeLadder, [125])
    XCTAssertEqual(pyramid.wholeSizeLadder, [AdvertisedSize(width: 125, height: 500)])
  }

  // MARK: - IIIF 3 size pairs, multiple tile groups, exact edge tiles, max fallback

  func testIIIF3Level0UsesExactSizePairsSecondaryTileGroupsAndEdgeTileSizes() throws {
    let service = "https://img.example/iiif/3/doc"
    let json =
      #"{"@context":"http://iiif.io/api/image/3/context.json","type":"ImageService3","profile":"level0","width":2346,"height":3140,"sizes":[{"width":400,"height":600},{"width":200,"height":300}],"tiles":[{"width":512,"height":512,"scaleFactors":[1,2]},{"width":256,"height":128,"scaleFactors":[4,8]}]}"#
    let info = try XCTUnwrap(ServiceInfo.parse(json))
    XCTAssertEqual(info.version, .v3)
    XCTAssertFalse(info.supportsArbitrarySizes)
    XCTAssertEqual(
      info.advertisedSizes,
      [AdvertisedSize(width: 400, height: 600), AdvertisedSize(width: 200, height: 300)])
    XCTAssertEqual(info.tileConfigs.count, 2)
    XCTAssertEqual(info.tileConfigs[1], TileConfig(width: 256, height: 128, scaleFactors: [4, 8]))

    let pyramid = TilePyramid(width: 2_346, height: 3_140, info: info)
    XCTAssertEqual(pyramid.scaleFactors, [1, 2, 4, 8])

    // Exact w,h whole URLs for IIIF 3 level0 (never bare w,).
    XCTAssertEqual(
      pyramid.wholeURL(service: service, width: 400, format: "jpg"),
      service + "/full/400,600/0/default.jpg")
    XCTAssertEqual(
      pyramid.wholeURL(service: service, size: AdvertisedSize(width: 200, height: 300), format: "jpg"),
      service + "/full/200,300/0/default.jpg")
    // Unsupported width falls back to v3 `max`, not bare `w,`.
    XCTAssertEqual(
      pyramid.wholeURL(service: service, width: 999, format: "jpg"),
      service + "/full/max/0/default.jpg")

    // Secondary tile group (256x128 at scale 4) is honored with exact edge-tile sizing.
    // spanX = 1024, spanY = 512 -> columns = 3, rows = 7.
    XCTAssertEqual(pyramid.columns(scale: 4), 3)
    XCTAssertEqual(pyramid.rows(scale: 4), 7)
    // Edge tile (col 2, row 6): x=2048, y=3072, w=298, h=68 -> ceil(298/4)=75, ceil(68/4)=17.
    XCTAssertEqual(
      pyramid.tileURL(service: service, scale: 4, column: 2, row: 6, format: "jpg"),
      service + "/2048,3072,298,68/75,17/0/default.jpg")
    // Full interior tile (col 0, row 0) at scale 4 emits exact 256,128.
    XCTAssertEqual(
      pyramid.tileURL(service: service, scale: 4, column: 0, row: 0, format: "jpg"),
      service + "/0,0,1024,512/256,128/0/default.jpg")
  }

  func testIIIF3Level0WithoutSizesUsesMaxFallbackAndV2UsesFull() throws {
    let service = "https://img.example/iiif/doc"
    let v3NoSizes = try XCTUnwrap(
      ServiceInfo.parse(
        #"{"@context":"http://iiif.io/api/image/3/context.json","type":"ImageService3","profile":"level0","width":1000,"height":1500}"#
      ))
    let v3Pyramid = TilePyramid(width: 1_000, height: 1_500, info: v3NoSizes)
    XCTAssertTrue(v3Pyramid.wholeSizeLadder.isEmpty)
    XCTAssertEqual(v3Pyramid.wholeMaxURL(service: service, format: "jpg"), service + "/full/max/0/default.jpg")

    let v2NoSizes = try XCTUnwrap(
      ServiceInfo.parse(
        #"{"@context":"http://iiif.io/api/image/2/context.json","profile":["http://iiif.io/api/image/2/level2.json"],"width":1000,"height":1500}"#
      ))
    XCTAssertEqual(v2NoSizes.version, .v2)
    let v2Pyramid = TilePyramid(width: 1_000, height: 1_500, info: v2NoSizes)
    XCTAssertEqual(v2Pyramid.wholeMaxURL(service: service, format: "jpg"), service + "/full/full/0/default.jpg")
  }

  // MARK: - ArtifactView vertical-script dual-axis scrolling CSS

  func testArtifactViewMarkupCSSPreservesVerticalScriptDualAxisScrolling() throws {
    #if SERVER
      let css = HTMLGlobalStyle.collecting {
        _ = ArtifactView(
          markup: { div { "Page" } },
          canvas: { [] }
        ).build()
      }.currentStyleSheets().map(\.css).joined(separator: "\n")
      XCTAssertTrue(css.contains("overflow:auto") || css.contains("overflow: auto"))
      XCTAssertTrue(css.contains("data-writing-mode^='vertical'"))
      XCTAssertTrue(css.contains(".tei-view[data-writing-mode^='vertical'] [data-layer='rendering']"), css)
      XCTAssertTrue(css.contains(".tei-page[data-writing-mode^='vertical'] [data-layer='rendering']"), css)
      XCTAssertTrue(css.contains("[data-layer][data-writing-mode^='vertical']"), css)
      XCTAssertTrue(css.contains("[data-layer]:has(> .tei-page-text[data-writing-mode^='vertical'])"), css)
      XCTAssertTrue(css.contains("[data-layer]:has(> .tei-text-block[data-writing-mode^='vertical'])"), css)
      XCTAssertTrue(css.contains("[data-layer]:has(> .tei-page-text > .tei-text-block[data-writing-mode^='vertical'])"), css)
      XCTAssertFalse(
        css.contains("[data-layer]:has([data-writing-mode^='vertical'])"),
        "Unscoped :has([data-writing-mode^='vertical']) must not match inline <bdi> vertical spans inside horizontal layers")
      XCTAssertFalse(
        css.contains("[data-layer]:has([style*='writing-mode: vertical'])"),
        "Unscoped :has([style*='writing-mode: vertical']) must not match inline spans inside horizontal layers")
      XCTAssertFalse(
        css.contains("[data-layer]:has([style*='writing-mode:vertical'])"),
        "Unscoped :has([style*='writing-mode:vertical']) must not match inline spans inside horizontal layers")
      XCTAssertTrue(css.contains(".artifact-compare-parse"), css)
      XCTAssertTrue(css.contains("writing-mode: vertical"))
      XCTAssertTrue(css.contains("max-content"))
      XCTAssertTrue(css.contains("artifact-footer (max-width: 623.98px)"), css)
    #endif
  }
}
