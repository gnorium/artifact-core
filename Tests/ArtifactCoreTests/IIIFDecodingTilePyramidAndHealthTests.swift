import Foundation
import XCTest

@testable import ArtifactCore

/// Regression coverage for IIIF manifest/service decoding, tile pyramids, and host health:
/// - Plain painting image (`imgs`, `live: false`) and blank canvas decoding
/// - Native service-image coordinates mapped to canvas coordinates
/// - Implicit `maxHeight = maxWidth` and Image API 2.1 profile limits
/// - Version-specific `w,h` size syntax (`TilePyramid`, `TileURL.bestTile`, `sizeByWh`)
/// - Multiple tile definitions retained and queried per scale factor
/// - 64-bit `maxArea` limits and optional `below: Int? = nil` bound
/// - Hierarchical IIIF Presentation 3 `Range`, array `behavior`, recursive `RangeItem`
/// - `SpecificResource` targets and inline `TextualBody` without `id`
/// - Deterministic UTF-8-ordered, case-insensitive, non-empty `LanguageMap` selection
/// - Schema errors separated from transient unread fetch failures
/// - `HostHealth` gate-transition listener wake-up on probe success, failure, and cancel
/// - `ArchiveCopyQueue` retains deferred cooling copies instead of dropping them
/// - `ServiceImageLoadState` & `classifyResponse` bound retries and exhaust strictly once
final class IIIFDecodingTilePyramidAndHealthTests: XCTestCase {
  // MARK: - Plain painting images & blank canvases

  func testPlainPaintingImageAndBlankCanvasDisableServiceAccess() {
    let json =
      #"{"label":"Plate","canvases":[{"id":"https://example.org/iiif/p1","w":2000,"h":3000,"l":"1r"},{"id":"https://example.org/files/foo.jpg","w":1200,"h":1800,"l":"Plate 1","imgs":["https://example.org/files/foo.jpg"],"live":false},{"id":"https://example.org/canvas/c3","w":1000,"h":1500,"l":"Blank","blank":true}]}"#
    let manifest = ArtifactManifest.parse(json)
    XCTAssertEqual(manifest.pages.count, 3)
    XCTAssertEqual(manifest.pages[0].images, [])
    XCTAssertTrue(manifest.pages[0].live)
    XCTAssertFalse(manifest.pages[0].blank)

    XCTAssertEqual(manifest.pages[1].images, ["https://example.org/files/foo.jpg"])
    XCTAssertFalse(manifest.pages[1].live)
    XCTAssertFalse(manifest.pages[1].blank)

    // Explicit blank canvas must force `live = false` and empty `images` even when omitted.
    XCTAssertEqual(manifest.pages[2].images, [])
    XCTAssertFalse(manifest.pages[2].live)
    XCTAssertTrue(manifest.pages[2].blank)

    // Explicit blank canvas with stray `imgs` or `live: true` still disables image and service access.
    let coerced = ArtifactManifest.parse(
      #"{"canvases":[{"id":"https://example.org/canvas/c4","w":1000,"h":1500,"imgs":["https://example.org/x.jpg"],"live":true,"blank":true}]}"#
    )
    XCTAssertTrue(coerced.pages[0].blank)
    XCTAssertFalse(coerced.pages[0].live)
    XCTAssertEqual(coerced.pages[0].images, [])
  }

  // MARK: - Native service coordinates mapped onto canvas space

