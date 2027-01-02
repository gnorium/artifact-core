import XCTest

@testable import ArtifactCore

/// Regression coverage for polygon hit testing, homography sync, and axis layout:
/// - Strict polygon hit testing & Hamlet Q1 p. 6 `(385, 218)` overlapping
///   AABB reproducer (`vp` on L4 vs `food` on L5).
/// - Multi-polygon element zones without disjoint union & precision retention.
/// - Snapshot- and pane-generation-keyed cache keys.
/// - Split-word per-fragment indexing (`majeſti-` / `call`) for hit-fragment
///   navigation and scrolling.
/// - Noncanonical `<surface>` extent normalization & degenerate/non-finite
///   `FrameCoordinates` guards.
/// - Projective `Homography` pane sync & overlay exit (`SyncTransform`) with
///   exact parallelogram `(100,100),(900,140),(900,940),(100,900)` reproducer.
/// - Vertical scan-side column grouping (`scanRows`) & logical-axis
///   registration (`registrationLogical`) for `vertical-rl` and `vertical-lr`.
/// - Multi-column `scanBlock` row/band partitioning & RTL justified
///   paragraph-final alignment (`lastLinesStart`).
final class HitTestingHomographyAndAxisTests: XCTestCase {
  func testBorderInteriorFallsThroughToPaintedElement() {
    let elements = OverlayRegistration.parseElementZones(
      "1:0,0 100,0 100,100 0,100;2:10,10 90,10 90,90 10,90")
    func hit(_ x: Double) -> Int? {
      let result = OverlayRegistration.resolveElementHit(point: (x, 50), elements: elements) { id, u, v in
        id == 1 || u < 0.05 || u > 0.95 || v < 0.05 || v > 0.95
      }
      return result?.elementIndex
    }
    XCTAssertEqual(hit(50), 1)
    XCTAssertEqual(hit(12), 2)
    XCTAssertNil(OverlayRegistration.resolveElementHit(
      point: (50, 50), elements: elements, acceptsPaint: { _, _, _ in false }))
  }

  func testBandClipIsRelativeToTheFragmentAndFollowsThePolygon() {
    XCTAssertEqual(
      OverlayRegistration.bandClip([10, 20, 30, 20, 20, 40], box: [10, 20, 30, 40]),
      "polygon(0% 0%, 100% 0%, 50% 100%)")
    XCTAssertNil(OverlayRegistration.bandClip([0, 0, 0, 1, 0, 2], box: [0, 0, 0, 2]))
  }

  func testEdgeDoesNotMakeADegenerateOrNonfinitePolygonHittable() {
    XCTAssertFalse(OverlayRegistration.pointInPolygon(x: 0, y: 0, polygon: [0, 0, 1, 0, .nan, 1, 0, 2]))
    XCTAssertFalse(OverlayRegistration.pointInPolygon(x: 1, y: 1, polygon: [0, 0, 1, 1, 2, 2]))
    XCTAssertTrue(OverlayRegistration.pointInPolygon(x: 1, y: 1, polygon: [0, 0, 1, 1, 0, 2]))
  }

  func testVerticalFragmentsCompareWidthsOfUnequalLengthGlyphs() {
    let layout = OverlayRegistration.scanLayout(
      "line - - 0 0 10 0 10 40 0 40;word - a 0 0 10 0 10 30 0 30;word - b 0 30 10 30 10 40 0 40")
    let zones = OverlayRegistration.wordPolygons(layout)
    XCTAssertEqual(OverlayRegistration.wordFragments(["a", "b"], in: zones).count, 2)
    let vertical = OverlayRegistration.wordFragments(["a", "b"], in: zones, vertical: true)
    XCTAssertEqual(vertical.count, 1)
    XCTAssertEqual(vertical.first?.box, [0, 0, 10, 40])
    XCTAssertNil(vertical.first?.bandClip)
  }

  func testScaledViewportUsesLayoutUnitsForPanAndRejectsClippedPointers() throws {
    func point(_ x: Double, width: Double = 400) -> (x: Double, y: Double)? {
      FrameCoordinates.spacePoint(
        clientX: x, clientY: 70, viewportX: 10, viewportY: 20, viewportWidth: 200, viewportHeight: 100,
        panX: -50, panY: -30, zoom: 0.5, frameWidth: 1000, frameHeight: 1000,
        layoutWidth: width, layoutHeight: 300)
    }
    let center = try XCTUnwrap(point(110))
    XCTAssertEqual(center.x, 500)
    XCTAssertEqual(center.y, 360)
    XCTAssertNil(point(9))
    XCTAssertNil(point(110, width: 0))
  }

