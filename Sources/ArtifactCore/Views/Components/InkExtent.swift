import EmbeddedSwiftUtilities

/// Where a rendered line's ink is, from what its layout and its font tell of
/// it (the overlay's target, user, 2026-10-14): the scan's zone is measured
/// on its ink, so the rendered page's content is too, never its text's font
/// boxes, which stand above and below the glyphs by the font's ascent and
/// descent and run on past the last glyph by its letter-spacing.
///
/// A text node's range draws, on each line it is set on, its font box as the
/// page is zoomed; `measureText` in the node's font gives, in the font's own
/// CSS pixels, that box's ascent and descent and the ink's, and each glyph's
/// ink from its start. gnorium-python's `layout_preview` (`_TEXT_BLOCK`)
/// measures the same box, rule for rule (user, 2026-10-14).
struct InkExtent {
  /// The layout axis of a text block or text node, derived from its CSS
  /// `writing-mode`.
  enum WritingAxis: Equatable, Sendable {
    case horizontal
    case verticalRL
    case verticalLR

    /// Maps a CSS computed `writing-mode` value to its measurement axis.
    static func from(cssWritingMode: String) -> WritingAxis {
      let normalized = stringLowercased(stringTrim(cssWritingMode))
      if stringEquals(normalized, "vertical-rl") || stringEquals(normalized, "sideways-rl") {
        return .verticalRL
      }
      if stringEquals(normalized, "vertical-lr") || stringEquals(normalized, "sideways-lr") {
        return .verticalLR
      }
      return .horizontal
    }

    var isVertical: Bool {
      switch self {
      case .horizontal: return false
      case .verticalRL, .verticalLR: return true
      }
    }

    var isRightToLeftColumns: Bool {
      switch self {
      case .verticalRL: return true
      case .horizontal, .verticalLR: return false
      }
    }
  }

  /// Pure geometric rectangle used for axis-aware line/column detection and
  /// glyph grouping without depending on DOM types.
  struct MeasuredRect: Equatable, Sendable {
    var left: Double
    var top: Double
    var right: Double
    var bottom: Double

    var width: Double { right - left }
    var height: Double { bottom - top }
  }

  /// A contiguous sequence of glyphs belonging to one horizontal line or one
  /// vertical column, with its UTF-16 (`start`..`end`) and UTF-8
  /// (`from`..`to`) bounds and its first and last glyph rectangles.
  struct GlyphRun: Equatable, Sendable {
    var start: Int
    var end: Int
    var from: Int
    var to: Int
    var firstRect: MeasuredRect
    var lastRect: MeasuredRect
  }

  var left = Double.infinity
  var top = Double.infinity
  var right = -Double.infinity
  var bottom = -Double.infinity

  /// The box around all taken, as left, top, right, bottom; nil where
  /// nothing was.
  var box: [Double]? {
    right > left && bottom > top ? [left, top, right, bottom] : nil
  }

  /// Takes a box drawn as it is: a rule's, a figure's, a printed box's.
  mutating func take(left: Double, top: Double, right: Double, bottom: Double) {
    guard right > left, bottom > top else { return }
    self.left = min(self.left, left)
    self.top = min(self.top, top)
    self.right = max(self.right, right)
    self.bottom = max(self.bottom, bottom)
  }

  /// Whether a text node's client rects all lie on a single line (overlapping
  /// in Y for horizontal writing, or overlapping in X for vertical writing).
  static func isSingleLine(_ clientRects: [MeasuredRect], axis: WritingAxis) -> Bool {
    guard let first = clientRects.first else { return false }
    if axis.isVertical {
      return clientRects.allSatisfy { $0.left < first.right && first.left < $0.right }
    }
    return clientRects.allSatisfy { $0.top < first.bottom && first.top < $0.bottom }
  }

