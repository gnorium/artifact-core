import XCTest

@testable import ArtifactCore

/// The overlay's registration (user, 2026-10-14) on prod madrigal dd5cc0b2's
/// canvas 3 (2026-10-17): the Etymological Dictionary's title page, a pasted
/// bookplate at its top, its title mid-page, saved before baselines were
/// kept. The edition set the title's three display lines at the body's
/// leading, the print's white between them dropped (its block 67px against
/// the scan's 566px at 0.209 a pixel): laid by the block's height, the whole
/// scan shrank to 56%, and the bookplate's lines stood in the blank between
/// the edition's bookplate (y 180–225) and its title (y 445–512).
final class OverlayRegistrationTests: XCTestCase {
  static let size = (width: 2820.0, height: 3781.0)
  /// The page's text block (`p3-textblock`), 0–1000.
  static let textBlock = [141.21, 385.12, 897.24, 386.72, 896.67, 536.41, 140.64, 534.81]
  /// The rendered title's ink box in the layer's pixels (left, top, right,
  /// bottom), the pane's 780px fitting the page's 92.28em: 8.45px an em.
  static let title = [400.0, 445.0, 1400.0, 512.0]
  /// The rendered em over the work's em on the scan (the type area declared) (40.40px: 2820 over the
  /// type area's 61.07em measure and two 4.37em margins).
  static let typeScale = 8.45 / 40.40
  /// The bookplate's block on the scan (`marginalia`), 0–1000.
  static let bookplate = [282.16, 60.9, 663.73, 61.71, 663.34, 162.74, 281.78, 161.93]

  /// The page's scan layout as `TEIView` handed it on prod (11 fields a
  /// zone: no baselines), and a line saved since with its baseline (15).
  static let layout =
    "block main - 141.21 385.12 897.24 386.72 897.16 408.67 141.13 407.07;"
    + "line - - 141.21 385.12 897.24 386.72 897.16 408.67 141.13 407.07;"
    + "word - p3-wz21 141.21 385.12 200.43 385.24 200.35 407.19 141.13 407.07;"
    + "block marginalia - 282.16 60.9 663.73 61.71 663.34 162.74 281.78 161.93;"
    + "line - - 395.99 61.14 548.48 61.46 548.43 73.1 395.95 72.78;"
    + "line - - 282.05 89.99 663.61 90.8 663.53 113.28 281.97 112.47 282.05 110 663.61 110.8"

  func testOldAndNewZonesBothParseUnshifted() {
    let zones = OverlayRegistration.scanLayout(Self.layout)
    XCTAssertEqual(zones.map(\.kind), [0, 1, 2, 0, 1, 1])
    XCTAssertEqual(zones.map(\.main), [true, true, true, false, false, false])
    XCTAssertEqual(zones.map(\.id), ["", "", "p3-wz21", "", "", ""])
    // An old zone's corners are its eight numbers, no baseline.
    XCTAssertEqual(zones[1].points, [141.21, 385.12, 897.24, 386.72, 897.16, 408.67, 141.13, 407.07])
    XCTAssertEqual(zones[4].baseline, [])
    // A new line's corners the same eight, its baseline the four after.
    XCTAssertEqual(zones[5].points, [282.05, 89.99, 663.61, 90.8, 663.53, 113.28, 281.97, 112.47])
    XCTAssertEqual(zones[5].baseline, [282.05, 110, 663.61, 110.8])
    // Anything else is no zone; none at all, none.
    XCTAssertEqual(OverlayRegistration.scanLayout("line - - 1 2 3 4 5 6 7 8 9 10;line - - 1 2 3 4 5 6 7 x").count, 0)
    XCTAssertEqual(OverlayRegistration.scanLayout("").count, 0)
  }

  func testTheWorksEmOnTheScan() {
    XCTAssertEqual(OverlayRegistration.scanEm("14.3246", width: 2820), 40.395, accuracy: 0.001)
    XCTAssertEqual(OverlayRegistration.scanEm("", width: 2820), 0)
    XCTAssertEqual(OverlayRegistration.scanEm("14.3246", width: 0), 0)
  }

