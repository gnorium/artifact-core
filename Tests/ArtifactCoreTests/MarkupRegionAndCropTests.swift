import XCTest

@testable import ArtifactCore

/// Regression tests for nonstandard `<surface>` coordinates and crop interactions:
/// - `MarkupRegion` nonstandard `<surface>` coordinate systems
///   (parsing, bounds validation, 0–1000 normalization, inverse-transformed edits,
///   and exact preservation of untouched polygon vertices).
/// - `CropInteractionState` committed-crop tracking, click-to-clear
///   notification, and `blur`/abort synchronization.
final class MarkupRegionAndCropTests: XCTestCase {
  private func region(_ text: String, caretAt needle: String, zones: String = "") -> MarkupRegion? {
    let bytes = Array(text.utf8)
    let caret = text.range(of: needle).map { text.utf8.distance(from: text.utf8.startIndex, to: $0.lowerBound) } ?? 0
    return MarkupRegion.at(bytes, caret: caret, zones: zones)
  }

  private func slice(_ text: String, _ region: MarkupRegion) -> String {
    String(decoding: Array(text.utf8)[region.valueStart..<region.valueEnd], as: UTF8.self)
  }

  private func replace(_ text: String, _ region: MarkupRegion, with value: String) -> String {
    var bytes = Array(text.utf8)
    bytes.replaceSubrange(region.valueStart..<region.valueEnd, with: Array(value.utf8))
    return String(decoding: bytes, as: UTF8.self)
  }

  // MARK: - Nonstandard <surface> coordinate systems

