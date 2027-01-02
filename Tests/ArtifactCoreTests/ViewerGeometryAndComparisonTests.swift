import DOMBuilder
import HTMLBuilder
import XCTest

@testable import ArtifactCore

/// Regression coverage for viewer navigation, zoom/geometry, indexing, and comparison:
/// - Non-live/blank canvas metadata, permanent manifest schema
///   classification, and archive-copy preservation.
/// - Overflow-safe `startCanvas: Int.max` clamping before 1-based conversion.
/// - Explicit `(pageIndex, serviceID, occurrence)` pane matching with
///   zero cross-canvas misattribution and repeated-service disambiguation.
/// - `ArtifactNavigationTarget` parsing and resolution for pending mid-load events.
/// - `ViewerZoom.Surface.refitPreservingRegion` retains pan across fullscreen transitions.
/// - Degenerate/collinear polygon rejection before mutating or committing edits.
/// - `MarkupRegion.isSame(as:)` tracks editability and source-span identity.
/// - UTF-8 byte-keyed `DocumentIndex`, `ByteMap`, and `ByteSet` (NFC/NFD distinct, O(1)).
/// - Namespace-qualified `tei:surface` and `tei:zone` resolution & non-TEI rejection.
/// - `BidiRunMeasurement` RTL/bidi detection and visual client-rect unioning.
/// - `ArtifactComparison.columnKey` honors `data-tei-column` identity.
/// - Strict transitive visual-row comparator on `(0,2), (0.4,1), (0.8,0)`.
/// - Single-pass partition grouping, reverse-pass `lastLinesStart`, and prep budgets.
/// - Ordered interval / spatial window binary-search helpers.
/// - Rule color fingerprinting and `currentColor` resolution.
/// - Strict `< 1.5` px visual-comparison equality threshold.
final class ViewerGeometryAndComparisonTests: XCTestCase {
  func testExplicitCanvasIndexWinsOverPositionWithoutServiceMarkers() {
    let panes = [
      ArtifactPaneMatcher.PaneIdentity(position: 0, serviceID: "", pageIndex: 2, occurrence: nil),
      ArtifactPaneMatcher.PaneIdentity(position: 1, serviceID: "", pageIndex: nil, occurrence: nil),
    ]
    let services = ["first", "second", "third"]
    for windowed in [true, false] {
      XCTAssertNil(ArtifactPaneMatcher.matchPane(
        targetIndex: 0, targetService: services[0], serviceIDs: services, panes: panes, windowed: windowed))
      XCTAssertEqual(ArtifactPaneMatcher.canvasIndex(
        for: panes[0], occurrence: 0, in: services, windowed: windowed), 2)
      XCTAssertEqual(ArtifactPaneMatcher.matchPane(
        targetIndex: 1, targetService: services[1], serviceIDs: services, panes: panes, windowed: windowed),
        windowed ? nil : 1)
    }
  }

  private func elements(in node: DOM.Node) -> [DOM.Element] {
    guard let element = node as? DOM.Element else { return [] }
    return [element] + element.children.flatMap { elements(in: $0) }
  }

  private func attribute(_ name: String, of element: DOM.Element) -> String? {
    element.attributes.first { $0.0 == name }?.1
  }

  // MARK: - Non-live direct images & blank canvases

  func testManifestDistinguishesNonLiveDirectImagesAndBlankCanvases() {
    let manifest = ArtifactManifest.parse(
      #"{"canvases":[{"id":"https://example.org/files/foo.jpg","w":1200,"h":1800,"l":"Plate 1","imgs":["https://example.org/files/foo.jpg"],"live":false},{"id":"https://example.org/canvas/c3","w":1000,"h":1500,"l":"Blank","blank":true},{"id":"https://example.org/a","w":800,"h":1200,"l":"Archived","imgs":["https://archive.example/a.jpg","https://archive.example/b.jpg"],"live":false}]}"#
    )
    XCTAssertEqual(manifest.pages.count, 3)
    XCTAssertFalse(manifest.pages[0].live)
    XCTAssertEqual(manifest.pages[0].images, ["https://example.org/files/foo.jpg"])
    XCTAssertTrue(manifest.pages[1].blank)
    XCTAssertEqual(manifest.pages[2].images, ["https://archive.example/a.jpg", "https://archive.example/b.jpg"])
    XCTAssertFalse(manifest.pages[2].live)
  }

  // MARK: - Permanent schema errors halt retries