  /// The scan's bookplate laid through the registration: its top and
  /// bottom in the layer's pixels.
  private func bookplate(typeScale: Double) throws -> (top: Double, bottom: Double) {
    let box = OverlayRegistration.laid(Self.title, zone: Self.textBlock, size: Self.size, spans: false, typeScale: typeScale)
    let target = [box[0], box[1], box[2], box[1], box[2], box[3], box[0], box[3]]
    let corners = (0..<8).map { Self.textBlock[$0] / 1000 * ($0 % 2 == 0 ? Self.size.width : Self.size.height) }
    let map = try XCTUnwrap(Homography(from: corners, to: target))
    let ys = (0..<4).map {
      map.apply(x: Self.bookplate[2 * $0] / 1000 * Self.size.width, y: Self.bookplate[2 * $0 + 1] / 1000 * Self.size.height).y
    }
    return (ys.min() ?? 0, ys.max() ?? 0)
  }

  func testATitlePageSetTighterThanItsPrintIsLaidAtTheTypesScale() throws {
    // The block's height says 0.118 a pixel, the type 0.209: the type's.
    let box = OverlayRegistration.laid(Self.title, zone: Self.textBlock, size: Self.size, spans: false, typeScale: Self.typeScale)
    XCTAssertEqual(box[1], 445)
    XCTAssertEqual(box[3], 445 + 565.98 * Self.typeScale, accuracy: 0.01)
    XCTAssertEqual((box[0] + box[2]) / 2, 900, accuracy: 1e-9)
    XCTAssertEqual(box[2] - box[0], 2132.01 * Self.typeScale, accuracy: 0.01)
    // Its bookplate where the edition's starts (y 180), never in the blank.
    let laid = try bookplate(typeScale: Self.typeScale)
    XCTAssertEqual(laid.top, 188.4, accuracy: 0.5)
    XCTAssertEqual(laid.bottom, 268.3, accuracy: 0.5)
  }

  func testWithNoTypeScaleTheBlocksHeightLaysItAsBefore() throws {
    // The prod bug's picture: the bookplate at y 300–345.
    let box = OverlayRegistration.laid(Self.title, zone: Self.textBlock, size: Self.size, spans: false, typeScale: 0)
    XCTAssertEqual(box[1], 445)
    XCTAssertEqual(box[3], 512, accuracy: 1e-9)
    let laid = try bookplate(typeScale: 0)
    XCTAssertEqual(laid.top, 299.7, accuracy: 0.5)
    XCTAssertEqual(laid.bottom, 345.0, accuracy: 0.5)
  }

  /// A body page's block 2.1% taller than the type's scale gives (a
  /// scanner's stretch, a scale's rounding) is still laid at the type's
  /// scale: its height never sets it, so the difference shows.
  func testABodyPagesStretchIsLaidAtTheTypesScale() {
    let height = 565.98 * Self.typeScale * 1.021
    let box = [400.0, 445.0, 1400.0, 445 + height]
    let laid = OverlayRegistration.laid(box, zone: Self.textBlock, size: Self.size, spans: false, typeScale: Self.typeScale)
    XCTAssertEqual(laid[1], 445)
    XCTAssertEqual(laid[3], 445 + 565.98 * Self.typeScale, accuracy: 0.01)
    XCTAssertEqual(laid[2] - laid[0], 2132.01 * Self.typeScale, accuracy: 0.01)
  }

  /// A block spanning the type area's measure, its type area declared: at the
  /// type's scale too, from its top, centered—its width no more a measure
  /// of the scale than its height.
  func testASpanningBlockIsLaidAtTheTypesScale() {
    let width = 2132.01 * Self.typeScale * 1.021
    let box = [100.0, 50.0, 100 + width, 50 + 565.98 * Self.typeScale * 1.021]
    let laid = OverlayRegistration.laid(box, zone: Self.textBlock, size: Self.size, spans: true, typeScale: Self.typeScale)
    XCTAssertEqual(laid[1], 50)
    XCTAssertEqual(laid[3], 50 + 565.98 * Self.typeScale, accuracy: 0.01)
    XCTAssertEqual((laid[0] + laid[2]) / 2, 100 + width / 2, accuracy: 1e-9)
    XCTAssertEqual(laid[2] - laid[0], 2132.01 * Self.typeScale, accuracy: 0.01)
  }