  func testScaledSurfaceBoxNormalizesAndInverseTransformsEdits() throws {
    let text =
      ##"<facsimile><surface ulx="0" uly="0" lrx="2000" lry="3000"><zone xml:id="z1" ulx="200" uly="300" lrx="1400" lry="2100"/></surface></facsimile><text><p facs="#z1">Hello</p></text>"##

    // Direct caret on <zone> and indirect caret via facs="#z1" agree.
    for needle in [#"xml:id="z1""#, "Hello"] {
      let found = try XCTUnwrap(region(text, caretAt: needle))
      XCTAssertEqual([found.x, found.y, found.width, found.height], [100, 100, 600, 600])
      XCTAssertEqual(found.surfaceULX, 0)
      XCTAssertEqual(found.surfaceULY, 0)
      XCTAssertEqual(found.surfaceLRX, 2000)
      XCTAssertEqual(found.surfaceLRY, 3000)
      XCTAssertTrue(found.editable)
      XCTAssertEqual(slice(text, found), #"200" uly="300" lrx="1400" lry="2100"#)

      let edited = found.writing(x: 150, y: 200, width: 500, height: 400)
      XCTAssertEqual(edited, #"300" uly="600" lrx="1300" lry="1800"#)

      let updatedText = replace(text, found, with: edited)
      let reparsed = try XCTUnwrap(region(updatedText, caretAt: needle))
      XCTAssertEqual([reparsed.x, reparsed.y, reparsed.width, reparsed.height], [150, 200, 500, 400])
    }

    // writtenZones emits normalized 0–1000 coordinates for the nonstandard surface.
    XCTAssertEqual(MarkupRegion.writtenZones(Array(text.utf8)), "z1 100 100 600 600")
  }

  func testScaledSurfacePolygonNormalizesScalesAndPreservesUntouchedVertices() throws {
    // Vertex 0 uses raw coordinates (201, 303) that do not land on an exact
    // 0–1000 display grid multiple; dragging vertex 1 must preserve (201, 303).
    let text =
      ##"<surface ulx="0" uly="0" lrx="2000" lry="3000"><zone xml:id="p1" points="201,303 1400,300 1400,2100 200,2100"/></surface>"##
    let found = try XCTUnwrap(region(text, caretAt: #"xml:id="p1""#))
    XCTAssertEqual([found.x, found.y, found.width, found.height], [100, 100, 600, 600])
    XCTAssertEqual(found.points, [101, 101, 700, 100, 700, 700, 100, 700])
    XCTAssertEqual(found.rawPoints, [201, 303, 1400, 300, 1400, 2100, 200, 2100])
    XCTAssertTrue(found.editable)

    // Single-vertex drag writes surface coordinates for vertex 1 while preserving
    // exact rawPoints for vertices 0, 2, and 3.
    let vertexMoved = found.writing(vertex: 1, toX: 800, y: 150)
    XCTAssertEqual(vertexMoved, "201,303 1600,450 1400,2100 200,2100")

    // Vertex drag beyond normalized bounds clamps to the enclosing surface.
    let vertexClamped = found.writing(vertex: 2, toX: 1200, y: -10)
    XCTAssertEqual(vertexClamped, "201,303 1400,300 2000,0 200,2100")

    // Bounding-box edit scales all vertices into the enclosing surface space.
    let boxText =
      ##"<surface ulx="0" uly="0" lrx="2000" lry="3000"><zone xml:id="p2" points="200,300 600,300 600,900 200,900"/></surface>"##
    let polyBox = try XCTUnwrap(region(boxText, caretAt: #"xml:id="p2""#))
    XCTAssertEqual([polyBox.x, polyBox.y, polyBox.width, polyBox.height], [100, 100, 200, 200])
    XCTAssertEqual(
      polyBox.writing(x: 200, y: 200, width: 400, height: 300),
      "400,600 1200,600 1200,1500 400,1500")
  }

  func testNonZeroOriginSurfaceBoxAndPolygon() throws {
    let text =
      ##"<facsimile><surface ulx="100" uly="200" lrx="2100" lry="2200">"##
      + ##"<zone xml:id="b1" ulx="1100" uly="1200" lrx="1700" lry="1800"/>"##
      + ##"<zone xml:id="p1" points="301.5,402.5 1300,400 1300,1400 300,1400"/>"##
      + ##"</surface></facsimile>"##

    // Box with coordinates > 1000 on non-zero origin surface (2000 x 2000 span).
    let box = try XCTUnwrap(region(text, caretAt: #"xml:id="b1""#))
    XCTAssertEqual([box.x, box.y, box.width, box.height], [500, 500, 300, 300])
    XCTAssertEqual(box.surfaceULX, 100)
    XCTAssertEqual(box.surfaceULY, 200)
    XCTAssertEqual(box.surfaceLRX, 2100)
    XCTAssertEqual(box.surfaceLRY, 2200)
    XCTAssertEqual(
      box.writing(x: 400, y: 450, width: 350, height: 250),
      #"900" uly="1100" lrx="1600" lry="1600"#)

    // Polygon with fractional untouched vertex on non-zero origin surface.
    let poly = try XCTUnwrap(region(text, caretAt: #"xml:id="p1""#))
    XCTAssertEqual([poly.x, poly.y, poly.width, poly.height], [100, 100, 500, 500])
    XCTAssertEqual(poly.points, [101, 101, 600, 100, 600, 600, 100, 600])
    XCTAssertEqual(poly.rawPoints, [301.5, 402.5, 1300, 400, 1300, 1400, 300, 1400])
    XCTAssertEqual(
      poly.writing(vertex: 1, toX: 700, y: 200),
      "301.5,402.5 1500,600 1300,1400 300,1400")
    // Clamping to normalized (0, 1000) maps to (surfaceULX, surfaceLRY).
    XCTAssertEqual(
      poly.writing(vertex: 3, toX: -50, y: 1200),
      "301.5,402.5 1300,400 1300,1400 100,2200")
  }

  func testSurfaceBoundsRejectionAndMultipleSurfaces() throws {
    // Rejects degenerate surface (lrx <= ulx or lry <= uly).
    let zeroWidthSurface =
      ##"<surface ulx="100" uly="0" lrx="100" lry="1000"><zone xml:id="z" ulx="100" uly="10" lrx="200" lry="20"/></surface>"##
    XCTAssertNil(region(zeroWidthSurface, caretAt: #"xml:id="z""#))

    let zeroHeightSurface =
      ##"<surface ulx="0" uly="500" lrx="1000" lry="500"><zone xml:id="z" ulx="10" uly="500" lrx="20" lry="600"/></surface>"##
    XCTAssertNil(region(zeroHeightSurface, caretAt: #"xml:id="z""#))

    let invertedSurface =
      ##"<surface ulx="2000" uly="0" lrx="100" lry="1000"><zone xml:id="z" ulx="200" uly="10" lrx="300" lry="20"/></surface>"##
    XCTAssertNil(region(invertedSurface, caretAt: #"xml:id="z""#))

    // Rejects coordinates outside non-zero origin surface (< surfaceULX or > surfaceLRX).
    let belowOrigin =
      ##"<surface ulx="100" uly="200" lrx="2100" lry="2200"><zone xml:id="z" ulx="50" uly="300" lrx="500" lry="600"/></surface>"##
    XCTAssertNil(region(belowOrigin, caretAt: #"xml:id="z""#))

    let pastMax =
      ##"<surface ulx="100" uly="200" lrx="2100" lry="2200"><zone xml:id="z" points="300,400 2200,400 1000,1000"/></surface>"##
    XCTAssertNil(region(pastMax, caretAt: #"xml:id="z""#))

    // Tracking open/close across multiple surfaces restores default 0..1000 after </surface>.
    let multi =
      ##"<facsimile>"##
      + ##"<surface ulx="0" uly="0" lrx="2000" lry="2000"><zone xml:id="s1" ulx="200" uly="200" lrx="600" lry="600"/></surface>"##
      + ##"<surface ulx="100" uly="200" lrx="2100" lry="2200"><zone xml:id="s2" ulx="300" uly="400" lrx="700" lry="800"/></surface>"##
      + ##"<zone xml:id="outside" ulx="1200" uly="100" lrx="1500" lry="400"/>"##
      + ##"</facsimile><text><p facs="#s1">One</p><p facs="#s2">Two</p></text>"##

    let first = try XCTUnwrap(region(multi, caretAt: "One"))
    XCTAssertEqual([first.x, first.y, first.width, first.height], [100, 100, 200, 200])
    XCTAssertEqual(first.surfaceLRX, 2000)

    let second = try XCTUnwrap(region(multi, caretAt: "Two"))
    XCTAssertEqual([second.x, second.y, second.width, second.height], [100, 100, 200, 200])
    XCTAssertEqual(second.surfaceULX, 100)
    XCTAssertEqual(second.surfaceULY, 200)

    // Zone after </surface> falls back to 0..1000 and rejects coordinates > 1000.
    XCTAssertNil(region(multi, caretAt: #"xml:id="outside""#))
    XCTAssertEqual(MarkupRegion.writtenZones(Array(multi.utf8)), "s1 100 100 200 200;s2 100 100 200 200")
  }

  // MARK: - CropInteractionState click-to-clear & blur sync

  func testClickOutsideCommittedCropClearsAndEmitsClearEvent() {
    var state = CropInteractionState()

    // Draw and commit an initial crop.
    state.beginDrag(kind: .draw, startX: 100, startY: 100, anchorX: 100, anchorY: 100)
    state.updateDrag(pointX: 300, pointY: 250, frameWidth: 1000, frameHeight: 1000)
    let committed = state.finishDrag(zoom: 1.0)
    XCTAssertEqual(committed, .commit(CropInteractionState.Rect(x: 100, y: 100, width: 200, height: 150)))
    XCTAssertTrue(state.hasCommittedCrop)

    // Click outside the crop without dragging: starts a zero-size .draw drag.
    state.beginDrag(kind: .draw, startX: 600, startY: 600, anchorX: 600, anchorY: 600)
    XCTAssertEqual(state.box.width, 0)
    XCTAssertEqual(state.box.height, 0)
    XCTAssertTrue(state.hasCommittedCrop)
    XCTAssertEqual(state.previousCrop, CropInteractionState.Rect(x: 100, y: 100, width: 200, height: 150))

    // Release without dragging: must clear AND emit clear so ThreadView drops the old crop.
    let cleared = state.finishDrag(zoom: 1.0)
    XCTAssertEqual(cleared, .clear(emitClear: true))
    XCTAssertFalse(state.hasCommittedCrop)
    XCTAssertEqual(state.box, .zero)
    XCTAssertNil(state.previousCrop)

    // Subsequent bare click when nothing is committed should NOT emit a redundant clear.
    state.beginDrag(kind: .draw, startX: 700, startY: 700, anchorX: 700, anchorY: 700)
    XCTAssertEqual(state.finishDrag(zoom: 1.0), .clear(emitClear: false))
  }

  func testBlurDuringDragRestoresCommittedCropOrClearsUncommittedDrag() {
    var state = CropInteractionState()

    // 1) No committed crop yet: draw partially, then blur -> clears visual box.
    state.beginDrag(kind: .draw, startX: 50, startY: 50, anchorX: 50, anchorY: 50)
    state.updateDrag(pointX: 200, pointY: 180, frameWidth: 1000, frameHeight: 1000)
    XCTAssertEqual(state.box, CropInteractionState.Rect(x: 50, y: 50, width: 150, height: 130))
    let abortedInitial = state.abortDrag()
    XCTAssertEqual(abortedInitial, .cleared(emitClear: true))
    XCTAssertEqual(state.box, .zero)
    XCTAssertFalse(state.hasCommittedCrop)
    XCTAssertFalse(state.isDragging)

    // 2) Commit a valid crop, then start .move and blur -> restores committed crop.
    let initialBox = CropInteractionState.Rect(x: 100, y: 120, width: 240, height: 180)
    state.beginDrag(kind: .draw, startX: 100, startY: 120, anchorX: 100, anchorY: 120)
    state.updateDrag(pointX: 340, pointY: 300, frameWidth: 1000, frameHeight: 1000)
    XCTAssertEqual(state.finishDrag(zoom: 1.0), .commit(initialBox))

    state.beginDrag(kind: .move, startX: 200, startY: 200, anchorX: 100, anchorY: 120)
    state.updateDrag(pointX: 400, pointY: 350, frameWidth: 1000, frameHeight: 1000)
    XCTAssertNotEqual(state.box, initialBox)
    XCTAssertEqual(state.abortDrag(), .restored(initialBox))
    XCTAssertEqual(state.box, initialBox)
    XCTAssertTrue(state.hasCommittedCrop)
    XCTAssertFalse(state.isDragging)

    // 3) Start .resize on committed crop and blur -> restores committed crop.
    state.beginDrag(kind: .resize, startX: 340, startY: 300, anchorX: 100, anchorY: 120)
    state.updateDrag(pointX: 500, pointY: 450, frameWidth: 1000, frameHeight: 1000)
    XCTAssertEqual(state.abortDrag(), .restored(initialBox))
    XCTAssertEqual(state.box, initialBox)
    XCTAssertTrue(state.hasCommittedCrop)

    // 4) Start new .draw outside committed crop and blur -> restores committed crop.
    state.beginDrag(kind: .draw, startX: 600, startY: 600, anchorX: 600, anchorY: 600)
    state.updateDrag(pointX: 720, pointY: 740, frameWidth: 1000, frameHeight: 1000)
    XCTAssertEqual(state.abortDrag(), .restored(initialBox))
    XCTAssertEqual(state.box, initialBox)
    XCTAssertTrue(state.hasCommittedCrop)

    // 5) Resize committed crop below 4px threshold and release -> clears and emits clear.
    state.beginDrag(kind: .resize, startX: 340, startY: 300, anchorX: 100, anchorY: 120)
    state.updateDrag(pointX: 101, pointY: 121, frameWidth: 1000, frameHeight: 1000)
    XCTAssertEqual(state.finishDrag(zoom: 1.0), .clear(emitClear: true))
    XCTAssertEqual(state.box, .zero)
    XCTAssertFalse(state.hasCommittedCrop)

    // 6) Keyboard-committed crop cleared via click outside also emits clear.
    state.box = CropInteractionState.Rect(x: 250, y: 250, width: 500, height: 500)
    state.markCommitted()
    state.beginDrag(kind: .draw, startX: 10, startY: 10, anchorX: 10, anchorY: 10)
    XCTAssertEqual(state.finishDrag(zoom: 1.0), .clear(emitClear: true))
    XCTAssertFalse(state.hasCommittedCrop)
  }
}
