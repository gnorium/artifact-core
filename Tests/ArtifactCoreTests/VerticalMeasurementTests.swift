import XCTest

@testable import ArtifactCore

/// Regression coverage for vertical manuscript (`vertical-rl` / `vertical-lr`)
/// writing-axis detection, single-line/multi-column glyph grouping without
/// dropping intermediate characters, cross-axis vertical column ink scaling,
/// and vertical column pairing/ordering.
final class VerticalMeasurementTests: XCTestCase {
  // MARK: - Helper

  private static func glyphTuples(
    for text: String, rects: [InkExtent.MeasuredRect]
  ) -> (bytes: [UInt8], glyphs: [(start: Int, end: Int, from: Int, to: Int, rect: InkExtent.MeasuredRect)]) {
    let bytes = Array(text.utf8)
    var glyphs: [(start: Int, end: Int, from: Int, to: Int, rect: InkExtent.MeasuredRect)] = []
    var unit = 0
    var byte = 0
    var rectIndex = 0
    for scalar in text.unicodeScalars {
      let units = UTF16.width(scalar)
      let size = UTF8.width(scalar)
      if !(scalar == " " || scalar == "\t" || scalar == "\n" || scalar == "\r") {
        glyphs.append((unit, unit + units, byte, byte + size, rects[rectIndex]))
        rectIndex += 1
      }
      unit += units
      byte += size
    }
    return (bytes, glyphs)
  }

  // MARK: - 1. WritingAxis.from(cssWritingMode:)

  func testWritingAxisFromCSSWritingMode() {
    XCTAssertEqual(InkExtent.WritingAxis.from(cssWritingMode: "vertical-rl"), .verticalRL)
    XCTAssertEqual(InkExtent.WritingAxis.from(cssWritingMode: "vertical-lr"), .verticalLR)
    XCTAssertEqual(InkExtent.WritingAxis.from(cssWritingMode: "sideways-rl"), .verticalRL)
    XCTAssertEqual(InkExtent.WritingAxis.from(cssWritingMode: "sideways-lr"), .verticalLR)
    XCTAssertEqual(InkExtent.WritingAxis.from(cssWritingMode: "horizontal-tb"), .horizontalLTR)
    XCTAssertEqual(InkExtent.WritingAxis.from(cssWritingMode: ""), .horizontalLTR)
    XCTAssertEqual(InkExtent.WritingAxis.from(cssWritingMode: "horizontal-tb", direction: "rtl"), .horizontalRTL)
    XCTAssertEqual(InkExtent.WritingAxis.from(cssWritingMode: "", direction: " RTL "), .horizontalRTL)
    XCTAssertEqual(InkExtent.WritingAxis.from(cssWritingMode: "  VERTICAL-RL  "), .verticalRL)
    XCTAssertEqual(InkExtent.WritingAxis.from(cssWritingMode: "  Vertical-LR "), .verticalLR)

    XCTAssertTrue(InkExtent.WritingAxis.verticalRL.isVertical)
    XCTAssertTrue(InkExtent.WritingAxis.verticalLR.isVertical)
    XCTAssertFalse(InkExtent.WritingAxis.horizontalLTR.isVertical)
    XCTAssertFalse(InkExtent.WritingAxis.horizontalRTL.isVertical)

    XCTAssertTrue(InkExtent.WritingAxis.verticalRL.isRightToLeftColumns)
    XCTAssertFalse(InkExtent.WritingAxis.verticalLR.isRightToLeftColumns)
    XCTAssertFalse(InkExtent.WritingAxis.horizontalLTR.isRightToLeftColumns)
    XCTAssertFalse(InkExtent.WritingAxis.horizontalRTL.isRightToLeftColumns)

    XCTAssertTrue(InkExtent.WritingAxis.horizontalRTL.isHorizontalRTL)
    XCTAssertFalse(InkExtent.WritingAxis.horizontalLTR.isHorizontalRTL)
    XCTAssertFalse(InkExtent.WritingAxis.verticalRL.isHorizontalRTL)
    XCTAssertFalse(InkExtent.WritingAxis.verticalLR.isHorizontalRTL)
  }