  /// A left-set block is laid from its left edge, a right-set one from its
  /// right, whatever the edition face's widths ran its lines to (user,
  /// 2026-10-27: Hamlet Q1's verse, its lines 11% wider than the print's
  /// before the fit, stood every start half the overrun right, centered).
  func testALeftSetBlockIsLaidFromItsLeftEdge() {
    let width = 2132.01 * Self.typeScale
    let box = [100.0, 50.0, 100 + width * 1.11, 200.0]
    let left = OverlayRegistration.laid(
      box, zone: Self.textBlock, size: Self.size, spans: false, typeScale: Self.typeScale, anchor: .left)
    XCTAssertEqual(left[0], 100)
    XCTAssertEqual(left[2] - left[0], width, accuracy: 0.01)
    let right = OverlayRegistration.laid(
      box, zone: Self.textBlock, size: Self.size, spans: false, typeScale: Self.typeScale, anchor: .right)
    XCTAssertEqual(right[2], box[2])
    XCTAssertEqual(OverlayRegistration.anchor([.left, .left, .center, .justified, .left]), .left)
    XCTAssertEqual(OverlayRegistration.anchor([.right, .right, .center]), .right)
    XCTAssertEqual(OverlayRegistration.anchor([.left, .center, .center, .justified]), .center)
  }

  /// With no type area declared, a spanning block is laid by its width, from
  /// its left, at one scale both ways: the image never stretched (user,
  /// 2026-10-28).
  func testWithNoTypeAreaASpanningBlockIsLaidByItsWidth() {
    let box = [100.0, 50.0, 526.4, 163.2]
    let laid = OverlayRegistration.laid(box, zone: Self.textBlock, size: Self.size, spans: true, typeScale: 0)
    XCTAssertEqual(Array(laid[0..<3]), Array(box[0..<3]))
    XCTAssertEqual(laid[3], 163.2, accuracy: 0.01)
  }

  /// The title's "OF THE" on prod madrigal dd5cc0b2's page 3 (2026-10-18),
  /// letter-spaced, a zone a letter: its `<w>`s name `p3-wz27 p3-wz28
  /// p3-wz29` and `p3-wz30`–`p3-wz33`, on one scan line; and a word broken
  /// over two lines (`p3-wz26`, the line before, and `p3-wz34`).
  static let titleLayout =
    "block main - 141.21 385.12 897.24 386.72 897.16 408.67 141.13 407.07;"
    + "line - - 141.21 385.12 897.24 386.72 897.16 408.67 141.13 407.07 141.13 406.49 897.16 408.09;"
    + "word - p3-wz26 746.18 386.4 897.24 386.72 897.16 408.67 746.1 408.35;"
    + "block main - 484.57 455.14 553.36 455.28 553.33 463.22 484.54 463.07;"
    + "line - - 484.57 455.14 553.36 455.28 553.33 463.22 484.54 463.07 484.54 462.96 553.33 463.11;"
    + "word - p3-wz27 484.57 455.14 488.47 455.15 488.44 463.08 484.54 463.07;"
    + "word - p3-wz28 492.01 455.15 494.5 455.16 494.47 463.09 491.98 463.09;"
    + "word - p3-wz29 496.98 455.16 505.49 455.18 505.46 463.12 496.95 463.1;"
    + "word - p3-wz30 519.67 455.21 529.25 455.23 529.22 463.17 519.64 463.15;"
    + "word - p3-wz31 531.73 455.24 534.92 455.24 534.89 463.18 531.7 463.17;"
    + "word - p3-wz32 538.47 455.25 541.66 455.26 541.63 463.19 538.44 463.19;"
    + "word - p3-wz33 544.85 455.27 553.36 455.28 553.33 463.22 544.82 463.2;"
    + "block main - 283.28 513.43 755.27 514.43 755.18 536.11 283.2 535.11;"
    + "line - - 283.28 513.43 755.27 514.43 755.18 536.11 283.2 535.11 283.2 534.66 755.19 535.66;"
    + "word - p3-wz34 283.28 513.43 418.39 513.71 418.3 535.4 283.2 535.11"

  /// A word whose `@facs` names several zones on one scan line is one box,
  /// their union, never its letters apart (user, 2026-10-18).
  func testALetterSpacedWordIsOneBoxTheUnionOfItsZones() {
    let zones = OverlayRegistration.wordZones(OverlayRegistration.scanLayout(Self.titleLayout))
    XCTAssertEqual(zones.map(\.line), [0, 1, 1, 1, 1, 1, 1, 1, 2])
    let of = OverlayRegistration.wordBoxes(["p3-wz27", "p3-wz28", "p3-wz29"], in: zones)
    XCTAssertEqual(of.count, 1)
    XCTAssertEqual(of[0], [484.54, 455.14, 505.49, 463.12])
    let the = OverlayRegistration.wordBoxes(["p3-wz30", "p3-wz31", "p3-wz32", "p3-wz33"], in: zones)
    XCTAssertEqual(the, [[519.64, 455.21, 553.36, 463.22]])
  }

