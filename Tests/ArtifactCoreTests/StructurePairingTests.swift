import XCTest

@testable import ArtifactCore

/// The structure overlay's pairing (user, 2026-10-14): the edition's rows and
/// the scan's paired in order, a row off by a whole leading left unpaired, a
/// pair within a quarter of the leading quiet.
final class StructurePairingTests: XCTestCase {
  static let leading = 20.0

  static func row(_ top: Double, _ bottom: Double) -> StructureRow {
    StructureRow(left: 0, top: top, right: 100, bottom: bottom)
  }

  func testLinesWhoseInkTouchesAcrossTightLeadingStayRowsApart() {
    // Each line's box 33 tall at a pitch of 20 (a tilted line's upright
    // box): they overlap by 13, under half a line, so none is beside the
    // next (Hamlet Q1 p. 4 chained 37 lines into 2 rows).
    let lines = (0..<5).map { Self.row(Double($0) * 20, Double($0) * 20 + 33) }
    XCTAssertEqual(StructurePairing.rows(lines).count, 5)
    // Two columns of one row overlap by most of their height.
    let columns = [StructureRow(left: 0, top: 0, right: 40, bottom: 12), StructureRow(left: 60, top: 2, right: 100, bottom: 13)]
    XCTAssertEqual(StructurePairing.rows(columns).count, 1)
  }

  func testInkOfItsOwnOnALinesBaselineIsThatLinesRow() {
    // A comma measured as ink of its own (its own text node): a box 5 tall
    // at the line's foot, on the line's baseline, overlapping the line by
    // under half its own height. One row, never two.
    var line = Self.row(0, 12)
    line.baseline = 10
    var comma = Self.row(10, 15)
    comma.baseline = 10
    var next = Self.row(20, 32)
    next.baseline = 30
    XCTAssertEqual(StructurePairing.rows([line, comma, next]).count, 2)
  }

  func testALineAStainStretchedTallNeverTakesTheLineUnderIt() {
    // Hamlet Q1's title page (2026-10-30): a blot above the imprint made its
    // box 54 tall; the date a leading (20) below, 12 tall, fell within half
    // of that. Within the shorter's own height too, or two rows, never one.
    var imprint = Self.row(0, 54)
    imprint.baseline = 50
    var date = Self.row(60, 72)
    date.baseline = 70
    XCTAssertFalse(StructurePairing.beside(imprint, date))
    XCTAssertFalse(StructurePairing.beside(date, imprint))
    XCTAssertEqual(StructurePairing.rows([imprint, date]).count, 2)
  }

  func testBesideStrictHeightThresholdsAndMissingBaselineFallback() {
    // Shorter-height guard is strict (<): apart == minHeight fails even when apart < maxHeight / 2.
    var tall = Self.row(0, 54)
    tall.baseline = 50
    var short = StructureRow(left: 105, top: 50, right: 205, bottom: 62)
    short.baseline = 62
    XCTAssertFalse(StructurePairing.beside(tall, short))
    short.baseline = 61.5
    XCTAssertTrue(StructurePairing.beside(tall, short))

    // Half-taller guard is strict (<): apart == maxHeight / 2 fails even when apart < minHeight.
    var first = Self.row(0, 10)
    first.baseline = 10
    var second = StructureRow(left: 105, top: 5, right: 205, bottom: 15)
    second.baseline = 15
    XCTAssertFalse(StructurePairing.beside(first, second))
    second.baseline = 14.5
    XCTAssertTrue(StructurePairing.beside(first, second))

    // Missing baseline falls back to strict vertical overlap > minHeight / 2.
    let noBaseline = Self.row(0, 10)
    var halfOverlap = Self.row(5, 15)
    halfOverlap.baseline = 10
    XCTAssertFalse(StructurePairing.beside(noBaseline, halfOverlap))
    var moreOverlap = Self.row(4, 14)
    moreOverlap.baseline = 10
    XCTAssertTrue(StructurePairing.beside(noBaseline, moreOverlap))
  }

  func testStackedOverlappingLinesNeverMergeWhenOneBoxExpands() {
    // Hamlet Q1 p. 64 L33/L34: horizontally overlapping full-width lines a full leading apart.
    var l33 = StructureRow(left: 2486, top: 4881, right: 4394, bottom: 5034)
    l33.baseline = 4978
    var l34 = StructureRow(left: 2503, top: 4917, right: 4677, bottom: 5180)
    l34.baseline = 5089
    XCTAssertFalse(StructurePairing.beside(l33, l34))
    XCTAssertFalse(StructurePairing.beside(l34, l33))
    XCTAssertEqual(StructurePairing.rows([l33, l34]).count, 2)

    // Stacked fragments sharing one baseline (< minHeight / 4) still merge; == minHeight / 4 does not.
    var base = StructureRow(left: 100, top: 0, right: 200, bottom: 20)
    base.baseline = 15
    var coincident = StructureRow(left: 100, top: 0, right: 200, bottom: 20)
    coincident.baseline = 19.5
    XCTAssertTrue(StructurePairing.beside(base, coincident))
    var boundary = StructureRow(left: 100, top: 0, right: 200, bottom: 20)
    boundary.baseline = 20
    XCTAssertFalse(StructurePairing.beside(base, boundary))
  }

