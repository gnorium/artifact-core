/// The edition's line structure against the scan's (user, 2026-10-14): the
/// structure overlay draws both in one scene, so their divergence is seen,
/// and the word correspondence pairs their lines. The rule is the model's
/// review image's, step for step (gnorium-python `layout_measure`'s
/// structure image): a change here is made there too.
///
/// A row is a line's ink box, left, top, right and bottom, in one coordinate
/// space (the rendered page's, the scan's laid in it by the overlay's registration),
/// and its baseline: where its letters sit, what its place down the page
/// is judged by (user, 2026-10-17: typeface is not parity—the edition is
/// set in Noto on purpose, so how far the print's face and Noto reach above
/// the x-height or below the baseline is no difference).
struct StructureRow: Equatable {
  var left: Double
  var top: Double
  var right: Double
  var bottom: Double
  /// The edges an edition's line is set by (its block's alignment), and
  /// its type's em (its font-size, in that space's pixels): what its edges
  /// across are judged by. A scan's line has none.
  var alignment: StructureAlignment = .none
  var em: Double = 0
  /// The block it is a line of (an id; -1 none): a justified block's last
  /// line is set from its start alone.
  var block: Int32 = -1
  /// Its baseline: an edition's line's face's alphabetic baseline (its font
  /// box's top plus the font's ascent), a scan's line's stored
  /// `<path type="baseline">`, laid as its zone is; nil where there is none
  /// (a scan line with no x-height measured), then its ink's bottom
  /// (`seated`). `baselineEm`: the em of the line it is the baseline of.
  var baseline: Double? = nil
  var baselineEm: Double = 0
  /// Physical block/column partition ordinal (`>= 0`); `-1` means unpartitioned.
  /// Rows from distinct non-negative partitions never merge across column gutters.
  var scanBlock: Int = -1

  /// Where its letters sit: its baseline, else its ink's bottom
  /// (gnorium-python `layout_measure.baseline`).
  var seated: Double { baseline ?? bottom }

  /// The box around both, the first's setting kept (a left-set and a
  /// right-set line both edges); the baseline the
  /// larger type's (a superscript's or a small note's is not the row's),
  /// the lower of equal ones (gnorium-python `layout_preview._LINES`).
  func joined(_ other: StructureRow) -> StructureRow {
    var joined = self
    // A left-set line beside a right-set one (a speech and its stage
    // direction set to the measure's right, Hamlet Q1 p. 19, user
    // 2026-10-28): the row is judged by both edges, the first's start and
    // the other's end, never the first's alone; no block's last line.
    if (alignment == .left && other.alignment == .right) || (alignment == .right && other.alignment == .left) {
      joined.alignment = .justified
      joined.block = -1
    }
    if joined.scanBlock < 0 { joined.scanBlock = other.scanBlock }
    joined.left = min(left, other.left)
    joined.top = min(top, other.top)
    joined.right = max(right, other.right)
    joined.bottom = max(bottom, other.bottom)
    if let theirs = other.baseline {
      if let ours = baseline {
        if other.baselineEm > baselineEm || (other.baselineEm == baselineEm && theirs > ours) {
          joined.baseline = theirs
          joined.baselineEm = other.baselineEm
        }
      } else {
        joined.baseline = theirs
        joined.baselineEm = other.baselineEm
      }
    }
    return joined
  }
}

/// The edges a line is set by: those the print aligns.
enum StructureAlignment: Equatable {
  /// None judged: a scan's line, or a line whose setting is not known.
  case none
  case left
  case right
  case center
  /// Both edges: a justified block's line, but its last (`left`).
  case justified
}

/// Bounded preparatory and DP work accountant shared across `StructurePairing`,
/// `OverlayRegistration`, and visual comparison.
struct ComparisonBudget {
  private(set) var remaining: Int

  init(limit: Int = StructurePairing.maxComparisonCells) {
    remaining = max(0, limit)
  }

  mutating func charge(_ work: Int) -> Bool {
    guard work >= 0, work <= remaining else {
      remaining = 0
      return false
    }
    remaining -= work
    return true
  }
}