  /// A word broken over lines is a box a line, in reading order; a zone the
  /// layout lacks is left out.
  func testAWordBrokenOverLinesIsABoxALine() {
    let zones = OverlayRegistration.wordZones(OverlayRegistration.scanLayout(Self.titleLayout))
    XCTAssertEqual(
      OverlayRegistration.wordBoxes(["p3-wz26", "p3-wz34", "p3-wz99"], in: zones),
      [[746.1, 386.4, 897.24, 408.67], [283.2, 513.43, 418.39, 535.4]])
    XCTAssertEqual(OverlayRegistration.wordBoxes(["p3-wz99"], in: zones), [])
  }

  /// Hamlet Q1 p. 3: a two-line dropped initial ("S") and its single-line
  /// continuation ("Tand") share one scan line in the facsimile but differ
  /// sharply in height; keeping both boxes apart prevents the highlight from
  /// covering "Tis I." on the second line.
  func testDropCapAndContinuationKeepSeparateBoxesOnSameLine() {
    let zones: [(id: String, line: Int, box: [Double])] = [
      ("p9-wz16", 4, [344, 446, 363, 474]),
      ("p9-wz17", 4, [363, 446, 398, 458]),
    ]
    XCTAssertEqual(
      OverlayRegistration.wordBoxes(["p9-wz16", "p9-wz17"], in: zones),
      [[344, 446, 363, 474], [363, 446, 398, 458]])

    // Projected quote/lemma/Find lineBands must preserve the same separation
    // instead of recombining "S" and "Tand" over "Tis I." beneath the continuation.
    let scanZones = [
      ScanWordZone(
        id: "p9-wz16", block: 0, line: 4,
        polygon: [344, 446, 363, 446, 363, 474, 344, 474], box: [344, 446, 363, 474], baseline: []),
      ScanWordZone(
        id: "p9-wz17", block: 0, line: 4,
        polygon: [363, 446, 398, 446, 398, 458, 363, 458], box: [363, 446, 398, 458], baseline: []),
    ]
    let fragments = OverlayRegistration.wordFragments(["p9-wz16", "p9-wz17"], in: scanZones)
    let bands = OverlayRegistration.lineBands(fragments.map { (block: $0.block, line: $0.line, box: $0.box) })
    XCTAssertEqual(bands, [[344, 446, 363, 474], [363, 446, 398, 458]])
  }

  /// Hamlet Q1 p. 4 (user, 2026-10-28): the edition stood half a leading
  /// and more below its scan, more so down the page; one pairing's median
  /// laid the scan the wrong way and paired every line with the next. The
  /// scan is laid where its rows pair at least cost: each with its own.
  /// gnorium-python `test_the_scan_is_laid_down_where_its_lines_pair_at_least_cost_never_a_row_off`.
  func testTheScanIsLaidDownWhereItsRowsPairAtLeastCostNeverARowOff() throws {
    let leading = 20.0
    let scan = (0..<36).map { n in StructureRow(left: 10, top: 20 * Double(n), right: 30, bottom: 20 * Double(n) + 10) }
    let edition = (0..<36).map { n in
      StructureRow(
        left: 10, top: 20 * Double(n) + 9.4 + 0.13 * Double(n), right: 30, bottom: 20 * Double(n) + 19.4 + 0.13 * Double(n))
    }
    let initialMatches = try XCTUnwrap(StructurePairing.pair(edition: edition, scan: scan, leading: leading))
    let first = OverlayRegistration.baselineShift(initialMatches, edition: edition, scan: scan)
    XCTAssertLessThan(first, 0, "the median of the first pairing lays the scan the wrong way")
    let laid = try XCTUnwrap(OverlayRegistration.registrationDown(edition: edition, scan: scan, leading: leading))
    XCTAssertGreaterThan(laid.down, 9.4)
    XCTAssertLessThan(laid.down, 14)
    var pairs: [[Int]] = []
    for match in laid.matches { if case .pair(let e, let s, _) = match { pairs.append([e, s]) } }
    XCTAssertEqual(pairs, (0..<36).map { [$0, $0] })
    let shortLaid = try XCTUnwrap(
      OverlayRegistration.registrationDown(edition: Array(edition[0..<2]), scan: Array(scan[0..<2]), leading: leading))
    XCTAssertEqual(shortLaid.down, 0)
  }

