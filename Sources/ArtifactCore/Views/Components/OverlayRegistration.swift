import EmbeddedSwiftUtilities

/// One zone of the scan's measured layout (`TEIView`'s `data-scan-layout`,
/// the tools' zones, never the model's).
struct ScanZone {
  /// 0 a block, 1 a line, 2 a word.
  let kind: Int
  /// Whether it is of the main text: its block's subtype.
  let main: Bool
  /// A word's id, which its `<w>`'s `@facs` names; "" for the others.
  let id: String
  /// Its four corners, x and y in turn, in the 0–1000 space.
  let points: [Double]
  /// A line's baseline's two ends, the same way; empty where it has none.
  var baseline: [Double] = []
  /// 0-based physical block ordinal assigned as `block` zones appear in
  /// reading order (`-1` before any block zone).
  var block: Int = -1
}

/// A scan layout word zone retaining its exact 4-corner polygon, fast-filter
/// AABB, owning physical block/line indices, and owning line baseline segment
/// (`[x0, y0, x1, y1]` in 0–1000 space, or empty if the line has no baseline).
struct ScanWordZone {
  let id: String
  let block: Int
  let line: Int
  let polygon: [Double]
  let box: [Double]
  let baseline: [Double]
}

#if SERVER
  extension ScanWordZone: Equatable {}
#endif

/// The edge registration lays the scan's text block on across
/// (`OverlayRegistration.laid`).
enum OverlayAnchor: Equatable {
  case left, center, right
}

/// How the reader's overlay lays the scan under the edition (user,
/// 2026-10-14): the page's measured text block (its corners on the scan)
/// onto the rendered main text block, by one homography. The rule is the
/// model's review image's (gnorium-python `layout_measure.laid_on`): a
/// change here is made there too.
enum OverlayRegistration {
  /// Where registration lays the zone (`zone`: its corners, 0–1000 over
  /// an image of `size` pixels) on the rendered main text block's box
  /// (`box`: left, top, right, bottom).
  ///
  /// Where the work's type area is declared (`typeScale` > 0: the box's units
  /// per pixel of the scan, the rendered em over the work's em on the scan,
  /// `data-scan-em`), always at the type's scale: the scan at its own size
  /// from the block's top, centered across it. Only the scan's global
  /// alignment is noise; its typesetting is signal to match (user,
  /// 2026-10-17), so the block's height—the edition's typesetting—never
  /// sets the scale: a title page whose edition sets its display lines
  /// closer than the print shows them closer, its bookplate where the print
  /// has it, never the whole scan shrunk onto the edition's block; a
  /// scanner's stretch across a justified page shows as a difference.
  ///
  /// With no type area declared (0), by the block itself: its height, centered
  /// across it, the scan's own proportions kept (a line's width is the
  /// face's, so a centered block's width is no measure of the scan's); a
  /// block spanning the type area's measure (`spans`: its lines justified to
  /// it) by its width, from its left, its proportions kept too.
  /// Across, by the edge the block is set from (`anchor`, user
  /// 2026-10-27): a left-set block's left edge on the rendered block's
  /// left, a right-set block's right on its right, a centered or justified
  /// one centered. A left-set page's lines start where the print's do,
  /// whatever the edition face's widths: before the fit tunes them, a
  /// face wider than the print's runs its lines past the measure, and the
  /// block centered on that wider edition stood every line's start half
  /// the overrun right (Hamlet Q1, a whole page off by its starts).
  static func laid(
    _ box: [Double], zone: [Double], size: (width: Double, height: Double), spans: Bool, typeScale: Double,
    anchor: OverlayAnchor = .center, axis: InkExtent.WritingAxis = .horizontalLTR
  ) -> [Double] {
    guard box.count == 4, zone.count == 8 else { return box }
    let corners = (0..<8).map { zone[$0] / zoneExtent * ($0 % 2 == 0 ? size.width : size.height) }
    let across = ((corners[2] - corners[0]) * (corners[2] - corners[0]) + (corners[3] - corners[1]) * (corners[3] - corners[1])).squareRoot()
    let down = ((corners[6] - corners[0]) * (corners[6] - corners[0]) + (corners[7] - corners[1]) * (corners[7] - corners[1])).squareRoot()
    guard down > 0 else { return box }
    let typed = typeScale > 0
    // With no type area declared: horizontal spanning blocks scale by width
    // (`across`), vertical spanning blocks scale along column height (`down`),
    // and non-spanning blocks scale along the block-progression extent so the
    // image is never stretched.
    let horizontalSpanning = !typed && !axis.isVertical && spans && across > 0
    let scale: Double
    if typed {
      scale = typeScale
    } else if axis.isVertical {
      if spans {
        scale = (box[3] - box[1]) / down
      } else if across > 0 {
        scale = (box[2] - box[0]) / across
      } else {
        scale = (box[3] - box[1]) / down
      }
    } else {
      scale = horizontalSpanning ? (box[2] - box[0]) / across : (box[3] - box[1]) / down
    }
    let width = across * scale
    let effectiveAnchor: OverlayAnchor
    if axis.isRightToLeftColumns {
      effectiveAnchor = .right
    } else if axis.isVertical {
      effectiveAnchor = .left
    } else if horizontalSpanning {
      effectiveAnchor = axis.isHorizontalRTL ? .right : .left
    } else {
      effectiveAnchor = anchor
    }
    let left: Double
    switch effectiveAnchor {
    case .left: left = box[0]
    case .right: left = box[2] - width
    case .center: left = (box[0] + box[2]) / 2 - width / 2
    }
    let bottom = (typed || horizontalSpanning || (axis.isVertical && !spans)) ? box[1] + down * scale : box[3]
    return [left, box[1], left + width, bottom]
  }

  /// How far down the page the scan is laid after the text block's
  /// registration (user, 2026-10-28): the median distance from the scan's
  /// paired baselines (`StructureRow.seated`) to the edition's, positive
  /// where the edition's stand lower; 0 under three pairs (too few to say
  /// where the page's lines are). gnorium-python
  /// `layout_measure.baseline_shift`.
  static func baselineShift(_ matches: [StructurePairing.Match], edition: [StructureRow], scan: [StructureRow]) -> Double {
    var distances: [Double] = []
    for match in matches {
      if case .pair(let e, let s, _) = match { distances.append(edition[e].seated - scan[s].seated) }
    }
    guard distances.count >= 3 else { return 0 }
    distances.sort()
    let middle = distances.count / 2
    return distances.count % 2 == 1 ? distances[middle] : (distances[middle - 1] + distances[middle]) / 2
  }

  /// What a pairing costs as `StructurePairing.pair` weighs it: twice each
  /// pair's baselines' distance, a leading for each row left alone.
  /// gnorium-python `layout_measure.pairing_cost`.
  static func pairingCost(_ matches: [StructurePairing.Match], edition: [StructureRow], scan: [StructureRow], leading: Double)
    -> Double
  {
    var cost = 0.0
    for match in matches {
      if case .pair(let e, let s, _) = match {
        cost += 2 * abs(edition[e].seated - scan[s].seated)
      } else {
        cost += leading
      }
    }
    return cost
  }