enum StructurePairing {
  /// How a row of one structure stands to the other's.
  enum Match: Equatable {
    /// An edition row and a scan row paired, `within` the tolerance or not.
    case pair(edition: Int, scan: Int, within: Bool)
    /// An edition row the scan has no row for: extra in the edition.
    case extra(edition: Int)
    /// A scan row the edition has no row for: missing from the edition.
    case missing(scan: Int)
  }

  /// Groups `boxes` once by `scanBlock` in `O(N)` and sorts partition keys
  /// (non-negative ascending, negative last) in `O(P log P)`.
  static func groupedByPartition(
    _ boxes: [StructureRow], budget: inout ComparisonBudget
  ) -> [[StructureRow]]? {
    guard budget.charge(boxes.count) else { return nil }
    var byPartition: [Int: [StructureRow]] = [:]
    for box in boxes {
      byPartition[box.scanBlock, default: []].append(box)
    }
    let partitionCount = byPartition.count
    guard partitionCount <= 1 || budget.charge(partitionCount * partitionCount.bitWidth) else {
      return nil
    }
    let sortedKeys = byPartition.keys.sorted { a, b in
      if a >= 0 && b >= 0 { return a < b }
      return a >= 0
    }
    var groups: [[StructureRow]] = []
    groups.reserveCapacity(sortedKeys.count)
    for key in sortedKeys {
      if let group = byPartition[key] { groups.append(group) }
    }
    return groups
  }

  /// Lines side by side (within the same physical block/column partition when
  /// `scanBlock >= 0`) taken as one row: boxes `beside` each other joined, top
  /// to bottom (gnorium-python `layout_measure._rows`). Rows in distinct
  /// non-negative `scanBlock` partitions never merge across column gutters.
  static func rows(_ boxes: [StructureRow]) -> [StructureRow] {
    var budget = ComparisonBudget(limit: Int.max)
    return rowsChecked(boxes, budget: &budget) ?? []
  }

  static func rowsChecked(_ boxes: [StructureRow], budget: inout ComparisonBudget) -> [StructureRow]? {
    guard let groups = groupedByPartition(boxes, budget: &budget) else { return nil }
    var out: [StructureRow] = []
    out.reserveCapacity(boxes.count)
    for group in groups {
      guard budget.charge(group.count) else { return nil }
      var partRows: [StructureRow] = []
      for box in group.sorted(by: { $0.top < $1.top }) {
        if let last = partRows.last, beside(last, box) {
          partRows[partRows.count - 1] = last.joined(box)
        } else {
          partRows.append(box)
        }
      }
      out.append(contentsOf: partRows)
    }
    return out
  }

  /// Whether a line stands beside a row: on its baseline where both have
  /// one—within half the taller's height, so a comma or an italic tail
  /// measured as ink of its own (a text node of its own) is its line's row,
  /// whatever its height (Hamlet Q1, user 2026-10-27: such fragments stood
  /// as rows of their own, the line beside them unpaired)—and within the
  /// shorter's own height, so a line whose box a stain stretched tall never
  /// takes the line under it for its own (Hamlet Q1's title page,
  /// 2026-10-30: a blot above the imprint joined it to the date); horizontally
  /// stacked lines (overlapping by more than half the narrower's width) only
  /// merge when their baselines coincide within a quarter of the shorter's
  /// height; else, where a
  /// box has no baseline (a scan's line zone kept as a box), overlapping
  /// down the page by more than half the shorter's height. Lines one above
  /// the other overlap only by their ascenders and descenders where the
  /// leading is tight (a scan line's box, all of its ink, is as tall as the
  /// line pitch), and more so where a tilted line's box is upright (Hamlet
  /// Q1's p. 4 chained 37 lines into 2 rows).
  static func beside(_ row: StructureRow, _ line: StructureRow) -> Bool {
    if let a = row.baseline, let b = line.baseline {
      let apart = abs(a - b)
      let rHeight = row.bottom - row.top
      let lHeight = line.bottom - line.top
      let inlineOverlap = min(row.right, line.right) - max(row.left, line.left)
      let minInline = min(row.right - row.left, line.right - line.left)
      if minInline > 0 && inlineOverlap > minInline / 2 {
        return apart < min(rHeight, lHeight) / 4
      }
      return apart < max(rHeight, lHeight) / 2 && apart < min(rHeight, lHeight)
    }
    return min(row.bottom, line.bottom) - max(row.top, line.top) > min(row.bottom - row.top, line.bottom - line.top) / 2
  }

