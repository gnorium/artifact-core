import XCTest

@testable import ArtifactCore

/// Wave 37 WP-37A regression coverage for Finding #2 [P1]:
/// Vertical manuscript (`vertical-rl` / `vertical-lr`) writing-axis detection,
/// single-line/multi-column glyph grouping without dropping intermediate
/// characters, cross-axis vertical column ink scaling, and vertical column
/// pairing/ordering.
final class Wave37VerticalMeasurementTests: XCTestCase {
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
    XCTAssertEqual(InkExtent.WritingAxis.from(cssWritingMode: "horizontal-tb"), .horizontal)
    XCTAssertEqual(InkExtent.WritingAxis.from(cssWritingMode: ""), .horizontal)
    XCTAssertEqual(InkExtent.WritingAxis.from(cssWritingMode: "  VERTICAL-RL  "), .verticalRL)
    XCTAssertEqual(InkExtent.WritingAxis.from(cssWritingMode: "  Vertical-LR "), .verticalLR)

    XCTAssertTrue(InkExtent.WritingAxis.verticalRL.isVertical)
    XCTAssertTrue(InkExtent.WritingAxis.verticalLR.isVertical)
    XCTAssertFalse(InkExtent.WritingAxis.horizontal.isVertical)

    XCTAssertTrue(InkExtent.WritingAxis.verticalRL.isRightToLeftColumns)
    XCTAssertFalse(InkExtent.WritingAxis.verticalLR.isRightToLeftColumns)
    XCTAssertFalse(InkExtent.WritingAxis.horizontal.isRightToLeftColumns)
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
    XCTAssertFalse(InkExtent.isSingleLine(rects, axis: .horizontal))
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
    XCTAssertTrue(InkExtent.isSingleLine([col1Client, col2Client], axis: .horizontal))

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
    let hRuns = InkExtent.groupGlyphs(hGlyphs, axis: .horizontal)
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
}