  func testScaledViewportCropVertexTouchPanAndPinchConvertScreenToLayoutAcrossScales() throws {
    for scale in [0.5, 2.0] {
      let layoutW = 400.0
      let layoutH = 300.0
      let viewportX = 10.0
      let viewportY = 20.0
      let viewportW = layoutW * scale
      let viewportH = layoutH * scale
      let panX = -50.0
      let panY = -30.0
      let zoom = 0.5
      let frameW = 1000.0
      let frameH = 1000.0

      // Layout coordinate (200, 150) corresponds to image pixel ((200 + 50)/0.5, (150 + 30)/0.5) = (500, 360).
      let clientX = viewportX + 200.0 * scale
      let clientY = viewportY + 150.0 * scale
      let imgPt = try XCTUnwrap(
        FrameCoordinates.framePoint(
          clientX: clientX, clientY: clientY,
          viewportX: viewportX, viewportY: viewportY, viewportWidth: viewportW, viewportHeight: viewportH,
          panX: panX, panY: panY, zoom: zoom,
          frameWidth: frameW, frameHeight: frameH,
          layoutWidth: layoutW, layoutHeight: layoutH))
      XCTAssertEqual(imgPt.x, 500.0, accuracy: 1e-9)
      XCTAssertEqual(imgPt.y, 360.0, accuracy: 1e-9)

      // Crop creation from (500, 360) to (700, 560) in image space via screen coordinates.
      let endClientX = viewportX + (panX + 700.0 * zoom) * scale
      let endClientY = viewportY + (panY + 560.0 * zoom) * scale
      let endImg = try XCTUnwrap(
        FrameCoordinates.framePoint(
          clientX: endClientX, clientY: endClientY,
          viewportX: viewportX, viewportY: viewportY, viewportWidth: viewportW, viewportHeight: viewportH,
          panX: panX, panY: panY, zoom: zoom,
          frameWidth: frameW, frameHeight: frameH,
          layoutWidth: layoutW, layoutHeight: layoutH))
      var crop = CropInteractionState()
      crop.beginDrag(kind: .draw, startX: imgPt.x, startY: imgPt.y, anchorX: imgPt.x, anchorY: imgPt.y)
      crop.updateDrag(pointX: endImg.x, pointY: endImg.y, frameWidth: frameW, frameHeight: frameH)
      let screenScale = try XCTUnwrap(
        FrameCoordinates.screenScale(
          viewportWidth: viewportW, viewportHeight: viewportH,
          layoutWidth: layoutW, layoutHeight: layoutH))
      XCTAssertEqual(
        crop.finishDrag(zoom: zoom, screenScaleX: screenScale.x, screenScaleY: screenScale.y),
        .commit(CropInteractionState.Rect(x: 500, y: 360, width: 200, height: 200)))

      // Crop handle hit testing preserves an explicit 8px screen-space threshold at both 0.5x and 2x CSS scale.
      let nwScreenX = viewportX + (panX + 500.0 * zoom) * scale
      let nwScreenY = viewportY + (panY + 360.0 * zoom) * scale
      XCTAssertEqual(
        FrameCoordinates.cropPart(
          clientX: nwScreenX + 7.5, clientY: nwScreenY + 7.5,
          viewportX: viewportX, viewportY: viewportY, viewportWidth: viewportW, viewportHeight: viewportH,
          panX: panX, panY: panY, zoom: zoom,
          cropX: 500, cropY: 360, cropWidth: 200, cropHeight: 200,
          layoutWidth: layoutW, layoutHeight: layoutH, screenReach: 8.0),
        "nw")
      XCTAssertEqual(
        FrameCoordinates.cropPart(
          clientX: nwScreenX + 9.0, clientY: nwScreenY + 9.0,
          viewportX: viewportX, viewportY: viewportY, viewportWidth: viewportW, viewportHeight: viewportH,
          panX: panX, panY: panY, zoom: zoom,
          cropX: 500, cropY: 360, cropWidth: 200, cropHeight: 200,
          layoutWidth: layoutW, layoutHeight: layoutH, screenReach: 8.0),
        "move")

      // Polygon vertex hit testing and vertex dragging under CSS scaling.
      let vertices = [500, 360, 700, 360, 700, 560]
      XCTAssertEqual(
        FrameCoordinates.vertexAt(
          clientX: nwScreenX + 6.0, clientY: nwScreenY,
          viewportX: viewportX, viewportY: viewportY, viewportWidth: viewportW, viewportHeight: viewportH,
          panX: panX, panY: panY, zoom: zoom,
          frameWidth: frameW, frameHeight: frameH, vertices: vertices,
          layoutWidth: layoutW, layoutHeight: layoutH, screenReach: 8.0),
        0)
      XCTAssertEqual(
        FrameCoordinates.vertexAt(
          clientX: nwScreenX + 9.0, clientY: nwScreenY,
          viewportX: viewportX, viewportY: viewportY, viewportWidth: viewportW, viewportHeight: viewportH,
          panX: panX, panY: panY, zoom: zoom,
          frameWidth: frameW, frameHeight: frameH, vertices: vertices,
          layoutWidth: layoutW, layoutHeight: layoutH, screenReach: 8.0),
        -1)

      // Touch pan converts screen delta into layout delta before panning the surface.
      let panDelta = try XCTUnwrap(
        FrameCoordinates.layoutDelta(
          deltaClientX: 40.0 * scale, deltaClientY: -20.0 * scale,
          viewportWidth: viewportW, viewportHeight: viewportH,
          layoutWidth: layoutW, layoutHeight: layoutH))
      XCTAssertEqual(panDelta.dx, 40.0, accuracy: 1e-9)
      XCTAssertEqual(panDelta.dy, -20.0, accuracy: 1e-9)

      // Two-finger pinch converts touch positions into layout centroid & separation so the pinned content stays under the fingers.
      var surface = ViewerZoom.Surface()
      surface.frameWidth = frameW
      surface.frameHeight = frameH
      surface.lay(viewportWidth: layoutW, viewportHeight: layoutH, fit: 0.3, scale: 2.0)
      surface.pan(toX: panX, y: panY)
      let startGeom = try XCTUnwrap(
        FrameCoordinates.pinchGeometry(
          clientX0: viewportX + 150.0 * scale, clientY0: viewportY + 150.0 * scale,
          clientX1: viewportX + 250.0 * scale, clientY1: viewportY + 150.0 * scale,
          viewportX: viewportX, viewportY: viewportY, viewportWidth: viewportW, viewportHeight: viewportH,
          layoutWidth: layoutW, layoutHeight: layoutH))
      XCTAssertEqual(startGeom.distance, 100.0, accuracy: 1e-9)
      XCTAssertEqual(startGeom.centerX, 200.0, accuracy: 1e-9)
      XCTAssertEqual(startGeom.centerY, 150.0, accuracy: 1e-9)
      let pinch = try XCTUnwrap(
        ViewerZoom.TouchPinch(
          distance: startGeom.distance, zoom: surface.zoom,
          contentX: (startGeom.centerX - surface.panX) / surface.zoom,
          contentY: (startGeom.centerY - surface.panY) / surface.zoom,
          centerX: startGeom.centerX, centerY: startGeom.centerY))
      let moveGeom = try XCTUnwrap(
        FrameCoordinates.pinchGeometry(
          clientX0: viewportX + 145.0 * scale, clientY0: viewportY + 160.0 * scale,
          clientX1: viewportX + 295.0 * scale, clientY1: viewportY + 160.0 * scale,
          viewportX: viewportX, viewportY: viewportY, viewportWidth: viewportW, viewportHeight: viewportH,
          layoutWidth: layoutW, layoutHeight: layoutH))
      let nextZoom = try XCTUnwrap(pinch.zoom(forDistance: moveGeom.distance))
      surface.pinch(
        to: nextZoom, contentX: pinch.contentX, contentY: pinch.contentY,
        toX: moveGeom.centerX, y: moveGeom.centerY)
      XCTAssertEqual(surface.panX + pinch.contentX * surface.zoom, moveGeom.centerX, accuracy: 1e-9)
      XCTAssertEqual(surface.panY + pinch.contentY * surface.zoom, moveGeom.centerY, accuracy: 1e-9)
    }
  }

  func testMixedWritingDirectionMarginalNoteBaselinesProjectOntoGroupAxis() {
    // 1. Horizontal page with a vertical-LR marginal note whose baseline runs from (25, 100) to (25, 200).
    let verticalNoteBox = StructureRow(left: 15, top: 100, right: 35, bottom: 200)
    let laidVerticalNote = LaidScanLine(
      row: OverlayRegistration.ScanRow(box: verticalNoteBox, lines: []),
      baselineSegment: (x1: 25, y1: 100, x2: 25, y2: 200))

    let projectedLR = laidVerticalNote.projected(for: .verticalLR)
    XCTAssertEqual(projectedLR.box.baseline ?? -1, 25, accuracy: 1e-9)
    let logicalLR = OverlayRegistration.logicalRow(projectedLR.box, axis: .verticalLR)
    XCTAssertEqual(logicalLR.baseline ?? -1, 25, accuracy: 1e-9)
    let editionLR = OverlayRegistration.logicalRow(
      StructureRow(left: 15, top: 100, right: 35, bottom: 200, em: 14, baseline: 25),
      axis: .verticalLR)
    XCTAssertTrue(StructurePairing.within(editionLR, logicalLR, leading: 24))

    // 2. Horizontal page with a vertical-RL marginal note: projected scalar is 25, logical baseline is -25.
    let projectedRL = laidVerticalNote.projected(for: .verticalRL)
    XCTAssertEqual(projectedRL.box.baseline ?? -1, 25, accuracy: 1e-9)
    let logicalRL = OverlayRegistration.logicalRow(projectedRL.box, axis: .verticalRL)
    XCTAssertEqual(logicalRL.baseline ?? 1, -25, accuracy: 1e-9)
    let editionRL = OverlayRegistration.logicalRow(
      StructureRow(left: 15, top: 100, right: 35, bottom: 200, em: 14, baseline: 25),
      axis: .verticalRL)
    XCTAssertTrue(StructurePairing.within(editionRL, logicalRL, leading: 24))

    // 3. Vertical page with a horizontal marginal note whose baseline runs from (100, 250) to (200, 250).
    let horizontalNoteBox = StructureRow(left: 100, top: 236, right: 200, bottom: 254)
    let laidHorizontalNote = LaidScanLine(
      row: OverlayRegistration.ScanRow(box: horizontalNoteBox, lines: []),
      baselineSegment: (x1: 100, y1: 250, x2: 200, y2: 250))
    let projectedHoriz = laidHorizontalNote.projected(for: .horizontalLTR)
    XCTAssertEqual(projectedHoriz.box.baseline ?? -1, 250, accuracy: 1e-9)
    let editionHoriz = StructureRow(left: 100, top: 236, right: 200, bottom: 254, em: 14, baseline: 250)
    XCTAssertTrue(StructurePairing.within(editionHoriz, projectedHoriz.box, leading: 20))

    // 4. Horizontal note without a baseline segment on a vertical page keeps `baseline == nil` (seated at bottom).
    let noBaselineNote = LaidScanLine(
      row: OverlayRegistration.ScanRow(box: horizontalNoteBox, lines: []),
      baselineSegment: nil)
    let projectedNoBaseline = noBaselineNote.projected(for: .horizontalLTR)
    XCTAssertNil(projectedNoBaseline.box.baseline)
    XCTAssertEqual(projectedNoBaseline.box.seated, 254, accuracy: 1e-9)
  }

  func testHomographyRejectsProjectionPoleInsidePage() {
    let square: [Double] = [0, 0, 100, 0, 100, 100, 0, 100]
    XCTAssertNil(Homography(from: square, to: [0, 0, 100, 100, 100, 0, 0, 100]))
    XCTAssertNil(Homography(from: square, to: [0, 0, 100, 0, 100, .nan, 0, 100]))
    XCTAssertNotNil(Homography(from: square, to: [100, 0, 0, 0, 0, 100, 100, 100]))
  }

