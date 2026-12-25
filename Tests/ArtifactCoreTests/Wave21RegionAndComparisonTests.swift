import XCTest

@testable import ArtifactCore

/// Wave 21 WP-21F (Audit #26 Findings #2, #5, #13, #14, #15):
/// - #2: Rectangular raw surface corner preservation, per-axis polygon preservation,
///   single-vertex axis preservation, and no-op round-trips.
/// - #5: Bounded Needleman–Wunsch structure comparison with rolling 1D cost rows,
///   2-bit packed traceback, overflow-checked dimensions, and failable registration.
/// - #13: Single-axis keyboard crop resize (`CropInteractionState.resizeByKey`).
/// - #14: Multi-pointer `facs` / `sameAs` / `corresp` union resolution and XML entity decoding.
/// - #15: Overflow-safe `MarkupRegion.checked` and `MarkupRegion.box(around:)`.
final class Wave21RegionAndComparisonTests: XCTestCase {
  private func region(_ text: String, caretAt needle: String, zones: String = "") -> MarkupRegion? {
    let bytes = Array(text.utf8)
    let caret = text.range(of: needle).map { text.utf8.distance(from: text.utf8.startIndex, to: $0.lowerBound) } ?? 0
    return MarkupRegion.at(bytes, caret: caret, zones: zones)
  }

  // MARK: - Finding #2: Raw rectangular corners & per-axis polygon preservation