  /// Groups measured glyphs into contiguous line runs (Y-overlap for
  /// horizontal text) or column runs (X-overlap tracking running column
  /// `minLeft`/`maxRight` for vertical text) without dropping intermediate
  /// glyphs.
  static func groupGlyphs(
    _ glyphs: [(start: Int, end: Int, from: Int, to: Int, rect: MeasuredRect)],
    axis: WritingAxis
  ) -> [GlyphRun] {
    var grouped: [(run: GlyphRun, minCross: Double, maxCross: Double)] = []
    for glyph in glyphs {
      let rect = glyph.rect
      if axis.isVertical {
        if let last = grouped.last, rect.left < last.maxCross && last.minCross < rect.right {
          let idx = grouped.count - 1
          grouped[idx].run.end = glyph.end
          grouped[idx].run.to = glyph.to
          grouped[idx].run.lastRect = rect
          grouped[idx].minCross = min(last.minCross, rect.left)
          grouped[idx].maxCross = max(last.maxCross, rect.right)
        } else {
          let run = GlyphRun(
            start: glyph.start, end: glyph.end, from: glyph.from, to: glyph.to,
            firstRect: rect, lastRect: rect)
          grouped.append((run, rect.left, rect.right))
        }
      } else {
        if let last = grouped.last, rect.top < last.maxCross && last.minCross < rect.bottom {
          let idx = grouped.count - 1
          grouped[idx].run.end = glyph.end
          grouped[idx].run.to = glyph.to
          grouped[idx].run.lastRect = rect
        } else {
          let run = GlyphRun(
            start: glyph.start, end: glyph.end, from: glyph.from, to: glyph.to,
            firstRect: rect, lastRect: rect)
          grouped.append((run, rect.top, rect.bottom))
        }
      }
    }
    return grouped.map { $0.run }
  }

  /// How many of the page's pixels a pixel of the font is: the line's
  /// drawn height against its font box's (ascent and descent). Nil where
  /// either has none.
  static func scale(drawnHeight: Double, fontAscent: Double, fontDescent: Double) -> Double? {
    let font = fontAscent + fontDescent
    guard font > 0, drawnHeight > 0 else { return nil }
    return drawnHeight / font
  }

  /// A line's ink top and bottom: its drawn font box less the font's ascent
  /// and descent, plus its glyphs' ink's, as scaled.
  static func vertical(
    drawnTop: Double, drawnBottom: Double, fontAscent: Double, fontDescent: Double, inkAscent: Double,
    inkDescent: Double, scale: Double
  ) -> (top: Double, bottom: Double) {
    (drawnTop + (fontAscent - inkAscent) * scale, drawnBottom - (fontDescent - inkDescent) * scale)
  }

  /// A glyph's ink across: from where its range starts, its ink's left
  /// edge (`actualBoundingBoxLeft`, to the left of the start) and right
  /// edge (`actualBoundingBoxRight`), as scaled. Its advance and the
  /// letter-spacing after it are no part of it.
  static func horizontal(drawnLeft: Double, inkLeft: Double, inkRight: Double, scale: Double) -> (
    left: Double, right: Double
  ) {
    (drawnLeft - inkLeft * scale, drawnLeft + inkRight * scale)
  }

  /// A vertical column's ink box and central baseline: derives zoom scale from
  /// the cross-axis font box width (`drawnRight - drawnLeft`), spans along Y
  /// from the first non-whitespace glyph's top to the last glyph's bottom, and
  /// centers the scaled cross-axis ink thickness on `(drawnLeft + drawnRight) / 2`.
  static func verticalColumn(
    drawnLeft: Double, drawnRight: Double,
    firstGlyphTop: Double, lastGlyphBottom: Double,
    fontAscent: Double, fontDescent: Double,
    inkAscent: Double, inkDescent: Double
  ) -> (left: Double, top: Double, right: Double, bottom: Double, baseline: Double)? {
    let drawnThickness = drawnRight - drawnLeft
    guard
      let scale = scale(
        drawnHeight: drawnThickness, fontAscent: fontAscent, fontDescent: fontDescent)
    else { return nil }
    let top = min(firstGlyphTop, lastGlyphBottom)
    let bottom = max(firstGlyphTop, lastGlyphBottom)
    guard bottom > top else { return nil }
    let baseline = (drawnLeft + drawnRight) / 2
    let inkSpan = inkAscent + inkDescent
    let left: Double
    let right: Double
    if inkSpan > 0 {
      let half = min(drawnThickness, inkSpan * scale) / 2
      left = baseline - half
      right = baseline + half
    } else {
      left = drawnLeft
      right = drawnRight
    }
    guard right > left else { return nil }
    return (left: left, top: top, right: right, bottom: bottom, baseline: baseline)
  }
}