  /// How many of a pairing's pairs stand where their print lines do, by
  /// what neither side's place across sets: their baselines (`seated`)
  /// within a quarter of the `leading` and the edition's row set at its
  /// print line's size (`StructurePairing.sized`, by the pairing's own
  /// `widthRatio`). gnorium-python `layout_measure.agreeing`.
  static func agreeing(_ matches: [StructurePairing.Match], edition: [StructureRow], scan: [StructureRow], leading: Double)
    -> Int
  {
    let ratio = StructurePairing.widthRatio(matches, edition: edition, scan: scan)
    var count = 0
    for match in matches {
      guard case .pair(let e, let s, _) = match else { continue }
      if abs(edition[e].seated - scan[s].seated) <= leading / 4 && StructurePairing.sized(edition[e], scan[s], ratio: ratio) {
        count += 1
      }
    }
    return count
  }

  /// How many times a place is settled at its own pairs' median
  /// (`registrationDown`; gnorium-python `layout_measure.SETTLINGS`).
  static let settlings = 8

  /// How far down the scan's rows are laid on the edition's and the main
  /// text's matches there (user, 2026-10-28). The median of one pairing on
  /// the text block's registration (`baselineShift`) is not enough: where
  /// the edition stands half a leading off the scan, part of its rows pair
  /// with their neighbors, and that median locks every row one off (Hamlet
  /// Q1 p. 4: 31 rows each paired with the next). So each place one leading
  /// either side of that median is paired too, each settled at its own
  /// pairs' median (again until it moves them no more), and the scan is laid where the most of its rows agree
  /// with their partners (`agreeing`: baselines and widths), the least cost
  /// (`pairingCost`) of those; not moved under three pairs. Baselines alone
  /// cannot tell a row off from the right one: on a page whose lines all
  /// stand a leading apart, every row paired with its neighbor sits on its
  /// baseline as well (Hamlet Q1 p. 37 and p. 58: laid a row low, each
  /// line's start and end its neighbor's). gnorium-python
  /// `layout_measure.registration_down`.
  static func registrationDown(
    edition: [StructureRow], scan: [StructureRow], leading: Double,
    maxCells: Int = StructurePairing.maxComparisonCells
  ) -> (down: Double, matches: [StructurePairing.Match])? {
    func lowered(_ by: Double) -> [StructureRow] {
      scan.map { row in
        var moved = row
        moved.top += by
        moved.bottom += by
        moved.baseline = row.baseline.map { $0 + by }
        return moved
      }
    }
    guard case .paired(let matches) = StructurePairing.align(
      edition: edition, scan: scan, leading: leading, maxCells: maxCells)
    else { return nil }
    var paired = 0
    for match in matches { if case .pair = match { paired += 1 } }
    guard paired >= 3 else { return (0, matches) }
    let first = baselineShift(matches, edition: edition, scan: scan)
    var best: (agree: Int, cost: Double, down: Double, matches: [StructurePairing.Match])?
    for start in [first, first - leading, first + leading] {
      // Settled at its own pairs' median until it moves them no more
      // (gnorium-python `layout_measure._settled`): one pairing reached from
      // two starts is one place.
      var down = start
      var laid = lowered(down)
      guard case .paired(var found) = StructurePairing.align(
        edition: edition, scan: laid, leading: leading, maxCells: maxCells)
      else { return nil }
      for _ in 0..<settlings {
        let shift = baselineShift(found, edition: edition, scan: laid)
        if abs(shift) < 1e-9 { break }
        down += shift
        laid = lowered(down)
        guard case .paired(let nextFound) = StructurePairing.align(
          edition: edition, scan: laid, leading: leading, maxCells: maxCells)
        else { return nil }
        found = nextFound
      }
      let agree = agreeing(found, edition: edition, scan: laid, leading: leading)
      let cost = pairingCost(found, edition: edition, scan: laid, leading: leading)
      if best.map({ agree > $0.agree || (agree == $0.agree && cost < $0.cost - 1e-9) }) ?? true {
        best = (agree, cost, down, found)
      }
    }
    return best.map { ($0.down, $0.matches) } ?? (0, matches)
  }

  /// How far across the page the scan is laid after the text block's
  /// registration (user, 2026-10-28): the median distance from the scan's
  /// paired lines to the edition's by the edges each edition line is set
  /// by (`StructureAlignment`: a left-set line's start, a right-set one's
  /// end, a centered one's middle, a justified one's both, halved), positive
  /// where the edition's stand right; 0 under three such pairs.
  /// gnorium-python `layout_measure.edge_shift`.
  static func edgeShift(_ matches: [StructurePairing.Match], edition: [StructureRow], scan: [StructureRow]) -> Double {
    var distances: [Double] = []
    for match in matches {
      guard case .pair(let e, let s, _) = match else { continue }
      let a = edition[e]
      let b = scan[s]
      switch a.alignment {
      case .left: distances.append(a.left - b.left)
      case .right: distances.append(a.right - b.right)
      case .center: distances.append((a.left + a.right) / 2 - (b.left + b.right) / 2)
      case .justified: distances.append((a.left - b.left + a.right - b.right) / 2)
      case .none: break
      }
    }
    guard distances.count >= 3 else { return 0 }
    distances.sort()
    let middle = distances.count / 2
    return distances.count % 2 == 1 ? distances[middle] : (distances[middle - 1] + distances[middle]) / 2
  }

  /// The edge a block's lines are mostly set from: left or right where more
  /// than half of them are set so (`StructureAlignment`), else its center (a
  /// centered block, a justified one, a mix).
  static func anchor(_ alignments: [StructureAlignment]) -> OverlayAnchor {
    let left = alignments.filter { $0 == .left }.count
    let right = alignments.filter { $0 == .right }.count
    if left * 2 > alignments.count { return .left }
    if right * 2 > alignments.count { return .right }
    return .center
  }

  /// The space a zone's corners are in, over the whole image.
  static let zoneExtent = 1000.0

  /// The page's scan layout (`data-scan-layout`, `TEIView.scanLayoutData`):
  /// its zones in reading order, a line's main-ness its block's. A zone is
  /// its type, its block's subtype, its word's id and its four corners
  /// (11 fields), and a line's baseline's two ends after them where it has
  /// one (15): a page saved before baselines were kept reads as one with
  /// none.
  static func scanLayout(_ text: String) -> [ScanZone] {
    guard !stringIsEmpty(text) else { return [] }
    var zones: [ScanZone] = []
    var main = true
    var block = -1
    for entry in stringSplit(text, separator: ";") {
      let parts = stringSplit(entry, separator: " ")
      guard parts.count == 11 || parts.count == 15 else { continue }
      var points: [Double] = []
      for index in 3..<parts.count {
        guard let value = parseDouble(parts[index]), value.isFinite else { break }
        points.append(value)
      }
      guard points.count == parts.count - 3 else { continue }
      let baseline = points.count == 12 ? Array(points[8..<12]) : []
      points = Array(points[0..<8])
      let kind = stringEquals(parts[0], "block") ? 0 : stringEquals(parts[0], "line") ? 1 : 2
      if kind == 0 {
        main = !stringEquals(parts[1], "marginalia")
        block += 1
      }
      zones.append(
        ScanZone(
          kind: kind, main: main, id: stringEquals(parts[2], "-") ? "" : parts[2], points: points,
          baseline: baseline, block: block))
    }
    return zones
  }