  // MARK: - Overlapping word polygons (Hamlet Q1 p. 6 `(385, 218)`)

  func testHamletQ1Page6OverlappingPolygonsResolvePoint385_218ToFoodNotVp() throws {
    // Exact geometry from `gnorium-python/tests/fixtures/structural/pages/hamlet-q1-p6.xml`:
    // L4 `vp` (`p12-wz15`) and L5 `food` (`p12-wz22`) have overlapping AABBs at (385, 218),
    // but (385, 218) lies strictly outside `vp`'s skewed polygon and strictly inside `food`'s.
    let layout =
      "block main - 343.21 167.38 666.06 173.47 655.85 762.79 332.99 756.7;"
      + "line - - 345.66 200.08 550.65 203.95 550.36 221.03 345.36 217.16 345.45 211.89 550.45 215.76;"
      + "word - p12-wz15 385.04 205.79 398.4 206.04 398.19 218.16 384.83 217.91;"
      + "line - - 344.08 216.53 545.63 220.34 545.36 235.91 343.81 232.11 343.89 227.81 545.44 231.62;"
      + "word - p12-wz22 368.49 216.99 393.89 217.47 393.68 229.59 368.28 229.11"

    let parsed = OverlayRegistration.scanLayout(layout)
    XCTAssertEqual(parsed.count, 5)
    XCTAssertEqual(parsed.map(\.block), [0, 0, 0, 0, 0])

    let wordZones = OverlayRegistration.wordPolygons(parsed)
    XCTAssertEqual(wordZones.count, 2)
    let vp = wordZones[0]
    let food = wordZones[1]
    XCTAssertEqual(vp.id, "p12-wz15")
    XCTAssertEqual(vp.line, 0)
    XCTAssertEqual(vp.box, [384.83, 205.79, 398.4, 218.16])
    XCTAssertEqual(food.id, "p12-wz22")
    XCTAssertEqual(food.line, 1)
    XCTAssertEqual(food.box, [368.28, 216.99, 393.89, 229.59])

    // Confirm both AABBs contain (385, 218), reproducing the legacy AABB bug.
    XCTAssertTrue(385 >= vp.box[0] && 385 <= vp.box[2] && 218 >= vp.box[1] && 218 <= vp.box[3])
    XCTAssertTrue(385 >= food.box[0] && 385 <= food.box[2] && 218 >= food.box[1] && 218 <= food.box[3])

    // Strict polygon membership rejects `vp` and accepts `food`.
    XCTAssertFalse(OverlayRegistration.pointInPolygon(x: 385, y: 218, polygon: vp.polygon))
    XCTAssertTrue(OverlayRegistration.pointInPolygon(x: 385, y: 218, polygon: food.polygon))

    let candidates = [
      OverlayRegistration.WordHitCandidate(
        wordIndex: 0, fragmentIndex: 0, zoneIndex: 0, polygon: vp.polygon, box: vp.box,
        lineIndex: vp.line, baseline: vp.baseline),
      OverlayRegistration.WordHitCandidate(
        wordIndex: 1, fragmentIndex: 0, zoneIndex: 1, polygon: food.polygon, box: food.box,
        lineIndex: food.line, baseline: food.baseline),
    ]

    // Even with `vp` first in reading order, (385, 218) strictly resolves to `food`.
    let hitFood = try XCTUnwrap(OverlayRegistration.resolveWordHit(point: (385, 218), candidates: candidates))
    XCTAssertEqual(hitFood, OverlayRegistration.WordHit(wordIndex: 1, fragmentIndex: 0, zoneIndex: 1))

    // Interior of `vp` resolves cleanly to `vp`.
    let hitVp = try XCTUnwrap(OverlayRegistration.resolveWordHit(point: (390, 212), candidates: candidates))
    XCTAssertEqual(hitVp, OverlayRegistration.WordHit(wordIndex: 0, fragmentIndex: 0, zoneIndex: 0))

    // Outside both polygons returns nil.
    XCTAssertNil(OverlayRegistration.resolveWordHit(point: (360, 210), candidates: candidates))
  }

  func testWordHitResolverTieBreaksByBaselineDistanceThenAreaThenReadingOrder() throws {
    let rectA = [100.0, 100.0, 200.0, 100.0, 200.0, 125.0, 100.0, 125.0]
    let rectB = [100.0, 110.0, 200.0, 110.0, 200.0, 135.0, 100.0, 135.0]

    // 1. Both polygons contain (150, 120): line B's baseline (y=122, dist=2) beats line A's (y=108, dist=12).
    let byBaseline = [
      OverlayRegistration.WordHitCandidate(
        wordIndex: 0, fragmentIndex: 0, zoneIndex: 0, polygon: rectA, box: [100, 100, 200, 125],
        lineIndex: 0, baseline: [100, 108, 200, 108]),
      OverlayRegistration.WordHitCandidate(
        wordIndex: 1, fragmentIndex: 0, zoneIndex: 1, polygon: rectB, box: [100, 110, 200, 135],
        lineIndex: 1, baseline: [100, 122, 200, 122]),
    ]
    let baselineHit = try XCTUnwrap(OverlayRegistration.resolveWordHit(point: (150, 120), candidates: byBaseline))
    XCTAssertEqual(baselineHit.wordIndex, 1)

    // 2. Equal baseline distance: smaller polygon area wins over larger enclosing polygon.
    let smallRect = [140.0, 112.0, 160.0, 112.0, 160.0, 124.0, 140.0, 124.0]
    let byArea = [
      OverlayRegistration.WordHitCandidate(
        wordIndex: 0, fragmentIndex: 0, zoneIndex: 0, polygon: rectA, box: [100, 100, 200, 125],
        lineIndex: 0, baseline: [100, 120, 200, 120]),
      OverlayRegistration.WordHitCandidate(
        wordIndex: 1, fragmentIndex: 0, zoneIndex: 1, polygon: smallRect, box: [140, 112, 160, 124],
        lineIndex: 0, baseline: [100, 120, 200, 120]),
    ]
    let areaHit = try XCTUnwrap(OverlayRegistration.resolveWordHit(point: (150, 118), candidates: byArea))
    XCTAssertEqual(areaHit.wordIndex, 1)

    // 3. Closed-space words sharing identical polygon & zoneIndex tie-break by reading order.
    let sharedZone = [
      OverlayRegistration.WordHitCandidate(
        wordIndex: 3, fragmentIndex: 0, zoneIndex: 7, polygon: smallRect, box: [140, 112, 160, 124],
        lineIndex: 0, baseline: [100, 120, 200, 120]),
      OverlayRegistration.WordHitCandidate(
        wordIndex: 2, fragmentIndex: 0, zoneIndex: 7, polygon: smallRect, box: [140, 112, 160, 124],
        lineIndex: 0, baseline: [100, 120, 200, 120]),
    ]
    let sharedHit = try XCTUnwrap(OverlayRegistration.resolveWordHit(point: (150, 118), candidates: sharedZone))
    XCTAssertEqual(sharedHit, OverlayRegistration.WordHit(wordIndex: 2, fragmentIndex: 0, zoneIndex: 7))

    // 4. On-edge boundary points pass and non-finite coordinates fail closed.
    XCTAssertTrue(OverlayRegistration.pointInPolygon(x: 100, y: 110, polygon: rectA))
    XCTAssertFalse(OverlayRegistration.pointInPolygon(x: .nan, y: 110, polygon: rectA))
    XCTAssertNil(OverlayRegistration.resolveWordHit(point: (.infinity, 110), candidates: byBaseline))
  }

  // MARK: - Multi-polygon element zones without disjoint union

