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
  /// `writing-mode` and `direction`.
  enum WritingAxis: Equatable, Sendable {
    case horizontalLTR
    case horizontalRTL
    case verticalRL
    case verticalLR

    /// Maps CSS computed `writing-mode` and `direction` values to the measurement axis.
    static func from(cssWritingMode: String, direction: String = "ltr") -> WritingAxis {
      let normalized = stringLowercased(stringTrim(cssWritingMode))
      if stringEquals(normalized, "vertical-rl") || stringEquals(normalized, "sideways-rl") {
        return .verticalRL
      }
      if stringEquals(normalized, "vertical-lr") || stringEquals(normalized, "sideways-lr") {
        return .verticalLR
      }
      if stringEquals(stringLowercased(stringTrim(direction)), "rtl") {
        return .horizontalRTL
      }
      return .horizontalLTR
    }

    var isVertical: Bool {
      switch self {
      case .horizontalLTR, .horizontalRTL: return false
      case .verticalRL, .verticalLR: return true
      }
    }

    var isRightToLeftColumns: Bool {
      switch self {
      case .verticalRL: return true
      case .horizontalLTR, .horizontalRTL, .verticalLR: return false
      }
    }

    var isHorizontalRTL: Bool {
      switch self {
      case .horizontalRTL: return true
      case .horizontalLTR, .verticalRL, .verticalLR: return false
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

  /// Whether `candidate` lies on the same horizontal line or vertical column
  /// as `reference`: requires substantial cross-axis overlap (> half the
  /// smaller extent) and bounded center distance (< half the larger extent),
  /// matching `StructurePairing`'s half-extent criterion.
  static func sameCrossAxisBand(
    reference: MeasuredRect, candidate: MeasuredRect, axis: WritingAxis
  ) -> Bool {
    let refLo = axis.isVertical ? reference.left : reference.top
    let refHi = axis.isVertical ? reference.right : reference.bottom
    let candLo = axis.isVertical ? candidate.left : candidate.top
    let candHi = axis.isVertical ? candidate.right : candidate.bottom
    let refExtent = refHi - refLo
    let candExtent = candHi - candLo
    let minExtent = min(refExtent, candExtent)
    let maxExtent = max(refExtent, candExtent)
    guard minExtent > 0, maxExtent > 0 else { return false }
    let overlap = min(refHi, candHi) - max(refLo, candLo)
    guard overlap > minExtent / 2 else { return false }
    let centerDist = abs((refLo + refHi) / 2 - (candLo + candHi) / 2)
    return centerDist < maxExtent / 2
  }

  /// Whether a text node's client rects all lie on a single line (substantial
  /// cross-axis overlap in Y for horizontal writing, or in X for vertical
  /// writing, against the widest/tallest stable reference rect).
  static func isSingleLine(_ clientRects: [MeasuredRect], axis: WritingAxis) -> Bool {
    guard var reference = clientRects.first else { return false }
    var bestExtent = axis.isVertical ? reference.width : reference.height
    for rect in clientRects {
      let extent = axis.isVertical ? rect.width : rect.height
      if extent > bestExtent {
        bestExtent = extent
        reference = rect
      }
    }
    guard bestExtent > 0 else { return false }
    return clientRects.allSatisfy {
      sameCrossAxisBand(reference: reference, candidate: $0, axis: axis)
    }
  }

  /// Groups measured glyphs into contiguous line runs (horizontal text) or
  /// column runs (vertical text) using substantial cross-axis overlap against
  /// a stable single-glyph reference interval so adjacent overlapping columns
  /// or tightly spaced lines never bridge transitively.
  static func groupGlyphs(
    _ glyphs: [(start: Int, end: Int, from: Int, to: Int, rect: MeasuredRect)],
    axis: WritingAxis
  ) -> [GlyphRun] {
    var grouped: [(run: GlyphRun, reference: MeasuredRect)] = []
    for glyph in glyphs {
      let rect = glyph.rect
      if let last = grouped.last,
        sameCrossAxisBand(reference: last.reference, candidate: rect, axis: axis)
      {
        let idx = grouped.count - 1
        grouped[idx].run.end = glyph.end
        grouped[idx].run.to = glyph.to
        grouped[idx].run.lastRect = rect
        let refExtent = axis.isVertical ? last.reference.width : last.reference.height
        let candExtent = axis.isVertical ? rect.width : rect.height
        if candExtent > refExtent {
          grouped[idx].reference = rect
        }
      } else {
        let run = GlyphRun(
          start: glyph.start, end: glyph.end, from: glyph.from, to: glyph.to,
          firstRect: rect, lastRect: rect)
        grouped.append((run, rect))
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

  /// Whether `text` renders upright in a vertical writing mode (rather than
  /// rotated 90° sideways): `false` for `sideways-rl`/`sideways-lr` or
  /// `text-orientation: sideways`, `true` for `text-orientation: upright`, and
  /// under default `text-orientation: mixed` `true` whenever the run contains
  /// upright CJK/Kana/Hangul/vertical-form/fullwidth/halfwidth glyphs whose
  /// horizontal Canvas2D ascent+descent measures inline height rather than
  /// column ink width.
  static func isUprightVerticalRun(
    _ text: String, cssWritingMode: String, textOrientation: String = ""
  ) -> Bool {
    let mode = stringLowercased(stringTrim(cssWritingMode))
    if stringEquals(mode, "sideways-rl") || stringEquals(mode, "sideways-lr") {
      return false
    }
    let orientation = stringLowercased(stringTrim(textOrientation))
    if stringEquals(orientation, "sideways") || stringEquals(orientation, "sideways-right") {
      return false
    }
    if stringEquals(orientation, "upright") {
      return true
    }
    for scalar in text.unicodeScalars {
      if isUprightVerticalScalar(scalar.value) { return true }
    }
    return false
  }

  private static func isUprightVerticalScalar(_ v: UInt32) -> Bool {
    if v < 0x1100 { return false }
    switch v {
    case 0x1100...0x11FF,       // Hangul Jamo
         0x203B, 0x203C, 0x2047...0x2049,  // Upright CJK-adjacent symbols
         0x2E80...0x2FDF,       // CJK Radicals / Kangxi Radicals
         0x2FF0...0x2FFF,       // Ideographic Description Characters
         0x3000...0x303F,       // CJK Symbols and Punctuation (。、「」 etc.)
         0x3040...0x309F,       // Hiragana
         0x30A0...0x30FF,       // Katakana (incl. ー, ・)
         0x3100...0x31FF,       // Bopomofo, Hangul Compat Jamo, Kanbun, CJK Strokes, Katakana Phonetic Ext
         0x3200...0x4DBF,       // Enclosed/Compat CJK, CJK Unified Ideographs Ext A
         0x4E00...0x9FFF,       // CJK Unified Ideographs
         0xA000...0xA4CF,       // Yi
         0xAC00...0xD7AF,       // Hangul Syllables
         0xF900...0xFAFF,       // CJK Compatibility Ideographs
         0xFE10...0xFE1F,       // Vertical Forms
         0xFE30...0xFE6F,       // CJK Compatibility Forms & Small Form Variants
         0xFF00...0xFFEF,       // Halfwidth and Fullwidth Forms (incl. halfwidth Kana/punctuation)
         0x16FE0...0x18D7F,     // Ideographic Symbols, Tangut, Khitan
         0x1B000...0x1B2FF,     // Kana Supplement / Extended / Nushu
         0x20000...0x323AF:     // CJK Unified Ideographs Ext B-I & Compat Supplement
      return true
    default:
      return false
    }
  }

  /// A vertical column's ink box and central baseline: spans along Y from the
  /// first non-whitespace glyph's top to the last glyph's bottom and places
  /// the central baseline on `(drawnLeft + drawnRight) / 2`.
  /// - For upright vertical runs (`upright: true`, e.g. CJK ideographs, kana,
  ///   CJK punctuation, halfwidth marks, or `text-orientation: upright`), uses
  ///   the DOM range rect's horizontal bounds `drawnLeft...drawnRight` directly
  ///   rather than horizontal Canvas2D `actualBoundingBoxAscent + Descent`
  ///   (which measures vertical glyph height, not horizontal column width).
  /// - For sideways rotated runs (`upright: false`), scales cross-axis ink
  ///   thickness from `inkAscent + inkDescent` relative to the font box.
  static func verticalColumn(
    drawnLeft: Double, drawnRight: Double,
    firstGlyphTop: Double, lastGlyphBottom: Double,
    fontAscent: Double = 0, fontDescent: Double = 0,
    inkAscent: Double = 0, inkDescent: Double = 0,
    upright: Bool = false
  ) -> (left: Double, top: Double, right: Double, bottom: Double, baseline: Double)? {
    let drawnThickness = drawnRight - drawnLeft
    guard drawnThickness > 0 else { return nil }
    let top = min(firstGlyphTop, lastGlyphBottom)
    let bottom = max(firstGlyphTop, lastGlyphBottom)
    guard bottom > top else { return nil }
    let baseline = (drawnLeft + drawnRight) / 2
    if upright {
      return (left: drawnLeft, top: top, right: drawnRight, bottom: bottom, baseline: baseline)
    }
    guard
      let scale = scale(
        drawnHeight: drawnThickness, fontAscent: fontAscent, fontDescent: fontDescent)
    else { return nil }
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

  /// Splits non-whitespace text into WASI-safe grapheme-cluster spans in UTF-16
  /// code units (`start..<end`) and UTF-8 bytes (`from..<to`), keeping
  /// combining marks, variation selectors, Hangul jamo tails, ZWJ sequences,
  /// and Indic/Khmer/Myanmar virama/coeng conjuncts attached to their base.
  static func graphemeClusters(in text: String) -> [(start: Int, end: Int, from: Int, to: Int)] {
    var clusters: [(start: Int, end: Int, from: Int, to: Int)] = []
    var unit = 0
    var byte = 0
    var inCluster = false
    var previousJoined = false
    var pendingRegionalIndicator = false
    for scalar in text.unicodeScalars {
      let units = UTF16.width(scalar)
      let size = UTF8.width(scalar)
      let v = scalar.value
      if v == 0x20 || v == 0x09 || v == 0x0A || v == 0x0D {
        inCluster = false
        previousJoined = false
        pendingRegionalIndicator = false
      } else {
        let isRI = v >= 0x1F1E6 && v <= 0x1F1FF
        let extends = inCluster && !clusters.isEmpty
          && (previousJoined || isClusterExtending(v) || (isRI && pendingRegionalIndicator))
        if extends {
          let last = clusters.count - 1
          clusters[last].end = unit + units
          clusters[last].to = byte + size
          pendingRegionalIndicator = isRI ? !pendingRegionalIndicator : false
        } else {
          clusters.append((start: unit, end: unit + units, from: byte, to: byte + size))
          pendingRegionalIndicator = isRI
        }
        inCluster = true
        previousJoined = joinsNextScalar(v)
      }
      unit += units
      byte += size
    }
    return clusters
  }

  /// Scalars that extend the preceding grapheme cluster (combining marks,
  /// script vowel signs/diacritics, variation selectors, joiners, skin-tone
  /// modifiers, trailing Hangul jamo).
  private static func isClusterExtending(_ v: UInt32) -> Bool {
    if v < 0x0300 { return false }
    switch v {
    case 0x0300...0x036F,      // Combining Diacritical Marks
         0x0483...0x0489,      // Cyrillic combining marks
         0x0591...0x05BD, 0x05BF, 0x05C1...0x05C2, 0x05C4...0x05C5, 0x05C7,  // Hebrew marks
         0x0610...0x061A, 0x064B...0x065F, 0x0670, 0x06D6...0x06DC,
         0x06DF...0x06E4, 0x06E7...0x06E8, 0x06EA...0x06ED,                  // Arabic marks
         0x0711, 0x0730...0x074A, 0x07A6...0x07B0, 0x07EB...0x07F3, 0x07FD,  // Syriac/Thaana/NKo
         0x0816...0x0819, 0x081B...0x0823, 0x0825...0x0827, 0x0829...0x082D,
         0x0859...0x085B, 0x08D3...0x08E1, 0x08E3...0x08FF,                  // Samaritan/Mandaic/Arabic Ext
         0x0900...0x0903, 0x093A...0x094F, 0x0951...0x0957, 0x0962...0x0963, // Devanagari
         0x0981...0x0983, 0x09BC, 0x09BE...0x09C4, 0x09C7...0x09C8,
         0x09CB...0x09CD, 0x09D7, 0x09E2...0x09E3, 0x09FE,                   // Bengali
         0x0A01...0x0A03, 0x0A3C, 0x0A3E...0x0A42, 0x0A47...0x0A48,
         0x0A4B...0x0A4D, 0x0A51, 0x0A70...0x0A71, 0x0A75,                   // Gurmukhi
         0x0A81...0x0A83, 0x0ABC, 0x0ABE...0x0AC5, 0x0AC7...0x0AC9,
         0x0ACB...0x0ACD, 0x0AE2...0x0AE3, 0x0AFA...0x0AFF,                  // Gujarati
         0x0B01...0x0B03, 0x0B3C, 0x0B3E...0x0B44, 0x0B47...0x0B48,
         0x0B4B...0x0B4D, 0x0B55...0x0B57, 0x0B62...0x0B63,                  // Oriya
         0x0B82, 0x0BBE...0x0BC2, 0x0BC6...0x0BC8, 0x0BCA...0x0BCD, 0x0BD7,  // Tamil
         0x0C00...0x0C04, 0x0C3C, 0x0C3E...0x0C44, 0x0C46...0x0C48,
         0x0C4A...0x0C4D, 0x0C55...0x0C56, 0x0C62...0x0C63,                  // Telugu
         0x0C81...0x0C83, 0x0CBC, 0x0CBE...0x0CC4, 0x0CC6...0x0CC8,
         0x0CCA...0x0CCD, 0x0CD5...0x0CD6, 0x0CE2...0x0CE3,                  // Kannada
         0x0D00...0x0D03, 0x0D3B...0x0D3C, 0x0D3E...0x0D44, 0x0D46...0x0D48,
         0x0D4A...0x0D4D, 0x0D57, 0x0D62...0x0D63,                           // Malayalam
         0x0D81...0x0D83, 0x0DCA, 0x0DCF...0x0DD4, 0x0DD6, 0x0DD8...0x0DDF,
         0x0DF2...0x0DF3,                                                     // Sinhala
         0x0E31, 0x0E34...0x0E3A, 0x0E47...0x0E4E,                           // Thai
         0x0EB1, 0x0EB4...0x0EBC, 0x0EC8...0x0ECE,                           // Lao
         0x0F18...0x0F19, 0x0F35, 0x0F37, 0x0F39, 0x0F3E...0x0F3F,
         0x0F71...0x0F84, 0x0F86...0x0F87, 0x0F8D...0x0F97, 0x0F99...0x0FBC,
         0x0FC6,                                                              // Tibetan
         0x102B...0x103E, 0x1056...0x1059, 0x105E...0x1060, 0x1062...0x1064,
         0x1067...0x106D, 0x1071...0x1074, 0x1082...0x108D, 0x108F,
         0x109A...0x109D,                                                     // Myanmar
         0x1160...0x11FF,                                                     // Hangul medial/final Jamo
         0x135D...0x135F,                                                     // Ethiopic marks
         0x1712...0x1715, 0x1732...0x1734, 0x1752...0x1753, 0x1772...0x1773,
         0x17B4...0x17D3, 0x17DD,                                             // Khmer/Philippine marks
         0x180B...0x180F, 0x1885...0x1886, 0x18A9,                            // Mongolian FVS/marks
         0x1AB0...0x1AFF, 0x1DC0...0x1DFF,                                    // Combining Diacritical Ext/Supp
         0x200C...0x200D,                                                     // ZWNJ / ZWJ
         0x20D0...0x20FF,                                                     // Combining Diacritical for Symbols
         0x2DE0...0x2DFF,                                                     // Cyrillic Extended-A
         0x302A...0x302F, 0x3099...0x309A,                                    // CJK/Kana combining marks
         0xA66F...0xA672, 0xA674...0xA67D, 0xA69E...0xA69F,                   // Cyrillic Extended-B
         0xD7B0...0xD7FB,                                                     // Hangul Jamo Extended-B
         0xFE00...0xFE0F,                                                     // Variation Selectors
         0xFE20...0xFE2F,                                                     // Combining Half Marks
         0x1F3FB...0x1F3FF,                                                   // Emoji skin-tone modifiers
         0xE0100...0xE01EF:                                                   // Variation Selectors Supplement
      return true
    default:
      return false
    }
  }

  /// Joiners/viramas whose immediately following non-whitespace scalar stays
  /// inside the same grapheme cluster (ZWJ emoji/script ligatures, Indic
  /// viramas, Myanmar virama, Khmer coeng).
  private static func joinsNextScalar(_ v: UInt32) -> Bool {
    switch v {
    case 0x200D, 0x094D, 0x09CD, 0x0A4D, 0x0ACD, 0x0B4D, 0x0BCD, 0x0C4D, 0x0CCD, 0x0D4D, 0x0DCA, 0x1039, 0x17D2:
      return true
    default:
      return false
    }
  }
}