  /// Hamlet Q1 p. 37 (2026-10-29): its lines a leading apart, the render
  /// one row longer at the foot (its signature under its catchword), the
  /// scan laid a row low paired every row with its neighbor on its
  /// baseline as well as each with its own, and cost a hair less. The scan
  /// is laid where the most rows agree with their partners, widths and
  /// all: each its own. gnorium-python
  /// `test_the_scan_is_laid_where_its_lines_agree_with_their_own_never_a_neighbor_s`.
  func testTheScanIsLaidWhereItsRowsAgreeWithTheirOwnNeverANeighbors() throws {
    let leading = 1.26
    // Top, height, left, right, baseline (and the edition's type's em), in em.
    let editionRows: [[Double]] = [
      [0.0, 0.78, 9.56, 19.24, 0.77, 1.0],
      [1.72, 0.88, 8.17, 20.63, 2.39, 0.88],
      [3.03, 1.01, 1.35, 27.63, 3.8, 1.0],
      [4.29, 1.0, 0.05, 7.49, 5.05, 1.0],
      [5.54, 1.01, 0.04, 25.17, 6.31, 1.0],
      [6.81, 0.91, 0.04, 17.77, 7.57, 1.0],
      [8.06, 1.01, 0.02, 16.75, 8.83, 1.0],
      [9.32, 1.01, 0.04, 21.71, 10.09, 1.0],
      [10.58, 1.01, 0.04, 28.73, 11.35, 1.0],
      [11.84, 1.01, 0.06, 27.24, 12.61, 1.0],
      [13.1, 1.01, 0.02, 21.3, 13.87, 1.0],
      [14.35, 1.01, 0.02, 28.49, 15.12, 1.0],
      [15.61, 1.01, 0.04, 27.15, 16.38, 1.0],
      [16.87, 1.01, 0.04, 28.15, 17.64, 1.0],
      [18.14, 0.91, 0.04, 10.47, 18.9, 1.0],
      [19.39, 1.01, 1.36, 27.88, 20.16, 1.0],
      [20.85, 0.81, 0.05, 4.75, 21.42, 1.0],
      [21.92, 1.0, 1.35, 24.04, 22.68, 1.0],
      [23.17, 1.01, 0.02, 19.09, 23.94, 1.0],
      [24.43, 1.0, 0.0, 25.79, 25.19, 1.0],
      [25.68, 1.01, 0.02, 22.91, 26.45, 1.0],
      [26.94, 0.92, 0.04, 19.79, 27.71, 1.0],
      [28.2, 1.01, 0.02, 26.52, 28.97, 1.0],
      [29.47, 0.91, 0.04, 19.56, 30.23, 1.0],
      [30.72, 1.01, 0.02, 20.7, 31.49, 1.0],
      [31.99, 1.0, 0.02, 10.46, 32.75, 1.0],
      [33.25, 1.0, 1.36, 16.08, 34.01, 1.0],
      [34.5, 1.01, 1.35, 26.6, 35.27, 1.0],
      [35.75, 1.01, 0.04, 25.74, 36.52, 1.0],
      [37.01, 1.01, 0.02, 19.77, 37.78, 1.0],
      [38.27, 1.01, 0.06, 23.74, 39.04, 1.0],
      [39.53, 1.01, 0.0, 22.17, 40.3, 1.0],
      [40.79, 0.92, 0.02, 20.45, 41.56, 1.0],
      [42.05, 1.01, 0.0, 20.77, 42.82, 1.0],
      [43.31, 1.01, 0.0, 24.29, 44.08, 1.0],
      [44.57, 1.01, 0.06, 20.47, 45.34, 1.0],
      [45.82, 1.01, 0.0, 23.3, 46.59, 1.0],
      [47.21, 0.71, 27.55, 28.8, 47.92, 1.0],
      [48.45, 0.72, 0.04, 1.35, 49.18, 1.0],
    ]
    let scanRows: [[Double]] = [
      [0.0, 1.44, 8.71, 18.18, 1.02],
      [1.81, 1.24, 6.85, 19.72, 2.63],
      [2.99, 1.41, 1.52, 26.48, 3.96],
      [4.28, 1.3, 0.17, 7.23, 5.23],
      [5.33, 1.53, 0.16, 23.51, 6.48],
      [6.82, 1.19, 0.2, 16.65, 7.74],
      [8.05, 1.31, 0.17, 15.94, 9.0],
      [9.32, 1.27, 0.19, 20.47, 10.24],
      [10.59, 1.27, 0.15, 26.38, 11.5],
      [11.84, 1.49, 0.19, 26.39, 12.77],
      [13.08, 1.29, 0.16, 20.58, 14.01],
      [14.3, 1.31, 0.14, 26.31, 15.25],
      [15.56, 1.03, 0.14, 26.33, 16.52],
      [16.84, 1.36, 0.1, 26.31, 17.78],
      [18.1, 1.12, 0.13, 10.51, 19.0],
      [19.25, 1.42, 1.33, 26.29, 20.27],
      [20.92, 0.98, 0.13, 4.67, 21.52],
      [21.83, 1.36, 1.41, 23.5, 22.77],
      [23.11, 1.28, 0.07, 18.11, 24.03],
      [24.35, 1.29, 0.06, 24.53, 25.28],
      [25.6, 1.33, 0.07, 21.97, 26.54],
      [26.87, 1.13, 0.08, 18.82, 27.77],
      [28.1, 1.33, 0.07, 25.32, 29.05],
      [29.36, 1.13, 0.06, 18.23, 30.28],
      [30.61, 1.28, 0.05, 18.87, 31.55],
      [31.88, 1.26, 0.0, 10.14, 32.82],
      [33.1, 1.32, 1.26, 15.56, 34.05],
      [34.15, 1.53, 1.37, 26.16, 35.29],
      [35.64, 1.3, 0.07, 23.72, 36.56],
      [36.9, 1.12, 0.07, 18.82, 37.8],
      [38.02, 1.44, 0.07, 22.4, 39.08],
      [39.38, 1.31, 0.09, 20.82, 40.33],
      [40.66, 1.1, 0.07, 19.74, 41.59],
      [41.92, 1.3, 0.03, 19.59, 42.85],
      [42.99, 1.49, 0.06, 22.62, 44.11],
      [44.43, 1.21, 0.08, 19.17, 45.38],
      [45.68, 1.42, 0.12, 22.21, 46.67],
      [46.92, 1.33, 15.74, 26.26, 48.0],
    ]
    let edition = editionRows.map {
      StructureRow(left: $0[2], top: $0[0], right: $0[3], bottom: $0[0] + $0[1], em: $0[5], baseline: $0[4])
    }
    let scan = scanRows.map { StructureRow(left: $0[2], top: $0[0], right: $0[3], bottom: $0[0] + $0[1], baseline: $0[4]) }
    let laid = try XCTUnwrap(OverlayRegistration.registrationDown(edition: edition, scan: scan, leading: leading))
    XCTAssertLessThan(abs(laid.down), leading / 4)
    var pairs: [[Int]] = []
    for match in laid.matches { if case .pair(let e, let s, _) = match { pairs.append([e, s]) } }
    XCTAssertEqual(pairs, (0..<scan.count).map { [$0, $0] })
    // By baselines alone the row-low place, settled at its own median, is the cheaper.
    func lowered(_ by: Double) -> [StructureRow] {
      scan.map { row in
        var moved = row
        moved.top += by
        moved.bottom += by
        moved.baseline = row.baseline.map { $0 + by }
        return moved
      }
    }
    let baseMatches = try XCTUnwrap(StructurePairing.pair(edition: edition, scan: scan, leading: leading))
    let start = OverlayRegistration.baselineShift(baseMatches, edition: edition, scan: scan) + leading
    let startMatches = try XCTUnwrap(StructurePairing.pair(edition: edition, scan: lowered(start), leading: leading))
    let lower = start + OverlayRegistration.baselineShift(startMatches, edition: edition, scan: lowered(start))
    let low = try XCTUnwrap(StructurePairing.pair(edition: edition, scan: lowered(lower), leading: leading))
    let here = lowered(laid.down)
    XCTAssertLessThan(
      OverlayRegistration.pairingCost(low, edition: edition, scan: lowered(lower), leading: leading),
      OverlayRegistration.pairingCost(laid.matches, edition: edition, scan: here, leading: leading))
    XCTAssertGreaterThan(
      OverlayRegistration.agreeing(laid.matches, edition: edition, scan: here, leading: leading),
      OverlayRegistration.agreeing(low, edition: edition, scan: lowered(lower), leading: leading) + 20)
  }