  /// Whether a vertical piece belongs to the same column as `column`: their
  /// horizontal projections overlap by more than half the narrower's width
  /// (cross-axis counterpart to ``beside(_:_:)``).
  static func besideVertical(_ column: StructureRow, _ piece: StructureRow) -> Bool {
    let minWidth = min(column.right - column.left, piece.right - piece.left)
    guard minWidth > 0 else { return false }
    return min(column.right, piece.right) - max(column.left, piece.left) > minWidth / 2
  }

  /// Vertical pieces stacked in the same column (and same physical `scanBlock`
  /// partition when `scanBlock >= 0`) joined into one column box, ordered
  /// right-to-left (`vertical-rl`) or left-to-right (`vertical-lr`) by column
  /// center (`midX`), breaking ties top-to-bottom.
  static func columns(_ boxes: [StructureRow], rightToLeft: Bool) -> [StructureRow] {
    var budget = ComparisonBudget(limit: Int.max)
    return columnsChecked(boxes, rightToLeft: rightToLeft, budget: &budget) ?? []
  }

  static func columnsChecked(
    _ boxes: [StructureRow], rightToLeft: Bool, budget: inout ComparisonBudget
  ) -> [StructureRow]? {
    guard let groups = groupedByPartition(boxes, budget: &budget) else { return nil }
    var out: [StructureRow] = []
    out.reserveCapacity(boxes.count)
    for group in groups {
      guard budget.charge(group.count) else { return nil }
      let sorted = group.sorted { a, b in
        let midA = (a.left + a.right) / 2
        let midB = (b.left + b.right) / 2
        if midA != midB {
          return rightToLeft ? (midA > midB) : (midA < midB)
        }
        return a.top < b.top
      }
      var cols: [StructureRow] = []
      for box in sorted {
        if let last = cols.last, besideVertical(last, box) {
          cols[cols.count - 1] = last.joined(box)
        } else {
          cols.append(box)
        }
      }
      out.append(contentsOf: cols)
    }
    return out
  }

  /// Whether a pair is within the tolerance: its baselines (`seated`)
  /// within a quarter of the body's leading (`leading`), half a half-line,
  /// where the gap grid's rounding (gnorium-python `type_scale`: a gap is a
  /// whole number of half-lines) puts a gap on another step; and across,
  /// each edge the edition's line is set by (`aligned`) within an em of
  /// its type.
  static func within(_ edition: StructureRow, _ scan: StructureRow, leading: Double) -> Bool {
    abs(edition.seated - scan.seated) <= leading / 4 && aligned(edition, scan)
  }

  /// Whether a figure's drawing stands on its zone (user, 2026-10-30:
  /// Hamlet Q1's woodcut device drawn a third of an em to an em off its
  /// print, which the lines' pairing never saw), by the lines' tolerance:
  /// its top and its bottom within a quarter of the body's leading
  /// (`leading`), as a baseline, and its start and its end within an em of
  /// the body (`em`), as a justified line's two edges. gnorium-python
  /// `structure_check.figure_faults`.
  static func figureWithin(_ edition: StructureRow, _ scan: StructureRow, em: Double, leading: Double) -> Bool {
    abs(edition.top - scan.top) <= leading / 4 && abs(edition.bottom - scan.bottom) <= leading / 4
      && abs(edition.left - scan.left) <= em && abs(edition.right - scan.right) <= em
  }