  // MARK: - 2. Single-column vertical text preserves all intermediate glyphs

  func testSingleColumnVerticalGlyphsGroupIntoOneRunWithoutDroppingCharacters() throws {
    let text = "天地玄黄宇"
    // 5 CJK glyphs stacked along Y inside one vertical column at x: 200..220
    // (including a slight punctuation/kerning shift on the 3rd glyph).
    let rects = [
      InkExtent.MeasuredRect(left: 200, top: 10, right: 220, bottom: 30),
      InkExtent.MeasuredRect(left: 200, top: 30, right: 220, bottom: 50),
      InkExtent.MeasuredRect(left: 204, top: 50, right: 222, bottom: 70),
      InkExtent.MeasuredRect(left: 200, top: 70, right: 220, bottom: 90),
      InkExtent.MeasuredRect(left: 200, top: 90, right: 220, bottom: 110),
    ]

    // Client rects for the column satisfy vertical isSingleLine (and do not
    // satisfy horizontal isSingleLine, which caused the original character drop).
    XCTAssertTrue(InkExtent.isSingleLine(rects, axis: .verticalRL))
    XCTAssertTrue(InkExtent.isSingleLine(rects, axis: .verticalLR))
    XCTAssertFalse(InkExtent.isSingleLine(rects, axis: .horizontalLTR))
    XCTAssertFalse(InkExtent.isSingleLine([], axis: .verticalRL))

    let (bytes, glyphs) = Self.glyphTuples(for: text, rects: rects)
    let runs = InkExtent.groupGlyphs(glyphs, axis: .verticalRL)
    XCTAssertEqual(runs.count, 1)

    let run = try XCTUnwrap(runs.first)
    XCTAssertEqual(run.start, 0)
    XCTAssertEqual(run.end, 5)
    XCTAssertEqual(run.from, 0)
    XCTAssertEqual(run.to, bytes.count)
    XCTAssertEqual(String(decoding: bytes[run.from..<run.to], as: UTF8.self), text)
    XCTAssertEqual(run.firstRect, rects[0])
    XCTAssertEqual(run.lastRect, rects[4])
  }

  // MARK: - 3. Two-column vertical text splits into two intact column runs

  func testTwoColumnVerticalTextSplitsIntoTwoIntactRuns() {
    let text = "天地玄宇宙洪"
    // vertical-rl: Column 1 at x: 200..220, Column 2 at x: 160..180, both
    // sharing the same Y span 10..70.
    let col1Client = InkExtent.MeasuredRect(left: 200, top: 10, right: 220, bottom: 70)
    let col2Client = InkExtent.MeasuredRect(left: 160, top: 10, right: 180, bottom: 70)

    // Vertical isSingleLine detects 2 columns; horizontal Y-overlap would
    // mistakenly classify them as a single line.
    XCTAssertFalse(InkExtent.isSingleLine([col1Client, col2Client], axis: .verticalRL))
    XCTAssertTrue(InkExtent.isSingleLine([col1Client, col2Client], axis: .horizontalLTR))

    let glyphRects = [
      InkExtent.MeasuredRect(left: 200, top: 10, right: 220, bottom: 30),
      InkExtent.MeasuredRect(left: 200, top: 30, right: 220, bottom: 50),
      InkExtent.MeasuredRect(left: 200, top: 50, right: 220, bottom: 70),
      InkExtent.MeasuredRect(left: 160, top: 10, right: 180, bottom: 30),
      InkExtent.MeasuredRect(left: 160, top: 30, right: 180, bottom: 50),
      InkExtent.MeasuredRect(left: 160, top: 50, right: 180, bottom: 70),
    ]
    let (bytes, glyphs) = Self.glyphTuples(for: text, rects: glyphRects)
    let runs = InkExtent.groupGlyphs(glyphs, axis: .verticalRL)
    XCTAssertEqual(runs.count, 2)

    XCTAssertEqual(String(decoding: bytes[runs[0].from..<runs[0].to], as: UTF8.self), "天地玄")
    XCTAssertEqual(runs[0].firstRect, glyphRects[0])
    XCTAssertEqual(runs[0].lastRect, glyphRects[2])

    XCTAssertEqual(String(decoding: bytes[runs[1].from..<runs[1].to], as: UTF8.self), "宇宙洪")
    XCTAssertEqual(runs[1].firstRect, glyphRects[3])
    XCTAssertEqual(runs[1].lastRect, glyphRects[5])

    // Horizontal grouping continues to group by Y-overlap unchanged.
    let horizRects = [
      InkExtent.MeasuredRect(left: 10, top: 20, right: 20, bottom: 36),
      InkExtent.MeasuredRect(left: 20, top: 20, right: 30, bottom: 36),
      InkExtent.MeasuredRect(left: 10, top: 44, right: 20, bottom: 60),
      InkExtent.MeasuredRect(left: 20, top: 44, right: 30, bottom: 60),
    ]
    let (hBytes, hGlyphs) = Self.glyphTuples(for: "abcd", rects: horizRects)
    let hRuns = InkExtent.groupGlyphs(hGlyphs, axis: .horizontalLTR)
    XCTAssertEqual(hRuns.count, 2)
    XCTAssertEqual(String(decoding: hBytes[hRuns[0].from..<hRuns[0].to], as: UTF8.self), "ab")
    XCTAssertEqual(String(decoding: hBytes[hRuns[1].from..<hRuns[1].to], as: UTF8.self), "cd")
  }