  /// Axis-aligned bounding box `[minX, minY, maxX, maxY]` for a flat polygon
  /// `[x0, y0, x1, y1, ...]` with at least 3 finite vertices; `nil` otherwise.
  static func polygonBox(_ polygon: [Double]) -> [Double]? {
    guard polygon.count >= 6, polygon.count % 2 == 0 else { return nil }
    var minX = Double.infinity
    var minY = Double.infinity
    var maxX = -Double.infinity
    var maxY = -Double.infinity
    var i = 0
    while i < polygon.count {
      let x = polygon[i]
      let y = polygon[i + 1]
      guard x.isFinite, y.isFinite else { return nil }
      if x < minX { minX = x }
      if x > maxX { maxX = x }
      if y < minY { minY = y }
      if y > maxY { maxY = y }
      i += 2
    }
    guard minX.isFinite, maxX.isFinite, minY.isFinite, maxY.isFinite, maxX >= minX, maxY >= minY else {
      return nil
    }
    return [minX, minY, maxX, maxY]
  }

  /// Parses the authoritative server-serialized word geometry collection
  /// (`data-word-geometry`, `TEIView.wordGeometryData`): each `;`-separated
  /// entry carries `<id> <block> <line> <x0> <y0> <x1> <y1> <x2> <y2> <x3> <y3>`
  /// (11 fields), optionally followed by its owning line baseline's two ends
  /// `<bx0> <by0> <bx1> <by1>` (15 fields), in 0–1000 surface space.
  static func wordGeometry(_ text: String) -> [ScanWordZone] {
    guard !stringIsEmpty(text) else { return [] }
    var out: [ScanWordZone] = []
    for entry in stringSplit(text, separator: ";") {
      let parts = stringSplit(entry, separator: " ")
      guard parts.count == 11 || parts.count == 15 else { continue }
      let id = parts[0]
      guard !stringIsEmpty(id),
        let block = parseInt(parts[1]),
        let line = parseInt(parts[2])
      else { continue }
      var coords: [Double] = []
      coords.reserveCapacity(parts.count - 3)
      var index = 3
      while index < parts.count {
        guard let value = parseDouble(parts[index]), value.isFinite else { break }
        coords.append(value)
        index += 1
      }
      guard coords.count == parts.count - 3 else { continue }
      let polygon = Array(coords[0..<8])
      let baseline = coords.count == 12 ? Array(coords[8..<12]) : []
      guard let box = polygonBox(polygon) else { continue }
      out.append(
        ScanWordZone(
          id: id, block: block, line: line, polygon: polygon, box: box, baseline: baseline))
    }
    return out
  }

  /// The scan layout's word zones retaining exact 4-corner polygons, AABBs,
  /// owning physical block/line indices, and owning line baseline segments.
  static func wordPolygons(_ zones: [ScanZone]) -> [ScanWordZone] {
    var out: [ScanWordZone] = []
    var line = -1
    var currentBaseline: [Double] = []
    var currentBlock = -1
    for zone in zones {
      if zone.kind == 0 {
        currentBlock = zone.block
        currentBaseline = []
        continue
      }
      if zone.kind == 1 {
        line += 1
        currentBaseline = zone.baseline.count == 4 ? zone.baseline : []
        if zone.block >= 0 { currentBlock = zone.block }
        continue
      }
      guard zone.kind == 2, !stringIsEmpty(zone.id), zone.points.count == 8,
        let box = polygonBox(zone.points)
      else { continue }
      let block = zone.block >= 0 ? zone.block : currentBlock
      out.append(
        ScanWordZone(
          id: zone.id, block: block, line: line, polygon: zone.points, box: box,
          baseline: currentBaseline))
    }
    return out
  }

  /// The scan layout's word zones, each with the line it is on (the line
  /// zone before it in reading order, by its place among the lines; -1
  /// before any) and its box (left, top, right, bottom, 0–1000): what a
  /// word's `@facs` names (`wordBoxes`).
  static func wordZones(_ zones: [ScanZone]) -> [(id: String, line: Int, box: [Double])] {
    var out: [(id: String, line: Int, box: [Double])] = []
    var line = -1
    for zone in zones {
      if zone.kind == 1 { line += 1 }
      guard zone.kind == 2, !stringIsEmpty(zone.id), zone.points.count == 8 else { continue }
      let p = zone.points
      out.append(
        (zone.id, line,
         [min(p[0], p[2], p[4], p[6]), min(p[1], p[3], p[5], p[7]), max(p[0], p[2], p[4], p[6]), max(p[1], p[3], p[5], p[7])]))
    }
    return out
  }

  /// A word's boxes on the scan, as its `<w>`'s `@facs` names its zones
  /// (`ids`; the model's grouping is the authority, never a merging of
  /// ours): one box a scan line its zones are on when their heights match,
  /// their union (bounding box), in reading order. A word the print
  /// letter-spaces ("O F", a zone a letter) is one box, never its letters
  /// apart (user, 2026-10-18); a word broken over lines one a line; and a
  /// multi-line dropped initial paired with its single-line continuation
  /// (Hamlet Q1 p. 3's "STand") keeps both boxes apart so the highlight
  /// forms an L/Γ shape rather than swallowing the line below ("Tis I.").
  /// A zone the layout does not hold is left out.
  /// Embedded-Swift-safe open-chained hash table over UTF-8 bytes so overlay
  /// lookups stay O(1) without pulling in `_swift_stdlib_getNormData`.
  struct StringIndexTable: Sendable {
    private var buckets: [[(key: String, value: Int)]]
    private let mask: Int

    init(capacity: Int) {
      var size = 64
      while size < capacity * 2 && size < 16_384 { size *= 2 }
      buckets = Array(repeating: [], count: size)
      mask = size - 1
    }

    private func slot(_ key: String) -> Int {
      var hash: UInt64 = 14_695_981_039_346_656_037
      for byte in key.utf8 {
        hash ^= UInt64(byte)
        hash = hash &* 1_099_511_628_211
      }
      return Int(hash & UInt64(mask))
    }

    mutating func insert(_ key: String, value: Int) {
      let bucket = slot(key)
      for entry in buckets[bucket] where stringEquals(entry.key, key) { return }
      buckets[bucket].append((key, value))
    }

    func value(for key: String) -> Int? {
      let bucket = slot(key)
      for entry in buckets[bucket] where stringEquals(entry.key, key) { return entry.value }
      return nil
    }
  }