  /// Whether an edition's line stands across where its scan line does, by
  /// the edges the print aligns (user, 2026-10-14): a left-set line's left
  /// edge, a right-set line's right, a centered line's center, a justified
  /// line's both (its block's last line its left alone); a ragged edge is
  /// never judged. Only gross misalignment counts: an edge more than one em
  /// of the line's own type from the scan's, the em being the unit the
  /// edition face's widths differ from the print's in (Noto set at the
  /// print's measured size is a little wider or narrower than its face,
  /// never an em a line off). No other constant.
  static func aligned(_ edition: StructureRow, _ scan: StructureRow) -> Bool {
    let em = edition.em
    guard em > 0 else { return true }
    let left = abs(edition.left - scan.left) <= em
    let right = abs(edition.right - scan.right) <= em
    switch edition.alignment {
    case .none: return true
    case .left: return left
    case .right: return right
    case .center: return abs((edition.left + edition.right) / 2 - (scan.left + scan.right) / 2) <= em
    case .justified: return left && right
    }
  }

  /// Whether an edition's line is set at its print line's size (user,
  /// 2026-10-28: Hamlet Q1 p. 19's "you this." set at 0.74 of the body,
  /// its start where the print's, passed): its width against the print
  /// line's, by the page's own ratio of the two (`widthRatio`, the edition
  /// face's width over the print's), within an em of its type or
  /// `widthShare` of the width, whichever is more. No ratio (0), no
  /// judgment.
  static func sized(_ edition: StructureRow, _ scan: StructureRow, ratio: Double) -> Bool {
    let expected = (scan.right - scan.left) * ratio
    guard ratio > 0, expected > 0 else { return true }
    return abs((edition.right - edition.left) - expected) <= max(edition.em, expected * widthShare)
  }

  /// How far a line's width may stray from the page's ratio: Noto set at
  /// the print's measured size runs within a few percent of the print's
  /// line widths across a page (Hamlet Q1 p. 19: 1–5%), while mixed
  /// roman/italic historical dictionary lines (Skeat canvas 9) reach 14.1%;
  /// a line past a sixth narrower or wider is set at another size.
  static let widthShare = 0.15

  /// The page's ratio of the edition's line widths to the print's: the
  /// median over its paired rows (`matches`); 0 with none.
  static func widthRatio(_ matches: [Match], edition: [StructureRow], scan: [StructureRow]) -> Double {
    var ratios: [Double] = []
    for match in matches {
      guard case .pair(let e, let s, _) = match, scan[s].right > scan[s].left else { continue }
      ratios.append((edition[e].right - edition[e].left) / (scan[s].right - scan[s].left))
    }
    guard !ratios.isEmpty else { return 0 }
    ratios.sort()
    let middle = ratios.count / 2
    return ratios.count % 2 == 1 ? ratios[middle] : (ratios[middle - 1] + ratios[middle]) / 2
  }

  /// A justified block's last line set from its logical start alone (a
  /// paragraph's ragged end): each row whose block no later row is of.
  /// - Horizontal LTR (`!rightToLeft && !vertical`): `.left`
  /// - Horizontal RTL (`rightToLeft && !vertical`): `.right`
  /// - Vertical (`vertical`): `.left` (logical inline start = top in projected
  ///   logical coordinates).
  static func lastLinesStart(
    _ rows: [StructureRow], rightToLeft: Bool = false, vertical: Bool = false
  ) -> [StructureRow] {
    let startAlignment: StructureAlignment = (!vertical && rightToLeft) ? .right : .left
    // Single O(N) reverse pass tracking seen block IDs, avoiding O(N^2) tail scans.
    var seenBlocks: Set<Int32> = []
    var result = rows
    var index = result.count - 1
    while index >= 0 {
      let block = result[index].block
      if block >= 0 {
        let isLast = seenBlocks.insert(block).inserted
        if isLast && result[index].alignment == .justified {
          result[index].alignment = startAlignment
        }
      }
      index -= 1
    }
    return result
  }

  /// Horizontal-LTR shorthand forwarding to ``lastLinesStart(_:rightToLeft:vertical:)``.
  static func lastLinesLeft(_ rows: [StructureRow]) -> [StructureRow] {
    lastLinesStart(rows, rightToLeft: false, vertical: false)
  }

  /// Upper bound on Needleman–Wunsch DP table cells (`(n + 1) * (m + 1)`).
  /// At 2 bits per traceback cell this caps traceback storage at 256 KiB and
  /// bounds CPU/memory safely on wasm32.
  static let maxComparisonCells = 1_048_576