  func testLaidAxesScaleVerticalSpansAndAnchorVerticalRLAndHorizontalRTLToRight() {
    // 1000x1000 scan, text block zone 100..500 in X (across = 400), 100..900 in Y (down = 800).
    let zone = [100.0, 100.0, 500.0, 100.0, 500.0, 900.0, 100.0, 900.0]
    let size = (width: 1000.0, height: 1000.0)
    // Rendered box: width = 300 (x: 50..350), height = 400 (y: 20..420).
    let box = [50.0, 20.0, 350.0, 420.0]

    // Vertical-RL spanning: scale = (420 - 20) / 800 = 0.5 -> width = 400 * 0.5 = 200, anchored right -> x: 150..350.
    let vRL = OverlayRegistration.laid(
      box, zone: zone, size: size, spans: true, typeScale: 0, anchor: .center, axis: .verticalRL)
    XCTAssertEqual(vRL[0], 150, accuracy: 1e-9)
    XCTAssertEqual(vRL[1], 20, accuracy: 1e-9)
    XCTAssertEqual(vRL[2], 350, accuracy: 1e-9)
    XCTAssertEqual(vRL[3], 420, accuracy: 1e-9)

    // Vertical-LR spanning: same scale 0.5 -> width = 200, anchored left -> x: 50..250.
    let vLR = OverlayRegistration.laid(
      box, zone: zone, size: size, spans: true, typeScale: 0, anchor: .center, axis: .verticalLR)
    XCTAssertEqual(vLR[0], 50, accuracy: 1e-9)
    XCTAssertEqual(vLR[2], 250, accuracy: 1e-9)
    XCTAssertEqual(vLR[3], 420, accuracy: 1e-9)

    // Horizontal-RTL spanning with typeScale 0: scale = 300 / 400 = 0.75, anchored right -> x: 50..350, height = 600.
    let hRTL = OverlayRegistration.laid(
      box, zone: zone, size: size, spans: true, typeScale: 0, anchor: .left, axis: .horizontalRTL)
    XCTAssertEqual(hRTL[0], 50, accuracy: 1e-9)
    XCTAssertEqual(hRTL[2], 350, accuracy: 1e-9)
    XCTAssertEqual(hRTL[3], 620, accuracy: 1e-9)
  }