  static func wordBoxes(
    _ ids: [String], in zones: [(id: String, line: Int, box: [Double])], index: StringIndexTable? = nil
  ) -> [[Double]] {
    let table: StringIndexTable
    if let index {
      table = index
    } else {
      var built = StringIndexTable(capacity: zones.count)
      for i in zones.indices { built.insert(zones[i].id, value: i) }
      table = built
    }
    var lines: [Int] = []
    var boxes: [[Double]] = []
    for id in ids {
      guard let zoneIndex = table.value(for: id) else { continue }
      let zone = zones[zoneIndex]
      if let lineIndex = lines.indices.first(where: { i in
        lines[i] == zone.line && compatibleCrossAxis(boxes[i], zone.box, vertical: false)
      }) {
        let box = boxes[lineIndex]
        boxes[lineIndex] = [
          min(box[0], zone.box[0]), min(box[1], zone.box[1]), max(box[2], zone.box[2]), max(box[3], zone.box[3]),
        ]
      } else {
        lines.append(zone.line)
        boxes.append(zone.box)
      }
    }
    return boxes
  }

  /// The work's em on the page's scan (`data-scan-em`,
  /// `TEIView.scanEmData`) in the scan's pixels, its image `width` pixels
  /// wide; 0 where it is not given.
  static func scanEm(_ text: String, width: Double) -> Double {
    guard !stringIsEmpty(text), let fraction = parseDouble(text), fraction > 0, width > 0 else { return 0 }
    return fraction / zoneExtent * width
  }

  // MARK: - Snapshot/generation cache key

  /// Deterministic snapshot- and generation-pinned cache key for `WordLinks`,
  /// `Structure`, `OverlayTarget`, and `registrationShift`.
  static func cacheKey(serviceID: String, layer: String, snapshot: String, paneGen: String) -> String {
    stringJoin([serviceID, layer, snapshot, paneGen], separator: "\u{1F}")
  }

  // MARK: - Polygon hit testing & multi-polygon element resolution

  /// A word's grouped visual fragment on the scan, retaining physical block,
  /// scan line, baseline, union box (for highlight bands), exact constituent
  /// polygons (for hit testing), and constituent zone indices (for closed-space
  /// multi-word hover).
  struct WordFragment {
    /// 0-based distinct-line fragment index matching split `.tei-word` DOM parts.
    let fragmentIndex: Int
    let block: Int
    let line: Int
    /// Visual bounding box `[minX, minY, maxX, maxY]` in 0–1000 space.
    var box: [Double]
    let baseline: [Double]
    /// Constituent scan word polygons (each 8 doubles) and their index in `zones`.
    var polygons: [(zoneIndex: Int, polygon: [Double], box: [Double])]

    var bandClip: String? {
      // Letter-spaced words intentionally keep a continuous band.
      guard polygons.count == 1 else { return nil }
      return OverlayRegistration.bandClip(polygons[0].polygon, box: box)
    }
  }

  /// Groups a word's scan zone IDs into visual fragments (matching `wordBoxes`'s
  /// height-compatible same-line grouping) while retaining each constituent
  /// zone's exact polygon, physical block, scan line, baseline, and 0-based
  /// distinct-line `fragmentIndex` for split-word fragment navigation.
  static func wordFragments(
    _ ids: [String], in zones: [ScanWordZone], index: StringIndexTable? = nil, vertical: Bool = false
  ) -> [WordFragment] {
    let table: StringIndexTable
    if let index {
      table = index
    } else {
      var built = StringIndexTable(capacity: zones.count)
      for i in zones.indices { built.insert(zones[i].id, value: i) }
      table = built
    }
    var fragments: [WordFragment] = []
    var seenLines: [Int] = []
    for id in ids {
      guard let zoneIndex = table.value(for: id) else { continue }
      let zone = zones[zoneIndex]
      let lineOrdinal: Int
      if let existingLine = seenLines.firstIndex(of: zone.line) {
        lineOrdinal = existingLine
      } else {
        lineOrdinal = seenLines.count
        seenLines.append(zone.line)
      }
      if let fragIndex = fragments.indices.first(where: { i in
        fragments[i].line == zone.line && fragments[i].block == zone.block
          && compatibleCrossAxis(fragments[i].box, zone.box, vertical: vertical)
      }) {
        let box = fragments[fragIndex].box
        fragments[fragIndex].box = [
          min(box[0], zone.box[0]), min(box[1], zone.box[1]),
          max(box[2], zone.box[2]), max(box[3], zone.box[3]),
        ]
        fragments[fragIndex].polygons.append((zoneIndex, zone.polygon, zone.box))
      } else {
        fragments.append(
          WordFragment(
            fragmentIndex: lineOrdinal,
            block: zone.block,
            line: zone.line,
            box: zone.box,
            baseline: zone.baseline,
            polygons: [(zoneIndex, zone.polygon, zone.box)]))
      }
    }
    return fragments
  }

  /// Candidate polygon for `resolveWordHit`.
  struct WordHitCandidate {
    let wordIndex: Int
    let fragmentIndex: Int
    let zoneIndex: Int
    let polygon: [Double]
    let box: [Double]
    let lineIndex: Int
    let baseline: [Double]

    init(
      wordIndex: Int, fragmentIndex: Int, zoneIndex: Int = -1, polygon: [Double],
      box: [Double], lineIndex: Int, baseline: [Double]
    ) {
      self.wordIndex = wordIndex
      self.fragmentIndex = fragmentIndex
      self.zoneIndex = zoneIndex
      self.polygon = polygon
      self.box = box
      self.lineIndex = lineIndex
      self.baseline = baseline
    }
  }

  /// Winning word hit returned by `resolveWordHit`.
  struct WordHit: Equatable {
    let wordIndex: Int
    let fragmentIndex: Int
    let zoneIndex: Int
  }

  /// Multi-polygon element zone parsed from `data-element-zones`.
  struct ParsedElementZone: Equatable {
    let elementIndex: Int
    let polygons: [[Double]]
    let boxes: [[Double]]
  }

  /// Winning element hit returned by `resolveElementHit`.
  struct ElementHit: Equatable {
    let elementIndex: Int
    let polygonIndex: Int
  }

  /// Pure 2D point-in-polygon test using ray casting with an on-edge/on-vertex
  /// inclusion epsilon of `1e-6`. Returns `false` for non-finite inputs or
  /// polygons with fewer than 3 vertices.
  static func pointInPolygon(x: Double, y: Double, polygon: [Double]) -> Bool {
    guard x.isFinite, y.isFinite, polygon.count >= 6, polygon.count % 2 == 0 else { return false }
    // Check the entire polygon before returning a hit on its first edge.
    let area = polygonArea(polygon)
    guard area.isFinite, area > 0 else { return false }
    let n = polygon.count / 2
    let eps = 1e-6
    let epsSq = eps * eps
    var inside = false
    var j = n - 1
    for i in 0..<n {
      let xi = polygon[2 * i]
      let yi = polygon[2 * i + 1]
      let xj = polygon[2 * j]
      let yj = polygon[2 * j + 1]
      guard xi.isFinite, yi.isFinite, xj.isFinite, yj.isFinite else { return false }
      let dx = xi - xj
      let dy = yi - yj
      let lenSq = dx * dx + dy * dy
      if lenSq <= 1e-24 {
        let vx = x - xj
        let vy = y - yj
        if vx * vx + vy * vy <= epsSq { return true }
      } else {
        let t = max(0.0, min(1.0, ((x - xj) * dx + (y - yj) * dy) / lenSq))
        let px = xj + t * dx
        let py = yj + t * dy
        let rx = x - px
        let ry = y - py
        if rx * rx + ry * ry <= epsSq { return true }
      }
      if (yi > y) != (yj > y) {
        let intersectX = xj + (y - yj) * (xi - xj) / (yi - yj)
        if x < intersectX { inside = !inside }
      }
      j = i
    }
    return inside
  }