  // MARK: - 4. InkExtent.verticalColumn cross-axis scale & central baseline

  func testVerticalColumnUsesCrossAxisScaleAndCentralBaseline() throws {
    // Font box height = 16 + 4 = 20 CSS px, ink = 11 + 3 = 14 CSS px.
    // Zoomed 2x: column drawn width (cross-axis) is 40 px while column height
    // along Y is 500 px (must NOT affect scale).
    let col = try XCTUnwrap(
      InkExtent.verticalColumn(
        drawnLeft: 200, drawnRight: 240,
        firstGlyphTop: 10, lastGlyphBottom: 510,
        fontAscent: 16, fontDescent: 4,
        inkAscent: 11, inkDescent: 3))
    // scale = 40 / 20 = 2.0; ink width = 14 * 2.0 = 28 -> half = 14 around 220.
    XCTAssertEqual(col.baseline, 220, accuracy: 1e-9)
    XCTAssertEqual(col.left, 206, accuracy: 1e-9)
    XCTAssertEqual(col.right, 234, accuracy: 1e-9)
    XCTAssertEqual(col.top, 10, accuracy: 1e-9)
    XCTAssertEqual(col.bottom, 510, accuracy: 1e-9)
    XCTAssertEqual((col.left + col.right) / 2, col.baseline, accuracy: 1e-9)

    // Doubling column height along Y leaves cross-axis ink edges unchanged.
    let taller = try XCTUnwrap(
      InkExtent.verticalColumn(
        drawnLeft: 200, drawnRight: 240,
        firstGlyphTop: 10, lastGlyphBottom: 1010,
        fontAscent: 16, fontDescent: 4,
        inkAscent: 11, inkDescent: 3))
    XCTAssertEqual(taller.left, col.left, accuracy: 1e-9)
    XCTAssertEqual(taller.right, col.right, accuracy: 1e-9)
    XCTAssertEqual(taller.top, 10, accuracy: 1e-9)
    XCTAssertEqual(taller.bottom, 1010, accuracy: 1e-9)

    // Zero or non-positive ink metrics fall back to the drawn column edges.
    let fallback = try XCTUnwrap(
      InkExtent.verticalColumn(
        drawnLeft: 200, drawnRight: 220,
        firstGlyphTop: 50, lastGlyphBottom: 150,
        fontAscent: 16, fontDescent: 4,
        inkAscent: 0, inkDescent: 0))
    XCTAssertEqual(fallback.left, 200, accuracy: 1e-9)
    XCTAssertEqual(fallback.right, 220, accuracy: 1e-9)
    XCTAssertEqual(fallback.baseline, 210, accuracy: 1e-9)

    // Oversized ink metrics clamp to [drawnLeft, drawnRight].
    let clamped = try XCTUnwrap(
      InkExtent.verticalColumn(
        drawnLeft: 200, drawnRight: 220,
        firstGlyphTop: 10, lastGlyphBottom: 110,
        fontAscent: 16, fontDescent: 4,
        inkAscent: 20, inkDescent: 8))
    XCTAssertEqual(clamped.left, 200, accuracy: 1e-9)
    XCTAssertEqual(clamped.right, 220, accuracy: 1e-9)

    // Degenerate zero-width or zero-height inputs return nil.
    XCTAssertNil(
      InkExtent.verticalColumn(
        drawnLeft: 200, drawnRight: 200,
        firstGlyphTop: 10, lastGlyphBottom: 110,
        fontAscent: 16, fontDescent: 4,
        inkAscent: 11, inkDescent: 3))
    XCTAssertNil(
      InkExtent.verticalColumn(
        drawnLeft: 200, drawnRight: 220,
        firstGlyphTop: 10, lastGlyphBottom: 10,
        fontAscent: 16, fontDescent: 4,
        inkAscent: 11, inkDescent: 3))
  }