  func testTilePyramidMaps2000x2000ServiceOnto1000x1000Canvas() throws {
    let info = try XCTUnwrap(
      ServiceInfo.parse(
        #"{"@context":"http://iiif.io/api/image/3/context.json","type":"ImageService3","profile":"level2","width":2000,"height":2000,"tiles":[{"width":512,"height":512,"scaleFactors":[1,2]}]}"#
      ))
    let pyramid = TilePyramid(canvasWidth: 1000, canvasHeight: 1000, info: info)
    XCTAssertEqual(pyramid.width, 2000)
    XCTAssertEqual(pyramid.height, 2000)
    XCTAssertEqual(pyramid.canvasWidth, 1000)
    XCTAssertEqual(pyramid.canvasHeight, 1000)

    // All 4×4 tiles cover the full 2000×2000 image, not just the upper-left 1000×1000 quarter.
    XCTAssertEqual(pyramid.columns(scale: 1), 4)
    XCTAssertEqual(pyramid.rows(scale: 1), 4)
    let visible = pyramid.visibleTiles(
      scale: 1, panX: 0, panY: 0, zoom: 1, viewportWidth: 1000, viewportHeight: 1000)
    XCTAssertEqual(visible.count, 16)

    let bottomRight = pyramid.region(scale: 1, column: 3, row: 3)
    XCTAssertEqual(bottomRight.x, 1536)
    XCTAssertEqual(bottomRight.y, 1536)
    XCTAssertEqual(bottomRight.width, 464)
    XCTAssertEqual(bottomRight.height, 464)

    let dest = pyramid.canvasRect(for: bottomRight)
    XCTAssertEqual(dest.x, 768, accuracy: 1e-9)
    XCTAssertEqual(dest.y, 768, accuracy: 1e-9)
    XCTAssertEqual(dest.width, 232, accuracy: 1e-9)
    XCTAssertEqual(dest.height, 232, accuracy: 1e-9)
  }

  // MARK: - Implicit maxHeight & Image API 2.1 profile limits

  func testPortraitMaxWidthAndImageAPI2ProfileLimits() throws {
    let portrait = try XCTUnwrap(
      ServiceInfo.parse(
        #"{"@context":"http://iiif.io/api/image/3/context.json","type":"ImageService3","profile":"level2","width":1000,"height":3000,"maxWidth":1000}"#
      ))
    let portraitPyramid = TilePyramid(width: 1000, height: 3000, info: portrait)
    XCTAssertFalse(portraitPyramid.serves(width: 1000))  // height = 3000 > 1000
    XCTAssertFalse(portraitPyramid.serves(width: 500))   // height = 1500 > 1000
    XCTAssertTrue(portraitPyramid.serves(width: 250))    // height = 750 <= 1000

    let v2ProfileLimits = try XCTUnwrap(
      ServiceInfo.parse(
        #"{"@context":"http://iiif.io/api/image/2/context.json","width":1000,"height":3000,"profile":["http://iiif.io/api/image/2/level2.json",{"formats":["jpg"],"maxWidth":1000,"maxArea":500000}]}"#
      ))
    XCTAssertEqual(v2ProfileLimits.version, .v2)
    XCTAssertEqual(v2ProfileLimits.maxWidth, 1000)
    XCTAssertEqual(v2ProfileLimits.maxArea, 500_000)
    let v2Pyramid = TilePyramid(width: 1000, height: 3000, info: v2ProfileLimits)
    XCTAssertFalse(v2Pyramid.serves(width: 1000))
    XCTAssertTrue(v2Pyramid.serves(width: 250))  // 250*750 = 187_500 <= 500_000

    let badV2Profile = try XCTUnwrap(
      ServiceInfo.parse(
        #"{"@context":"http://iiif.io/api/image/2/context.json","width":1000,"height":1000,"profile":["http://iiif.io/api/image/2/level2.json",{"maxHeight":0}]}"#
      ))
    XCTAssertTrue(badV2Profile.hasInvalidMaxLimit)
  }

  // MARK: - Version-specific w,h syntax & sizeByWh-only services