  /// Area of a simple polygon via the shoelace formula; `Double.infinity` if
  /// malformed or non-finite.
  static func polygonArea(_ polygon: [Double]) -> Double {
    guard polygon.count >= 6, polygon.count % 2 == 0 else { return Double.infinity }
    let n = polygon.count / 2
    var sum = 0.0
    var j = n - 1
    for i in 0..<n {
      let xi = polygon[2 * i]
      let yi = polygon[2 * i + 1]
      let xj = polygon[2 * j]
      let yj = polygon[2 * j + 1]
      guard xi.isFinite, yi.isFinite, xj.isFinite, yj.isFinite else { return Double.infinity }
      sum += (xj - polygon[0]) * (yi - polygon[1]) - (xi - polygon[0]) * (yj - polygon[1])
      j = i
    }
    return abs(sum) / 2.0
  }

  /// Distance from `(x, y)` to a line's baseline segment `[x0, y0, x1, y1]`,
  /// falling back to the center of `fallbackBox` when no valid baseline exists.
  static func distanceToBaseline(x: Double, y: Double, baseline: [Double], fallbackBox: [Double]) -> Double {
    guard x.isFinite, y.isFinite else { return Double.infinity }
    if baseline.count == 4 {
      let x0 = baseline[0]
      let y0 = baseline[1]
      let x1 = baseline[2]
      let y1 = baseline[3]
      if x0.isFinite && y0.isFinite && x1.isFinite && y1.isFinite {
        let dx = x1 - x0
        let dy = y1 - y0
        let lenSq = dx * dx + dy * dy
        if lenSq > 1e-12 {
          let t = max(0.0, min(1.0, ((x - x0) * dx + (y - y0) * dy) / lenSq))
          let px = x0 + t * dx
          let py = y0 + t * dy
          return ((x - px) * (x - px) + (y - py) * (y - py)).squareRoot()
        }
        return ((x - x0) * (x - x0) + (y - y0) * (y - y0)).squareRoot()
      }
    }
    if fallbackBox.count == 4,
      fallbackBox[0].isFinite, fallbackBox[1].isFinite, fallbackBox[2].isFinite, fallbackBox[3].isFinite
    {
      let cx = (fallbackBox[0] + fallbackBox[2]) / 2
      let cy = (fallbackBox[1] + fallbackBox[3]) / 2
      return ((x - cx) * (x - cx) + (y - cy) * (y - cy)).squareRoot()
    }
    return Double.infinity
  }

  /// Shared deterministic word hit resolver used identically by scan click,
  /// scan hover, overlay hover, and compare-overlay hover:
  /// 1. Fast AABB pre-filter (`box`).
  /// 2. Strict `pointInPolygon` check against exact `polygon`.
  /// 3. Deterministic tie-break among containing polygons:
  ///    (a) smallest distance to owning line's baseline,
  ///    (b) smallest polygon area,
  ///    (c) reading order `(wordIndex, fragmentIndex)`.
  static func resolveWordHit(
    point: (x: Double, y: Double),
    candidates: [WordHitCandidate]
  ) -> WordHit? {
    guard point.x.isFinite, point.y.isFinite else { return nil }
    var best: (hit: WordHit, dist: Double, area: Double)?
    for c in candidates {
      guard c.box.count == 4,
        point.x >= c.box[0] - 1e-6, point.x <= c.box[2] + 1e-6,
        point.y >= c.box[1] - 1e-6, point.y <= c.box[3] + 1e-6
      else { continue }
      guard pointInPolygon(x: point.x, y: point.y, polygon: c.polygon) else { continue }
      let dist = distanceToBaseline(x: point.x, y: point.y, baseline: c.baseline, fallbackBox: c.box)
      let area = polygonArea(c.polygon)
      let hit = WordHit(wordIndex: c.wordIndex, fragmentIndex: c.fragmentIndex, zoneIndex: c.zoneIndex)
      if let current = best {
        let better: Bool
        if abs(dist - current.dist) > 1e-9 {
          better = dist < current.dist
        } else if abs(area - current.area) > 1e-9 {
          better = area < current.area
        } else if hit.wordIndex != current.hit.wordIndex {
          better = hit.wordIndex < current.hit.wordIndex
        } else {
          better = hit.fragmentIndex < current.hit.fragmentIndex
        }
        if better { best = (hit, dist, area) }
      } else {
        best = (hit, dist, area)
      }
    }
    return best?.hit
  }

  /// Parses multi-polygon `data-element-zones`
  /// (`<index>:<x0>,<y0> <x1>,<y1> ...|<x0>,<y0> ...;...`) into independent
  /// per-fragment polygons and AABBs in 0–1000 space. Never unions
  /// disjoint zones into one bounding rectangle.
  static func parseElementZones(_ text: String) -> [ParsedElementZone] {
    guard !stringIsEmpty(text) else { return [] }
    var result: [ParsedElementZone] = []
    for entry in stringSplit(text, separator: ";") {
      let headAndRest = stringSplit(entry, separator: ":")
      guard headAndRest.count == 2, let elementIndex = parseInt(headAndRest[0]) else { continue }
      var polygons: [[Double]] = []
      var boxes: [[Double]] = []
      for rawPolygon in stringSplit(headAndRest[1], separator: "|") {
        var vertices: [Double] = []
        var valid = true
        for rawVertex in stringSplit(rawPolygon, separator: " ") {
          guard !stringIsEmpty(rawVertex) else { continue }
          let pair = stringSplit(rawVertex, separator: ",")
          guard pair.count == 2,
            let x = parseDouble(pair[0]), let y = parseDouble(pair[1]),
            x.isFinite, y.isFinite
          else {
            valid = false
            break
          }
          vertices.append(x)
          vertices.append(y)
        }
        guard valid, vertices.count >= 6, let box = polygonBox(vertices) else { continue }
        polygons.append(vertices)
        boxes.append(box)
      }
      if !polygons.isEmpty {
        result.append(ParsedElementZone(elementIndex: elementIndex, polygons: polygons, boxes: boxes))
      }
    }
    return result
  }