  func testRowsInPlaceArePairedWithinTheTolerance() throws {
    let edition = [Self.row(0, 12), Self.row(20, 32), Self.row(40, 52)]
    let scan = [Self.row(1, 13), Self.row(21, 31), Self.row(39, 52)]
    XCTAssertEqual(
      try XCTUnwrap(StructurePairing.pair(edition: edition, scan: scan, leading: Self.leading)),
      [.pair(edition: 0, scan: 0, within: true), .pair(edition: 1, scan: 1, within: true), .pair(edition: 2, scan: 2, within: true)])
  }

  func testAPairPastAQuarterOfTheLeadingIsOff() throws {
    // 6 > 20 / 4: a gap on another half-line step.
    let matches = try XCTUnwrap(
      StructurePairing.pair(edition: [Self.row(0, 12), Self.row(26, 38)], scan: [Self.row(0, 12), Self.row(20, 32)], leading: Self.leading))
    XCTAssertEqual(matches, [.pair(edition: 0, scan: 0, within: true), .pair(edition: 1, scan: 1, within: false)])
  }

  func testALineThePrintHasAndTheEditionLacksIsMissing() throws {
    let edition = [Self.row(0, 12), Self.row(40, 52)]
    let scan = [Self.row(0, 12), Self.row(20, 32), Self.row(40, 52)]
    XCTAssertEqual(
      try XCTUnwrap(StructurePairing.pair(edition: edition, scan: scan, leading: Self.leading)),
      [.pair(edition: 0, scan: 0, within: true), .missing(scan: 1), .pair(edition: 1, scan: 2, within: true)])
  }

  func testALineTheEditionAddsIsExtra() throws {
    let edition = [Self.row(0, 12), Self.row(20, 32), Self.row(40, 52)]
    let scan = [Self.row(0, 12), Self.row(40, 52)]
    XCTAssertEqual(
      try XCTUnwrap(StructurePairing.pair(edition: edition, scan: scan, leading: Self.leading)),
      [.pair(edition: 0, scan: 0, within: true), .extra(edition: 1), .pair(edition: 2, scan: 1, within: true)])
  }

  /// Typeface is not parity (user, 2026-10-17): a print line reaching 6px
  /// higher and 4px lower than the edition's (its capitals, its
  /// descenders), its letters on the same baseline, is within; the same
  /// boxes on baselines 6px apart are off (gnorium-python
  /// `test_the_faces_ascenders_and_descenders_are_no_difference`).
  func testTheFacesAscendersAndDescendersAreNoDifference() {
    var edition = StructureRow(left: 10, top: 10, right: 30, bottom: 22)
    edition.baseline = 20
    var print = StructureRow(left: 10, top: 4, right: 30, bottom: 26)
    print.baseline = 20
    XCTAssertTrue(StructurePairing.within(edition, print, leading: Self.leading))
    print.baseline = 26
    XCTAssertFalse(StructurePairing.within(edition, print, leading: Self.leading))
    // A row with no baseline is placed by its ink's bottom.
    XCTAssertEqual(Self.row(0, 12).seated, 12)
  }

  /// A row's baseline is its largest type's, the lower of equal ones.
  func testARowsBaselineIsItsLargestTypes() {
    let body = StructureRow(left: 0, top: 0, right: 40, bottom: 12, em: 16, baseline: 10, baselineEm: 16)
    let superscript = StructureRow(left: 40, top: -4, right: 46, bottom: 4, em: 10, baseline: 3, baselineEm: 10)
    XCTAssertEqual(superscript.joined(body).baseline, 10)
    XCTAssertEqual(body.joined(superscript).baseline, 10)
    let lower = StructureRow(left: 50, top: 0, right: 90, bottom: 13, em: 16, baseline: 11, baselineEm: 16)
    XCTAssertEqual(body.joined(lower).baseline, 11)
  }

  func testLinesSideBySideAreOneRow() {
    let rows = StructurePairing.rows([
      StructureRow(left: 50, top: 1, right: 90, bottom: 11), StructureRow(left: 0, top: 0, right: 40, bottom: 10),
      StructureRow(left: 0, top: 20, right: 40, bottom: 30),
    ])
    XCTAssertEqual(rows, [StructureRow(left: 0, top: 0, right: 90, bottom: 11), StructureRow(left: 0, top: 20, right: 40, bottom: 30)])
  }
}

/// Across, only the edges the print aligns, and only past an em of the
/// line's own type (user, 2026-10-14).
final class StructureAlignmentTests: XCTestCase {
  static func row(_ left: Double, _ right: Double, _ alignment: StructureAlignment, block: Int32 = -1) -> StructureRow {
    StructureRow(left: left, top: 0, right: right, bottom: 10, alignment: alignment, em: 16, block: block)
  }