  func testDisjointElementZonesDoNotFabricateEmptyGapHitboxAndPreservePrecision() throws {
    let encoded =
      "42:100.25,100.5 200.75,100.5 200.75,120.25 100.25,120.25|"
      + "100.25,180.5 200.75,180.5 200.75,200.25 100.25,200.25;"
      + "77:300,300 400,300 400,400 300,400;"
      + "99:bad,data"

    let elements = OverlayRegistration.parseElementZones(encoded)
    XCTAssertEqual(elements.count, 2)

    // Provenance note 42 retains two independent fragment polygons at decimal precision.
    XCTAssertEqual(elements[0].elementIndex, 42)
    XCTAssertEqual(elements[0].polygons.count, 2)
    XCTAssertEqual(elements[0].boxes[0], [100.25, 100.5, 200.75, 120.25])
    XCTAssertEqual(elements[0].boxes[1], [100.25, 180.5, 200.75, 200.25])

    // Empty gap at (150, 150) between the two disjoint zones MUST NOT hit element 42.
    XCTAssertNil(OverlayRegistration.resolveElementHit(point: (150, 150), elements: elements))

    // Clicking inside fragment 0 and fragment 1 resolves to their respective indices.
    XCTAssertEqual(
      try XCTUnwrap(OverlayRegistration.resolveElementHit(point: (150, 110), elements: elements)),
      OverlayRegistration.ElementHit(elementIndex: 42, polygonIndex: 0))
    XCTAssertEqual(
      try XCTUnwrap(OverlayRegistration.resolveElementHit(point: (150, 190), elements: elements)),
      OverlayRegistration.ElementHit(elementIndex: 42, polygonIndex: 1))

    // Glossable figure element 77 resolves cleanly.
    XCTAssertEqual(
      try XCTUnwrap(OverlayRegistration.resolveElementHit(point: (350, 350), elements: elements)),
      OverlayRegistration.ElementHit(elementIndex: 77, polygonIndex: 0))

    // Nested element tie-break prefers smaller fragment polygon area.
    let nested = OverlayRegistration.parseElementZones(
      "10:0,0 100,0 100,100 0,100;11:40,40 60,40 60,60 40,60")
    XCTAssertEqual(
      try XCTUnwrap(OverlayRegistration.resolveElementHit(point: (50, 50), elements: nested)),
      OverlayRegistration.ElementHit(elementIndex: 11, polygonIndex: 0))
  }

  // MARK: - Snapshot- and generation-keyed cache identity

  func testCacheKeyDistinguishesPageSnapshotAndPaneGeneration() {
    let base = OverlayRegistration.cacheKey(
      serviceID: "https://iiif.example/p6", layer: "rendering", snapshot: "v1:aaaa", paneGen: "1")
    let same = OverlayRegistration.cacheKey(
      serviceID: "https://iiif.example/p6", layer: "rendering", snapshot: "v1:aaaa", paneGen: "1")
    let newerSnapshot = OverlayRegistration.cacheKey(
      serviceID: "https://iiif.example/p6", layer: "rendering", snapshot: "v1:bbbb", paneGen: "1")
    let newerGen = OverlayRegistration.cacheKey(
      serviceID: "https://iiif.example/p6", layer: "rendering", snapshot: "v1:aaaa", paneGen: "2")

    XCTAssertEqual(base, same)
    XCTAssertNotEqual(base, newerSnapshot)
    XCTAssertNotEqual(base, newerGen)
  }

  // MARK: - Split-word fragment indexing & hit-fragment navigation

  func testSplitWordFragmentsResolveSecondFragmentIndexIndependently() throws {
    // Hamlet Q1 p. 6 split word `majeſti-` (`p12-wz164`) / `call` (`p12-wz165`).
    let layout =
      "block main - 340 486 661 492 660 521 340 517;"
      + "line - - 356.92 486.74 660.53 492.47 660.24 509.24 356.63 503.51 356.71 498.76 660.32 504.49;"
      + "word - p12-wz164 617.3 492.79 654.24 493.49 654.04 505.14 617.1 504.44;"
      + "line - - 341.04 499.62 529.38 503.18 529.08 520.55 340.74 516.99 340.79 514.22 529.13 517.77;"
      + "word - p12-wz165 341.11 503.53 358.25 503.85 358.05 514.86 340.92 514.53"

    let zones = OverlayRegistration.wordPolygons(OverlayRegistration.scanLayout(layout))
    let fragments = OverlayRegistration.wordFragments(["p12-wz164", "p12-wz165"], in: zones)
    XCTAssertEqual(fragments.count, 2)
    XCTAssertEqual(fragments[0].fragmentIndex, 0)
    XCTAssertEqual(fragments[1].fragmentIndex, 1)

    var candidates: [OverlayRegistration.WordHitCandidate] = []
    for frag in fragments {
      for poly in frag.polygons {
        candidates.append(
          OverlayRegistration.WordHitCandidate(
            wordIndex: 0, fragmentIndex: frag.fragmentIndex, zoneIndex: poly.zoneIndex,
            polygon: poly.polygon, box: poly.box, lineIndex: frag.line, baseline: frag.baseline))
      }
    }

    // Clicking fragment 1 (`call` on the second line) returns fragmentIndex == 1.
    let secondHit = try XCTUnwrap(OverlayRegistration.resolveWordHit(point: (350, 509), candidates: candidates))
    XCTAssertEqual(secondHit, OverlayRegistration.WordHit(wordIndex: 0, fragmentIndex: 1, zoneIndex: 1))

    // Clicking fragment 0 (`majeſti-` on the first line) returns fragmentIndex == 0.
    let firstHit = try XCTUnwrap(OverlayRegistration.resolveWordHit(point: (635, 499), candidates: candidates))
    XCTAssertEqual(firstHit, OverlayRegistration.WordHit(wordIndex: 0, fragmentIndex: 0, zoneIndex: 0))

    // Drop cap + continuation on the same scan line keep 2 boxes with fragmentIndex == 0,
    // while a split continuation on the next line advances to fragmentIndex == 1.
    let dropZones = [
      ScanWordZone(
        id: "z-cap", block: 0, line: 0,
        polygon: [344, 446, 363, 446, 363, 474, 344, 474], box: [344, 446, 363, 474], baseline: []),
      ScanWordZone(
        id: "z-cont", block: 0, line: 0,
        polygon: [363, 446, 398, 446, 398, 458, 363, 458], box: [363, 446, 398, 458], baseline: []),
      ScanWordZone(
        id: "z-next", block: 0, line: 1,
        polygon: [344, 480, 380, 480, 380, 492, 344, 492], box: [344, 480, 380, 492], baseline: []),
    ]
    let dropFrags = OverlayRegistration.wordFragments(["z-cap", "z-cont", "z-next"], in: dropZones)
    XCTAssertEqual(dropFrags.count, 3)
    XCTAssertEqual(dropFrags.map(\.fragmentIndex), [0, 0, 1])
  }

  // MARK: - Noncanonical surface extent normalization & FrameCoordinates guards

  func testFrameCoordinatesNormalizesNoncanonicalSurfaceAndRejectsDegenerateOrNonFiniteInputs() throws {
    // Noncanonical surface (100, 200) -> (2100, 1200): center (1100, 700) maps to (500, 500).
    let center = try XCTUnwrap(
      FrameCoordinates.normalizeSurfacePoint(x: 1100, y: 700, ulx: 100, uly: 200, lrx: 2100, lry: 1200))
    XCTAssertEqual(center.x, 500, accuracy: 1e-9)
    XCTAssertEqual(center.y, 500, accuracy: 1e-9)

    let origin = try XCTUnwrap(
      FrameCoordinates.normalizeSurfacePoint(x: 100, y: 200, ulx: 100, uly: 200, lrx: 2100, lry: 1200))
    XCTAssertEqual(origin.x, 0, accuracy: 1e-9)
    XCTAssertEqual(origin.y, 0, accuracy: 1e-9)

    // Degenerate or non-finite surface extents fail closed.
    XCTAssertNil(FrameCoordinates.normalizeSurfacePoint(x: 100, y: 200, ulx: 100, uly: 200, lrx: 100, lry: 1200))
    XCTAssertNil(FrameCoordinates.normalizeSurfacePoint(x: 100, y: 200, ulx: 2100, uly: 200, lrx: 100, lry: 1200))
    XCTAssertNil(FrameCoordinates.normalizeSurfacePoint(x: 100, y: 200, ulx: 100, uly: 1200, lrx: 2100, lry: 1200))
    XCTAssertNil(FrameCoordinates.normalizeSurfacePoint(x: .nan, y: 700, ulx: 100, uly: 200, lrx: 2100, lry: 1200))

    // Valid viewport pointer maps accurately into 0–1000 space.
    let sp = try XCTUnwrap(
      FrameCoordinates.spacePoint(
        clientX: 250, clientY: 300,
        viewportX: 50, viewportY: 100, viewportWidth: 800, viewportHeight: 600,
        panX: 0, panY: 0, zoom: 0.5, frameWidth: 1000, frameHeight: 1000))
    XCTAssertEqual(sp.x, 400, accuracy: 1e-9)
    XCTAssertEqual(sp.y, 400, accuracy: 1e-9)

    // Degenerate frame/viewport/zoom and non-finite pointers return nil.
    XCTAssertNil(
      FrameCoordinates.spacePoint(
        clientX: .nan, clientY: 300, viewportX: 0, viewportY: 0, viewportWidth: 800, viewportHeight: 600,
        panX: 0, panY: 0, zoom: 1, frameWidth: 1000, frameHeight: 1000))
    XCTAssertNil(
      FrameCoordinates.spacePoint(
        clientX: 100, clientY: 100, viewportX: 0, viewportY: 0, viewportWidth: 800, viewportHeight: 600,
        panX: 0, panY: 0, zoom: 0, frameWidth: 1000, frameHeight: 1000))
    XCTAssertNil(
      FrameCoordinates.spacePoint(
        clientX: 100, clientY: 100, viewportX: 0, viewportY: 0, viewportWidth: 800, viewportHeight: 600,
        panX: 0, panY: 0, zoom: 1, frameWidth: 0, frameHeight: 1000))
    XCTAssertNil(
      FrameCoordinates.spacePoint(
        clientX: 100, clientY: 100, viewportX: 0, viewportY: 0, viewportWidth: 0, viewportHeight: 600,
        panX: 0, panY: 0, zoom: 1, frameWidth: 1000, frameHeight: 1000))
    XCTAssertNil(
      FrameCoordinates.spacePoint(
        clientX: 1500, clientY: 100, viewportX: 0, viewportY: 0, viewportWidth: 800, viewportHeight: 600,
        panX: 0, panY: 0, zoom: 1, frameWidth: 1000, frameHeight: 1000))
  }