  /// Clip a band's paint to its hit polygon in box-relative percentages.
  static func bandClip(_ polygon: [Double], box: [Double]) -> String? {
    guard box.count == 4, polygon.count >= 6, polygon.count % 2 == 0 else { return nil }
    let width = box[2] - box[0], height = box[3] - box[1]
    guard width > 0, height > 0 else { return nil }
    var vertices: [String] = []
    for i in 0..<(polygon.count / 2) {
      let x = (polygon[2 * i] - box[0]) / width * 100
      let y = (polygon[2 * i + 1] - box[1]) / height * 100
      guard x.isFinite, y.isFinite else { return nil }
      vertices.append(stringJoin([doubleToString(x), "% ", doubleToString(y), "%"], separator: ""))
    }
    return stringJoin(["polygon(", stringJoin(vertices, separator: ", "), ")"], separator: "")
  }

  /// Resolves an element hit by testing each fragment polygon independently
  /// (AABB pre-filter + strict `pointInPolygon`), never unioning disjoint zones.
  /// Ties break by smallest fragment polygon area, then `elementIndex`,
  /// then `polygonIndex`.
  static func resolveElementHit(
    point: (x: Double, y: Double),
    elements: [ParsedElementZone],
    acceptsPaint: (_ index: Int, _ xFraction: Double, _ yFraction: Double) -> Bool = { _, _, _ in true }
  ) -> ElementHit? {
    guard point.x.isFinite, point.y.isFinite else { return nil }
    var best: (hit: ElementHit, area: Double)?
    for element in elements {
      let count = min(element.polygons.count, element.boxes.count)
      for polyIndex in 0..<count {
        let box = element.boxes[polyIndex]
        guard box.count == 4,
          point.x >= box[0] - 1e-6, point.x <= box[2] + 1e-6,
          point.y >= box[1] - 1e-6, point.y <= box[3] + 1e-6
        else { continue }
        let polygon = element.polygons[polyIndex]
        guard box[2] > box[0], box[3] > box[1],
          pointInPolygon(x: point.x, y: point.y, polygon: polygon),
          acceptsPaint(element.elementIndex,
            (point.x - box[0]) / (box[2] - box[0]), (point.y - box[1]) / (box[3] - box[1]))
        else { continue }
        let area = polygonArea(polygon)
        let hit = ElementHit(elementIndex: element.elementIndex, polygonIndex: polyIndex)
        if let current = best {
          let better: Bool
          if abs(area - current.area) > 1e-9 {
            better = area < current.area
          } else if hit.elementIndex != current.hit.elementIndex {
            better = hit.elementIndex < current.hit.elementIndex
          } else {
            better = hit.polygonIndex < current.hit.polygonIndex
          }
          if better { best = (hit, area) }
        } else {
          best = (hit, area)
        }
      }
    }
    return best?.hit
  }

  // MARK: - Projective pane-sync & overlay-exit homography

  /// Bidirectional projective transform between the rendered text layer's
  /// unzoomed coordinates and the photographed scan's pixel coordinates,
  /// built from the 4 corners of the rendered text block and the 4 photographed
  /// corners of the scan's text block zone.
  struct SyncTransform {
    let textToScan: Homography
    let scanToText: Homography

    init?(textBlock: [Double], scanZone: [Double], scanSize: (width: Double, height: Double)) {
      guard textBlock.count == 4, scanZone.count >= 8,
        textBlock[0].isFinite, textBlock[1].isFinite, textBlock[2].isFinite, textBlock[3].isFinite,
        textBlock[2] > textBlock[0], textBlock[3] > textBlock[1],
        scanSize.width.isFinite, scanSize.height.isFinite, scanSize.width > 0, scanSize.height > 0
      else { return nil }
      var scanCorners: [Double] = []
      scanCorners.reserveCapacity(8)
      for i in 0..<8 {
        let v = scanZone[i]
        guard v.isFinite else { return nil }
        scanCorners.append(v / OverlayRegistration.zoneExtent * (i % 2 == 0 ? scanSize.width : scanSize.height))
      }
      let textCorners = [
        textBlock[0], textBlock[1],
        textBlock[2], textBlock[1],
        textBlock[2], textBlock[3],
        textBlock[0], textBlock[3],
      ]
      guard
        let forward = Homography(
          from: textCorners,
          to: scanCorners,
          domain: (minX: textBlock[0], minY: textBlock[1], maxX: textBlock[2], maxY: textBlock[3])),
        let inverse = Homography(
          from: scanCorners,
          to: textCorners,
          domain: (minX: 0, minY: 0, maxX: scanSize.width, maxY: scanSize.height))
      else { return nil }
      self.textToScan = forward
      self.scanToText = inverse
    }

    private static func map(_ h: Homography, x: Double, y: Double) -> (x: Double, y: Double)? {
      h.tryApply(x: x, y: y)
    }

    /// Analytical horizontal Jacobian norm `||∂(textToScan)/∂x||` at unzoomed
    /// text point `(tx, ty)`: local scan pixels per text-layer pixel along the
    /// horizontal text axis.
    func localScanPerTextScale(atTextX tx: Double, y ty: Double) -> Double? {
      guard let mapped = Self.map(textToScan, x: tx, y: ty) else { return nil }
      let v = textToScan.values
      let w = v[6] * tx + v[7] * ty + v[8]
      let dXdx = (v[0] - v[6] * mapped.x) / w
      let dYdx = (v[3] - v[6] * mapped.y) / w
      let scale = (dXdx * dXdx + dYdx * dYdx).squareRoot()
      guard scale.isFinite, scale > 1e-6 else { return nil }
      return scale
    }

    /// Maps unzoomed text-layer `(tx, ty)` into photographed scan pixels plus
    /// local `scanPixels / textPixel` stretch at that anchor.
    func mapTextToScan(x tx: Double, y ty: Double) -> (x: Double, y: Double, scale: Double)? {
      guard let pt = Self.map(textToScan, x: tx, y: ty),
        let scale = localScanPerTextScale(atTextX: tx, y: ty)
      else { return nil }
      return (pt.x, pt.y, scale)
    }

    /// Maps photographed scan pixels `(sx, sy)` into unzoomed text-layer
    /// coordinates plus the exact matching local `scanPixels / textPixel`
    /// stretch at the mapped text anchor (exact inverse of `mapTextToScan`).
    func mapScanToText(x sx: Double, y sy: Double) -> (x: Double, y: Double, scale: Double)? {
      guard let pt = Self.map(scanToText, x: sx, y: sy),
        let scale = localScanPerTextScale(atTextX: pt.x, y: pt.y)
      else { return nil }
      return (pt.x, pt.y, scale)
    }
  }

  // MARK: - Logical-axis projection, vertical scan rows & partitioned highlight bands

  /// A row of the scan's structure laid in the shown layer's own pixels: its
  /// box, its lines' laid corners, its sorted word boxes, and optionally its
  /// transformed baseline endpoints `[x0, y0, x1, y1]` retained until its
  /// owning group's writing axis is known.
  struct ScanRow {
    var box: StructureRow
    var lines: [[Double]]
    var words: [StructureRow] = []
    var baselineEndpoints: [Double] = []
  }