  /// Outcome of aligning two row sequences under the DP cell budget.
  enum Alignment: Equatable {
    case paired([Match])
    case unavailable
  }

  /// Returns `(editionCount + 1) * (scanCount + 1)` when non-negative,
  /// overflow-free, and within `maxCells`; `nil` otherwise.
  static func requiredCells(
    editionCount: Int, scanCount: Int, maxCells: Int = maxComparisonCells
  ) -> Int? {
    guard editionCount >= 0, scanCount >= 0, maxCells > 0 else { return nil }
    let rows = editionCount.addingReportingOverflow(1)
    let cols = scanCount.addingReportingOverflow(1)
    guard !rows.overflow, !cols.overflow else { return nil }
    let cells = rows.partialValue.multipliedReportingOverflow(by: cols.partialValue)
    guard !cells.overflow, cells.partialValue <= maxCells else { return nil }
    return cells.partialValue
  }

  /// Checks preparatory input volume against `maxBudget` before grouping,
  /// sorting, or allocating pairing matrices.
  static func withinPrepBudget(
    editionCount: Int, scanCount: Int, maxBudget: Int = maxComparisonCells
  ) -> Bool {
    guard editionCount >= 0, scanCount >= 0, maxBudget > 0 else { return false }
    let sum = editionCount.addingReportingOverflow(scanCount)
    guard !sum.overflow, sum.partialValue <= maxBudget else { return false }
    return requiredCells(editionCount: editionCount, scanCount: scanCount, maxCells: maxBudget) != nil
  }

  /// The two structures' rows paired in order by dynamic programming
  /// (Needleman–Wunsch): a pair costs twice its baselines' distance
  /// (`seated`), a row left unpaired the body's leading (`leading`)—a row
  /// off by a whole line is no pair of it. Uses rolling 1D cost rows (`O(m)`)
  /// and a 2-bit packed flat traceback table (`(cells + 3) / 4` bytes),
  /// returning `.unavailable` without allocating when dimensions overflow or
  /// exceed `maxCells`. When `edition` carries side-by-side multi-column
  /// partitions (`scanBlock >= 0`) and `scan` has lines confined to column
  /// bands, partitions both sides by column band (matching spanning
  /// headers/footers separately) so lines never cross-pair across column
  /// gutters.
  static func align(
    edition: [StructureRow], scan: [StructureRow], leading: Double,
    maxCells: Int = maxComparisonCells
  ) -> Alignment {
    if let partitioned = alignMultiColumn(
      edition: edition, scan: scan, leading: leading, maxCells: maxCells)
    {
      return partitioned
    }
    return alignSequence(edition: edition, scan: scan, leading: leading, maxCells: maxCells)
  }