  // MARK: - Projective homography pane sync & overlay exit

  func testProjectiveSyncTransformMapsParallelogramExactlyAndRoundTrips() throws {
    // Parallelogram reproducer: (100,100), (900,140), (900,940), (100,900)
    // in a 1000×1000 frame; relative text position (0.25, 0.5) must map to (300, 510), not (300, 520).
    let scanZone = [100.0, 100.0, 900.0, 140.0, 900.0, 940.0, 100.0, 900.0]
    let textBlock = [0.0, 0.0, 400.0, 800.0]
    let transform = try XCTUnwrap(
      OverlayRegistration.SyncTransform(textBlock: textBlock, scanZone: scanZone, scanSize: (1000, 1000)))

    let forward = try XCTUnwrap(transform.mapTextToScan(x: 0.25 * 400, y: 0.5 * 800))
    XCTAssertEqual(forward.x, 300.0, accuracy: 1e-6)
    XCTAssertEqual(forward.y, 510.0, accuracy: 1e-6)
    let expectedScale = (800.0 * 800.0 + 40.0 * 40.0).squareRoot() / 400.0
    XCTAssertEqual(forward.scale, expectedScale, accuracy: 1e-6)

    // Exact inverse returns relative text position (0.25, 0.5) -> (100, 400) with identical local scale.
    let inverse = try XCTUnwrap(transform.mapScanToText(x: 300.0, y: 510.0))
    XCTAssertEqual(inverse.x / 400.0, 0.25, accuracy: 1e-6)
    XCTAssertEqual(inverse.y / 800.0, 0.5, accuracy: 1e-6)
    XCTAssertEqual(inverse.scale, expectedScale, accuracy: 1e-6)
  }

  func testProjectiveSyncTransformCapturesKeystoneLocalScaleAndRejectsSingularQuads() throws {
    // Perspective keystone trapezoid: top width 700, bottom width 900.
    let keystone = [150.0, 100.0, 850.0, 100.0, 950.0, 900.0, 50.0, 900.0]
    let textBlock = [0.0, 0.0, 500.0, 1000.0]
    let transform = try XCTUnwrap(
      OverlayRegistration.SyncTransform(textBlock: textBlock, scanZone: keystone, scanSize: (1000, 1000)))

    let topMapped = try XCTUnwrap(transform.mapTextToScan(x: 250, y: 100))
    let bottomMapped = try XCTUnwrap(transform.mapTextToScan(x: 250, y: 900))
    XCTAssertGreaterThan(bottomMapped.scale, topMapped.scale)

    let roundTripped = try XCTUnwrap(transform.mapScanToText(x: bottomMapped.x, y: bottomMapped.y))
    XCTAssertEqual(roundTripped.x, 250, accuracy: 1e-6)
    XCTAssertEqual(roundTripped.y, 900, accuracy: 1e-6)
    XCTAssertEqual(roundTripped.scale, bottomMapped.scale, accuracy: 1e-6)

    // Collinear or non-finite quads return nil.
    let collinear = [0.0, 0.0, 100.0, 0.0, 200.0, 0.0, 300.0, 0.0]
    XCTAssertNil(
      OverlayRegistration.SyncTransform(textBlock: textBlock, scanZone: collinear, scanSize: (1000, 1000)))
    XCTAssertNil(
      OverlayRegistration.SyncTransform(textBlock: [0, 0, 0, 100], scanZone: keystone, scanSize: (1000, 1000)))
  }

  // MARK: - Vertical scan rows & logical-axis registration

  func testVerticalScanRowsKeepOverlappingYColumnsDistinctAndSortWordsAlongY() {
    let colATop = OverlayRegistration.ScanRow(
      box: StructureRow(left: 200, top: 10, right: 220, bottom: 300, baseline: 210, scanBlock: 0),
      lines: [[200, 10, 220, 10, 220, 300, 200, 300]],
      words: [
        StructureRow(left: 200, top: 200, right: 220, bottom: 260),
        StructureRow(left: 200, top: 40, right: 220, bottom: 100),
      ])
    let colABottom = OverlayRegistration.ScanRow(
      box: StructureRow(left: 201, top: 320, right: 220, bottom: 500, baseline: 210, scanBlock: 0),
      lines: [[201, 320, 220, 320, 220, 500, 201, 500]],
      words: [StructureRow(left: 201, top: 350, right: 220, bottom: 420)])
    let colB = OverlayRegistration.ScanRow(
      box: StructureRow(left: 160, top: 10, right: 180, bottom: 500, baseline: 170, scanBlock: 0),
      lines: [[160, 10, 180, 10, 180, 500, 160, 500]],
      words: [StructureRow(left: 160, top: 120, right: 180, bottom: 180)])

    // vertical-rl: Col A (merged stacked pieces) first, Col B second; words sorted top-to-bottom along Y.
    let rl = OverlayRegistration.scanRows([colB, colABottom, colATop], axis: .verticalRL)
    XCTAssertEqual(rl.count, 2)
    XCTAssertEqual(rl[0].box.left, 200)
    XCTAssertEqual(rl[0].box.right, 220)
    XCTAssertEqual(rl[0].box.top, 10)
    XCTAssertEqual(rl[0].box.bottom, 500)
    XCTAssertEqual(rl[0].words.map(\.top), [40, 200, 350])
    XCTAssertEqual(rl[1].box.left, 160)
    XCTAssertEqual(rl[1].box.right, 180)

    // vertical-lr: Col B (x=160) precedes Col A (x=200).
    let lr = OverlayRegistration.scanRows([colB, colABottom, colATop], axis: .verticalLR)
    XCTAssertEqual(lr.count, 2)
    XCTAssertEqual(lr[0].box.left, 160)
    XCTAssertEqual(lr[1].box.left, 200)
  }