  func testRegistrationLogicalOnMultiColumnPageRecoversShiftWithoutCrossColumnPairing() throws {
    let leading = 20.0
    var edition: [StructureRow] = []
    var scan: [StructureRow] = []
    // Column 1 (X 40..240): 6 lines; Column 2 (X 300..500): 5 lines.
    // Scan is shifted down by -11px and left by -6px (so edition - scan = +11 in Y, +6 in X),
    // with Column 2 listed before Column 1 in `scan`.
    for i in 0..<6 {
      let y = 60.0 + Double(i) * leading
      edition.append(
        StructureRow(
          left: 40, top: y, right: 200 + Double(i * 6), bottom: y + 12,
          alignment: .left, em: 14, baseline: y + 10, scanBlock: 0))
    }
    for i in 0..<5 {
      let y = 60.0 + Double(i) * leading
      edition.append(
        StructureRow(
          left: 300, top: y, right: 440 + Double(i * 8), bottom: y + 12,
          alignment: .left, em: 14, baseline: y + 10, scanBlock: 1))
    }
    // Scan: Column 2 first, then Column 1, shifted by (-6, -11).
    for i in 0..<5 {
      let y = 60.0 + Double(i) * leading - 11.0
      scan.append(
        StructureRow(
          left: 294, top: y, right: 434 + Double(i * 8), bottom: y + 12,
          baseline: y + 10, scanBlock: 0))
    }
    for i in 0..<6 {
      let y = 60.0 + Double(i) * leading - 11.0
      scan.append(
        StructureRow(
          left: 34, top: y, right: 194 + Double(i * 6), bottom: y + 12,
          baseline: y + 10, scanBlock: 1))
    }

    let reg = try XCTUnwrap(
      OverlayRegistration.registrationLogical(
        edition: edition, scan: scan, leading: leading, axis: .horizontalLTR))
    XCTAssertEqual(reg.dy, 11.0, accuracy: 1e-6)
    XCTAssertEqual(reg.dx, 6.0, accuracy: 1e-6)
    var pairCount = 0
    for match in reg.matches {
      guard case .pair(let e, let s, _) = match else {
        return XCTFail("Unexpected unmatched row in multi-column registration: \(match)")
      }
      pairCount += 1
      let editionIsCol1 = e < 6
      let scanIsCol1 = s >= 5
      XCTAssertEqual(editionIsCol1, scanIsCol1, "Cross-column pair detected: edition \(e) with scan \(s)")
    }
    XCTAssertEqual(pairCount, 11)
  }