  func testIIIF3Level0AndSizeByWhOnlyAndBestTileExactDimensions() throws {
    let service = "https://img.example/iiif/3/item"
    let level0 = try XCTUnwrap(
      ServiceInfo.parse(
        #"{"@context":"http://iiif.io/api/image/3/context.json","type":"ImageService3","profile":"level0","width":3000,"height":2000,"sizes":[{"width":300,"height":200}]}"#
      ))
    XCTAssertFalse(level0.supportsArbitrarySizes)
    XCTAssertFalse(level0.supportsSizeByWh)
    let level0Pyramid = TilePyramid(width: 3000, height: 2000, info: level0)
    XCTAssertEqual(
      level0Pyramid.wholeURL(service: service, width: 300, format: "jpg"),
      service + "/full/300,200/0/default.jpg")

    let sizeByWhOnly = try XCTUnwrap(
      ServiceInfo.parse(
        #"{"@context":"http://iiif.io/api/image/3/context.json","type":"ImageService3","profile":"level0","width":3000,"height":2000,"extraFeatures":["sizeByWh"]}"#
      ))
    XCTAssertFalse(sizeByWhOnly.supportsArbitrarySizes)
    XCTAssertTrue(sizeByWhOnly.supportsSizeByWh)
    let whPyramid = TilePyramid(width: 3000, height: 2000, info: sizeByWhOnly)
    XCTAssertEqual(
      whPyramid.wholeURL(service: service, width: 300, format: "jpg"),
      service + "/full/300,200/0/default.jpg")

    let exactTile = try XCTUnwrap(
      TileURL.bestTile(
        serviceID: service, tileWidth: 512, tileHeight: 256, scaleFactor: 2, x: 2, y: 3,
        frameWidth: 2346, frameHeight: 1600, includeHeight: true))
    XCTAssertEqual(exactTile, service + "/2048,1536,298,64/149,32/0/default.jpg")
  }

  // MARK: - Additional tile definitions retained

  func testMultipleTileDefinitionsChooseCorrectGridPerScale() throws {
    let info = try XCTUnwrap(
      ServiceInfo.parse(
        #"{"@context":"http://iiif.io/api/image/3/context.json","type":"ImageService3","profile":"level2","width":8192,"height":8192,"tiles":[{"width":256,"scaleFactors":[1]},{"width":512,"scaleFactors":[4,8]}]}"#
      ))
    let pyramid = TilePyramid(width: 8192, height: 8192, info: info)
    XCTAssertEqual(pyramid.scaleFactors, [1, 4, 8])
    XCTAssertEqual(pyramid.tileConfig(forScale: 1), TileConfig(width: 256, height: 256, scaleFactors: [1]))
    XCTAssertEqual(pyramid.tileConfig(forScale: 4), TileConfig(width: 512, height: 512, scaleFactors: [4, 8]))
    XCTAssertEqual(pyramid.tileConfig(forScale: 8), TileConfig(width: 512, height: 512, scaleFactors: [4, 8]))
    XCTAssertNil(pyramid.tileConfig(forScale: 2))

    // Scale 1 grid is 32×32 = 1024 (> 256 cap); scale 8 grid is 2×2 = 4 (<= 256 cap).
    let fitted = try XCTUnwrap(
      pyramid.fittedVisibleTiles(
        needed: 8192, panX: 0, panY: 0, zoom: 1, viewportWidth: 8192, viewportHeight: 8192))
    XCTAssertEqual(fitted.scale, 4)
    XCTAssertEqual(fitted.tiles.count, 16)
  }

  // MARK: - 64-bit maxArea & optional below bound

  func testMaxAreaThreeBillionAndOptionalBelowBound() throws {
    let info = try XCTUnwrap(
      ServiceInfo.parse(
        #"{"@context":"http://iiif.io/api/image/3/context.json","type":"ImageService3","profile":"level2","width":60000,"height":60000,"maxArea":3000000000}"#
      ))
    XCTAssertEqual(info.maxArea, 3_000_000_000)
    let pyramid = TilePyramid(width: 60_000, height: 60_000, info: info)
    XCTAssertFalse(pyramid.serves(width: 60_000))  // 3.6B > 3.0B
    XCTAssertTrue(pyramid.serves(width: 30_000))   // 900M <= 3.0B

    // Optional `below: nil` must NOT exclude `Int.max` when present in `wholeLadder`.
    let maxInfo = ServiceInfo(width: Int.max, height: 1, sizes: [Int.max, 100])
    let maxPyramid = TilePyramid(width: Int.max, height: 1, info: maxInfo)
    XCTAssertEqual(maxPyramid.wholeWidth(atLeast: Int.max) { _ in false }, Int.max)
    XCTAssertEqual(maxPyramid.wholeWidth(atLeast: Int.max, below: Int.max) { _ in false }, 100)
  }

  // MARK: - Hierarchical Ranges, SpecificResource, TextualBody