  func testVerticalLogicalRegistrationComputesPhysicalShiftsForRLAndLR() throws {
    let leading = 40.0

    // vertical-rl: 4 columns progressing right-to-left (x = 400, 360, 320, 280).
    // Edition sits +6px right in X and +10px lower in Y.
    let rlScan = [400.0, 360.0, 320.0, 280.0].map { x in
      StructureRow(left: x - 10, top: 50, right: x + 10, bottom: 350, baseline: x)
    }
    let rlEdition = [406.0, 366.0, 326.0, 286.0].map { x in
      StructureRow(left: x - 10, top: 60, right: x + 10, bottom: 360, alignment: .left, em: 16, baseline: x)
    }
    let rlReg = try XCTUnwrap(
      OverlayRegistration.registrationLogical(
        edition: rlEdition, scan: rlScan, leading: leading, axis: .verticalRL))
    XCTAssertEqual(rlReg.dx, 6.0, accuracy: 1e-6)
    XCTAssertEqual(rlReg.dy, 10.0, accuracy: 1e-6)
    var rlPairs: [[Int]] = []
    for m in rlReg.matches { if case .pair(let e, let s, _) = m { rlPairs.append([e, s]) } }
    XCTAssertEqual(rlPairs, [[0, 0], [1, 1], [2, 2], [3, 3]])

    // vertical-lr: 4 columns progressing left-to-right (x = 100, 140, 180, 220).
    // Edition sits -5px left in X and +8px lower in Y.
    let lrScan = [100.0, 140.0, 180.0, 220.0].map { x in
      StructureRow(left: x - 10, top: 50, right: x + 10, bottom: 350, baseline: x)
    }
    let lrEdition = [95.0, 135.0, 175.0, 215.0].map { x in
      StructureRow(left: x - 10, top: 58, right: x + 10, bottom: 358, alignment: .left, em: 16, baseline: x)
    }
    let lrReg = try XCTUnwrap(
      OverlayRegistration.registrationLogical(
        edition: lrEdition, scan: lrScan, leading: leading, axis: .verticalLR))
    XCTAssertEqual(lrReg.dx, -5.0, accuracy: 1e-6)
    XCTAssertEqual(lrReg.dy, 8.0, accuracy: 1e-6)
    var lrPairs: [[Int]] = []
    for m in lrReg.matches { if case .pair(let e, let s, _) = m { lrPairs.append([e, s]) } }
    XCTAssertEqual(lrPairs, [[0, 0], [1, 1], [2, 2], [3, 3]])
  }

  // MARK: - Multi-column row/band partitioning & RTL final-line alignment

  func testMultiColumnRowsNeverBridgeGuttersWhileWithinBlockFragmentsMerge() {
    // Column 1 (scanBlock 0) at x=10..90 (first row in 2 fragments) and Column 2 (scanBlock 1) at x=510..590,
    // sharing identical Y positions 0..12 and 20..32.
    let boxes = [
      StructureRow(left: 510, top: 0, right: 590, bottom: 12, baseline: 10, scanBlock: 1),
      StructureRow(left: 10, top: 0, right: 40, bottom: 12, baseline: 10, scanBlock: 0),
      StructureRow(left: 50, top: 1, right: 90, bottom: 12, baseline: 10, scanBlock: 0),
      StructureRow(left: 10, top: 20, right: 90, bottom: 32, baseline: 30, scanBlock: 0),
      StructureRow(left: 510, top: 20, right: 590, bottom: 32, baseline: 30, scanBlock: 1),
    ]

    let rows = StructurePairing.rows(boxes)
    XCTAssertEqual(rows.count, 4)
    XCTAssertEqual(rows[0].left, 10)
    XCTAssertEqual(rows[0].right, 90)
    XCTAssertEqual(rows[1].top, 20)
    XCTAssertEqual(rows[1].right, 90)
    XCTAssertEqual(rows[2].left, 510)
    XCTAssertEqual(rows[2].right, 590)
    XCTAssertEqual(rows[3].left, 510)
    XCTAssertEqual(rows[3].top, 20)

    // `OverlayRegistration.scanRows` enforces the same block partitioning.
    let scanLines = boxes.map { b in
      OverlayRegistration.ScanRow(box: b, lines: [[b.left, b.top, b.right, b.top, b.right, b.bottom, b.left, b.bottom]])
    }
    let groupedScan = OverlayRegistration.scanRows(scanLines, axis: .horizontalLTR)
    XCTAssertEqual(groupedScan.count, 4)
    XCTAssertEqual(groupedScan[0].box.right, 90)
    XCTAssertEqual(groupedScan[2].box.left, 510)

    // Horizontal RTL sorts words within each scan row descending by `right`.
    let rtlLine = OverlayRegistration.ScanRow(
      box: StructureRow(left: 100, top: 10, right: 400, bottom: 26, scanBlock: 0),
      lines: [[100, 10, 400, 10, 400, 26, 100, 26]],
      words: [
        StructureRow(left: 100, top: 10, right: 180, bottom: 26),
        StructureRow(left: 300, top: 10, right: 400, bottom: 26),
        StructureRow(left: 200, top: 10, right: 280, bottom: 26),
      ])
    let rtlGrouped = OverlayRegistration.scanRows([rtlLine], axis: .horizontalRTL)
    XCTAssertEqual(rtlGrouped.count, 1)
    XCTAssertEqual(rtlGrouped[0].words.map(\.right), [400, 280, 180])

    // `StructurePairing.columns` likewise never merges pieces across distinct `scanBlock` partitions.
    let verticalBlocks = [
      StructureRow(left: 200, top: 10, right: 220, bottom: 100, baseline: 210, scanBlock: 0),
      StructureRow(left: 200, top: 200, right: 220, bottom: 300, baseline: 210, scanBlock: 1),
    ]
    XCTAssertEqual(StructurePairing.columns(verticalBlocks, rightToLeft: true).count, 2)
  }

  func testRTLJustifiedFinalLinesAlignRightWithZeroEdgeShift() throws {
    // Reproducer: 3 RTL justified paragraph-final rows whose right edges
    // already match the scan (right = 500) while left edges differ by 40px (140 vs 100).
    let editionRaw = [
      StructureRow(left: 100, top: 0, right: 500, bottom: 12, alignment: .justified, em: 16, block: 1, baseline: 10),
      StructureRow(left: 140, top: 20, right: 500, bottom: 32, alignment: .justified, em: 16, block: 1, baseline: 30),
      StructureRow(left: 140, top: 40, right: 500, bottom: 52, alignment: .justified, em: 16, block: 2, baseline: 50),
      StructureRow(left: 140, top: 60, right: 500, bottom: 72, alignment: .justified, em: 16, block: 3, baseline: 70),
    ]
    let scan = [
      StructureRow(left: 100, top: 0, right: 500, bottom: 12, baseline: 10),
      StructureRow(left: 100, top: 20, right: 500, bottom: 32, baseline: 30),
      StructureRow(left: 100, top: 40, right: 500, bottom: 52, baseline: 50),
      StructureRow(left: 100, top: 60, right: 500, bottom: 72, baseline: 70),
    ]

    let rtlRows = StructurePairing.lastLinesStart(editionRaw, rightToLeft: true, vertical: false)
    XCTAssertEqual(rtlRows.map(\.alignment), [.justified, .right, .right, .right])

    let rtlMatches = try XCTUnwrap(StructurePairing.pair(edition: rtlRows, scan: scan, leading: 20))
    XCTAssertEqual(OverlayRegistration.edgeShift(rtlMatches, edition: rtlRows, scan: scan), 0.0, accuracy: 1e-9)
    XCTAssertTrue(StructurePairing.aligned(rtlRows[1], scan[1]))
    XCTAssertTrue(StructurePairing.aligned(rtlRows[2], scan[2]))
    XCTAssertTrue(StructurePairing.aligned(rtlRows[3], scan[3]))

    // Contrast: LTR treats final rows as `.left`, yielding the 40px shift when left edges differ.
    let ltrRows = StructurePairing.lastLinesStart(editionRaw, rightToLeft: false, vertical: false)
    XCTAssertEqual(ltrRows.map(\.alignment), [.justified, .left, .left, .left])
    XCTAssertEqual(OverlayRegistration.edgeShift(rtlMatches, edition: ltrRows, scan: scan), 40.0, accuracy: 1e-9)

    // Vertical justified paragraph-final rows align to `.left` (logical inline start = top).
    let verticalRows = StructurePairing.lastLinesStart(editionRaw, rightToLeft: false, vertical: true)
    XCTAssertEqual(verticalRows.map(\.alignment), [.justified, .left, .left, .left])
  }