  func testUprightVerticalRunsPreserveRangeHorizontalBoundsWithoutCanvasAscentBias() throws {
    // Upright detection under vertical-rl/vertical-lr vs sideways modes.
    XCTAssertTrue(InkExtent.isUprightVerticalRun("天地玄黄", cssWritingMode: "vertical-rl"))
    XCTAssertTrue(InkExtent.isUprightVerticalRun("。、「」", cssWritingMode: "vertical-rl"))
    XCTAssertTrue(InkExtent.isUprightVerticalRun("｡｢｣ｱｲ", cssWritingMode: "vertical-lr"))
    XCTAssertTrue(InkExtent.isUprightVerticalRun("ABC", cssWritingMode: "vertical-rl", textOrientation: "upright"))
    XCTAssertFalse(InkExtent.isUprightVerticalRun("Hello", cssWritingMode: "vertical-rl", textOrientation: "mixed"))
    XCTAssertFalse(InkExtent.isUprightVerticalRun("天地", cssWritingMode: "sideways-rl"))
    XCTAssertFalse(InkExtent.isUprightVerticalRun("天地", cssWritingMode: "sideways-lr"))
    XCTAssertFalse(InkExtent.isUprightVerticalRun("天地", cssWritingMode: "vertical-rl", textOrientation: "sideways"))

    // Upright CJK punctuation (`。`, tiny horizontal Canvas2D ascent+descent = 3px out of 20px):
    // upright verticalColumn must preserve the DOM range's horizontal bounds `200...240`
    // rather than collapsing column width to 6px.
    let uprightPunct = try XCTUnwrap(
      InkExtent.verticalColumn(
        drawnLeft: 200, drawnRight: 240,
        firstGlyphTop: 10, lastGlyphBottom: 50,
        fontAscent: 16, fontDescent: 4,
        inkAscent: 3, inkDescent: 0,
        upright: true))
    XCTAssertEqual(uprightPunct.left, 200, accuracy: 1e-9)
    XCTAssertEqual(uprightPunct.right, 240, accuracy: 1e-9)
    XCTAssertEqual(uprightPunct.baseline, 220, accuracy: 1e-9)
    XCTAssertEqual(uprightPunct.top, 10, accuracy: 1e-9)
    XCTAssertEqual(uprightPunct.bottom, 50, accuracy: 1e-9)

    // Works with zero font metrics (no Canvas2D call needed for upright runs).
    let uprightNoCanvas = try XCTUnwrap(
      InkExtent.verticalColumn(
        drawnLeft: 120, drawnRight: 150,
        firstGlyphTop: 20, lastGlyphBottom: 220,
        upright: true))
    XCTAssertEqual(uprightNoCanvas.left, 120, accuracy: 1e-9)
    XCTAssertEqual(uprightNoCanvas.right, 150, accuracy: 1e-9)
    XCTAssertEqual(uprightNoCanvas.baseline, 135, accuracy: 1e-9)

    // Degenerate bounds still return nil in upright mode.
    XCTAssertNil(
      InkExtent.verticalColumn(
        drawnLeft: 120, drawnRight: 120,
        firstGlyphTop: 20, lastGlyphBottom: 220,
        upright: true))
    XCTAssertNil(
      InkExtent.verticalColumn(
        drawnLeft: 120, drawnRight: 150,
        firstGlyphTop: 20, lastGlyphBottom: 20,
        upright: true))
  }