  func testMixedAxisMarginalNotesProjectRetainedBaselineEndpointsOntoOwnBlockAxis() throws {
    // Horizontal page containing a vertical-LR marginal note whose transformed baseline
    // runs from (25, 100) to (25, 200). Even if a stale page-axis scalar (150) sat on `box`,
    // retaining `baselineEndpoints` ensures vertical grouping and logical projection use X = 25.
    let verticalEndpoints = [25.0, 100.0, 25.0, 200.0]
    XCTAssertEqual(OverlayRegistration.projectBaseline(verticalEndpoints, axis: .verticalLR), 25.0)
    XCTAssertEqual(OverlayRegistration.projectBaseline(verticalEndpoints, axis: .verticalRL), 25.0)
    XCTAssertEqual(OverlayRegistration.projectBaseline(verticalEndpoints, axis: .horizontalLTR), 150.0)

    let rawVerticalLR = OverlayRegistration.ScanRow(
      box: StructureRow(left: 15, top: 100, right: 35, bottom: 200, baseline: 150),
      lines: [[15, 100, 35, 100, 35, 200, 15, 200]],
      baselineEndpoints: verticalEndpoints)
    let groupedLR = OverlayRegistration.scanRows([rawVerticalLR], axis: .verticalLR)
    XCTAssertEqual(groupedLR.count, 1)
    XCTAssertEqual(groupedLR[0].box.baseline, 25.0)

    let editionLR = StructureRow(
      left: 15, top: 100, right: 35, bottom: 200, alignment: .left, em: 14, baseline: 25.0)
    let logicalScanLR = OverlayRegistration.logicalRow(groupedLR[0], axis: .verticalLR)
    let logicalEditionLR = OverlayRegistration.logicalRow(editionLR, axis: .verticalLR)
    XCTAssertEqual(logicalScanLR.baseline, 25.0)
    XCTAssertTrue(StructurePairing.within(logicalEditionLR, logicalScanLR, leading: 24))

    // Horizontal page containing a vertical-RL note: logical block coordinate is -X = -25.
    let groupedRL = OverlayRegistration.scanRows([rawVerticalLR], axis: .verticalRL)
    XCTAssertEqual(groupedRL.count, 1)
    XCTAssertEqual(groupedRL[0].box.baseline, 25.0)
    let logicalScanRL = OverlayRegistration.logicalRow(groupedRL[0], axis: .verticalRL)
    let logicalEditionRL = OverlayRegistration.logicalRow(editionLR, axis: .verticalRL)
    XCTAssertEqual(logicalScanRL.baseline, -25.0)
    XCTAssertTrue(StructurePairing.within(logicalEditionRL, logicalScanRL, leading: 24))

    // Shifted vertical-LR note comparison shifts the projected X baseline by shift.x, not shift.y.
    let shiftedLR = OverlayRegistration.logicalRow(
      groupedLR[0], shiftedBy: (x: 15.0, y: 100.0), axis: .verticalLR)
    XCTAssertEqual(shiftedLR.baseline, 10.0)
    XCTAssertEqual(shiftedLR.left, 0.0)
    XCTAssertEqual(shiftedLR.top, 0.0)

    // Vertical page containing a horizontal marginal note whose baseline runs from (100, 36) to (300, 36).
    // Even if a vertical page initially stored mean X = 200, projecting on `.horizontalLTR` yields Y = 36.
    let horizEndpoints = [100.0, 36.0, 300.0, 36.0]
    let rawHorizNote = OverlayRegistration.ScanRow(
      box: StructureRow(left: 100, top: 20, right: 300, bottom: 40, baseline: 200),
      lines: [[100, 20, 300, 20, 300, 40, 100, 40]],
      baselineEndpoints: horizEndpoints)
    let groupedHoriz = OverlayRegistration.scanRows([rawHorizNote], axis: .horizontalLTR)
    XCTAssertEqual(groupedHoriz.count, 1)
    XCTAssertEqual(groupedHoriz[0].box.baseline, 36.0)

    let editionHoriz = StructureRow(
      left: 100, top: 20, right: 300, bottom: 40, alignment: .left, em: 16, baseline: 36.0)
    let logicalScanHoriz = OverlayRegistration.logicalRow(groupedHoriz[0], axis: .horizontalLTR)
    let logicalEditionHoriz = OverlayRegistration.logicalRow(editionHoriz, axis: .horizontalLTR)
    XCTAssertEqual(logicalScanHoriz.baseline, 36.0)
    XCTAssertTrue(StructurePairing.within(logicalEditionHoriz, logicalScanHoriz, leading: 20))
  }
}