  /// Projects transformed baseline endpoints `[x0, y0, x1, y1]` onto the scalar
  /// block coordinate for `axis`: mean X for vertical axes, mean Y for
  /// horizontal axes; `nil` unless four finite coordinates are present.
  static func projectBaseline(_ endpoints: [Double], axis: InkExtent.WritingAxis) -> Double? {
    guard endpoints.count == 4,
      endpoints[0].isFinite, endpoints[1].isFinite,
      endpoints[2].isFinite, endpoints[3].isFinite
    else { return nil }
    return axis.isVertical
      ? (endpoints[0] + endpoints[2]) / 2
      : (endpoints[1] + endpoints[3]) / 2
  }

  /// Groups laid scan lines into reading-order rows (horizontal) or columns
  /// (`vertical-rl` / `vertical-lr`), partitioned once in `O(N)` by
  /// `box.scanBlock` when `scanBlock >= 0` so multi-column rows never merge
  /// across column gutters. Projects any retained `baselineEndpoints` onto
  /// `axis` before merging and sorts word boxes along the inline axis
  /// (X for horizontal, Y for vertical).
  static func scanRows(_ lines: [ScanRow], axis: InkExtent.WritingAxis = .horizontalLTR) -> [ScanRow] {
    var budget = ComparisonBudget(limit: Int.max)
    return scanRowsChecked(lines, axis: axis, budget: &budget) ?? []
  }

  static func scanRowsChecked(
    _ lines: [ScanRow], axis: InkExtent.WritingAxis = .horizontalLTR, budget: inout ComparisonBudget
  ) -> [ScanRow]? {
    guard budget.charge(lines.count) else { return nil }
    var byPartition: [Int: [ScanRow]] = [:]
    for var line in lines {
      if let projected = projectBaseline(line.baselineEndpoints, axis: axis) {
        line.box.baseline = projected
      } else if axis.isVertical && line.box.baseline == nil {
        line.box.baseline = (line.box.left + line.box.right) / 2
      }
      byPartition[line.box.scanBlock, default: []].append(line)
    }
    let partitionCount = byPartition.count
    guard partitionCount <= 1 || budget.charge(partitionCount * partitionCount.bitWidth) else {
      return nil
    }
    let sortedKeys = byPartition.keys.sorted { a, b in
      if a >= 0 && b >= 0 { return a < b }
      return a >= 0
    }
    var out: [ScanRow] = []
    out.reserveCapacity(lines.count)
    for key in sortedKeys {
      guard let group = byPartition[key] else { continue }
      guard budget.charge(group.count) else { return nil }
      let sorted: [ScanRow]
      if axis.isVertical {
        let rtl = axis.isRightToLeftColumns
        sorted = group.sorted { a, b in
          let midA = (a.box.left + a.box.right) / 2
          let midB = (b.box.left + b.box.right) / 2
          if midA != midB { return rtl ? (midA > midB) : (midA < midB) }
          return a.box.top < b.box.top
        }
      } else {
        sorted = group.sorted { $0.box.top < $1.box.top }
      }
      var rows: [ScanRow] = []
      for var line in sorted {
        if axis.isVertical {
          line.words.sort { $0.top < $1.top }
        } else if axis.isHorizontalRTL {
          line.words.sort { $0.right > $1.right }
        } else {
          line.words.sort { $0.left < $1.left }
        }
        let merges: Bool
        if let last = rows.last {
          merges = axis.isVertical
            ? StructurePairing.besideVertical(last.box, line.box)
            : StructurePairing.beside(last.box, line.box)
        } else {
          merges = false
        }
        if merges {
          let last = rows[rows.count - 1]
          let joinedBox = last.box.joined(line.box)
          rows[rows.count - 1].box = joinedBox
          rows[rows.count - 1].lines += line.lines
          rows[rows.count - 1].words += line.words
          if !line.baselineEndpoints.isEmpty {
            if last.baselineEndpoints.isEmpty
              || (joinedBox.baseline == line.box.baseline && joinedBox.baseline != last.box.baseline)
            {
              rows[rows.count - 1].baselineEndpoints = line.baselineEndpoints
            }
          }
          if axis.isVertical {
            rows[rows.count - 1].words.sort { $0.top < $1.top }
          } else if axis.isHorizontalRTL {
            rows[rows.count - 1].words.sort { $0.right > $1.right }
          } else {
            rows[rows.count - 1].words.sort { $0.left < $1.left }
          }
        } else {
          rows.append(line)
        }
      }
      out.append(contentsOf: rows)
    }
    return out
  }

  /// Projects a physical `StructureRow` into logical `(inline, block)` space so
  /// horizontal (LTR/RTL), `vertical-lr`, and `vertical-rl` share one pairing
  /// and registration implementation:
  /// - `.horizontalLTR` / `.horizontalRTL`: identity (`inline = X`, `block = Y`).
  /// - `.verticalLR`: `inline = Y`, `block = X` (columns progress left-to-right).
  /// - `.verticalRL`: `inline = Y`, `block = -X` (columns progress right-to-left).
  static func logicalRow(_ row: StructureRow, axis: InkExtent.WritingAxis) -> StructureRow {
    let finiteBaseline = row.baseline.flatMap { $0.isFinite ? $0 : nil }
    switch axis {
    case .horizontalLTR, .horizontalRTL:
      if row.baseline != finiteBaseline {
        var sanitized = row
        sanitized.baseline = finiteBaseline
        return sanitized
      }
      return row
    case .verticalLR:
      let colBase = finiteBaseline ?? ((row.left + row.right) / 2)
      return StructureRow(
        left: row.top, top: row.left, right: row.bottom, bottom: row.right,
        alignment: row.alignment, em: row.em, block: row.block,
        baseline: colBase, baselineEm: row.baselineEm, scanBlock: row.scanBlock)
    case .verticalRL:
      let colBase = finiteBaseline ?? ((row.left + row.right) / 2)
      return StructureRow(
        left: row.top, top: -row.right, right: row.bottom, bottom: -row.left,
        alignment: row.alignment, em: row.em, block: row.block,
        baseline: -colBase, baselineEm: row.baselineEm, scanBlock: row.scanBlock)
    }
  }

  /// Projects a physical `StructureRow` with retained transformed baseline
  /// endpoints `[x0, y0, x1, y1]` onto `axis`, ensuring mixed-axis marginal
  /// notes project their baselines on their own block axis rather than the
  /// surrounding page's axis.
  static func logicalRow(
    _ row: StructureRow, baselineEndpoints: [Double], axis: InkExtent.WritingAxis
  ) -> StructureRow {
    var projected = row
    if let scalar = projectBaseline(baselineEndpoints, axis: axis) {
      projected.baseline = scalar
    }
    return logicalRow(projected, axis: axis)
  }

  /// Projects a `ScanRow` onto `axis`, re-projecting retained baseline endpoints
  /// when present.
  static func logicalRow(_ scanRow: ScanRow, axis: InkExtent.WritingAxis) -> StructureRow {
    logicalRow(scanRow.box, baselineEndpoints: scanRow.baselineEndpoints, axis: axis)
  }