  // MARK: - 5. StructurePairing.besideVertical & columns(_:rightToLeft:)

  func testStructurePairingColumnsOrdersVerticalRLAndLRAndNeverMergesAdjacentColumns() {
    // Column A (rightmost, x: 200..220) in two stacked pieces,
    // Column B (middle, x: 160..180) in two stacked pieces,
    // Column C (leftmost, x: 120..140) single piece, sharing identical Y spans.
    let colATop = StructureRow(left: 200, top: 10, right: 220, bottom: 50, baseline: 210)
    let colABottom = StructureRow(left: 202, top: 60, right: 220, bottom: 110, baseline: 211)
    let colBTop = StructureRow(left: 160, top: 10, right: 180, bottom: 50, baseline: 170)
    let colBBottom = StructureRow(left: 160, top: 60, right: 180, bottom: 110, baseline: 170)
    let colC = StructureRow(left: 120, top: 10, right: 140, bottom: 110, baseline: 130)

    // besideVertical strict > minWidth / 2 threshold.
    XCTAssertTrue(StructurePairing.besideVertical(colATop, colABottom))
    XCTAssertFalse(StructurePairing.besideVertical(colATop, colBTop))
    let halfOverlap = StructureRow(left: 210, top: 60, right: 230, bottom: 110)
    XCTAssertFalse(StructurePairing.besideVertical(colATop, halfOverlap))
    let overHalfOverlap = StructureRow(left: 209, top: 60, right: 229, bottom: 110)
    XCTAssertTrue(StructurePairing.besideVertical(colATop, overHalfOverlap))
    let zeroWidth = StructureRow(left: 210, top: 10, right: 210, bottom: 50)
    XCTAssertFalse(StructurePairing.besideVertical(colATop, zeroWidth))

    let unsorted = [colBBottom, colC, colABottom, colBTop, colATop]

    // vertical-rl: columns ordered right-to-left (A -> B -> C), stacked pieces merged.
    let rlColumns = StructurePairing.columns(unsorted, rightToLeft: true)
    XCTAssertEqual(rlColumns.count, 3)
    XCTAssertEqual(rlColumns[0].left, 200)
    XCTAssertEqual(rlColumns[0].right, 220)
    XCTAssertEqual(rlColumns[0].top, 10)
    XCTAssertEqual(rlColumns[0].bottom, 110)
    XCTAssertEqual(rlColumns[1].left, 160)
    XCTAssertEqual(rlColumns[1].right, 180)
    XCTAssertEqual(rlColumns[1].top, 10)
    XCTAssertEqual(rlColumns[1].bottom, 110)
    XCTAssertEqual(rlColumns[2].left, 120)
    XCTAssertEqual(rlColumns[2].right, 140)
    XCTAssertEqual(rlColumns[2].top, 10)
    XCTAssertEqual(rlColumns[2].bottom, 110)

    // vertical-lr: columns ordered left-to-right (C -> B -> A), never merging side-by-side columns.
    let lrColumns = StructurePairing.columns(unsorted, rightToLeft: false)
    XCTAssertEqual(lrColumns.count, 3)
    XCTAssertEqual(lrColumns[0].left, 120)
    XCTAssertEqual(lrColumns[1].left, 160)
    XCTAssertEqual(lrColumns[2].left, 200)
  }

  // MARK: - 5. Grapheme clusters & complex shaping detection