  func testMultiColumnLineBandsNeverBridgeColumnGutters() {
    let items: [(block: Int, line: Int, box: [Double])] = [
      (block: 0, line: 0, box: [10, 100, 50, 112]),
      (block: 0, line: 0, box: [55, 100, 90, 112]),
      (block: 1, line: 0, box: [510, 100, 550, 112]),
      (block: 1, line: 0, box: [555, 100, 590, 112]),
    ]

    let bands = OverlayRegistration.lineBands(items, vertical: false)
    XCTAssertEqual(bands.count, 2)
    XCTAssertEqual(bands[0], [10, 100, 90, 112])
    XCTAssertEqual(bands[1], [510, 100, 590, 112])

    // Vertical bands merge along Y within one column block and physical line without bridging adjacent columns.
    let verticalItems: [(block: Int, line: Int, box: [Double])] = [
      (block: 0, line: 0, box: [200, 20, 220, 60]),
      (block: 0, line: 0, box: [200, 70, 220, 120]),
      (block: 1, line: 0, box: [160, 20, 180, 120]),
    ]
    let verticalBands = OverlayRegistration.lineBands(verticalItems, vertical: true)
    XCTAssertEqual(verticalBands.count, 2)
    XCTAssertEqual(verticalBands[0], [200, 20, 220, 120])
    XCTAssertEqual(verticalBands[1], [160, 20, 180, 120])
  }

  func testWordGeometryParsesNormalizedRectanglesAndMeasuredPolygonsForHitTestingAndFragments() throws {
    let encoded =
      "z1 0 0 200 100 230 100 230 130 200 130;"
      + "z2 0 0 240 100 270 100 270 130 240 130;"
      + "skewed 1 2 370.25 202.1 405.75 204.5 404.9 224.8 369.4 222.4 345.45 211.89 550.45 215.76;"
      + "malformed 0 0 1 2 3"
    let zones = OverlayRegistration.wordGeometry(encoded)
    XCTAssertEqual(zones.count, 3)
    XCTAssertEqual(zones[0].id, "z1")
    XCTAssertEqual(zones[0].block, 0)
    XCTAssertEqual(zones[0].line, 0)
    XCTAssertEqual(zones[0].box, [200, 100, 230, 130])
    XCTAssertEqual(zones[1].id, "z2")
    XCTAssertEqual(zones[1].box, [240, 100, 270, 130])
    XCTAssertEqual(zones[2].id, "skewed")
    XCTAssertEqual(zones[2].block, 1)
    XCTAssertEqual(zones[2].line, 2)
    XCTAssertEqual(zones[2].baseline, [345.45, 211.89, 550.45, 215.76])

    let f1 = OverlayRegistration.wordFragments(["z1"], in: zones)
    let f2 = OverlayRegistration.wordFragments(["z2"], in: zones)
    XCTAssertEqual(f1.count, 1)
    XCTAssertEqual(f2.count, 1)
    let candidates = [
      OverlayRegistration.WordHitCandidate(
        wordIndex: 0, fragmentIndex: f1[0].fragmentIndex, zoneIndex: f1[0].polygons[0].zoneIndex,
        polygon: f1[0].polygons[0].polygon, box: f1[0].polygons[0].box,
        lineIndex: f1[0].line, baseline: f1[0].baseline),
      OverlayRegistration.WordHitCandidate(
        wordIndex: 1, fragmentIndex: f2[0].fragmentIndex, zoneIndex: f2[0].polygons[0].zoneIndex,
        polygon: f2[0].polygons[0].polygon, box: f2[0].polygons[0].box,
        lineIndex: f2[0].line, baseline: f2[0].baseline),
    ]
    XCTAssertEqual(
      try XCTUnwrap(OverlayRegistration.resolveWordHit(point: (215, 115), candidates: candidates)),
      OverlayRegistration.WordHit(wordIndex: 0, fragmentIndex: 0, zoneIndex: 0))
    XCTAssertEqual(
      try XCTUnwrap(OverlayRegistration.resolveWordHit(point: (255, 115), candidates: candidates)),
      OverlayRegistration.WordHit(wordIndex: 1, fragmentIndex: 0, zoneIndex: 1))
    XCTAssertNil(OverlayRegistration.resolveWordHit(point: (235, 115), candidates: candidates))
  }

  func testLineBandsPreserveSeparatedDropCapsDistinctLinesAndVerticalCrossAxisRatio() {
    // Hamlet Q1 p. 3: two-line dropped initial "S" and continuation "Tand" + "who" on line 4,
    // plus "Tis" below "Tand" on line 5. "S" must never merge with "Tand" over "Tis".
    let hamletLine: [(block: Int, line: Int, box: [Double])] = [
      (block: 0, line: 4, box: [344, 446, 363, 474]),
      (block: 0, line: 4, box: [363, 446, 398, 458]),
      (block: 0, line: 4, box: [402, 446, 430, 458]),
    ]
    XCTAssertEqual(
      OverlayRegistration.lineBands(hamletLine, vertical: false),
      [[344, 446, 363, 474], [363, 446, 430, 458]])

    // Distinct physical lines never recombine even when their vertical intervals overlap.
    let overlappingLines: [(block: Int, line: Int, box: [Double])] = [
      (block: 0, line: 4, box: [363, 446, 398, 464]),
      (block: 0, line: 5, box: [400, 452, 440, 470]),
    ]
    XCTAssertEqual(
      OverlayRegistration.lineBands(overlappingLines, vertical: false),
      [[363, 446, 398, 464], [400, 452, 440, 470]])

    // Vertical writing applies the same 1.5 cross-axis ratio on X width and requires matching physical line.
    let verticalDropCap: [(block: Int, line: Int, box: [Double])] = [
      (block: 0, line: 0, box: [200, 100, 240, 130]),
      (block: 0, line: 0, box: [200, 130, 220, 180]),
      (block: 0, line: 0, box: [200, 185, 220, 240]),
      (block: 0, line: 1, box: [200, 130, 220, 180]),
    ]
    XCTAssertEqual(
      OverlayRegistration.lineBands(verticalDropCap, vertical: true),
      [[200, 100, 240, 130], [200, 130, 220, 240], [200, 130, 220, 180]])
  }

  // MARK: - SVG-local painted-shape hit testing (offscreen-safe figure correspondence)

  func testSVGLocalHitTestPreservesEvenOddAndNonZeroHolesAcrossTransformsAndViewBox() throws {
    // Ornamental border frame in a shifted viewBox with an evenodd transparent hole
    // and a rotated/translated inner emblem.
    let svg = """
      <svg xmlns="http://www.w3.org/2000/svg" viewBox="10 20 100 100" preserveAspectRatio="none">
        <path fill="currentColor" fill-rule="evenodd"
              d="M10 20 H110 V120 H10 Z M30 40 H90 V100 H30 Z"/>
        <g transform="translate(60, 70) rotate(45)">
          <rect x="-5" y="-5" width="10" height="10" fill="currentColor"/>
        </g>
      </svg>
      """
    let drawing = try XCTUnwrap(SVGDrawingHitTest.parseDrawingXML(svg))

    // Border ink around the outer 20% perimeter hits painted fill.
    XCTAssertTrue(drawing.containsPaintedPoint(normalizedX: 0.05, normalizedY: 0.5))
    XCTAssertTrue(drawing.containsPaintedPoint(normalizedX: 0.95, normalizedY: 0.5))
    // Transparent interior hole misses (preserving interior words/elements).
    XCTAssertFalse(drawing.containsPaintedPoint(normalizedX: 0.3, normalizedY: 0.3))
    XCTAssertFalse(drawing.containsPaintedPoint(normalizedX: 0.7, normalizedY: 0.7))
    // Center rotated emblem hits through the cumulative group transform.
    XCTAssertTrue(drawing.containsPaintedPoint(normalizedX: 0.5, normalizedY: 0.5))

    // Non-zero winding rule with opposite-wound inner hole also leaves the center transparent.
    let nonZeroSVG = """
      <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100" preserveAspectRatio="none">
        <path fill="black" fill-rule="nonzero"
              d="M0 0 L100 0 L100 100 L0 100 Z M25 25 L25 75 L75 75 L75 25 Z"/>
      </svg>
      """
    let nonZero = try XCTUnwrap(SVGDrawingHitTest.parseDrawingXML(nonZeroSVG))
    XCTAssertTrue(nonZero.containsPaintedPoint(normalizedX: 0.1, normalizedY: 0.5))
    XCTAssertFalse(nonZero.containsPaintedPoint(normalizedX: 0.5, normalizedY: 0.5))
  }