  func testHighResSurfaceRectangularZonePreservesUntouchedEdgesVerbatim() throws {
    // On a 0..4000 surface, 101 -> 25.25 (rounds to 25) and 301 -> 75.25 (rounds to 75).
    // Editing horizontally must NOT snap uly/lry from 101/301 to 100/300.
    let text =
      ##"<facsimile><surface ulx="0" uly="0" lrx="4000" lry="4000"><zone xml:id="z" ulx="101" uly="101" lrx="301" lry="301"/></surface></facsimile><text><p facs="#z">Hi</p></text>"##

    for needle in [#"xml:id="z""#, "Hi"] {
      let found = try XCTUnwrap(region(text, caretAt: needle))
      XCTAssertEqual([found.x, found.y, found.width, found.height], [25, 25, 50, 50])
      XCTAssertEqual(found.rawULX, 101)
      XCTAssertEqual(found.rawULY, 101)
      XCTAssertEqual(found.rawLRX, 301)
      XCTAssertEqual(found.rawLRY, 301)
      XCTAssertTrue(found.editable)

      // No-op round-trips verbatim.
      XCTAssertEqual(
        found.writing(x: found.x, y: found.y, width: found.width, height: found.height),
        #"101" uly="101" lrx="301" lry="301"#)

      // Horizontal nudge (+1 in 0..1000 => +4 in 0..4000) preserves uly/lry verbatim.
      XCTAssertEqual(
        found.writing(x: found.x + 1, y: found.y, width: found.width, height: found.height),
        #"105" uly="101" lrx="305" lry="301"#)

      // Vertical nudge (+1 in 0..1000 => +4 in 0..4000) preserves ulx/lrx verbatim.
      XCTAssertEqual(
        found.writing(x: found.x, y: found.y + 1, width: found.width, height: found.height),
        #"101" uly="105" lrx="301" lry="305"#)

      // Right-edge resize only preserves ulx, uly, lry verbatim.
      XCTAssertEqual(
        found.writing(x: found.x, y: found.y, width: found.width + 2, height: found.height),
        #"101" uly="101" lrx="309" lry="301"#)

      // Left-edge resize only preserves uly, lrx, lry verbatim.
      XCTAssertEqual(
        found.writing(x: found.x + 1, y: found.y, width: found.width - 1, height: found.height),
        #"105" uly="101" lrx="301" lry="301"#)
    }
  }

  func testFractionalSurfaceRectangularZonePreservesUntouchedEdges() throws {
    let text =
      ##"<surface ulx="0" uly="0" lrx="1" lry="1"><zone xml:id="f" ulx="0.1012" uly="0.2034" lrx="0.3056" lry="0.4078"/></surface>"##
    let found = try XCTUnwrap(region(text, caretAt: #"xml:id="f""#))
    XCTAssertEqual(found.rawULX, 0.1012)
    XCTAssertEqual(found.rawULY, 0.2034)
    XCTAssertEqual(found.rawLRX, 0.3056)
    XCTAssertEqual(found.rawLRY, 0.4078)

    // No-op round-trips verbatim.
    XCTAssertEqual(
      found.writing(x: found.x, y: found.y, width: found.width, height: found.height),
      #"0.1012" uly="0.2034" lrx="0.3056" lry="0.4078"#)

    // Horizontal move preserves exact fractional Y corners.
    let shifted = found.writing(x: found.x + 10, y: found.y, width: found.width, height: found.height)
    XCTAssertTrue(shifted.contains(#" uly="0.2034" "#))
    XCTAssertTrue(shifted.hasSuffix(#" lry="0.4078"#))
  }

  func testIsSameDistinguishesRawCornersWithinSameNormalizedCell() throws {
    let a = try XCTUnwrap(
      region(
        ##"<surface ulx="0" uly="0" lrx="4000" lry="4000"><zone xml:id="z" ulx="100" uly="100" lrx="300" lry="300"/></surface>"##,
        caretAt: #"xml:id="z""#))
    let b = try XCTUnwrap(
      region(
        ##"<surface ulx="0" uly="0" lrx="4000" lry="4000"><zone xml:id="z" ulx="101" uly="101" lrx="301" lry="301"/></surface>"##,
        caretAt: #"xml:id="z""#))
    XCTAssertEqual([a.x, a.y, a.width, a.height], [b.x, b.y, b.width, b.height])
    XCTAssertFalse(a.isSame(as: b))
    XCTAssertTrue(a.isSame(as: a))
  }

  func testPolygonBoxMoveAndSingleVertexDragPreserveUntouchedAxesVerbatim() throws {
    let text =
      ##"<surface ulx="0" uly="0" lrx="4000" lry="4000"><zone xml:id="p" points="101,103 301,107 303,309 105,307"/></surface>"##
    let found = try XCTUnwrap(region(text, caretAt: #"xml:id="p""#))
    XCTAssertEqual([found.x, found.y, found.width, found.height], [25, 26, 51, 51])

    // Horizontal box move preserves every vertex's exact raw Y coordinate (103, 107, 309, 307).
    let movedX = found.writing(x: found.x + 2, y: found.y, width: found.width, height: found.height)
    XCTAssertEqual(movedX, "109,103 309,107 311,309 113,307")

    // Vertical box move preserves every vertex's exact raw X coordinate (101, 301, 303, 105).
    let movedY = found.writing(x: found.x, y: found.y + 2, width: found.width, height: found.height)
    XCTAssertEqual(movedY, "101,111 301,115 303,317 105,315")

    // Single-vertex horizontal drag preserves that vertex's raw Y (103) and all other vertices verbatim.
    let v0X = found.writing(vertex: 0, toX: 50, y: found.points[1])
    XCTAssertEqual(v0X, "200,103 301,107 303,309 105,307")

    // Single-vertex vertical drag preserves that vertex's raw X (101) and all other vertices verbatim.
    let v0Y = found.writing(vertex: 0, toX: found.points[0], y: 50)
    XCTAssertEqual(v0Y, "101,200 301,107 303,309 105,307")

    // Single-vertex no-op drag round-trips verbatim.
    let v0Same = found.writing(vertex: 0, toX: found.points[0], y: found.points[1])
    XCTAssertEqual(v0Same, "101,103 301,107 303,309 105,307")
  }

  // MARK: - Finding #5: Bounded StructurePairing & failable OverlayRegistration

  private static func referencePair(
    edition: [StructureRow], scan: [StructureRow], leading: Double
  ) -> [StructurePairing.Match] {
    let n = edition.count
    let m = scan.count
    var cost = [[Double]](repeating: [Double](repeating: 0, count: m + 1), count: n + 1)
    var step = [[Int]](repeating: [Int](repeating: 0, count: m + 1), count: n + 1)
    for i in 0...n {
      for j in 0...m {
        if i == 0 && j == 0 { continue }
        var best = Double.infinity
        var move = 0
        if i > 0 && j > 0 {
          best = cost[i - 1][j - 1] + 2 * abs(edition[i - 1].seated - scan[j - 1].seated)
        }
        if i > 0, cost[i - 1][j] + leading < best {
          best = cost[i - 1][j] + leading
          move = 1
        }
        if j > 0, cost[i][j - 1] + leading < best {
          best = cost[i][j - 1] + leading
          move = 2
        } else if i > 0, j > 0, move == 1, cost[i][j - 1] + leading == best {
          move = edition[i - 1].top >= scan[j - 1].top ? 1 : 2
        }
        cost[i][j] = best
        step[i][j] = move
      }
    }
    var matches: [StructurePairing.Match] = []
    var i = n
    var j = m
    while i > 0 || j > 0 {
      switch step[i][j] {
      case 0:
        matches.append(
          .pair(edition: i - 1, scan: j - 1, within: StructurePairing.within(edition[i - 1], scan[j - 1], leading: leading)))
        i -= 1
        j -= 1
      case 1:
        matches.append(.extra(edition: i - 1))
        i -= 1
      default:
        matches.append(.missing(scan: j - 1))
        j -= 1
      }
    }
    return matches.reversed()
  }

  func testRollingAndTwoBitPackedAlignmentMatchesReferenceIncludingTieBreaking() throws {
    let leading = 20.0

    // Empty & one-sided edge cases.
    XCTAssertEqual(StructurePairing.align(edition: [], scan: [], leading: leading), .paired([]))
    let two = [StructureRow(left: 0, top: 0, right: 100, bottom: 12), StructureRow(left: 0, top: 20, right: 100, bottom: 32)]
    XCTAssertEqual(
      StructurePairing.align(edition: two, scan: [], leading: leading),
      .paired([.extra(edition: 0), .extra(edition: 1)]))
    XCTAssertEqual(
      StructurePairing.align(edition: [], scan: two, leading: leading),
      .paired([.missing(scan: 0), .missing(scan: 1)]))

    // Tie-breaking when extra and missing have identical cost: lower row comes last.
    let eHigher = [StructureRow(left: 0, top: 0, right: 100, bottom: 10)]
    let sLower = [StructureRow(left: 0, top: 50, right: 100, bottom: 60)]
    XCTAssertEqual(
      try XCTUnwrap(StructurePairing.pair(edition: eHigher, scan: sLower, leading: leading)),
      Self.referencePair(edition: eHigher, scan: sLower, leading: leading))
    XCTAssertEqual(
      try XCTUnwrap(StructurePairing.pair(edition: sLower, scan: eHigher, leading: leading)),
      Self.referencePair(edition: sLower, scan: eHigher, leading: leading))

    // Non-multiple-of-4 grid (13 x 17 -> 14 * 18 = 252 cells) exercising every 2-bit slot.
    let edition = (0..<13).map { i in
      let y = Double(i) * 24.0 + (i % 3 == 0 ? 7.0 : 0.0)
      return StructureRow(left: 10, top: y, right: 200, bottom: y + 12, baseline: y + 10)
    }
    let scan = (0..<17).map { j in
      let y = Double(j) * 19.0 + (j % 4 == 1 ? 3.5 : 0.0)
      return StructureRow(left: 12, top: y, right: 198, bottom: y + 12, baseline: y + 10)
    }
    let expected = Self.referencePair(edition: edition, scan: scan, leading: leading)
    XCTAssertEqual(StructurePairing.align(edition: edition, scan: scan, leading: leading), .paired(expected))
    XCTAssertEqual(try XCTUnwrap(StructurePairing.pair(edition: edition, scan: scan, leading: leading)), expected)
  }

  func testStructurePairingRejectsOverBudgetAndOverflowInputsWithoutAllocating() {
    XCTAssertEqual(StructurePairing.maxComparisonCells, 1_048_576)

    // Overflow & invalid dimensions in requiredCells.
    XCTAssertNil(StructurePairing.requiredCells(editionCount: Int.max, scanCount: 1))
    XCTAssertNil(StructurePairing.requiredCells(editionCount: 1, scanCount: Int.max))
    XCTAssertNil(StructurePairing.requiredCells(editionCount: Int.max / 2, scanCount: Int.max / 2, maxCells: Int.max))
    XCTAssertNil(StructurePairing.requiredCells(editionCount: -1, scanCount: 5))
    XCTAssertNil(StructurePairing.requiredCells(editionCount: 5, scanCount: -1))
    XCTAssertNil(StructurePairing.requiredCells(editionCount: 5, scanCount: 5, maxCells: 0))
    XCTAssertEqual(StructurePairing.requiredCells(editionCount: 1023, scanCount: 1023), 1_048_576)
    XCTAssertNil(StructurePairing.requiredCells(editionCount: 1024, scanCount: 1024))

    // Exact budget boundary on align.
    let a = (0..<4).map { StructureRow(left: 0, top: Double($0) * 20, right: 100, bottom: Double($0) * 20 + 10) }
    let b = (0..<5).map { StructureRow(left: 0, top: Double($0) * 20, right: 100, bottom: Double($0) * 20 + 10) }
    // (4 + 1) * (5 + 1) = 30 cells.
    if case .paired = StructurePairing.align(edition: a, scan: b, leading: 20, maxCells: 30) {
      // ok
    } else {
      XCTFail("expected exact-budget alignment to succeed")
    }
    XCTAssertEqual(StructurePairing.align(edition: a, scan: b, leading: 20, maxCells: 29), .unavailable)

    // Over default 1,048,576 cell budget (1025 x 1025 => 1,052,676 cells).
    let huge = (0..<1025).map { StructureRow(left: 0, top: Double($0) * 20, right: 100, bottom: Double($0) * 20 + 10) }
    XCTAssertEqual(StructurePairing.align(edition: huge, scan: huge, leading: 20), .unavailable)
    XCTAssertNil(StructurePairing.pair(edition: huge, scan: huge, leading: 20))
    XCTAssertNil(OverlayRegistration.registrationDown(edition: huge, scan: huge, leading: 20))

    // OverlayRegistration.registrationDown returns nil on custom small budget too.
    XCTAssertNil(OverlayRegistration.registrationDown(edition: a, scan: b, leading: 20, maxCells: 29))
  }

  // MARK: - Finding #13: Single-axis keyboard crop resize

  func testCropResizeByKeyOnlyClampsActiveAxisAndRespectsFrameEdges() {
    var state = CropInteractionState()

    // Thin horizontal strip (height 5 < minStepY 10): horizontal resize must NOT inflate height.
    state.box = CropInteractionState.Rect(x: 100, y: 100, width: 50, height: 5)
    state.resizeByKey(dx: 10, dy: 0, minStepX: 10, minStepY: 10, frameWidth: 1000, frameHeight: 1000)
    XCTAssertEqual(state.box, CropInteractionState.Rect(x: 100, y: 100, width: 60, height: 5))

    state.resizeByKey(dx: -100, dy: 0, minStepX: 10, minStepY: 10, frameWidth: 1000, frameHeight: 1000)
    XCTAssertEqual(state.box, CropInteractionState.Rect(x: 100, y: 100, width: 10, height: 5))

    // Narrow vertical strip (width 5 < minStepX 10): vertical resize must NOT inflate width.
    state.box = CropInteractionState.Rect(x: 100, y: 100, width: 5, height: 50)
    state.resizeByKey(dx: 0, dy: 10, minStepX: 10, minStepY: 10, frameWidth: 1000, frameHeight: 1000)
    XCTAssertEqual(state.box, CropInteractionState.Rect(x: 100, y: 100, width: 5, height: 60))

    // Near bottom edge (y = 996, h = 4 on 1000px frame): neither horizontal nor vertical resize overflows frame.
    state.box = CropInteractionState.Rect(x: 100, y: 996, width: 50, height: 4)
    state.resizeByKey(dx: 10, dy: 0, minStepX: 10, minStepY: 10, frameWidth: 1000, frameHeight: 1000)
    XCTAssertEqual(state.box, CropInteractionState.Rect(x: 100, y: 996, width: 60, height: 4))
    XCTAssertLessThanOrEqual(state.box.y + state.box.height, 1000)

    state.resizeByKey(dx: 0, dy: 10, minStepX: 10, minStepY: 10, frameWidth: 1000, frameHeight: 1000)
    XCTAssertEqual(state.box, CropInteractionState.Rect(x: 100, y: 996, width: 60, height: 4))
    XCTAssertLessThanOrEqual(state.box.y + state.box.height, 1000)

    state.resizeByKey(dx: 0, dy: -10, minStepX: 10, minStepY: 10, frameWidth: 1000, frameHeight: 1000)
    XCTAssertEqual(state.box, CropInteractionState.Rect(x: 100, y: 996, width: 60, height: 4))

    // Near right edge (x = 996, w = 4 on 1000px frame): stays within frame.
    state.box = CropInteractionState.Rect(x: 996, y: 100, width: 4, height: 50)
    state.resizeByKey(dx: 0, dy: 10, minStepX: 10, minStepY: 10, frameWidth: 1000, frameHeight: 1000)
    XCTAssertEqual(state.box, CropInteractionState.Rect(x: 996, y: 100, width: 4, height: 60))
    state.resizeByKey(dx: 10, dy: 0, minStepX: 10, minStepY: 10, frameWidth: 1000, frameHeight: 1000)
    XCTAssertEqual(state.box, CropInteractionState.Rect(x: 996, y: 100, width: 4, height: 60))
    XCTAssertLessThanOrEqual(state.box.x + state.box.width, 1000)
  }

  // MARK: - Finding #14: Multi-pointer facs/sameAs/corresp & XML entities

  func testMultiPointerFacsResolvesToNonEditableUnionAndDecodesEntities() throws {
    let text =
      ##"<facsimile><surface>"##
      + ##"<zone xml:id="a" ulx="10" uly="20" lrx="60" lry="70"/>"##
      + ##"<zone xml:id="b" ulx="100" uly="40" lrx="200" lry="120"/>"##
      + ##"<zone xml:id="c&amp;1" ulx="210" uly="10" lrx="260" lry="90"/>"##
      + ##"</surface></facsimile>"##
      + ##"<text>"##
      + ##"<w facs="#a">Single</w>"##
      + ##"<w facs="&#35;a">EntitySingle</w>"##
      + ##"<w facs="#a #b">Pair</w>"##
      + ##"<w facs="&#35;a&#x20;&#x23;b&#10;&#35;c&amp;1">EntityTriple</w>"##
      + ##"<w facs="#a #missing">Partial</w>"##
      + ##"<w facs="#missing1 #missing2">AllMissing</w>"##
      + ##"<w facs="&amp;#35;a">DoubleEncoded</w>"##
      + ##"<pb facs="https://example.org/img.jpg"/>"##
      + ##"</text>"##

    // Single pointer (plain and entity-encoded) remains editable.
    let single = try XCTUnwrap(region(text, caretAt: "Single"))
    XCTAssertEqual([single.x, single.y, single.width, single.height], [10, 20, 50, 50])
    XCTAssertTrue(single.editable)

    let entitySingle = try XCTUnwrap(region(text, caretAt: "EntitySingle"))
    XCTAssertEqual([entitySingle.x, entitySingle.y, entitySingle.width, entitySingle.height], [10, 20, 50, 50])
    XCTAssertTrue(entitySingle.editable)

    // Multi-pointer resolves to bounding union and is non-editable.
    let pair = try XCTUnwrap(region(text, caretAt: "Pair"))
    XCTAssertEqual([pair.x, pair.y, pair.width, pair.height], [10, 20, 190, 100])
    XCTAssertFalse(pair.editable)

    // Entity-encoded multi-pointer (including numeric whitespace & &amp; in id).
    let entityTriple = try XCTUnwrap(region(text, caretAt: "EntityTriple"))
    XCTAssertEqual([entityTriple.x, entityTriple.y, entityTriple.width, entityTriple.height], [10, 10, 250, 110])
    XCTAssertFalse(entityTriple.editable)

    // Partial resolution of multi-pointer keeps non-editable union of resolvable zones.
    let partial = try XCTUnwrap(region(text, caretAt: "Partial"))
    XCTAssertEqual([partial.x, partial.y, partial.width, partial.height], [10, 20, 50, 50])
    XCTAssertFalse(partial.editable)

    // Unresolvable multi-pointer returns nil (.invalid).
    XCTAssertNil(region(text, caretAt: "AllMissing"))

    // Non-fragment URLs and non-double-decoded entities return .nothing (no region).
    XCTAssertNil(region(text, caretAt: "DoubleEncoded"))
    XCTAssertNil(region(text, caretAt: "https://example.org/img.jpg"))

    // Non-fragment facs on child does NOT block enclosing ancestor's region (.nothing, not .invalid).
    let nested = ##"<div bbox="10 20 30 40"><pb facs="https://example.org/img.jpg"/></div>"##
    let inherited = try XCTUnwrap(region(nested, caretAt: "https://example.org/img.jpg"))
    XCTAssertEqual([inherited.x, inherited.y, inherited.width, inherited.height], [10, 20, 30, 40])
  }

  func testMultiPointerSameAsAndCorrespOnZoneResolveToNonEditableUnion() throws {
    let text =
      ##"<zone xml:id="a" ulx="10" uly="10" lrx="50" lry="50"/>"##
      + ##"<zone xml:id="b" ulx="80" uly="30" lrx="120" lry="90"/>"##
      + ##"<zone xml:id="u1" sameAs="#a #b"/>"##
      + ##"<zone xml:id="u2" corresp="&#35;a &#35;listed"/>"##

    let viaSameAs = try XCTUnwrap(region(text, caretAt: #"xml:id="u1""#))
    XCTAssertEqual([viaSameAs.x, viaSameAs.y, viaSameAs.width, viaSameAs.height], [10, 10, 110, 80])
    XCTAssertFalse(viaSameAs.editable)

    let viaCorresp = try XCTUnwrap(region(text, caretAt: #"xml:id="u2""#, zones: "listed 200 100 50 40"))
    XCTAssertEqual([viaCorresp.x, viaCorresp.y, viaCorresp.width, viaCorresp.height], [10, 10, 240, 130])
    XCTAssertFalse(viaCorresp.editable)
  }

  // MARK: - Finding #15: Overflow-safe bounds in checked & box(around:)

  func testCheckedAndZoneRejectOverflowingIntegersWithoutTrapping() {
    if case .invalid = MarkupRegion.checked(x: 1, y: 0, width: Int.max, height: 10) {
      // ok
    } else {
      XCTFail("expected .invalid for x=1, width=Int.max")
    }
    if case .invalid = MarkupRegion.checked(x: 0, y: 1, width: 10, height: Int.max) {
      // ok
    } else {
      XCTFail("expected .invalid for y=1, height=Int.max")
    }
    if case .invalid = MarkupRegion.checked(x: Int.max, y: 0, width: 1, height: 10) {
      // ok
    } else {
      XCTFail("expected .invalid for x=Int.max")
    }
    if case .invalid = MarkupRegion.checked(x: Int.min, y: 0, width: 10, height: 10) {
      // ok
    } else {
      XCTFail("expected .invalid for x=Int.min")
    }
    if case .invalid = MarkupRegion.checked(x: 1000, y: 0, width: 1, height: 1) {
      // ok
    } else {
      XCTFail("expected .invalid for x=1000")
    }

    // Valid extreme boundaries still pass.
    if case .region(let full) = MarkupRegion.checked(x: 0, y: 0, width: 1000, height: 1000) {
      XCTAssertEqual([full.x, full.y, full.width, full.height], [0, 0, 1000, 1000])
    } else {
      XCTFail("expected full 0..1000 box to be valid")
    }
    if case .region(let corner) = MarkupRegion.checked(x: 999, y: 999, width: 1, height: 1) {
      XCTAssertEqual([corner.x, corner.y, corner.width, corner.height], [999, 999, 1, 1])
    } else {
      XCTFail("expected 999,999,1,1 corner box to be valid")
    }

    // End-to-end through `MarkupRegion.zone(_:in:)` with Int.max string values.
    if case .invalid = MarkupRegion.zone("z1", in: "z1 1 0 \(Int.max) 10") {
      // ok
    } else {
      XCTFail("expected .invalid from zone with overflowing width")
    }
    if case .invalid = MarkupRegion.zone("z1", in: "z1 0 1 10 \(Int.max)") {
      // ok
    } else {
      XCTFail("expected .invalid from zone with overflowing height")
    }
  }

  func testBoxAroundRejectsOverflowingAndOutOfBoundsVerticesWithoutTrapping() {
    XCTAssertNil(MarkupRegion.box(around: [Int.min, 0, Int.max, 10, 0, 10]))
    XCTAssertNil(MarkupRegion.box(around: [0, Int.min, 10, Int.max, 5, 5]))
    XCTAssertNil(MarkupRegion.box(around: [-1, 0, 10, 10, 5, 5]))
    XCTAssertNil(MarkupRegion.box(around: [0, 0, 1001, 10, 5, 5]))
    XCTAssertNil(MarkupRegion.box(around: [10, 10, 10, 20, 10, 30]))

    let valid = MarkupRegion.box(around: [0, 0, 1000, 0, 1000, 1000])
    XCTAssertEqual([valid?.x, valid?.y, valid?.width, valid?.height], [0, 0, 1000, 1000])
  }
}