  func testManifestSchemaClassifiesPermanentErrorsApartFromTransientFailures() {
    // Transient / retryable payloads (aligned with `ArtifactManifest.parse`).
    XCTAssertFalse(ArtifactManifestSchema.isPermanentSchemaError(nil))
    XCTAssertFalse(ArtifactManifestSchema.isPermanentSchemaError(""))
    XCTAssertFalse(ArtifactManifestSchema.isPermanentSchemaError("   "))
    XCTAssertFalse(ArtifactManifestSchema.isPermanentSchemaError("null"))
    XCTAssertFalse(
      ArtifactManifestSchema.isPermanentSchemaError(
        #"{"canvases":[],"error":"The source URL took too long.","unread":true}"#))
    XCTAssertFalse(ArtifactManifestSchema.isPermanentSchemaError(#"{"error":"Network error"}"#))
    // Valid settled payloads.
    XCTAssertFalse(ArtifactManifestSchema.isPermanentSchemaError(#"{"canvases":[]}"#))
    XCTAssertFalse(
      ArtifactManifestSchema.isPermanentSchemaError(
        #"{"canvases":[{"id":"https://h/i1","w":400,"h":600}]}"#))
    // Permanent malformed/schema errors.
    XCTAssertTrue(ArtifactManifestSchema.isPermanentSchemaError("<html>500</html>"))
    XCTAssertTrue(ArtifactManifestSchema.isPermanentSchemaError("[]"))
    XCTAssertTrue(ArtifactManifestSchema.isPermanentSchemaError(#"{"label":"Missing canvases"}"#))
    XCTAssertTrue(ArtifactManifestSchema.isPermanentSchemaError(#"{"canvases":"oops"}"#))
    XCTAssertTrue(ArtifactManifestSchema.isPermanentSchemaError(#"{"canvases":{}}"#))
    XCTAssertTrue(ArtifactManifestSchema.isPermanentSchemaError(#"{"canvases":["#))
  }

  // MARK: - Overflow-safe startCanvas clamping

  func testStartCanvasIntMaxNeverOverflowsDuringRendering() throws {
    XCTAssertEqual(ArtifactPageInput.clampedStartCanvas(Int.max, pageCount: 2), 1)
    XCTAssertEqual(ArtifactPageInput.clampedStartCanvas(Int.max, pageCount: nil), Int.max - 1)
    XCTAssertEqual(ArtifactPageInput.clampedStartCanvas(-5, pageCount: 2), 0)
    XCTAssertEqual(ArtifactPageInput.clampedStartCanvas(nil, pageCount: 2), 0)

    let known = try XCTUnwrap(
      ArtifactView(
        manifestURL: "/testaments/manifest?url=x",
        startCanvas: Int.max,
        pageCount: 2,
        markupFollowsCanvas: true,
        markupFrames: [1, 2],
        markup: { div { "Page" }.data("service-id", "https://h/i1") },
        canvas: { FrameView(serviceID: "https://h/i1", active: true) }
      ).build() as? DOM.Element)
    XCTAssertEqual(attribute("data-current-frame-index", of: known), "1")
    XCTAssertEqual(attribute("data-markup-shown", of: known), "true")
    let input = try XCTUnwrap(
      elements(in: known).first { (attribute("class", of: $0) ?? "").contains("page-box") })
    XCTAssertEqual(attribute("value", of: input), "2")

    let unknown = try XCTUnwrap(
      ArtifactView(
        manifestURL: "/testaments/manifest?url=x",
        startCanvas: Int.max,
        markup: { div { "Page" }.data("service-id", "https://h/i1") },
        canvas: { FrameView(serviceID: "https://h/i1", active: true) }
      ).build() as? DOM.Element)
    XCTAssertEqual(attribute("data-current-frame-index", of: unknown), String(Int.max - 1))
  }

  // MARK: - Missing transcription never displays another canvas's text

  func testMissingTranscriptionNeverFallsBackPositionallyToMismatchedService() {
    let services = ["A", "B", "C"]
    let panes = [
      ArtifactPaneMatcher.PaneIdentity(position: 0, serviceID: "A", pageIndex: nil, occurrence: nil),
      ArtifactPaneMatcher.PaneIdentity(position: 1, serviceID: "C", pageIndex: nil, occurrence: nil),
    ]
    XCTAssertEqual(
      ArtifactPaneMatcher.matchPane(
        targetIndex: 0, targetService: "A", serviceIDs: services, panes: panes, windowed: false),
      0)
    // Canvas B must remain unmatched rather than selecting pane 1 (service C).
    XCTAssertNil(
      ArtifactPaneMatcher.matchPane(
        targetIndex: 1, targetService: "B", serviceIDs: services, panes: panes, windowed: false))
    XCTAssertEqual(
      ArtifactPaneMatcher.matchPane(
        targetIndex: 2, targetService: "C", serviceIDs: services, panes: panes, windowed: false),
      1)

    // Positional fallback IS allowed when pane identity is genuinely absent (empty serviceID).
    let unidentified = [
      ArtifactPaneMatcher.PaneIdentity(position: 0, serviceID: "", pageIndex: nil, occurrence: nil),
      ArtifactPaneMatcher.PaneIdentity(position: 1, serviceID: "", pageIndex: nil, occurrence: nil),
    ]
    XCTAssertEqual(
      ArtifactPaneMatcher.matchPane(
        targetIndex: 1, targetService: "B", serviceIDs: services, panes: unidentified, windowed: false),
      1)
  }

  // MARK: - Repeated service IDs disambiguated by occurrence and index

  func testRepeatedServiceIDsMatchDistinctOccurrencesAndNeverAliasCanvasZero() {
    let services = ["S", "X", "S"]
    XCTAssertEqual(ArtifactPaneMatcher.occurrenceOf(service: "S", atIndex: 0, in: services), 0)
    XCTAssertEqual(ArtifactPaneMatcher.occurrenceOf(service: "S", atIndex: 2, in: services), 1)
    XCTAssertEqual(ArtifactPaneMatcher.frameIndex(ofService: "S", in: services, occurrence: 0), 0)
    XCTAssertEqual(ArtifactPaneMatcher.frameIndex(ofService: "S", in: services, occurrence: 1), 2)
    XCTAssertNil(ArtifactPaneMatcher.frameIndex(ofService: "S", in: services, occurrence: 2))

    let panes = [
      ArtifactPaneMatcher.PaneIdentity(position: 0, serviceID: "S", pageIndex: nil, occurrence: nil),
      ArtifactPaneMatcher.PaneIdentity(position: 1, serviceID: "S", pageIndex: nil, occurrence: nil),
    ]
    XCTAssertEqual(
      ArtifactPaneMatcher.matchPane(
        targetIndex: 0, targetService: "S", serviceIDs: services, panes: panes, windowed: false),
      0)
    XCTAssertEqual(
      ArtifactPaneMatcher.matchPane(
        targetIndex: 2, targetService: "S", serviceIDs: services, panes: panes, windowed: false),
      1)
    XCTAssertEqual(
      ArtifactPaneMatcher.canvasIndex(for: panes[0], occurrence: 0, in: services, windowed: false), 0)
    XCTAssertEqual(
      ArtifactPaneMatcher.canvasIndex(for: panes[1], occurrence: 1, in: services, windowed: false), 2)

    // Only one pane for repeated service S -> second canvas (index 2) stays unmatched.
    let singlePane = [
      ArtifactPaneMatcher.PaneIdentity(position: 0, serviceID: "S", pageIndex: nil, occurrence: nil)
    ]
    XCTAssertNil(
      ArtifactPaneMatcher.matchPane(
        targetIndex: 2, targetService: "S", serviceIDs: services, panes: singlePane, windowed: false))
  }

  // MARK: - Pending navigation target parsing & resolution

  func testNavigationTargetParsesPlainServiceAndStructuredJSON() throws {
    let plain = try XCTUnwrap(ArtifactNavigationTarget.parse("https://h/i2", requestedAtGeneration: 3))
    XCTAssertEqual(plain.serviceID, "https://h/i2")
    XCTAssertNil(plain.occurrence)
    XCTAssertNil(plain.canvasIndex)
    XCTAssertEqual(plain.requestedAtGeneration, 3)

    let json = try XCTUnwrap(
      ArtifactNavigationTarget.parse(
        #"{"service":"S","canvasIndex":2,"occurrence":1}"#, requestedAtGeneration: 7))
    XCTAssertEqual(json.serviceID, "S")
    XCTAssertEqual(json.canvasIndex, 2)
    XCTAssertEqual(json.occurrence, 1)
    XCTAssertEqual(ArtifactPaneMatcher.resolveNavigationTarget(json, in: ["S", "X", "S"]), 2)

    let occOnly = try XCTUnwrap(
      ArtifactNavigationTarget.parse(#"{"service":"S","occurrence":1}"#))
    XCTAssertEqual(ArtifactPaneMatcher.resolveNavigationTarget(occOnly, in: ["S", "X", "S"]), 2)

    XCTAssertNil(ArtifactNavigationTarget.parse("   "))
    XCTAssertNil(ArtifactNavigationTarget.parse("{}"))
  }

  // MARK: - Fullscreen refit preserves pan position

  func testRefitPreservingRegionRetainsQuarterPanWithoutRecentering() throws {
    var surface = ViewerZoom.Surface()
    surface.frameWidth = 2000
    surface.frameHeight = 2000
    let initialFit = ViewerZoom.Surface.fit(
      frameWidth: 2000, frameHeight: 2000, viewportWidth: 400, viewportHeight: 400)
    surface.lay(viewportWidth: 400, viewportHeight: 400, fit: initialFit, scale: 3.0)
    let target = ViewerZoom.Region(centerX: 0.25, centerY: 0.25, scale: 3.0, maxScale: 5.0)
    surface.show(region: target)
    let captured = try XCTUnwrap(surface.region)
    XCTAssertEqual(captured.centerX, 0.25, accuracy: 1e-6)
    XCTAssertEqual(captured.centerY, 0.25, accuracy: 1e-6)

    // Enter fullscreen (1200x900) preserving captured normalized viewport.
    let fsFit = ViewerZoom.Surface.fit(
      frameWidth: 2000, frameHeight: 2000, viewportWidth: 1200, viewportHeight: 900)
    surface.refitPreservingRegion(
      captured, viewportWidth: 1200, viewportHeight: 900, fit: fsFit, fallbackScale: nil)
    let afterEnter = try XCTUnwrap(surface.region)
    XCTAssertEqual(afterEnter.centerX, 0.25, accuracy: 1e-3)
    XCTAssertEqual(afterEnter.centerY, 0.25, accuracy: 1e-3)
    XCTAssertNotEqual(afterEnter.centerX, 0.5)

    // Exit fullscreen back to 400x400 preserving region.
    surface.refitPreservingRegion(
      afterEnter, viewportWidth: 400, viewportHeight: 400, fit: initialFit, fallbackScale: nil)
    let afterExit = try XCTUnwrap(surface.region)
    XCTAssertEqual(afterExit.centerX, 0.25, accuracy: 1e-3)
    XCTAssertEqual(afterExit.centerY, 0.25, accuracy: 1e-3)
  }

  // MARK: - Collapsed / collinear polygon rejection

  func testCollapsedAndCollinearPolygonsAreRejectedBeforeWriting() throws {
    XCTAssertFalse(MarkupRegion.isValidPolygon([0, 0, 0, 50, 0, 100]))
    XCTAssertFalse(MarkupRegion.isValidPolygon([0, 0, 50, 0, 100, 0]))
    XCTAssertFalse(MarkupRegion.isValidPolygon([0, 0, 50, 50, 100, 100]))
    XCTAssertNil(MarkupRegion.box(around: [0, 0, 0, 50, 0, 100]))
    XCTAssertNil(MarkupRegion.box(around: [0, 0, 50, 50, 100, 100]))
    XCTAssertTrue(MarkupRegion.isValidPolygon([0, 0, 1000, 0, 500, 1]))
    XCTAssertNotNil(MarkupRegion.box(around: [0, 0, 1000, 0, 500, 1]))

    // Parsing a diagonal collinear <zone points="..."> rejects it as invalid.
    let collinearXML = Array(#"<zone xml:id="bad" points="0,0 50,50 100,100"/>"#.utf8)
    XCTAssertNil(MarkupRegion.at(collinearXML, caret: 10, zones: ""))

    // Dragging a vertex of a valid triangle onto the line of the other two fails validation.
    let validXML = Array(#"<zone xml:id="tri" points="0,0 100,0 0,100"/>"#.utf8)
    let region = try XCTUnwrap(MarkupRegion.at(validXML, caret: 10, zones: ""))
    XCTAssertNil(region.validatedWriting(vertex: 2, toX: 50, y: 0))
    XCTAssertNil(region.validatedWriting(vertex: 1, toX: 0, y: 50))
    XCTAssertEqual(region.validatedWriting(vertex: 2, toX: 100, y: 100), "0,0 100,0 100,100")

    // Scaling a polygon to zero width/height fails validation.
    XCTAssertNil(region.validatedWriting(x: 10, y: 10, width: 0, height: 10))
  }

  // MARK: - Editability and source-span identity in region equality

  func testRegionEqualityTracksEditabilityAndSourceSpanIdentity() {
    let editableA = MarkupRegion(x: 10, y: 20, width: 100, height: 50, valueStart: 20, valueEnd: 35, quote: 34)
    let readOnlyA = MarkupRegion(x: 10, y: 20, width: 100, height: 50, valueStart: -1, valueEnd: -1, quote: 0)
    let editableB = MarkupRegion(x: 10, y: 20, width: 100, height: 50, valueStart: 80, valueEnd: 95, quote: 34)
    let singleQuoteA = MarkupRegion(x: 10, y: 20, width: 100, height: 50, valueStart: 20, valueEnd: 35, quote: 39)

    XCTAssertTrue(editableA.isSame(as: editableA))
    XCTAssertFalse(editableA.isSame(as: readOnlyA))
    XCTAssertFalse(editableA.isSame(as: editableB))
    XCTAssertFalse(editableA.isSame(as: singleQuoteA))
  }

  // MARK: - UTF-8 byte-keyed DocumentIndex, ByteMap & ByteSet

  func testDocumentIndexResolvesManyZonesInSingleScanAndPreservesUTF8Exactness() throws {
    var parts: [String] = ["<facsimile><surface ulx=\"0\" uly=\"0\" lrx=\"1000\" lry=\"1000\">"]
    var refs: [String] = []
    for i in 0..<200 {
      parts.append("<zone xml:id=\"z\(i)\" ulx=\"\(i * 2)\" uly=\"\(i * 2)\" lrx=\"\(i * 2 + 10)\" lry=\"\(i * 2 + 10)\"/>")
      refs.append("#z\(i)")
      if i % 4 == 0 { refs.append("#z\(i)") }  // duplicates
    }
    let wTag = "<w facs=\"\(refs.joined(separator: " "))\">word</w>"
    parts.append("</surface></facsimile>")
    parts.append(wTag)
    let xml = Array(parts.joined().utf8)
    let index = MarkupRegion.DocumentIndex(xml)
    let caret = xml.count - wTag.utf8.count + 2
    let found = try XCTUnwrap(index.region(at: caret))
    XCTAssertEqual(found.x, 0)
    XCTAssertEqual(found.y, 0)
    XCTAssertEqual(found.width, 408)
    XCTAssertEqual(found.height, 408)

    // Exact UTF-8 distinction: NFC "é" vs NFD "e\u{0301}".
    let nfc = Array("é".utf8)
    let nfd = Array("e\u{0301}".utf8)
    var map = MarkupRegion.ByteMap<Int>()
    map.insertIfAbsent(nfc, value: 1)
    map.insertIfAbsent(nfd, value: 2)
    XCTAssertEqual(map.value(for: nfc), 1)
    XCTAssertEqual(map.value(for: nfd), 2)
    XCTAssertEqual(map.count, 2)

    let dedup = MarkupRegion.fragmentIdentifiersBytes(in: Array("#a #b #a #c #b".utf8))
    XCTAssertEqual(dedup.map { String(decoding: $0, as: UTF8.self) }, ["a", "b", "c"])
  }

  // MARK: - Namespace-qualified tei:surface and tei:zone

  func testNamespaceQualifiedTEISurfaceAndZoneAreEditableAndNonTEIIgnored() throws {
    let teiDoc =
      ##"<tei:TEI xmlns:tei="http://www.tei-c.org/ns/1.0"><tei:facsimile><tei:surface ulx="0" uly="0" lrx="2000" lry="3000"><tei:zone xml:id="z1" ulx="200" uly="300" lrx="1000" lry="1500"/></tei:surface></tei:facsimile><tei:text><tei:body><tei:w facs="#z1">hi</tei:w></tei:body></tei:text></tei:TEI>"##
    let bytes = Array(teiDoc.utf8)
    let zoneCaret = try XCTUnwrap(teiDoc.range(of: "<tei:zone")).lowerBound
    let zoneOffset = teiDoc[..<zoneCaret].utf8.count + 2
    let zoneRegion = try XCTUnwrap(MarkupRegion.at(bytes, caret: zoneOffset, zones: ""))
    XCTAssertEqual(zoneRegion.x, 100)
    XCTAssertEqual(zoneRegion.y, 100)
    XCTAssertEqual(zoneRegion.width, 400)
    XCTAssertEqual(zoneRegion.height, 400)
    XCTAssertTrue(zoneRegion.editable)
    XCTAssertEqual(MarkupRegion.writtenZones(bytes), "z1 100 100 400 400")

    let wordCaret = try XCTUnwrap(teiDoc.range(of: "<tei:w")).lowerBound
    let wordOffset = teiDoc[..<wordCaret].utf8.count + 2
    let wordRegion = try XCTUnwrap(MarkupRegion.at(bytes, caret: wordOffset, zones: ""))
    XCTAssertEqual(wordRegion.x, 100)
    XCTAssertEqual(wordRegion.width, 400)

    // Non-TEI default namespace must NOT be treated as a TEI zone.
    let otherDoc = #"<doc xmlns="http://other.example/ns"><zone xml:id="z2" ulx="0" uly="0" lrx="100" lry="100"/></doc>"#
    let otherBytes = Array(otherDoc.utf8)
    let otherCaret = try XCTUnwrap(otherDoc.range(of: "<zone")).lowerBound
    XCTAssertNil(MarkupRegion.at(otherBytes, caret: otherDoc[..<otherCaret].utf8.count + 2, zones: ""))
  }

  // MARK: - Bidirectional selection visual union

  func testBidiDetectionAndVisualUnionIncludeReorderedRuns() throws {
    XCTAssertTrue(BidiRunMeasurement.containsBidiOrRTL(Array("abc אבג".utf8)))
    XCTAssertTrue(BidiRunMeasurement.containsBidiOrRTL(Array("hello مرحبا".utf8)))
    XCTAssertTrue(BidiRunMeasurement.containsBidiOrRTL(Array("a\u{2067}b\u{2069}".utf8)))
    XCTAssertFalse(BidiRunMeasurement.containsBidiOrRTL(Array("plain Latin text 123".utf8)))

    let union = try XCTUnwrap(
      BidiRunMeasurement.visualUnion(of: [
        InkExtent.MeasuredRect(left: 10, top: 20, right: 40, bottom: 36),
        InkExtent.MeasuredRect(left: 44, top: 19, right: 98, bottom: 37),
      ]))
    XCTAssertEqual(union.left, 10)
    XCTAssertEqual(union.top, 19)
    XCTAssertEqual(union.right, 98)
    XCTAssertEqual(union.bottom, 37)
  }

  // MARK: - Column identity

  func testComparisonColumnKeyPrefersDataAttributeOverOrdinal() {
    XCTAssertEqual(ArtifactComparison.columnKey(dataAttribute: "2", fallbackIndex: 0), "2")
    XCTAssertEqual(ArtifactComparison.columnKey(dataAttribute: "  left ", fallbackIndex: 1), "left")
    XCTAssertEqual(ArtifactComparison.columnKey(dataAttribute: "", fallbackIndex: 1), "1")
    XCTAssertEqual(ArtifactComparison.columnKey(dataAttribute: nil, fallbackIndex: 3), "3")
  }

  func testScopedColumnKeyAndPairColumnsSeparateSubsequentGroupsAndSpreadPages() {
    // Two sequential `.tei-columns` groups on one page, each with local columns 1 and 2.
    let propTwoGroups: [ArtifactComparison.ColumnDescriptor] = [
      .init(spreadPageIndex: 0, columnGroupAttribute: "0", fallbackGroupIndex: 0, columnAttribute: "1", fallbackColumnIndex: 0),
      .init(spreadPageIndex: 0, columnGroupAttribute: "0", fallbackGroupIndex: 0, columnAttribute: "2", fallbackColumnIndex: 1),
      .init(spreadPageIndex: 0, columnGroupAttribute: "1", fallbackGroupIndex: 1, columnAttribute: "1", fallbackColumnIndex: 0),
      .init(spreadPageIndex: 0, columnGroupAttribute: "1", fallbackGroupIndex: 1, columnAttribute: "2", fallbackColumnIndex: 1),
    ]
    let keys = propTwoGroups.map { ArtifactComparison.scopedColumnKey(for: $0) }
    XCTAssertEqual(Set(keys).count, 4, "Subsequent column groups with identical local ordinals must not collide")

    // Both groups present on both sides: all four columns pair 1-to-1.
    let matchedAll = ArtifactComparison.pairColumns(proposed: propTwoGroups, previous: propTwoGroups)
    XCTAssertEqual(
      matchedAll,
      [
        .init(proposedIndex: 0, previousIndex: 0),
        .init(proposedIndex: 1, previousIndex: 1),
        .init(proposedIndex: 2, previousIndex: 2),
        .init(proposedIndex: 3, previousIndex: 3),
      ])

    // Added 2nd column group in proposed: unmatched group columns stay retained as proposed-only.
    let prevOneGroup = Array(propTwoGroups.prefix(2))
    let withAddedGroup = ArtifactComparison.pairColumns(proposed: propTwoGroups, previous: prevOneGroup)
    XCTAssertEqual(
      withAddedGroup,
      [
        .init(proposedIndex: 0, previousIndex: 0),
        .init(proposedIndex: 1, previousIndex: 1),
        .init(proposedIndex: 2, previousIndex: nil),
        .init(proposedIndex: 3, previousIndex: nil),
      ])

    // Removed 2nd column group in proposed: unmatched previous group columns stay retained as previous-only.
    let withRemovedGroup = ArtifactComparison.pairColumns(proposed: prevOneGroup, previous: propTwoGroups)
    XCTAssertEqual(
      withRemovedGroup,
      [
        .init(proposedIndex: 0, previousIndex: 0),
        .init(proposedIndex: 1, previousIndex: 1),
        .init(proposedIndex: nil, previousIndex: 2),
        .init(proposedIndex: nil, previousIndex: 3),
      ])

    // Facing spread pages with identical group path `"0"` and local column `"1"` never collide.
    let spreadLeft = ArtifactComparison.ColumnDescriptor(
      spreadPageIndex: 0, columnGroupAttribute: "0", fallbackGroupIndex: 0, columnAttribute: "1", fallbackColumnIndex: 0)
    let spreadRight = ArtifactComparison.ColumnDescriptor(
      spreadPageIndex: 1, columnGroupAttribute: "0", fallbackGroupIndex: 0, columnAttribute: "1", fallbackColumnIndex: 0)
    XCTAssertNotEqual(
      ArtifactComparison.scopedColumnKey(for: spreadLeft),
      ArtifactComparison.scopedColumnKey(for: spreadRight))

    // Missing `data-tei-column-group` falls back to DOM-order group ordinal within the spread page.
    let fallbackG0 = ArtifactComparison.ColumnDescriptor(
      spreadPageIndex: 0, columnGroupAttribute: nil, fallbackGroupIndex: 0, columnAttribute: "1", fallbackColumnIndex: 0)
    let fallbackG1 = ArtifactComparison.ColumnDescriptor(
      spreadPageIndex: 0, columnGroupAttribute: "  ", fallbackGroupIndex: 1, columnAttribute: "1", fallbackColumnIndex: 0)
    XCTAssertNotEqual(
      ArtifactComparison.scopedColumnKey(for: fallbackG0),
      ArtifactComparison.scopedColumnKey(for: fallbackG1))

    // Length-prefixed encoding prevents delimiter injection collisions.
    let trickyA = ArtifactComparison.scopedColumnKey(
      spreadPageIndex: 0, columnGroupAttribute: "a:c1:b", fallbackGroupIndex: 0, columnAttribute: "1", fallbackColumnIndex: 0)
    let trickyB = ArtifactComparison.scopedColumnKey(
      spreadPageIndex: 0, columnGroupAttribute: "a", fallbackGroupIndex: 0, columnAttribute: "b:c1:1", fallbackColumnIndex: 0)
    XCTAssertNotEqual(trickyA, trickyB)

    // Duplicate keys within one side pair in occurrence order instead of dropping the 2nd column.
    let dupProp = [spreadLeft, spreadLeft]
    let singlePrev = [spreadLeft]
    XCTAssertEqual(
      ArtifactComparison.pairColumns(proposed: dupProp, previous: singlePrev),
      [
        .init(proposedIndex: 0, previousIndex: 0),
        .init(proposedIndex: 1, previousIndex: nil),
      ])
  }

  // MARK: - Strict transitive visual-row sort comparator

  func testVisualRowComparatorIsStrictWeakOrderOnCyclicToleranceTriple() {
    let pts: [(top: Double, left: Double, idx: Int)] = [
      (0.0, 2.0, 0),
      (0.4, 1.0, 1),
      (0.8, 0.0, 2),
      (0.4, 1.0, 3),
    ]
    func less(_ a: (top: Double, left: Double, idx: Int), _ b: (top: Double, left: Double, idx: Int)) -> Bool {
      ArtifactComparison.strictHorizontalLess(
        topA: a.top, leftA: a.left, indexA: a.idx,
        topB: b.top, leftB: b.left, indexB: b.idx)
    }
    for a in pts {
      XCTAssertFalse(less(a, a))
      for b in pts {
        XCTAssertFalse(less(a, b) && less(b, a))
        for c in pts {
          if less(a, b) && less(b, c) {
            XCTAssertTrue(less(a, c), "Transitivity failed for \(a), \(b), \(c)")
          }
        }
      }
    }
  }

  // MARK: - Single-pass partition grouping, reverse lastLinesStart, prep budget

  func testSinglePassPartitionGroupingLastLinesAndPrepBudget() {
    var rows: [StructureRow] = []
    var scanLines: [OverlayRegistration.ScanRow] = []
    for i in 0..<250 {
      let row = StructureRow(
        left: 10, top: Double(i * 10), right: 100, bottom: Double(i * 10 + 8),
        alignment: .justified, em: 10, block: Int32(i), scanBlock: 249 - i)
      rows.append(row)
      scanLines.append(OverlayRegistration.ScanRow(box: row, lines: [[10, Double(i * 10), 100, Double(i * 10), 100, Double(i * 10 + 8), 10, Double(i * 10 + 8)]]))
    }
    let grouped = StructurePairing.rows(rows)
    XCTAssertEqual(grouped.count, 250)
    XCTAssertEqual(grouped.first?.scanBlock, 0)
    XCTAssertEqual(grouped.last?.scanBlock, 249)

    let groupedScan = OverlayRegistration.scanRows(scanLines, axis: .horizontalLTR)
    XCTAssertEqual(groupedScan.count, 250)
    XCTAssertEqual(groupedScan.first?.box.scanBlock, 0)

    let cols = StructurePairing.columns(rows, rightToLeft: true)
    XCTAssertEqual(cols.count, 250)

    let blockRows = [
      StructureRow(left: 0, top: 0, right: 100, bottom: 10, alignment: .justified, block: 1),
      StructureRow(left: 0, top: 12, right: 80, bottom: 22, alignment: .justified, block: 1),
      StructureRow(left: 0, top: 24, right: 100, bottom: 34, alignment: .justified, block: 2),
    ]
    let adjustedLTR = StructurePairing.lastLinesStart(blockRows, rightToLeft: false)
    XCTAssertEqual(adjustedLTR.map(\.alignment), [.justified, .left, .left])
    let adjustedRTL = StructurePairing.lastLinesStart(blockRows, rightToLeft: true)
    XCTAssertEqual(adjustedRTL.map(\.alignment), [.justified, .right, .right])

    XCTAssertFalse(StructurePairing.withinPrepBudget(editionCount: 2000, scanCount: 2000, maxBudget: 1_000_000))
    var budget = ComparisonBudget(limit: 5)
    XCTAssertTrue(budget.charge(3))
    XCTAssertFalse(budget.charge(3))
    XCTAssertEqual(budget.remaining, 0)
  }

  // MARK: - Binary-search interval & spatial window helpers

  func testIntervalAndSpatialWindowBinarySearchHelpers() {
    let prefixMaxBottom = [10.0, 25.0, 25.0, 50.0]
    XCTAssertEqual(ArtifactComparison.firstCandidateRow(prefixMaxEnds: prefixMaxBottom, position: 0), 0)
    XCTAssertEqual(ArtifactComparison.firstCandidateRow(prefixMaxEnds: prefixMaxBottom, position: 15), 1)
    XCTAssertEqual(ArtifactComparison.firstCandidateRow(prefixMaxEnds: prefixMaxBottom, position: 25), 1)
    XCTAssertEqual(ArtifactComparison.firstCandidateRow(prefixMaxEnds: prefixMaxBottom, position: 51), 4)

    let sorted = [10.0, 20.0, 20.0, 40.0]
    XCTAssertEqual(ArtifactComparison.lowerBound(sorted, target: 5), 0)
    XCTAssertEqual(ArtifactComparison.lowerBound(sorted, target: 20), 1)
    XCTAssertEqual(ArtifactComparison.lowerBound(sorted, target: 25), 3)
    XCTAssertEqual(ArtifactComparison.lowerBound(sorted, target: 50), 4)
  }

  // MARK: - Rule color & currentColor resolution

  func testRuleColorFingerprintAndCurrentColorResolution() {
    XCTAssertEqual(ArtifactRuleComparison.colorProperty, "border-block-start-color")
    XCTAssertNotEqual(
      ArtifactRuleComparison.fingerprint(style: "solid", width: "1px", color: "rgb(255, 0, 0)"),
      ArtifactRuleComparison.fingerprint(style: "solid", width: "1px", color: "rgb(0, 0, 255)"))
    XCTAssertEqual(
      ArtifactRuleComparison.resolvePaint("currentColor", currentColor: "rgb(0, 0, 255)"),
      "rgb(0, 0, 255)")
    XCTAssertEqual(
      ArtifactRuleComparison.resolvePaint("CURRENTCOLOR", currentColor: "rgb(12, 34, 56)"),
      "rgb(12, 34, 56)")
    XCTAssertEqual(
      ArtifactRuleComparison.resolvePaint("rgb(1, 2, 3)", currentColor: "rgb(0, 0, 255)"),
      "rgb(1, 2, 3)")
  }

  // MARK: - Strict < 1.5 px comparison threshold

  func testGeometryComparisonUsesStrictLessThanOnePointFivePixels() {
    let base = StructureRow(left: 10, top: 20, right: 110, bottom: 40)
    let below = StructureRow(left: 11.499, top: 20, right: 110, bottom: 40)
    let exactLeft = StructureRow(left: 11.5, top: 20, right: 110, bottom: 40)
    let exactTop = StructureRow(left: 10, top: 21.5, right: 110, bottom: 40)
    let exactRight = StructureRow(left: 10, top: 20, right: 111.5, bottom: 40)
    let exactBottom = StructureRow(left: 10, top: 20, right: 110, bottom: 41.5)
    let nanRow = StructureRow(left: .nan, top: 20, right: 110, bottom: 40)

    XCTAssertTrue(ArtifactComparison.isGeometryClose(base, below))
    XCTAssertFalse(ArtifactComparison.isGeometryClose(base, exactLeft))
    XCTAssertFalse(ArtifactComparison.isGeometryClose(base, exactTop))
    XCTAssertFalse(ArtifactComparison.isGeometryClose(base, exactRight))
    XCTAssertFalse(ArtifactComparison.isGeometryClose(base, exactBottom))
    XCTAssertFalse(ArtifactComparison.isGeometryClose(base, nanRow))
  }

  // MARK: - Transient archive failure recovery & comparison isolation

  func testArchivedImageFailureRetriesWithoutBlankingManifestOrDisturbingPrimaryFrame() {
    let manifest = ArtifactManifest.parse(
      #"{"canvases":[{"id":"https://h/i1","w":800,"h":1200,"live":false,"imgs":["https://archive.example/i1.jpg"]}]}"#)
    XCTAssertEqual(manifest.pages.count, 1)
    let page = manifest.pages[0]
    XCTAssertFalse(page.blank)
    XCTAssertFalse(page.live)
    XCTAssertTrue(page.isDrawable)

    // 1. Transient failure on primary archived image marks primary failed without mutating blankness.
    var loadState = ArtifactFrameLoadState()
    XCTAssertFalse(loadState.setFailed(true, isComparison: false))
    XCTAssertTrue(loadState.primaryFailed)
    XCTAssertFalse(loadState.comparisonFailed)
    XCTAssertTrue(loadState.hasFailure)

    // Retry retries primary only; successful reload clears failure and signals recovery.
    let retryPrimary = loadState.consumeRetry()
    XCTAssertTrue(retryPrimary.primary)
    XCTAssertFalse(retryPrimary.comparison)
    XCTAssertFalse(loadState.hasFailure)

    // Even if `handleNoImage` fires defensively on a drawable archived canvas, it records a retryable failure.
    XCTAssertEqual(
      loadState.handleNoImage(drawable: page.isDrawable, isComparison: false),
      .recordFailure(isComparison: false))
    XCTAssertTrue(loadState.primaryFailed)
    XCTAssertTrue(loadState.setFailed(false, isComparison: false))
    XCTAssertFalse(loadState.hasFailure)

    // 2. Successful primary image + failed comparison image leaves primary intact and retries only comparison.
    XCTAssertFalse(loadState.setFailed(true, isComparison: true))
    XCTAssertFalse(loadState.primaryFailed)
    XCTAssertTrue(loadState.comparisonFailed)
    XCTAssertTrue(loadState.hasFailure)
    let retryCompare = loadState.consumeRetry()
    XCTAssertFalse(retryCompare.primary)
    XCTAssertTrue(retryCompare.comparison)

    // Inherently non-drawable comparison canvas hides only comparison without disturbing primary.
    XCTAssertEqual(
      loadState.handleNoImage(drawable: false, isComparison: true),
      .hideFrame(isComparison: true))
    XCTAssertFalse(loadState.primaryFailed)
    XCTAssertFalse(loadState.comparisonFailed)
  }

  // MARK: - Sparse windowed pagination for large declared document counts

  func testLargeWindowedPageCountUsesSparseStorageProportionalToMaterializedWindow() throws {
    XCTAssertEqual(ArtifactPageInput.parsePageCount("2147483647"), 2_147_483_647)
    XCTAssertEqual(ArtifactPageInput.parsePageCount("0"), 0)
    XCTAssertEqual(ArtifactPageInput.parsePageCount("-5"), 0)
    XCTAssertEqual(ArtifactPageInput.parsePageCount("not-a-number"), 0)

    let declaredCount = 2_147_483_647
    var pages = ArtifactPageIndex(
      sparseCount: declaredCount,
      services: [
        1000: "https://iiif.example/shared",
        1001: "https://iiif.example/mid",
        1002: "https://iiif.example/shared",
      ])
    XCTAssertTrue(pages.isSparse)
    XCTAssertEqual(pages.count, declaredCount)
    XCTAssertEqual(pages.materializedCount, 3)
    XCTAssertEqual(pages.service(at: 0), "")
    XCTAssertEqual(pages.service(at: 1000), "https://iiif.example/shared")
    XCTAssertEqual(pages.service(at: 1001), "https://iiif.example/mid")
    XCTAssertEqual(pages.service(at: 1002), "https://iiif.example/shared")
    XCTAssertEqual(pages.service(at: declaredCount - 1), "")

    // Occurrence and reverse lookup stay proportional to the 3 materialized panes.
    XCTAssertEqual(pages.occurrenceOf(service: "https://iiif.example/shared", atIndex: 1000), 0)
    XCTAssertEqual(pages.occurrenceOf(service: "https://iiif.example/shared", atIndex: 1002), 1)
    XCTAssertEqual(pages.frameIndex(ofService: "https://iiif.example/shared", occurrence: 0), 1000)
    XCTAssertEqual(pages.frameIndex(ofService: "https://iiif.example/shared", occurrence: 1), 1002)

    // Matching, navigation, and label resolution work cleanly with zero dense allocation.
    let panes = [
      ArtifactPaneMatcher.PaneIdentity(position: 0, serviceID: "https://iiif.example/shared", pageIndex: 1000, occurrence: nil),
      ArtifactPaneMatcher.PaneIdentity(position: 1, serviceID: "https://iiif.example/mid", pageIndex: 1001, occurrence: nil),
      ArtifactPaneMatcher.PaneIdentity(position: 2, serviceID: "https://iiif.example/shared", pageIndex: 1002, occurrence: nil),
    ]
    XCTAssertEqual(
      ArtifactPaneMatcher.matchPane(
        targetIndex: 1002, targetService: "https://iiif.example/shared", pages: pages, panes: panes, windowed: true),
      2)
    XCTAssertNil(
      ArtifactPaneMatcher.matchPane(
        targetIndex: 500_000, targetService: "", pages: pages, panes: panes, windowed: true))

    var nav = ArtifactNavigationState(startService: "", startCanvas: 1001, savedIndex: 0)
    let opened = try XCTUnwrap(
      nav.resolveOpen(in: pages, authoritative: true, manifestSettled: true, parseFollowsFrame: false))
    XCTAssertEqual(opened.index, 1001)
    XCTAssertTrue(opened.persist)

    XCTAssertEqual(
      pages.resolveSparseLabel(
        at: 1001, manifestURL: "/manifest", hostPrintedPage: "", windowed: true, fetchPanes: { [] }),
      "1002")
    XCTAssertEqual(
      pages.resolveSparseLabel(
        at: declaredCount - 1, manifestURL: "/manifest", hostPrintedPage: "", windowed: true, fetchPanes: { [] }),
      "2147483647")

    // Adding a newly materialized pane updates only the sparse entry map.
    pages.setService("https://iiif.example/late", at: 2_000_000)
    XCTAssertEqual(pages.materializedCount, 4)
    XCTAssertEqual(pages.service(at: 2_000_000), "https://iiif.example/late")
  }
}