  /// Shifts a `ScanRow` by `(shift.x, shift.y)` in physical layer coordinates
  /// and projects it (with its retained baseline endpoints) onto `axis`.
  static func logicalRow(
    _ scanRow: ScanRow, shiftedBy shift: (x: Double, y: Double), axis: InkExtent.WritingAxis
  ) -> StructureRow {
    var shifted = scanRow.box
    shifted.left -= shift.x
    shifted.top -= shift.y
    shifted.right -= shift.x
    shifted.bottom -= shift.y
    if let scalar = projectBaseline(scanRow.baselineEndpoints, axis: axis) {
      shifted.baseline = scalar - (axis.isVertical ? shift.x : shift.y)
    } else if let existing = shifted.baseline, existing.isFinite {
      shifted.baseline = existing - (axis.isVertical ? shift.x : shift.y)
    }
    return logicalRow(shifted, axis: axis)
  }

  /// Computes physical `(dx, dy)` registration shifts and row matches across
  /// horizontal (LTR/RTL), `vertical-lr`, and `vertical-rl` writing axes.
  static func registrationLogical(
    edition: [StructureRow], scan: [StructureRow], leading: Double,
    axis: InkExtent.WritingAxis,
    maxCells: Int = StructurePairing.maxComparisonCells
  ) -> (dx: Double, dy: Double, matches: [StructurePairing.Match])? {
    let logicalEdition = edition.map { logicalRow($0, axis: axis) }
    let logicalScan = scan.map { logicalRow($0, axis: axis) }
    guard let laid = registrationDown(
      edition: logicalEdition, scan: logicalScan, leading: leading, maxCells: maxCells)
    else { return nil }
    let inlineShift = edgeShift(laid.matches, edition: logicalEdition, scan: logicalScan)
    let blockShift = laid.down
    switch axis {
    case .horizontalLTR, .horizontalRTL:
      return (dx: inlineShift, dy: blockShift, matches: laid.matches)
    case .verticalLR:
      return (dx: blockShift, dy: inlineShift, matches: laid.matches)
    case .verticalRL:
      return (dx: -blockShift, dy: inlineShift, matches: laid.matches)
    }
  }

  /// Inline-axis registration shift in logical coordinates (`dx` for horizontal,
  /// `dy` for vertical).
  static func edgeShiftLogical(
    _ matches: [StructurePairing.Match], edition: [StructureRow], scan: [StructureRow],
    axis: InkExtent.WritingAxis
  ) -> Double {
    let logicalEdition = edition.map { logicalRow($0, axis: axis) }
    let logicalScan = scan.map { logicalRow($0, axis: axis) }
    return edgeShift(matches, edition: logicalEdition, scan: logicalScan)
  }

  /// Whether two boxes on the same physical block and line have compatible
  /// cross-axis spans (vertical Y in horizontal text; horizontal X in vertical
  /// text) so they merge into one visual highlight band.
  ///
  /// - Requires genuine cross-axis overlap (`overlap > shorter / 2`).
  /// - Always merges boxes within the 1.5 cross-axis ratio.
  /// - When one fragment is taller/wider than a sibling on the same line or
  ///   column (e.g. capital `P` or tall ascender `ſ`/`f` paired with lowercase
  ///   `e`, or vertical CJK wide `一` paired with narrow `丨`), merges them when
  ///   the shorter box sits inside the taller box's cross-axis span
  ///   (`overlap >= 0.8 * shorter`) without looking like a multi-line or
  ///   multi-column dropped initial:
  ///   - Centered containment (`|bigMid - smallMid| < 0.22 * taller`): handles
  ///     vertical wide+narrow CJK glyphs, ascender+descender glyphs, and
  ///     mid-line marks while separating asymmetric two-column drop caps.
  ///   - Horizontal baseline seating (`hiOverhang <= 0.75 * shorter` and
  ///     `taller <= 3.0 * shorter`): merges capitals/ascenders/descenders on
  ///     one baseline while keeping two-line dropped initials hanging over the
  ///     line below separated.
  static func compatibleCrossAxis(_ a: [Double], _ b: [Double], vertical: Bool) -> Bool {
    guard a.count == 4, b.count == 4 else { return false }
    let crossLo = vertical ? 0 : 1
    let crossHi = crossLo + 2
    let aLo = a[crossLo], aHi = a[crossHi], bLo = b[crossLo], bHi = b[crossHi]
    let aSpan = aHi - aLo
    let bSpan = bHi - bLo
    let shorter = min(aSpan, bSpan)
    let taller = max(aSpan, bSpan)
    guard shorter > 0 else { return false }
    let overlap = min(aHi, bHi) - max(aLo, bLo)
    guard overlap > shorter / 2 else { return false }
    if taller <= 1.5 * shorter { return true }
    guard overlap >= 0.8 * shorter else { return false }
    let bigLo = aSpan >= bSpan ? aLo : bLo
    let bigHi = aSpan >= bSpan ? aHi : bHi
    let smallLo = aSpan >= bSpan ? bLo : aLo
    let smallHi = aSpan >= bSpan ? bHi : aHi
    let bigMid = (bigLo + bigHi) / 2
    let smallMid = (smallLo + smallHi) / 2
    if abs(bigMid - smallMid) < 0.22 * taller { return true }
    if !vertical {
      let hiOverhang = max(0, bigHi - smallHi)
      return hiOverhang <= 0.75 * shorter && taller <= 3.0 * shorter
    }
    return false
  }

  /// Word boxes merged into per-line (horizontal) or per-column (vertical)
  /// highlight bands, strictly partitioned by physical `block` AND physical
  /// `line`, requiring compatible cross-axis spans (`compatibleCrossAxis`) so
  /// same-line tall/short letter fragments stay together while dropped initials
  /// and distinct lines stay separate.
  static func lineBands(_ items: [(block: Int, line: Int, box: [Double])], vertical: Bool = false) -> [[Double]] {
    let valid = items.filter {
      $0.box.count == 4 && $0.box[0].isFinite && $0.box[1].isFinite && $0.box[2].isFinite && $0.box[3].isFinite
    }
    let sorted = valid.sorted { a, b in
      if a.block != b.block {
        if a.block >= 0 && b.block >= 0 { return a.block < b.block }
        return a.block >= 0
      }
      if a.line != b.line {
        if a.line >= 0 && b.line >= 0 { return a.line < b.line }
        return a.line >= 0
      }
      return vertical ? (a.box[1] < b.box[1]) : (a.box[0] < b.box[0])
    }
    var bands: [(block: Int, line: Int, box: [Double])] = []
    for item in sorted {
      let box = item.box
      let found = bands.firstIndex { existing in
        existing.block == item.block && existing.line == item.line
          && compatibleCrossAxis(existing.box, box, vertical: vertical)
      }
      if let index = found {
        let band = bands[index].box
        bands[index].box = [
          min(band[0], box[0]), min(band[1], box[1]), max(band[2], box[2]), max(band[3], box[3]),
        ]
      } else {
        bands.append(item)
      }
    }
    return bands.map { $0.box }
  }
}