  /// Pairs multi-column `edition` (`scanBlock >= 0` side-by-side partitions)
  /// and `scan` independently per column X-band (plus spanning header/footer
  /// rows), returning `nil` to fall back to flat 1D pairing when the layout is
  /// single-column or when `scan` contains only full-width spanning lines.
  private static func alignMultiColumn(
    edition: [StructureRow], scan: [StructureRow], leading: Double, maxCells: Int
  ) -> Alignment? {
    guard !edition.isEmpty, !scan.isEmpty, maxCells > 0 else { return nil }
    var partitionIndices: [Int: [Int]] = [:]
    var unpartitionedEdition: [Int] = []
    for index in edition.indices {
      let key = edition[index].scanBlock
      if key >= 0 {
        partitionIndices[key, default: []].append(index)
      } else {
        unpartitionedEdition.append(index)
      }
    }
    guard partitionIndices.count >= 2 else { return nil }

    struct PartitionBox {
      let key: Int
      let indices: [Int]
      let minLeft: Double
      let maxRight: Double
      let minTop: Double
      let maxBottom: Double
      var width: Double { max(0, maxRight - minLeft) }
      var centerX: Double { (minLeft + maxRight) / 2 }
    }

    let sortedKeys = partitionIndices.keys.sorted()
    var partitions: [PartitionBox] = []
    partitions.reserveCapacity(sortedKeys.count)
    for key in sortedKeys {
      guard let indices = partitionIndices[key], !indices.isEmpty else { continue }
      var minL = Double.infinity
      var maxR = -Double.infinity
      var minT = Double.infinity
      var maxB = -Double.infinity
      for idx in indices {
        let row = edition[idx]
        if row.left < minL { minL = row.left }
        if row.right > maxR { maxR = row.right }
        if row.top < minT { minT = row.top }
        if row.bottom > maxB { maxB = row.bottom }
      }
      partitions.append(
        PartitionBox(
          key: key, indices: indices, minLeft: minL, maxRight: maxR, minTop: minT, maxBottom: maxB))
    }

    // Identify partitions that sit side-by-side (overlapping along the block
    // progression axis and separated along the inline axis).
    var isColumnPartition = [Bool](repeating: false, count: partitions.count)
    for i in 0..<partitions.count {
      let a = partitions[i]
      for j in (i + 1)..<partitions.count {
        let b = partitions[j]
        guard min(a.maxBottom, b.maxBottom) > max(a.minTop, b.minTop) else { continue }
        let minW = min(a.width, b.width)
        guard minW > 0 else { continue }
        let hOverlap = min(a.maxRight, b.maxRight) - max(a.minLeft, b.minLeft)
        if hOverlap <= minW * 0.25 {
          isColumnPartition[i] = true
          isColumnPartition[j] = true
        }
      }
    }

    var columnPartitions: [PartitionBox] = []
    var spanningEditionIndices: [Int] = unpartitionedEdition
    var spanningSpans: [(minTop: Double, maxBottom: Double)] = []
    for (idx, part) in partitions.enumerated() {
      if isColumnPartition[idx] {
        columnPartitions.append(part)
      } else {
        spanningEditionIndices.append(contentsOf: part.indices)
        spanningSpans.append((part.minTop, part.maxBottom))
      }
    }
    guard columnPartitions.count >= 2 else { return nil }

    // Merge vertically stacked column partitions occupying the same horizontal
    // column band (e.g. upper and lower halves separated by a spanning heading).
    struct ColumnBand {
      var minLeft: Double
      var maxRight: Double
      var editionIndices: [Int]
      var scanIndices: [Int] = []
      var verticalSpans: [(minTop: Double, maxBottom: Double)]
      var width: Double { max(0, maxRight - minLeft) }
      var centerX: Double { (minLeft + maxRight) / 2 }
    }

    let sortedColParts = columnPartitions.sorted { $0.centerX < $1.centerX }
    var bands: [ColumnBand] = []
    for part in sortedColParts {
      if let lastIndex = bands.indices.last {
        let existing = bands[lastIndex]
        let minW = min(existing.width, part.width)
        let hOverlap = min(existing.maxRight, part.maxRight) - max(existing.minLeft, part.minLeft)
        if minW > 0 && hOverlap > minW * 0.25 {
          bands[lastIndex].minLeft = min(existing.minLeft, part.minLeft)
          bands[lastIndex].maxRight = max(existing.maxRight, part.maxRight)
          bands[lastIndex].editionIndices.append(contentsOf: part.indices)
          bands[lastIndex].verticalSpans.append((part.minTop, part.maxBottom))
          continue
        }
      }
      bands.append(
        ColumnBand(
          minLeft: part.minLeft, maxRight: part.maxRight,
          editionIndices: part.indices,
          verticalSpans: [(part.minTop, part.maxBottom)]))
    }
    guard bands.count >= 2 else { return nil }

    func verticalDistance(top: Double, bottom: Double, to spans: [(minTop: Double, maxBottom: Double)]) -> Double {
      var best = Double.infinity
      for span in spans {
        let d: Double
        if bottom < span.minTop {
          d = span.minTop - bottom
        } else if top > span.maxBottom {
          d = top - span.maxBottom
        } else {
          return 0
        }
        if d < best { best = d }
      }
      return best
    }

    var allColumnVerticalSpans: [(minTop: Double, maxBottom: Double)] = []
    for band in bands { allColumnVerticalSpans.append(contentsOf: band.verticalSpans) }

    // Partition scan rows into matching column bands or spanning rows.
    var spanningScanIndices: [Int] = []
    var assignedToColumnCount = 0
    for j in scan.indices {
      let row = scan[j]
      let rowWidth = max(0, row.right - row.left)
      let rowCenterX = (row.left + row.right) / 2
      var meaningfulBands = 0
      var bestBand = -1
      var bestOverlap = 0.0
      var bestCenterDist = Double.infinity
      for bIdx in bands.indices {
        let band = bands[bIdx]
        let overlap = max(0.0, min(row.right, band.maxRight) - max(row.left, band.minLeft))
        let threshold = min(rowWidth, band.width) * 0.25
        if overlap > 0 && overlap > threshold {
          meaningfulBands += 1
        }
        let centerDist = abs(rowCenterX - band.centerX)
        if overlap > bestOverlap + 1e-9 || (abs(overlap - bestOverlap) <= 1e-9 && overlap > 0 && centerDist < bestCenterDist) {
          bestOverlap = overlap
          bestBand = bIdx
          bestCenterDist = centerDist
        }
      }
      // 1. Wide scan row spanning across a column gutter belongs to spanning.
      if meaningfulBands >= 2 {
        spanningScanIndices.append(j)
        continue
      }
      let distToColumn = verticalDistance(top: row.top, bottom: row.bottom, to: allColumnVerticalSpans)
      // 2. Scan row vertically outside the column region and closer to a
      //    spanning header/footer/catchword belongs to spanning.
      if distToColumn > 0 && !spanningSpans.isEmpty {
        let distToSpanning = verticalDistance(top: row.top, bottom: row.bottom, to: spanningSpans)
        if distToSpanning < distToColumn {
          spanningScanIndices.append(j)
          continue
        }
      }
      // 3. Narrow gutter-centered header/footer vertically outside columns
      //    belongs to spanning even when missing from edition.
      if bestOverlap <= 0 && distToColumn > 0 {
        spanningScanIndices.append(j)
        continue
      }
      // 4. Match to the column band with the largest horizontal overlap.
      if bestBand >= 0 && bestOverlap > 0 {
        bands[bestBand].scanIndices.append(j)
        assignedToColumnCount += 1
        continue
      }
      // 5. Fallback for a vertically-inside row outside column edges: nearest band.
      var nearestBand = 0
      var nearestDist = Double.infinity
      for bIdx in bands.indices {
        let band = bands[bIdx]
        let d: Double
        if rowCenterX < band.minLeft {
          d = band.minLeft - rowCenterX
        } else if rowCenterX > band.maxRight {
          d = rowCenterX - band.maxRight
        } else {
          d = 0
        }
        if d < nearestDist {
          nearestDist = d
          nearestBand = bIdx
        }
      }
      bands[nearestBand].scanIndices.append(j)
      assignedToColumnCount += 1
    }

    // If no scan row fits within a column band (e.g. a single-column full-width
    // scan against a multi-column edition), fall back to flat pairing.
    guard assignedToColumnCount > 0 else { return nil }

    // Pair spanning bucket and each column band independently under shared cell budget.
    var remainingCells = maxCells
    var combined: [Match] = []
    combined.reserveCapacity(max(edition.count, scan.count))

    func sortEdition(_ indices: [Int]) -> [Int] {
      indices.sorted { a, b in
        let sa = edition[a].seated, sb = edition[b].seated
        if sa != sb { return sa < sb }
        if edition[a].top != edition[b].top { return edition[a].top < edition[b].top }
        return a < b
      }
    }

    func sortScan(_ indices: [Int]) -> [Int] {
      indices.sorted { a, b in
        let sa = scan[a].seated, sb = scan[b].seated
        if sa != sb { return sa < sb }
        if scan[a].top != scan[b].top { return scan[a].top < scan[b].top }
        return a < b
      }
    }

    func pairBucket(editionIndices rawE: [Int], scanIndices rawS: [Int]) -> Bool {
      let eIdx = sortEdition(rawE)
      let sIdx = sortScan(rawS)
      guard !eIdx.isEmpty || !sIdx.isEmpty else { return true }
      guard let needed = requiredCells(editionCount: eIdx.count, scanCount: sIdx.count, maxCells: remainingCells)
      else { return false }
      let subEdition = eIdx.map { edition[$0] }
      let subScan = sIdx.map { scan[$0] }
      guard case .paired(let subMatches) = alignSequence(
        edition: subEdition, scan: subScan, leading: leading, maxCells: remainingCells)
      else { return false }
      remainingCells -= needed
      for match in subMatches {
        switch match {
        case .pair(let ei, let sj, let within):
          combined.append(.pair(edition: eIdx[ei], scan: sIdx[sj], within: within))
        case .extra(let ei):
          combined.append(.extra(edition: eIdx[ei]))
        case .missing(let sj):
          combined.append(.missing(scan: sIdx[sj]))
        }
      }
      return true
    }

    if !pairBucket(editionIndices: spanningEditionIndices, scanIndices: spanningScanIndices) {
      return .unavailable
    }
    for band in bands {
      if !pairBucket(editionIndices: band.editionIndices, scanIndices: band.scanIndices) {
        return .unavailable
      }
    }
    return .paired(combined)
  }