  func testHierarchicalRangeAndAnnotationTargetsAndTextualBodiesDecode() throws {
    let manifestJSON = #"""
      {
        "id": "https://example.org/manifest/1",
        "type": "Manifest",
        "label": {"fr": ["Livre"], "de": ["Buch"]},
        "items": [
          {
            "id": "https://example.org/canvas/1",
            "type": "Canvas",
            "width": 1000,
            "height": 1500,
            "items": [
              {
                "id": "https://example.org/page/1",
                "type": "AnnotationPage",
                "items": [
                  {
                    "id": "https://example.org/anno/1",
                    "type": "Annotation",
                    "motivation": "commenting",
                    "body": {
                      "type": "TextualBody",
                      "value": "Marginal note",
                      "format": "text/plain",
                      "language": "en"
                    },
                    "target": {
                      "type": "SpecificResource",
                      "source": "https://example.org/canvas/1",
                      "selector": {
                        "type": "FragmentSelector",
                        "value": "xywh=10,20,30,40",
                        "conformsTo": "http://www.w3.org/TR/media-frags/"
                      }
                    }
                  }
                ]
              }
            ]
          }
        ],
        "structures": [
          {
            "id": "https://example.org/range/top",
            "type": "Range",
            "behavior": ["sequence"],
            "label": {"en": ["Contents"]},
            "items": [
              {
                "id": "https://example.org/range/ch1",
                "type": "Range",
                "label": {"en": ["Chapter 1"]},
                "items": [
                  {"id": "https://example.org/canvas/1", "type": "Canvas"},
                  {
                    "type": "SpecificResource",
                    "source": {"id": "https://example.org/canvas/1", "type": "Canvas"},
                    "selector": {"type": "PointSelector", "t": 12.5},
                    "label": {"en": ["Opening"]}
                  }
                ]
              }
            ]
          }
        ]
      }
      """#
    let manifest = try JSONDecoder().decode(Manifest.self, from: Data(manifestJSON.utf8))
    XCTAssertEqual(manifest.label?.best, "Buch")

    let topRange = try XCTUnwrap(manifest.structures?.first)
    XCTAssertEqual(topRange.behavior, ["sequence"])
    guard case .range(let ch1)? = topRange.items?.first else {
      return XCTFail("Expected nested Range item")
    }
    XCTAssertEqual(ch1.id, "https://example.org/range/ch1")
    guard case .canvas(let canvasID, let canvasType, _)? = ch1.items?.first else {
      return XCTFail("Expected Canvas range item")
    }
    XCTAssertEqual(canvasID, "https://example.org/canvas/1")
    XCTAssertEqual(canvasType, "Canvas")
    guard case .specificResource(let rangeSR)? = ch1.items?.dropFirst().first else {
      return XCTFail("Expected SpecificResource range item")
    }
    XCTAssertNil(rangeSR.id)
    XCTAssertEqual(rangeSR.source.id, "https://example.org/canvas/1")
    XCTAssertEqual(rangeSR.label?.best, "Opening")

    let anno = try XCTUnwrap(manifest.items?.first?.items.first?.items?.first)
    guard case .resource(let body)? = anno.body else {
      return XCTFail("Expected inline TextualBody resource")
    }
    XCTAssertNil(body.id)
    XCTAssertEqual(body.type, "TextualBody")
    XCTAssertEqual(body.value, "Marginal note")
    guard case .specificResource(let targetSR)? = anno.target else {
      return XCTFail("Expected SpecificResource target")
    }
    XCTAssertEqual(targetSR.source.id, "https://example.org/canvas/1")
    if case .object(let selector)? = targetSR.selector {
      XCTAssertEqual(selector.value, "xywh=10,20,30,40")
    } else {
      XCTFail("Expected FragmentSelector object")
    }

    // Round-trip encode/decode preserves hierarchy and embedded bodies.
    let reencoded = try JSONEncoder().encode(manifest)
    let roundTripped = try JSONDecoder().decode(Manifest.self, from: reencoded)
    XCTAssertEqual(roundTripped.structures?.first?.behavior, ["sequence"])
    XCTAssertEqual(roundTripped.items?.first?.items.first?.items?.first?.body?.primaryResource?.value, "Marginal note")
  }

  func testPresentation3PaintingAnnotationDecodesImageService2KeysAndRoundTrips() throws {
    let manifestJSON = #"""
      {
        "id": "https://example.org/manifest/p3-v2-service",
        "type": "Manifest",
        "label": {"en": ["Mixed IIIF 3 + ImageService2"]},
        "items": [
          {
            "id": "https://example.org/canvas/1",
            "type": "Canvas",
            "width": 2000,
            "height": 3000,
            "items": [
              {
                "id": "https://example.org/page/1",
                "type": "AnnotationPage",
                "items": [
                  {
                    "id": "https://example.org/anno/paint-1",
                    "type": "Annotation",
                    "motivation": "painting",
                    "body": {
                      "id": "https://example.org/image.jpg",
                      "type": "Image",
                      "format": "image/jpeg",
                      "width": 2000,
                      "height": 3000,
                      "service": [
                        {
                          "@id": "https://example.org/iiif/image",
                          "@type": "ImageService2",
                          "profile": "http://iiif.io/api/image/2/level2.json"
                        }
                      ]
                    },
                    "target": "https://example.org/canvas/1"
                  }
                ]
              }
            ]
          },
          {
            "id": "https://example.org/canvas/2",
            "type": "Canvas",
            "width": 1200,
            "height": 1600,
            "items": [
              {
                "id": "https://example.org/page/2",
                "type": "AnnotationPage",
                "items": [
                  {
                    "id": "https://example.org/anno/paint-2",
                    "type": "Annotation",
                    "motivation": "painting",
                    "body": {
                      "id": "https://example.org/image2.jpg",
                      "type": "Image",
                      "service": {
                        "@id": "https://example.org/iiif/image2",
                        "@type": "ImageService2",
                        "profile": [
                          "http://iiif.io/api/image/2/level1.json",
                          {"formats": ["jpg", "webp"], "maxWidth": 1024}
                        ]
                      }
                    },
                    "target": "https://example.org/canvas/2"
                  }
                ]
              }
            ]
          }
        ]
      }
      """#
    let manifest = try JSONDecoder().decode(Manifest.self, from: Data(manifestJSON.utf8))
    let firstService = try XCTUnwrap(
      manifest.items?.first?.items.first?.items?.first?.body?.primaryResource?.service?.first)
    XCTAssertEqual(firstService.id, "https://example.org/iiif/image")
    XCTAssertEqual(firstService.type, "ImageService2")
    XCTAssertEqual(firstService.profile, "http://iiif.io/api/image/2/level2.json")

    let secondService = try XCTUnwrap(
      manifest.items?.dropFirst().first?.items.first?.items?.first?.body?.primaryResource?.service?.first)
    XCTAssertEqual(secondService.id, "https://example.org/iiif/image2")
    XCTAssertEqual(secondService.type, "ImageService2")
    XCTAssertEqual(secondService.profile, "http://iiif.io/api/image/2/level1.json")
    XCTAssertEqual(secondService.formats, ["jpg", "webp"])
    XCTAssertEqual(secondService.maxWidth, 1024)

    // Round-trip encode/decode normalizes `@id`/`@type` to canonical `id`/`type`.
    let encoded = try JSONEncoder().encode(manifest)
    let roundTripped = try JSONDecoder().decode(Manifest.self, from: encoded)
    let rtFirst = try XCTUnwrap(
      roundTripped.items?.first?.items.first?.items?.first?.body?.primaryResource?.service?.first)
    XCTAssertEqual(rtFirst.id, "https://example.org/iiif/image")
    XCTAssertEqual(rtFirst.type, "ImageService2")
    XCTAssertEqual(rtFirst.profile, "http://iiif.io/api/image/2/level2.json")
  }

  // MARK: - Deterministic LanguageMap selection

  func testLanguageMapSelectionIsDeterministicCaseInsensitiveAndSkipsEmptyValues() {
    let frDe = LanguageMap(["fr": ["Livre"], "de": ["Buch"]])
    XCTAssertEqual(frDe.allLanguages, ["de", "fr"])
    XCTAssertEqual(frDe.best, "Buch")
    XCTAssertEqual(frDe.best(for: "FR"), "Livre")
    XCTAssertEqual(frDe["DE"], ["Buch"])

    let emptyEnglish = LanguageMap(["en": [], "fr": ["Livre"], "de": ["Buch"]])
    XCTAssertEqual(emptyEnglish.best, "Buch")

    let upperEnglish = LanguageMap(["EN": ["Book"], "de": ["Buch"]])
    XCTAssertEqual(upperEnglish.best, "Book")

    let emptyStringInEnglish = LanguageMap(["en": ["", "Book"], "de": ["Buch"]])
    XCTAssertEqual(emptyStringInEnglish.best, "Book")
  }

  // MARK: - Permanent schema errors vs transient unread errors

  func testArtifactManifestSeparatesSchemaErrorsFromTransientErrors() {
    let rawIIIF = ArtifactManifest.parse(
      #"{"@context":"http://iiif.io/api/presentation/3/context.json","type":"Manifest","items":[]}"#
    )
    XCTAssertTrue(rawIIIF.schemaError)
    XCTAssertFalse(rawIIIF.unread)
    XCTAssertFalse(rawIIIF.isRetryable)
    XCTAssertEqual(rawIIIF.canvasSwitch, .none)
    XCTAssertFalse(
      ArtifactManifest.shouldCacheResponse(
        ok: true,
        body: #"{"@context":"http://iiif.io/api/presentation/3/context.json","type":"Manifest","items":[]}"#))

    let badCanvasesType = ArtifactManifest.parse(#"{"canvases":"oops"}"#)
    XCTAssertTrue(badCanvasesType.schemaError)
    XCTAssertFalse(badCanvasesType.isRetryable)
    XCTAssertEqual(badCanvasesType.canvasSwitch, .none)

    let malformedJSON = ArtifactManifest.parse("{broken")
    XCTAssertTrue(malformedJSON.schemaError)
    XCTAssertFalse(malformedJSON.isRetryable)
    XCTAssertEqual(malformedJSON.canvasSwitch, .none)

    let transient = ArtifactManifest.parse(#"{"error":"Network error"}"#)
    XCTAssertFalse(transient.schemaError)
    XCTAssertTrue(transient.unread)
    XCTAssertTrue(transient.isRetryable)
    XCTAssertEqual(transient.canvasSwitch, .pending)
  }

  // MARK: - HostHealth gate-transition listeners

  func testHostHealthListenersWakeOnProbeSuccessFailureAndCancellation() {
    let host = HostHealth(name: "shared.example")
    var notifications = 0
    let token = host.registerListener { notifications += 1 }
    XCTAssertEqual(host.listenerCount, 1)

    // Probe cancellation wakes waiting Reader B.
    XCTAssertEqual(host.gate(.tile, now: 0), .probe)
    host.began(.tile, probe: true)
    XCTAssertEqual(host.gate(.tile, now: 0), .closed)
    host.cancelled(.tile, probe: true)
    XCTAssertEqual(notifications, 1)
    XCTAssertEqual(host.gate(.tile, now: 0), .probe)

    // Probe failure opens breaker and notifies.
    host.began(.tile, probe: true)
    XCTAssertTrue(host.finished(.tile, outcome: .failed(after: 1000), probe: true, now: 100))
    XCTAssertEqual(notifications, 2)

    // After cooldown expires, probe success closes breaker and notifies.
    XCTAssertEqual(host.gate(.tile, now: 2000), .probe)
    host.began(.tile, probe: true)
    XCTAssertTrue(host.finished(.tile, outcome: .answered(latency: 200), probe: true, now: 2100))
    XCTAssertEqual(notifications, 3)

    host.unregisterListener(token)
    XCTAssertEqual(host.listenerCount, 0)
    host.reset()
    XCTAssertEqual(notifications, 3)
  }

  // MARK: - Deferred cooling archived copies are never discarded

  func testArchiveCopyQueueRetainsCoolingCopyAfterOpenCopyFails() {
    let copyA = "https://cooling.example/a.jpg"
    let copyB = "https://open.example/b.jpg"
    var gates: [String: HostHealth.Gate] = [copyA: .closed, copyB: .open]
    let nextChanges: [String: Double] = [copyA: 5000]

    var queue = ArchiveCopyQueue([copyA, copyB])
    // Copy A is cooling, so open Copy B is tried first while A stays deferred.
    XCTAssertEqual(
      queue.next(
        now: 100,
        gate: { url, _ in gates[url] ?? .open },
        nextChange: { url, _ in nextChanges[url] }),
      .immediate(copyB))
    XCTAssertEqual(queue.deferred, [copyA])

    // Copy B returns 404 while A is still cooling -> A is deferred (NOT discarded!).
    XCTAssertEqual(
      queue.next(
        now: 200,
        gate: { url, _ in gates[url] ?? .open },
        nextChange: { url, _ in nextChanges[url] }),
      .deferred(copyA, observed: [copyA]))

    // Once A's cooldown expires, requeuing and pulling runs A immediately.
    queue.requeue(copyA)
    gates[copyA] = .open
    XCTAssertEqual(
      queue.next(
        now: 5001,
        gate: { url, _ in gates[url] ?? .open },
        nextChange: { url, _ in nextChanges[url] }),
      .immediate(copyA))

    // Only after A also fails is the queue exhausted.
    XCTAssertEqual(
      queue.next(
        now: 5100,
        gate: { url, _ in gates[url] ?? .open },
        nextChange: { url, _ in nextChanges[url] }),
      .exhausted)
  }

  // MARK: - Terminal HTTP classification & bounded ServiceImage retries

  func testServiceInfoClassifyResponseAndBoundedExhaustionStateMachine() {
    for status in [400, 403, 404, 410] {
      guard case .terminalFailure(let code) = ServiceInfo.classifyResponse(status: status, ok: false, body: "")
      else {
        return XCTFail("Expected terminalFailure for HTTP \(status)")
      }
      XCTAssertEqual(code, status)
    }
    guard case .transientFailure = ServiceInfo.classifyResponse(status: 503, ok: false, body: "") else {
      return XCTFail("Expected transientFailure for HTTP 503")
    }

    // Terminal failure exhausts strictly once and stops without looping.
    var terminalState = ServiceImageLoadState(maxAttemptsPerLoad: 4)
    terminalState.configure(candidateCount: 1)
    XCTAssertEqual(
      terminalState.nextStep(measured: true, isBad: { _ in false }, gateClosed: false, nextChangeDelay: nil),
      .loadCandidate(index: 0))
    terminalState.recordAttemptStarted()
    XCTAssertTrue(terminalState.recordFailure(.terminal(status: 404)))
    XCTAssertFalse(terminalState.recordFailure(.terminal(status: 404)))
    XCTAssertEqual(
      terminalState.nextStep(measured: true, isBad: { _ in false }, gateClosed: false, nextChangeDelay: 1000),
      .idle)

    // Single-size service returning transient failures retries at most once after cooldown, then exhausts once.
    var transientState = ServiceImageLoadState(maxAttemptsPerLoad: 4)
    transientState.configure(candidateCount: 1)
    XCTAssertEqual(
      transientState.nextStep(measured: true, isBad: { _ in false }, gateClosed: false, nextChangeDelay: nil),
      .loadCandidate(index: 0))
    transientState.recordAttemptStarted()
    XCTAssertFalse(transientState.recordFailure(.transient))
    XCTAssertEqual(
      transientState.nextStep(measured: true, isBad: { _ in true }, gateClosed: false, nextChangeDelay: 5000),
      .wait(delayMs: 5000))
    XCTAssertEqual(
      transientState.nextStep(measured: true, isBad: { _ in false }, gateClosed: false, nextChangeDelay: nil),
      .loadCandidate(index: 0))
    transientState.recordAttemptStarted()
    XCTAssertFalse(transientState.recordFailure(.transient))
    XCTAssertEqual(
      transientState.nextStep(measured: true, isBad: { _ in true }, gateClosed: false, nextChangeDelay: 10000),
      .exhausted)
    XCTAssertEqual(
      transientState.nextStep(measured: true, isBad: { _ in false }, gateClosed: false, nextChangeDelay: nil),
      .idle)

    // Explicit retry resets state cleanly.
    transientState.beginExplicitRetry()
    XCTAssertFalse(transientState.hasExhausted)
    XCTAssertEqual(
      transientState.nextStep(measured: true, isBad: { _ in false }, gateClosed: false, nextChangeDelay: nil),
      .loadCandidate(index: 0))
  }
}