  func testGraphemeClustersKeepCombiningMarksConjunctsAndZWJIntact() {
    // Decomposed Latin e + combining acute + plain x: 2 clusters, not 3 scalars.
    let decomposed = "e\u{0301}x"
    let decomposedClusters = InkExtent.graphemeClusters(in: decomposed)
    XCTAssertEqual(decomposedClusters.count, 2)
    let decomposedBytes = Array(decomposed.utf8)
    XCTAssertEqual(String(decoding: decomposedBytes[decomposedClusters[0].from..<decomposedClusters[0].to], as: UTF8.self), "e\u{0301}")
    XCTAssertEqual(String(decoding: decomposedBytes[decomposedClusters[1].from..<decomposedClusters[1].to], as: UTF8.self), "x")

    // Devanagari virama conjunct क्ष (क + ् + ष) forms one cluster.
    let conjunct = "\u{0915}\u{094D}\u{0937}"
    let conjunctClusters = InkExtent.graphemeClusters(in: conjunct)
    XCTAssertEqual(conjunctClusters.count, 1)

    // Arabic base + harakat stays one cluster per letter.
    let arabic = "س\u{064E}ل\u{064E}"
    let arabicClusters = InkExtent.graphemeClusters(in: arabic)
    XCTAssertEqual(arabicClusters.count, 2)

    // Spaces separate clusters without being emitted.
    let spaced = "a\u{0300} b"
    XCTAssertEqual(InkExtent.graphemeClusters(in: spaced).count, 2)
  }

  func testRequiresComplexShapingFlagsComplexScriptsAndPreservesPlainLatinAndCJK() {
    XCTAssertFalse(BidiRunMeasurement.requiresComplexShaping(Array("Hello, world! 1603".utf8)))
    XCTAssertFalse(BidiRunMeasurement.requiresComplexShaping(Array("天地玄黄".utf8)))
    XCTAssertTrue(BidiRunMeasurement.requiresComplexShaping(Array("مرحبا".utf8)))
    XCTAssertTrue(BidiRunMeasurement.requiresComplexShaping(Array("שלום".utf8)))
    XCTAssertTrue(BidiRunMeasurement.requiresComplexShaping(Array("नमस्ते".utf8)))
    XCTAssertTrue(BidiRunMeasurement.requiresComplexShaping(Array("ภาษาไทย".utf8)))
    XCTAssertTrue(BidiRunMeasurement.requiresComplexShaping(Array("ᠮᠠᠨᠵᡠ".utf8)))
    XCTAssertTrue(BidiRunMeasurement.requiresComplexShaping(Array("e\u{0301}".utf8)))
  }

  // MARK: - 6. Slightly overlapping columns and tightly spaced horizontal lines