  func testEachAlignmentJudgesItsOwnEdgesWithinAnEm() {
    let scan = StructureRow(left: 100, top: 0, right: 300, bottom: 10)
    XCTAssertTrue(StructurePairing.aligned(Self.row(110, 400, .left), scan))
    XCTAssertFalse(StructurePairing.aligned(Self.row(120, 300, .left), scan))
    XCTAssertTrue(StructurePairing.aligned(Self.row(0, 290, .right), scan))
    XCTAssertTrue(StructurePairing.aligned(Self.row(90, 330, .center), scan))
    XCTAssertFalse(StructurePairing.aligned(Self.row(120, 340, .center), scan))
    XCTAssertFalse(StructurePairing.aligned(Self.row(100, 280, .justified), scan))
    XCTAssertTrue(StructurePairing.aligned(Self.row(100, 280, .none), scan))
  }

  /// A speech and its stage direction set to the measure's right on one
  /// baseline (Hamlet Q1 p. 19, user 2026-10-28): one row, judged by the
  /// speech's start and the direction's end, never the speech's start alone.
  func testALeftSetLineBesideARightSetOneIsJudgedByBothEdges() {
    let row = Self.row(100, 300, .left, block: 1).joined(Self.row(500, 700, .right, block: 2))
    XCTAssertEqual(row.alignment, .justified)
    XCTAssertEqual(row.block, -1)
    let scan = StructureRow(left: 100, top: 0, right: 640, bottom: 10)
    XCTAssertFalse(StructurePairing.aligned(row, scan), "the direction set 60px (almost four ems) past the print's end")
    XCTAssertTrue(StructurePairing.aligned(row, StructureRow(left: 100, top: 0, right: 690, bottom: 10)))
    XCTAssertEqual(StructurePairing.lastLinesLeft([row]).first?.alignment, .justified)
  }

  func testAJustifiedBlocksLastLineIsSetFromItsStartAlone() {
    let rows = StructurePairing.lastLinesLeft([
      Self.row(0, 100, .justified, block: 1), Self.row(0, 60, .justified, block: 1), Self.row(0, 100, .justified, block: 2),
    ])
    XCTAssertEqual(rows.map(\.alignment), [.justified, .left, .left])
  }
}

/// A line's size, by the page's ratio of the edition's widths to the
/// print's (user, 2026-10-28).
final class StructureSizeTests: XCTestCase {
  func testALineSetSmallerThanItsPrintIsOffItsStartWhereThePrintsIs() throws {
    let lines = (0..<5).map { StructureRow(left: 0, top: Double($0) * 20, right: 400, bottom: Double($0) * 20 + 12, em: 16) }
    let scans = lines.map { StructureRow(left: 0, top: $0.top, right: 380, bottom: $0.bottom) }
    let matches = try XCTUnwrap(StructurePairing.pair(edition: lines, scan: scans, leading: 20))
    let ratio = StructurePairing.widthRatio(matches, edition: lines, scan: scans)
    XCTAssertEqual(ratio, 400.0 / 380, accuracy: 1e-9)
    // "you this.": 285 wide in print, 215 in the edition, set at 0.74.
    let small = StructureRow(left: 0, top: 0, right: 215, bottom: 10, alignment: .left, em: 12)
    let print = StructureRow(left: 0, top: 0, right: 285 / ratio, bottom: 10)
    XCTAssertFalse(StructurePairing.sized(small, print, ratio: ratio))
    // A long line a few percent off, a short one an em off: the face.
    XCTAssertTrue(StructurePairing.sized(StructureRow(left: 0, top: 0, right: 1640, bottom: 10, em: 44), StructureRow(left: 0, top: 0, right: 1700 / ratio, bottom: 10), ratio: ratio))
    XCTAssertTrue(StructurePairing.sized(StructureRow(left: 0, top: 0, right: 40, bottom: 10, em: 16), StructureRow(left: 0, top: 0, right: 30 / ratio, bottom: 10), ratio: ratio))
    XCTAssertTrue(StructurePairing.sized(small, print, ratio: 0))
  }
}

/// A figure's drawing against its zone (user, 2026-10-30: Hamlet Q1's
/// woodcut device drawn 1.13 em right of its print and 0.40 em low, which
/// no check saw): judged by the lines' tolerance, its top and bottom a
/// quarter of the body's leading, its start and end an em.
final class StructureFigureTests: XCTestCase {
  func testAFigureIsWithinWhereItsEdgesStandWithinTheLinesTolerance() {
    let zone = StructureRow(left: 100, top: 200, right: 400, bottom: 500)
    XCTAssertTrue(StructurePairing.figureWithin(
      StructureRow(left: 110, top: 202, right: 390, bottom: 497), zone, em: 16, leading: 20))
    XCTAssertFalse(StructurePairing.figureWithin(
      StructureRow(left: 118, top: 200, right: 400, bottom: 500), zone, em: 16, leading: 20), "its start past an em")
    XCTAssertFalse(StructurePairing.figureWithin(
      StructureRow(left: 100, top: 206, right: 400, bottom: 500), zone, em: 16, leading: 20), "its top past a quarter leading")
  }
}