  /// Flat 1D Needleman–Wunsch alignment on a single ordered column/sequence.
  private static func alignSequence(
    edition: [StructureRow], scan: [StructureRow], leading: Double,
    maxCells: Int = maxComparisonCells
  ) -> Alignment {
    let n = edition.count
    let m = scan.count
    guard withinPrepBudget(editionCount: n, scanCount: m, maxBudget: maxCells),
      let totalCells = requiredCells(editionCount: n, scanCount: m, maxCells: maxCells)
    else {
      return .unavailable
    }
    let cols = m + 1
    var prev = [Double](repeating: 0, count: cols)
    var curr = [Double](repeating: 0, count: cols)
    // 2 bits per cell: 0 = pair, 1 = edition row alone, 2 = scan row alone.
    let packedBytes = (totalCells >> 2) + ((totalCells & 3) != 0 ? 1 : 0)
    var moves = [UInt8](repeating: 0, count: packedBytes)
    for i in 0...n {
      let rowOffset = i * cols
      for j in 0...m {
        if i == 0 && j == 0 {
          curr[0] = 0
          continue
        }
        var best: Double
        var move: UInt8
        if i == 0 {
          best = curr[j - 1] + leading
          move = 2
        } else if j == 0 {
          best = prev[0] + leading
          move = 1
        } else {
          let a = edition[i - 1]
          let b = scan[j - 1]
          best = prev[j - 1] + 2 * abs(a.seated - b.seated)
          move = 0
          let extraCost = prev[j] + leading
          if extraCost < best {
            best = extraCost
            move = 1
          }
          let missingCost = curr[j - 1] + leading
          if missingCost < best {
            best = missingCost
            move = 2
          } else if move == 1, missingCost == best {
            // Of two equally good, the lower row last, so the pairing reads
            // top to bottom (gnorium-python `layout_measure.pair_lines`).
            move = edition[i - 1].top >= scan[j - 1].top ? 1 : 2
          }
        }
        curr[j] = best
        if move != 0 {
          let cell = rowOffset + j
          moves[cell >> 2] |= move << ((cell & 3) * 2)
        }
      }
      swap(&prev, &curr)
    }
    var matches: [Match] = []
    matches.reserveCapacity(max(n, m))
    var i = n
    var j = m
    while i > 0 || j > 0 {
      let cell = i * cols + j
      let move = (moves[cell >> 2] >> ((cell & 3) * 2)) & 3
      switch move {
      case 0:
        matches.append(.pair(edition: i - 1, scan: j - 1, within: within(edition[i - 1], scan[j - 1], leading: leading)))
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
    return .paired(matches.reversed())
  }

  /// Convenience wrapper over ``align(edition:scan:leading:maxCells:)`` returning
  /// `nil` when comparison exceeds ``maxComparisonCells``.
  static func pair(edition: [StructureRow], scan: [StructureRow], leading: Double) -> [Match]? {
    switch align(edition: edition, scan: scan, leading: leading) {
    case .paired(let matches): return matches
    case .unavailable: return nil
    }
  }
}