  func testSlightlyOverlappingVerticalColumnsRemainSeparateWithoutTransitiveBridging() {
    // Two vertical columns occupying [0, 20] and [18, 38] (2px overlap).
    let twoColsClient = [
      InkExtent.MeasuredRect(left: 0, top: 10, right: 20, bottom: 90),
      InkExtent.MeasuredRect(left: 18, top: 10, right: 38, bottom: 90),
    ]
    XCTAssertFalse(InkExtent.isSingleLine(twoColsClient, axis: .verticalLR))
    XCTAssertFalse(InkExtent.isSingleLine(twoColsClient, axis: .verticalRL))

    let twoColRects = [
      InkExtent.MeasuredRect(left: 0, top: 10, right: 20, bottom: 30),
      InkExtent.MeasuredRect(left: 0, top: 30, right: 20, bottom: 50),
      InkExtent.MeasuredRect(left: 18, top: 10, right: 38, bottom: 30),
      InkExtent.MeasuredRect(left: 18, top: 30, right: 38, bottom: 50),
    ]
    let (twoBytes, twoGlyphs) = Self.glyphTuples(for: "天地宇宙", rects: twoColRects)
    let twoRuns = InkExtent.groupGlyphs(twoGlyphs, axis: .verticalLR)
    XCTAssertEqual(twoRuns.count, 2)
    XCTAssertEqual(String(decoding: twoBytes[twoRuns[0].from..<twoRuns[0].to], as: UTF8.self), "天地")
    XCTAssertEqual(String(decoding: twoBytes[twoRuns[1].from..<twoRuns[1].to], as: UTF8.self), "宇宙")

    // Three overlapping vertical columns [0, 20], [16, 36], [32, 52] split into three intact runs.
    let threeColRects = [
      InkExtent.MeasuredRect(left: 0, top: 10, right: 20, bottom: 30),
      InkExtent.MeasuredRect(left: 0, top: 30, right: 20, bottom: 50),
      InkExtent.MeasuredRect(left: 16, top: 10, right: 36, bottom: 30),
      InkExtent.MeasuredRect(left: 16, top: 30, right: 36, bottom: 50),
      InkExtent.MeasuredRect(left: 32, top: 10, right: 52, bottom: 30),
      InkExtent.MeasuredRect(left: 32, top: 30, right: 52, bottom: 50),
    ]
    let (threeBytes, threeGlyphs) = Self.glyphTuples(for: "天地玄宇宙洪", rects: threeColRects)
    XCTAssertFalse(InkExtent.isSingleLine(threeColRects, axis: .verticalLR))
    let threeRuns = InkExtent.groupGlyphs(threeGlyphs, axis: .verticalLR)
    XCTAssertEqual(threeRuns.count, 3)
    XCTAssertEqual(String(decoding: threeBytes[threeRuns[0].from..<threeRuns[0].to], as: UTF8.self), "天地")
    XCTAssertEqual(String(decoding: threeBytes[threeRuns[1].from..<threeRuns[1].to], as: UTF8.self), "玄宇")
    XCTAssertEqual(String(decoding: threeBytes[threeRuns[2].from..<threeRuns[2].to], as: UTF8.self), "宙洪")

    // Stable column reference prevents transitive bridging: [0, 20] followed by shifted [9, 29]
    // (11px > 10px overlap) does NOT expand the reference interval to capture [18, 38].
    let bridgingRects = [
      InkExtent.MeasuredRect(left: 0, top: 10, right: 20, bottom: 30),
      InkExtent.MeasuredRect(left: 9, top: 30, right: 29, bottom: 50),
      InkExtent.MeasuredRect(left: 18, top: 10, right: 38, bottom: 30),
    ]
    let (bridgeBytes, bridgeGlyphs) = Self.glyphTuples(for: "天地宇", rects: bridgingRects)
    let bridgeRuns = InkExtent.groupGlyphs(bridgeGlyphs, axis: .verticalLR)
    XCTAssertEqual(bridgeRuns.count, 2)
    XCTAssertEqual(String(decoding: bridgeBytes[bridgeRuns[0].from..<bridgeRuns[0].to], as: UTF8.self), "天地")
    XCTAssertEqual(String(decoding: bridgeBytes[bridgeRuns[1].from..<bridgeRuns[1].to], as: UTF8.self), "宇")
  }

  func testTightlySpacedOverlappingHorizontalLinesRemainSeparate() {
    // Tight/negative-leading horizontal lines occupying Y [0, 20] and [17, 37] (3px overlap).
    let tightClient = [
      InkExtent.MeasuredRect(left: 10, top: 0, right: 120, bottom: 20),
      InkExtent.MeasuredRect(left: 10, top: 17, right: 120, bottom: 37),
    ]
    XCTAssertFalse(InkExtent.isSingleLine(tightClient, axis: .horizontalLTR))

    let tightGlyphRects = [
      InkExtent.MeasuredRect(left: 10, top: 0, right: 20, bottom: 20),
      InkExtent.MeasuredRect(left: 20, top: 1, right: 30, bottom: 21),
      InkExtent.MeasuredRect(left: 10, top: 17, right: 20, bottom: 37),
      InkExtent.MeasuredRect(left: 20, top: 17, right: 30, bottom: 37),
      InkExtent.MeasuredRect(left: 10, top: 34, right: 20, bottom: 54),
      InkExtent.MeasuredRect(left: 20, top: 34, right: 30, bottom: 54),
    ]
    let (bytes, glyphs) = Self.glyphTuples(for: "abcdef", rects: tightGlyphRects)
    let runs = InkExtent.groupGlyphs(glyphs, axis: .horizontalLTR)
    XCTAssertEqual(runs.count, 3)
    XCTAssertEqual(String(decoding: bytes[runs[0].from..<runs[0].to], as: UTF8.self), "ab")
    XCTAssertEqual(String(decoding: bytes[runs[1].from..<runs[1].to], as: UTF8.self), "cd")
    XCTAssertEqual(String(decoding: bytes[runs[2].from..<runs[2].to], as: UTF8.self), "ef")
  }
}