  func testSVGLocalHitTestSupportsPrimitivesStrokesVisibilityAndPreserveAspectRatio() throws {
    // Stroked-only ring (`fill="none"`) hits on its stroke and misses its hollow center;
    // hidden and `display:none` shapes never hit; curved arc/bezier paths hit accurately.
    let svg = """
      <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100" preserveAspectRatio="xMidYMid meet">
        <circle cx="50" cy="50" r="30" fill="none" stroke="black" stroke-width="6"/>
        <rect x="0" y="0" width="100" height="100" fill="black" display="none"/>
        <rect x="0" y="0" width="100" height="100" fill="black" visibility="hidden"/>
        <line x1="10" y1="90" x2="90" y2="90" stroke="black" stroke-width="4"/>
      </svg>
      """
    let drawing = try XCTUnwrap(SVGDrawingHitTest.parseDrawingXML(svg))

    // Square viewport (100x100): (0.8, 0.5) is at (80, 50) directly on the circle stroke.
    XCTAssertTrue(drawing.containsPaintedPoint(normalizedX: 0.8, normalizedY: 0.5, viewportWidth: 100, viewportHeight: 100))
    // Hollow center of stroked circle misses.
    XCTAssertFalse(drawing.containsPaintedPoint(normalizedX: 0.5, normalizedY: 0.5, viewportWidth: 100, viewportHeight: 100))
    // Line stroke at y=90 hits; slightly above line misses.
    XCTAssertTrue(drawing.containsPaintedPoint(normalizedX: 0.5, normalizedY: 0.9, viewportWidth: 100, viewportHeight: 100))
    XCTAssertFalse(drawing.containsPaintedPoint(normalizedX: 0.5, normalizedY: 0.85, viewportWidth: 100, viewportHeight: 100))

    // Wide 200x100 viewport with `xMidYMid meet` letterboxes the 100x100 viewBox into x=[50, 150]:
    // normalizedX=0.1 maps to viewport x=20 (outside viewBox), normalizedX=0.65 maps to viewBox x=80 (on circle stroke).
    XCTAssertFalse(drawing.containsPaintedPoint(normalizedX: 0.1, normalizedY: 0.5, viewportWidth: 200, viewportHeight: 100))
    XCTAssertTrue(drawing.containsPaintedPoint(normalizedX: 0.65, normalizedY: 0.5, viewportWidth: 200, viewportHeight: 100))
  }

  func testSVGLocalHitTestResolvesLocalAndExternalSymbolUseReferences() throws {
    // Matches `TEIView` + `TEIDrawing.referenced` production markup: outer `<svg>` with
    // `<use href="/figures/crest.svg#figure" width="100%" height="100%"/>` referencing
    // an external `<symbol id="figure" viewBox="..." preserveAspectRatio="none">`.
    let outerSVG = """
      <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 20 10" preserveAspectRatio="none">
        <use href="/figures/crest.svg#figure" width="100%" height="100%"/>
      </svg>
      """
    let externalSVG = """
      <svg xmlns="http://www.w3.org/2000/svg" width="200" height="100" viewBox="0 0 200 100">
        <symbol id="figure" viewBox="0 0 200 100" preserveAspectRatio="none">
          <path fill="currentColor" fill-rule="evenodd"
                d="M0 0 H200 V100 H0 Z M50 25 H150 V75 H50 Z"/>
        </symbol>
        <use href="#figure" width="100%" height="100%"/>
      </svg>
      """
    let drawing = try XCTUnwrap(SVGDrawingHitTest.parseDrawingXML(outerSVG))
    let externalDoc = try XCTUnwrap(SVGDrawingHitTest.parseXML(externalSVG))
    XCTAssertEqual(drawing.externalURLs, ["/figures/crest.svg"])

    let resolve: (String) -> SVGDrawingHitTest.Document? = { url in
      url == "/figures/crest.svg" ? externalDoc : nil
    }
    // Painted border of external symbol hits even with zero viewport dimensions (offscreen/unmounted).
    XCTAssertTrue(drawing.containsPaintedPoint(normalizedX: 0.1, normalizedY: 0.5, resolveExternal: resolve))
    // Transparent hole of external symbol misses.
    XCTAssertFalse(drawing.containsPaintedPoint(normalizedX: 0.5, normalizedY: 0.5, resolveExternal: resolve))

    // Also verify compact arc flags (`a20 20 0 1140 0`) and local `<defs><symbol>` reuse.
    let localUseSVG = """
      <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100" preserveAspectRatio="none">
        <defs>
          <symbol id="dot" viewBox="0 0 40 40" preserveAspectRatio="none">
            <path fill="black" d="M0 20 a20 20 0 1140 0 a20 20 0 11-40 0 Z"/>
          </symbol>
        </defs>
        <use href="#dot" x="50" y="50" width="50" height="50"/>
      </svg>
      """
    let localDrawing = try XCTUnwrap(SVGDrawingHitTest.parseDrawingXML(localUseSVG))
    XCTAssertTrue(localDrawing.containsPaintedPoint(normalizedX: 0.75, normalizedY: 0.75))
    XCTAssertFalse(localDrawing.containsPaintedPoint(normalizedX: 0.25, normalizedY: 0.25))
  }

  func testWordFragmentsAndLineBandsMergeTallShortSameLineGlyphsWhilePreservingDropCapsAndWrappedLines() {
    // Horizontal capital `P` (height 18) + short lowercase `e` (height 10) on the same baseline
    // have ratio 1.8 > 1.5, yet belong to one visual fragment and one line band.
    let horizZones = [
      ScanWordZone(
        id: "z-P", block: 0, line: 2,
        polygon: [100, 82, 112, 82, 112, 100, 100, 100], box: [100, 82, 112, 100], baseline: []),
      ScanWordZone(
        id: "z-e", block: 0, line: 2,
        polygon: [113, 90, 121, 90, 121, 100, 113, 100], box: [113, 90, 121, 100], baseline: []),
      // Tall ascender+descender `ſ` (height 23) + lowercase `e` (height 10), ratio 2.3.
      ScanWordZone(
        id: "z-slong", block: 0, line: 2,
        polygon: [122, 82, 130, 82, 130, 105, 122, 105], box: [122, 82, 130, 105], baseline: []),
      // Wrapped continuation on the next physical line must still split cleanly.
      ScanWordZone(
        id: "z-wrap", block: 0, line: 3,
        polygon: [100, 112, 125, 112, 125, 122, 100, 122], box: [100, 112, 125, 122], baseline: []),
    ]
    let horizFrags = OverlayRegistration.wordFragments(["z-P", "z-e", "z-slong", "z-wrap"], in: horizZones)
    XCTAssertEqual(horizFrags.count, 2)
    XCTAssertEqual(horizFrags[0].box, [100, 82, 130, 105])
    XCTAssertEqual(horizFrags[0].fragmentIndex, 0)
    XCTAssertEqual(horizFrags[1].box, [100, 112, 125, 122])
    XCTAssertEqual(horizFrags[1].fragmentIndex, 1)

    let horizBands = OverlayRegistration.lineBands([
      (block: 0, line: 2, box: [100, 82, 112, 100]),
      (block: 0, line: 2, box: [113, 90, 121, 100]),
      (block: 0, line: 2, box: [122, 82, 130, 105]),
      (block: 0, line: 3, box: [100, 112, 125, 122]),
    ], vertical: false)
    XCTAssertEqual(horizBands, [[100, 82, 130, 105], [100, 112, 125, 122]])

    // Vertical CJK wide glyph `一` (width 20, x=[200,220]) + narrow centered glyph `丨`
    // (width 6, x=[207,213], ratio 3.33) in the same column merge into one fragment and band.
    let vertZones = [
      ScanWordZone(
        id: "z-wide", block: 0, line: 0,
        polygon: [200, 100, 220, 100, 220, 108, 200, 108], box: [200, 100, 220, 108], baseline: []),
      ScanWordZone(
        id: "z-narrow", block: 0, line: 0,
        polygon: [207, 110, 213, 110, 213, 130, 207, 130], box: [207, 110, 213, 130], baseline: []),
    ]
    let vertFrags = OverlayRegistration.wordFragments(["z-wide", "z-narrow"], in: vertZones, vertical: true)
    XCTAssertEqual(vertFrags.count, 1)
    XCTAssertEqual(vertFrags[0].box, [200, 100, 220, 130])
    let vertBands = OverlayRegistration.lineBands([
      (block: 0, line: 0, box: [200, 100, 220, 108]),
      (block: 0, line: 0, box: [207, 110, 213, 130]),
    ], vertical: true)
    XCTAssertEqual(vertBands, [[200, 100, 220, 130]])
  }
}
