  import EmbeddedSwiftUtilities

  /// The region of the canvas a page's markup names where a caret stands
  /// (or a pointer rests) in its code, in the 0–1000 space over the whole
  /// image: x y its top-left corner, width and height its size.
  ///
  /// The element the caret is on (its start tag, its end tag, or its
  /// content), or the nearest element around it that names one, names it:
  /// by `bbox="x y w h"` (the explication prompt's rule: four whole numbers,
  /// inside the image), by `facs="#…"` (a zone of the document's facsimile,
  /// handed in as `zones`), or as a `<zone>` itself (its `xml:id` among
  /// `zones`, else its own corners). An element that names one wrongly (a
  /// partial or invalid bbox, typed as it is) names nothing, and the
  /// elements around it are not asked.
  ///
  /// Read from the code's UTF-8 bytes alone: no String comparison or
  /// normalization in the client.
  struct MarkupRegion {
    let x: Int
    let y: Int
    let width: Int
    let height: Int
    /// Where the `bbox` value that names it stands in the text (its first
    /// byte, and the byte after its last), when a bbox names it; -1 else.
    /// The region can be edited there.
    var valueStart = -1
    var valueEnd = -1
    /// For a `<zone>` that writes its corners as `ulx uly lrx lry` in that
    /// order, one after another and in one kind of quote: the quote, and the
    /// span `valueStart..<valueEnd` runs from the first value to the last
    /// (the attributes between are rewritten with them). 0 for a bbox.
    var quote: UInt8 = 0
    /// For a `<zone>` that writes `points`: its vertices, x y one after
    /// another in the 0–1000 space (empty for a box). The span
    /// `valueStart..<valueEnd` is the points value; the region is the box
    /// around them.
    var points: [Int] = []
    /// Enclosing `<surface>` coordinate system (`0, 0, 1000, 1000` when
    /// omitted or for `bbox`).
    var surfaceULX: Double = 0
    var surfaceULY: Double = 0
    var surfaceLRX: Double = 1000
    var surfaceLRY: Double = 1000
    /// For a `<zone>` that writes `points`: its raw vertices in the enclosing
    /// surface's coordinate space (`x y x y …`), preserved verbatim for
    /// untouched vertices on single-vertex drags.
    var rawPoints: [Double] = []
    /// For a rectangular `<zone>` (`ulx uly lrx lry`): its raw surface corners,
    /// preserved verbatim for any edge that did not move during an edit.
    var rawULX: Double? = nil
    var rawULY: Double? = nil
    var rawLRX: Double? = nil
    var rawLRY: Double? = nil

    init(
      x: Int, y: Int, width: Int, height: Int, valueStart: Int = -1, valueEnd: Int = -1, quote: UInt8 = 0,
      points: [Int] = [], surfaceULX: Double = 0, surfaceULY: Double = 0, surfaceLRX: Double = 1000,
      surfaceLRY: Double = 1000, rawPoints: [Double] = [],
      rawULX: Double? = nil, rawULY: Double? = nil, rawLRX: Double? = nil, rawLRY: Double? = nil
    ) {
      self.points = points
      self.quote = quote
      self.x = x
      self.y = y
      self.width = width
      self.height = height
      self.valueStart = valueStart
      self.valueEnd = valueEnd
      self.surfaceULX = surfaceULX
      self.surfaceULY = surfaceULY
      self.surfaceLRX = surfaceLRX
      self.surfaceLRY = surfaceLRY
      self.rawPoints = rawPoints
      self.rawULX = rawULX
      self.rawULY = rawULY
      self.rawLRX = rawLRX
      self.rawLRY = rawLRY
    }

    /// Whether a bbox names it, so it can be edited where it is written.
    var editable: Bool { valueStart >= 0 }

    /// Whether a point of the text stands inside its bbox's value.
    func holds(_ caret: Int) -> Bool { editable && caret >= valueStart && caret <= valueEnd }

    /// As a bbox writes it: "x y w h".
    var bbox: String {
      stringJoin([intToString(x), intToString(y), intToString(width), intToString(height)], separator: " ")
    }

    /// What replaces `valueStart..<valueEnd` for a box of this region's
    /// kind: a bbox's "x y w h", a polygon's `points` in its surface's
    /// coordinate space, or a zone's four corners with the attribute names
    /// between them kept, in its own quote.
    func writing(x nx: Int, y ny: Int, width nw: Int, height nh: Int) -> String {
      if !points.isEmpty || !rawPoints.isEmpty {
        return MarkupRegion.rawPointsText(scaledRawPoints(toX: nx, y: ny, width: nw, height: nh))
      }
      guard quote != 0 else { return MarkupRegion(x: nx, y: ny, width: nw, height: nh).bbox }
      let q = String(decoding: [quote], as: UTF8.self)
      let ulx: Double
      let uly: Double
      let lrx: Double
      let lry: Double
      if let rULX = rawULX, let rULY = rawULY, let rLRX = rawLRX, let rLRY = rawLRY,
        surfaceLRX > surfaceULX, surfaceLRY > surfaceULY
      {
        let dLeft = nx - x
        let dTop = ny - y
        let dRight = (nx + nw) - (x + width)
        let dBottom = (ny + nh) - (y + height)
        let adjustedX = MarkupRegion.adjustedAxisEdges(
          rawLow: rULX, rawHigh: rLRX, deltaLow: dLeft, deltaHigh: dRight,
          surfaceLow: surfaceULX, surfaceHigh: surfaceLRX,
          round: MarkupRegion.isIntegerAxis(surfaceULX, surfaceLRX))
        let adjustedY = MarkupRegion.adjustedAxisEdges(
          rawLow: rULY, rawHigh: rLRY, deltaLow: dTop, deltaHigh: dBottom,
          surfaceLow: surfaceULY, surfaceHigh: surfaceLRY,
          round: MarkupRegion.isIntegerAxis(surfaceULY, surfaceLRY))
        ulx = adjustedX.low
        lrx = adjustedX.high
        uly = adjustedY.low
        lry = adjustedY.high
      } else {
        ulx = editedSurfaceX(Double(nx))
        uly = editedSurfaceY(Double(ny))
        lrx = editedSurfaceX(Double(nx + nw))
        lry = editedSurfaceY(Double(ny + nh))
      }
      return stringJoin(
        [
          MarkupRegion.formatNumber(ulx), q, " uly=", q, MarkupRegion.formatNumber(uly), q, " lrx=", q,
          MarkupRegion.formatNumber(lrx), q, " lry=", q, MarkupRegion.formatNumber(lry),
        ], separator: "")
    }

    /// Shifts moved edges along one surface axis while preserving any unmoved
    /// edge's raw coordinate verbatim and maintaining strictly positive extent
    /// (`high > low`) without mutating an unmoved edge.
    private static func adjustedAxisEdges(
      rawLow: Double, rawHigh: Double, deltaLow: Int, deltaHigh: Int,
      surfaceLow: Double, surfaceHigh: Double, round: Bool
    ) -> (low: Double, high: Double) {
      let span = surfaceHigh - surfaceLow
      func shift(_ raw: Double, by delta: Int) -> Double {
        guard delta != 0 else { return raw }
        let moved = max(surfaceLow, min(surfaceHigh, raw + Double(delta) * span / 1000.0))
        return round ? moved.rounded() : moved
      }
      var nextLow = shift(rawLow, by: deltaLow)
      var nextHigh = shift(rawHigh, by: deltaHigh)
      if nextHigh <= nextLow {
        func bumpHigh(above low: Double) -> Double {
          if round {
            return min(surfaceHigh, low.rounded(.down) + 1.0)
          }
          let step = min(max(MarkupRegion.minSpan, span / 1000.0), (surfaceHigh - low) / 2.0)
          return min(surfaceHigh, low + step)
        }
        func lowerLow(below high: Double) -> Double {
          if round {
            return max(surfaceLow, high.rounded(.up) - 1.0)
          }
          let step = min(max(MarkupRegion.minSpan, span / 1000.0), (high - surfaceLow) / 2.0)
          return max(surfaceLow, high - step)
        }
        if deltaHigh != 0 && deltaLow == 0 {
          nextHigh = bumpHigh(above: nextLow)
        } else if deltaLow != 0 && deltaHigh == 0 {
          nextLow = lowerLow(below: nextHigh)
        } else if nextLow < surfaceHigh {
          nextHigh = bumpHigh(above: nextLow)
        } else {
          nextLow = lowerLow(below: nextHigh)
        }
      }
      return (nextLow, nextHigh)
    }

    /// Its vertices with the box around them moved and resized to the given
    /// one: each vertex keeps its place in the box, scaled with it.
    func scaled(toX nx: Int, y ny: Int, width nw: Int, height nh: Int) -> [Int] {
      var out: [Int] = []
      var index = 0
      while index + 1 < points.count {
        let px = nx + ((points[index] - x) * nw + width / 2) / max(1, width)
        let py = ny + ((points[index + 1] - y) * nh + height / 2) / max(1, height)
        out.append(max(0, min(1000, px)))
        out.append(max(0, min(1000, py)))
        index += 2
      }
      return out
    }

    /// Its vertices scaled to the normalized 0–1000 box `(nx, ny, nw, nh)` and
    /// inverse-transformed into the enclosing surface's coordinate space,
    /// preserving raw coordinates verbatim along any axis whose box edges did
    /// not move.
    private func scaledRawPoints(toX nx: Int, y ny: Int, width nw: Int, height nh: Int) -> [Double] {
      if rawPoints.count >= 6 && rawPoints.count % 2 == 0 {
        let dLeft = nx - x
        let dTop = ny - y
        let dRight = (nx + nw) - (x + width)
        let dBottom = (ny + nh) - (y + height)
        let xChanged = dLeft != 0 || dRight != 0
        let yChanged = dTop != 0 || dBottom != 0
        if !xChanged && !yChanged {
          return rawPoints
        }
        var rawLeft = rawPoints[0]
        var rawTop = rawPoints[1]
        var rawRight = rawPoints[0]
        var rawBottom = rawPoints[1]
        var index = 2
        while index + 1 < rawPoints.count {
          rawLeft = min(rawLeft, rawPoints[index])
          rawRight = max(rawRight, rawPoints[index])
          rawTop = min(rawTop, rawPoints[index + 1])
          rawBottom = max(rawBottom, rawPoints[index + 1])
          index += 2
        }
        let rawW = rawRight - rawLeft
        let rawH = rawBottom - rawTop
        let roundX = MarkupRegion.isIntegerAxis(surfaceULX, surfaceLRX)
        let roundY = MarkupRegion.isIntegerAxis(surfaceULY, surfaceLRY)
        let targetX = xChanged
          ? MarkupRegion.adjustedAxisEdges(
            rawLow: rawLeft, rawHigh: rawRight, deltaLow: dLeft, deltaHigh: dRight,
            surfaceLow: surfaceULX, surfaceHigh: surfaceLRX, round: roundX)
          : (low: rawLeft, high: rawRight)
        let targetY = yChanged
          ? MarkupRegion.adjustedAxisEdges(
            rawLow: rawTop, rawHigh: rawBottom, deltaLow: dTop, deltaHigh: dBottom,
            surfaceLow: surfaceULY, surfaceHigh: surfaceLRY, round: roundY)
          : (low: rawTop, high: rawBottom)
        let targetW = targetX.high - targetX.low
        let targetH = targetY.high - targetY.low
        var out: [Double] = []
        out.reserveCapacity(rawPoints.count)
        var i = 0
        while i + 1 < rawPoints.count {
          let px = rawPoints[i]
          let py = rawPoints[i + 1]
          if !xChanged {
            out.append(px)
          } else if dLeft == 0 && px == rawLeft {
            out.append(px)
          } else if dRight == 0 && px == rawRight {
            out.append(px)
          } else {
            let sxRaw = rawW > 0 ? targetX.low + (px - rawLeft) * targetW / rawW : targetX.low
            let sxClamped = max(surfaceULX, min(surfaceLRX, sxRaw))
            out.append(roundX ? sxClamped.rounded() : sxClamped)
          }
          if !yChanged {
            out.append(py)
          } else if dTop == 0 && py == rawTop {
            out.append(py)
          } else if dBottom == 0 && py == rawBottom {
            out.append(py)
          } else {
            let syRaw = rawH > 0 ? targetY.low + (py - rawTop) * targetH / rawH : targetY.low
            let syClamped = max(surfaceULY, min(surfaceLRY, syRaw))
            out.append(roundY ? syClamped.rounded() : syClamped)
          }
          i += 2
        }
        return out
      }
      let scaledNormalized = scaled(toX: nx, y: ny, width: nw, height: nh)
      var out: [Double] = []
      out.reserveCapacity(scaledNormalized.count)
      var index = 0
      while index + 1 < scaledNormalized.count {
        out.append(editedSurfaceX(Double(scaledNormalized[index])))
        out.append(editedSurfaceY(Double(scaledNormalized[index + 1])))
        index += 2
      }
      return out
    }

    /// What replaces the points value when vertex `vertex` is dragged to
    /// `px`, `py` (in normalized 0–1000 space); untouched vertices and any
    /// unmoved coordinate axis of the dragged vertex keep their exact raw
    /// surface coordinates.
    func writing(vertex: Int, toX px: Int, y py: Int) -> String {
      var moved: [Double]
      if !rawPoints.isEmpty {
        moved = rawPoints
      } else {
        moved = []
        moved.reserveCapacity(points.count)
        var index = 0
        while index + 1 < points.count {
          moved.append(editedSurfaceX(Double(points[index])))
          moved.append(editedSurfaceY(Double(points[index + 1])))
          index += 2
        }
      }
      if vertex >= 0, vertex * 2 + 1 < moved.count {
        let hasPoint = vertex * 2 + 1 < points.count
        if !hasPoint || px != points[vertex * 2] {
          moved[vertex * 2] = editedSurfaceX(Double(px))
        }
        if !hasPoint || py != points[vertex * 2 + 1] {
          moved[vertex * 2 + 1] = editedSurfaceY(Double(py))
        }
      }
      return MarkupRegion.rawPointsText(moved)
    }

    private func rawSurfaceX(_ normalizedX: Double) -> Double {
      let clamped = max(0.0, min(1000.0, normalizedX))
      guard surfaceLRX > surfaceULX else { return clamped }
      let raw = surfaceULX + clamped * (surfaceLRX - surfaceULX) / 1000.0
      return max(surfaceULX, min(surfaceLRX, raw))
    }

    private func rawSurfaceY(_ normalizedY: Double) -> Double {
      let clamped = max(0.0, min(1000.0, normalizedY))
      guard surfaceLRY > surfaceULY else { return clamped }
      let raw = surfaceULY + clamped * (surfaceLRY - surfaceULY) / 1000.0
      return max(surfaceULY, min(surfaceLRY, raw))
    }

    private func editedSurfaceX(_ normalizedX: Double) -> Double {
      let raw = rawSurfaceX(normalizedX)
      return MarkupRegion.isIntegerAxis(surfaceULX, surfaceLRX) ? raw.rounded() : raw
    }

    private func editedSurfaceY(_ normalizedY: Double) -> Double {
      let raw = rawSurfaceY(normalizedY)
      return MarkupRegion.isIntegerAxis(surfaceULY, surfaceLRY) ? raw.rounded() : raw
    }

    static func isIntegerAxis(_ low: Double, _ high: Double) -> Bool {
      low.isFinite && high.isFinite && low == low.rounded() && high == high.rounded() && (high - low) >= 1000.0
    }

    /// Formats a surface coordinate without trailing `.0` on exact integers,
    /// using Embedded-Swift-safe helpers only.
    static func formatNumber(_ value: Double) -> String {
      guard value.isFinite else { return "0" }
      let clean = value == 0 ? 0.0 : value
      if clean == clean.rounded() && abs(clean) <= maxCoordinate * 2 {
        return intToString(Int(clean))
      }
      return doubleToString(clean)
    }

    /// Raw surface-space vertices as `points` writes them: "x,y x,y …".
    static func rawPointsText(_ values: [Double]) -> String {
      var pairs: [String] = []
      var index = 0
      while index + 1 < values.count {
        pairs.append(
          stringJoin([formatNumber(values[index]), ",", formatNumber(values[index + 1])], separator: ""))
        index += 2
      }
      return stringJoin(pairs, separator: " ")
    }

    /// The box around vertices (x y x y …), as a region; nil for fewer
    /// than three, out-of-bounds vertices, or a box of no size.
    static func box(around values: [Int]) -> MarkupRegion? {
      guard values.count >= 6, values.count % 2 == 0 else { return nil }
      var left = values[0], top = values[1], right = values[0], bottom = values[1]
      var index = 2
      while index < values.count {
        left = min(left, values[index]); right = max(right, values[index])
        top = min(top, values[index + 1]); bottom = max(bottom, values[index + 1])
        index += 2
      }
      guard left >= 0, top >= 0, right <= 1000, bottom <= 1000, right > left, bottom > top else {
        return nil
      }
      guard case .region(let region) = checked(x: left, y: top, width: right - left, height: bottom - top) else {
        return nil
      }
      return region
    }

    /// Vertices as `points` writes them: "x,y x,y …".
    static func pointsText(_ values: [Int]) -> String {
      var pairs: [String] = []
      var index = 0
      while index + 1 < values.count {
        pairs.append(stringJoin([intToString(values[index]), ",", intToString(values[index + 1])], separator: ""))
        index += 2
      }
      return stringJoin(pairs, separator: " ")
    }

    func isSame(as other: MarkupRegion) -> Bool {
      x == other.x && y == other.y && width == other.width && height == other.height
        && points == other.points
        && rawULX == other.rawULX && rawULY == other.rawULY
        && rawLRX == other.rawLRX && rawLRY == other.rawLRY
        && rawPoints == other.rawPoints
        && surfaceULX == other.surfaceULX && surfaceULY == other.surfaceULY
        && surfaceLRX == other.surfaceLRX && surfaceLRY == other.surfaceLRY
    }

    /// `zones`: "id x y w h" in the 0–1000 space, one a ";" (`TEIView`'s
    /// `data-zones` on a page).
    static func at(_ text: [UInt8], caret: Int, zones: String) -> MarkupRegion? {
      // The zones written in the code first, as they stand while edited
      // (user, 2026-10-16), then the page's.
      let written = writtenZones(text)
      let zones = stringIsEmpty(written) ? zones : stringJoin([written, zones], separator: ";")
      var stack: [Tag] = []
      var surfaces: [(depth: Int, surface: Surface)] = []
      var candidates: [(tag: Tag, depth: Int)] = []
      var onTag = false
      for tag in tags(text) {
        // Touching a tag, either side of it, is being on it.
        if caret >= tag.start && caret <= tag.end + 1 {
          switch tag.kind {
          case .open, .empty:
            candidates = [(tag, stack.count)]
            var k = stack.count - 1
            while k >= 0 {
              candidates.append((stack[k], k))
              k -= 1
            }
          case .close:
            let top = stack.lastIndex(where: { sameName($0, tag, in: text) }) ?? (stack.count - 1)
            var k = top
            while k >= 0 {
              candidates.append((stack[k], k))
              k -= 1
            }
          }
          onTag = true
          break
        }
        if tag.start >= caret { break }
        switch tag.kind {
        case .open:
          let depth = stack.count
          stack.append(tag)
          if isTag(tag, named: "surface", in: text) {
            surfaces.append((depth, parseSurface(of: tag, in: text)))
          }
        case .empty: break
        case .close:
          if let index = stack.lastIndex(where: { sameName($0, tag, in: text) }) {
            stack.removeSubrange(index..<stack.count)
            while let last = surfaces.last, last.depth >= index {
              surfaces.removeLast()
            }
          }
        }
      }
      if !onTag {
        var k = stack.count - 1
        while k >= 0 {
          candidates.append((stack[k], k))
          k -= 1
        }
      }
      for candidate in candidates {
        let surface = enclosingSurface(forDepth: candidate.depth, in: surfaces)
        switch named(by: candidate.tag, in: text, zones: zones, surface: surface) {
        case .nothing: continue
        case .invalid: return nil
        case .region(let region): return region
        }
      }
      return nil
    }

    // MARK: - Surface coordinate system

    /// Upper bound on any facsimile coordinate (matches `TEIFacsimile.maxCoordinate`).
    static let maxCoordinate: Double = 10_000_000
    /// Minimum positive surface span to prevent division overflow.
    static let minSpan: Double = 1e-6

    struct Surface {
      let ulx: Double
      let uly: Double
      let lrx: Double
      let lry: Double
      let isValid: Bool

      static let standard = Surface(ulx: 0, uly: 0, lrx: 1000, lry: 1000, isValid: true)
      static let invalid = Surface(ulx: 0, uly: 0, lrx: 0, lry: 0, isValid: false)
    }

    static func isBounded(_ value: Double) -> Bool {
      value.isFinite && abs(value) <= maxCoordinate
    }

    static func validSpan(_ low: Double, _ high: Double) -> Double? {
      guard isBounded(low), isBounded(high) else { return nil }
      let span = high - low
      guard span.isFinite, span >= minSpan, span <= maxCoordinate * 2 else { return nil }
      return span
    }

    static func parseSurface(of tag: Tag, in text: [UInt8]) -> Surface {
      let attributes = self.attributes(of: tag, in: text)
      let ulxAttr = value(of: "ulx", in: attributes)
      let ulyAttr = value(of: "uly", in: attributes)
      let lrxAttr = value(of: "lrx", in: attributes)
      let lryAttr = value(of: "lry", in: attributes)
      if case .none = ulxAttr, case .none = ulyAttr, case .none = lrxAttr, case .none = lryAttr {
        return .standard
      }
      guard let ulxVal = ulxAttr, let ulxVal, let ulx = coordinate(ulxVal.bytes),
        let ulyVal = ulyAttr, let ulyVal, let uly = coordinate(ulyVal.bytes),
        let lrxVal = lrxAttr, let lrxVal, let lrx = coordinate(lrxVal.bytes),
        let lryVal = lryAttr, let lryVal, let lry = coordinate(lryVal.bytes),
        validSpan(ulx, lrx) != nil, validSpan(uly, lry) != nil
      else {
        return .invalid
      }
      return Surface(ulx: ulx, uly: uly, lrx: lrx, lry: lry, isValid: true)
    }

    static func enclosingSurface(forDepth depth: Int, in surfaces: [(depth: Int, surface: Surface)]) -> Surface {
      var i = surfaces.count - 1
      while i >= 0 {
        if surfaces[i].depth < depth { return surfaces[i].surface }
        i -= 1
      }
      return .standard
    }

    static func isTag(_ tag: Tag, named target: StaticString, in text: [UInt8]) -> Bool {
      target.withUTF8Buffer { buffer in
        guard tag.nameEnd - tag.nameStart == buffer.count else { return false }
        var offset = 0
        while offset < buffer.count {
          if text[tag.nameStart + offset] != buffer[offset] { return false }
          offset += 1
        }
        return true
      }
    }

    // MARK: - Tags

    struct Tag {
      enum Kind { case open, close, empty }
      let kind: Kind
      /// Its `<`, and its `>` (the text's last byte for a tag left open).
      let start: Int
      let end: Int
      let nameStart: Int
      let nameEnd: Int
    }

    /// The element tags of the text, in order; comments, CDATA sections,
    /// declarations and processing instructions passed over.
    static func tags(_ text: [UInt8]) -> [Tag] {
      var found: [Tag] = []
      let count = text.count
      var i = 0
      while i < count {
        guard text[i] == 60 else {  // "<"
          i += 1
          continue
        }
        let next = i + 1 < count ? text[i + 1] : 0
        if next == 63 {  // "?" — processing instruction: scan through "?>"
          var j = i + 2
          var resume = count
          while j + 1 < count {
            if text[j] == 63 && text[j + 1] == 62 {  // "?>"
              resume = j + 2
              break
            }
            j += 1
          }
          i = resume
          continue
        }
        if next == 33 {  // "!" — comment, CDATA section, or declaration
          if i + 3 < count, text[i + 2] == 45, text[i + 3] == 45 {  // "<!--"
            var j = i + 4
            var resume = count
            while j + 2 < count {
              if text[j] == 45 && text[j + 1] == 45 && text[j + 2] == 62 {  // "-->"
                resume = j + 3
                break
              }
              j += 1
            }
            i = resume
            continue
          }
          if i + 8 < count,
            text[i + 2] == 91, text[i + 3] == 67, text[i + 4] == 68, text[i + 5] == 65,
            text[i + 6] == 84, text[i + 7] == 65, text[i + 8] == 91  // "<![CDATA["
          {
            var j = i + 9
            var resume = count
            while j + 2 < count {
              if text[j] == 93 && text[j + 1] == 93 && text[j + 2] == 62 {  // "]]>"
                resume = j + 3
                break
              }
              j += 1
            }
            i = resume
            continue
          }
          // Declaration (e.g. <!DOCTYPE ...>, <!ENTITY ...>): quote- and
          // internal-subset-bracket-aware scan through its closing ">".
          var j = i + 2
          var quote: UInt8 = 0
          var bracketDepth = 0
          var resume = count
          while j < count {
            let byte = text[j]
            if quote != 0 {
              if byte == quote { quote = 0 }
            } else if bracketDepth > 0, byte == 60, j + 3 < count,
              text[j + 1] == 33, text[j + 2] == 45, text[j + 3] == 45
            {
              var k = j + 4
              while k + 2 < count {
                if text[k] == 45 && text[k + 1] == 45 && text[k + 2] == 62 { break }
                k += 1
              }
              j = k + 2 < count ? k + 3 : count
              continue
            } else if bracketDepth > 0, byte == 60, j + 1 < count, text[j + 1] == 63 {
              var k = j + 2
              while k + 1 < count {
                if text[k] == 63 && text[k + 1] == 62 { break }
                k += 1
              }
              j = k + 1 < count ? k + 2 : count
              continue
            } else if byte == 34 || byte == 39 {
              quote = byte
            } else if byte == 91 {  // "["
              bracketDepth += 1
            } else if byte == 93 {  // "]"
              if bracketDepth > 0 { bracketDepth -= 1 }
            } else if byte == 62 && bracketDepth == 0 {  // ">"
              resume = j + 1
              break
            }
            j += 1
          }
          i = resume
          continue
        }
        let closing = next == 47  // "/"
        let nameStart = closing ? i + 2 : i + 1
        var nameEnd = nameStart
        while nameEnd < count, !isSpace(text[nameEnd]), text[nameEnd] != 47, text[nameEnd] != 62, text[nameEnd] != 60 {
          nameEnd += 1
        }
        // The tag's end, past any quoted value; a "<" outside quotes ends a
        // tag left unfinished before it.
        var j = nameEnd
        var quote: UInt8 = 0
        var end = count - 1
        var resume = count
        while j < count {
          let byte = text[j]
          if quote != 0 {
            if byte == quote { quote = 0 }
          } else if byte == 34 || byte == 39 {
            quote = byte
          } else if byte == 62 {
            end = j
            resume = j + 1
            break
          } else if byte == 60 {
            end = j - 1
            resume = j
            break
          }
          j += 1
        }
        let kind: Tag.Kind =
          closing ? .close : (end > i && text[end] == 62 && text[end - 1] == 47 ? .empty : .open)
        found.append(Tag(kind: kind, start: i, end: end, nameStart: nameStart, nameEnd: nameEnd))
        i = resume
      }
      return found
    }

    static func sameName(_ a: Tag, _ b: Tag, in text: [UInt8]) -> Bool {
      guard a.nameEnd - a.nameStart == b.nameEnd - b.nameStart else { return false }
      var offset = 0
      while offset < a.nameEnd - a.nameStart {
        if text[a.nameStart + offset] != text[b.nameStart + offset] { return false }
        offset += 1
      }
      return true
    }

    static func isSpace(_ byte: UInt8) -> Bool {
      byte == 32 || byte == 9 || byte == 10 || byte == 13
    }

    // MARK: - What a tag names

    enum Named {
      case nothing
      case invalid
      case region(MarkupRegion)
    }

    static func named(by tag: Tag, in text: [UInt8], zones: String, surface: Surface = .standard) -> Named {
      guard tag.kind != .close else { return .nothing }
      let attributes = self.attributes(of: tag, in: text)
      if let bbox = value(of: "bbox", in: attributes) {
        guard let bbox, let box = numbers(bbox.bytes), box.count == 4 else { return .invalid }
        let named = checked(x: box[0], y: box[1], width: box[2], height: box[3])
        guard case .region(let region) = named else { return named }
        return .region(
          MarkupRegion(
            x: region.x, y: region.y, width: region.width, height: region.height, valueStart: bbox.start,
            valueEnd: bbox.start + bbox.bytes.count))
      }
      if let facs = value(of: "facs", in: attributes) {
        // A page break's facs is its image, not a zone.
        guard let facs else { return .nothing }
        let ids = fragmentIdentifiers(in: facs.bytes)
        guard !ids.isEmpty else { return .nothing }
        return referencedPointers(ids, in: text, zones: zones)
      }
      guard isTag(tag, named: "zone", in: text) else { return .nothing }
      // As it is written now (user, 2026-10-16): its corners, else its
      // points; listed by its id only where it writes neither.
      if case .some(let own) = written(attributes, surface: surface) {
        return editable(own, attributes, in: text)
      }
      // Geometry written elsewhere: a zone that points at another
      // (`sameAs`, `corresp`, "#id" or "#a #b"), else the zone of its own id
      // the page lists (the facsimile's). Edited where that lives, when a
      // single target is in the code; otherwise the region is shown.
      for name in ["sameAs", "corresp"] as [StaticString] {
        if let target = value(of: name, in: attributes), let target {
          let ids = fragmentIdentifiers(in: target.bytes)
          if !ids.isEmpty {
            let found = referencedPointers(ids, in: text, zones: zones)
            if case .region = found { return found }
          }
        }
      }
      if let id = value(of: "xml:id", in: attributes), let id {
        let decodedID = String(decoding: decodeXMLEntities(id.bytes), as: UTF8.self)
        let listed = referenced(decodedID, in: text, zones: zones)
        if case .region = listed { return listed }
      }
      return .invalid
    }

    /// Decodes XML predefined entities (`&amp;`, `&lt;`, `&gt;`, `&quot;`,
    /// `&apos;`) and numeric character references (`&#...;`, `&#x...;`) in a
    /// single pass over UTF-8 bytes without `Foundation` or Unicode tables.
    static func decodeXMLEntities(_ bytes: [UInt8]) -> [UInt8] {
      var out: [UInt8] = []
      out.reserveCapacity(bytes.count)
      let count = bytes.count
      var i = 0
      while i < count {
        guard bytes[i] == 38 else {  // "&"
          out.append(bytes[i])
          i += 1
          continue
        }
        var semi = i + 1
        let scanLimit = min(count, i + 16)
        while semi < scanLimit, bytes[semi] != 59, bytes[semi] != 38, !isSpace(bytes[semi]) {
          semi += 1
        }
        guard semi < scanLimit, bytes[semi] == 59, semi > i + 1 else {  // ";"
          out.append(38)
          i += 1
          continue
        }
        let bodyStart = i + 1
        let bodyLen = semi - bodyStart
        if bytes[bodyStart] == 35 {  // "#"
          if let scalar = parseNumericEntity(bytes, start: bodyStart + 1, end: semi) {
            appendUTF8(scalar, to: &out)
            i = semi + 1
            continue
          }
        } else if bodyLen == 3, bytes[bodyStart] == 97, bytes[bodyStart + 1] == 109, bytes[bodyStart + 2] == 112 {
          out.append(38)  // &amp;
          i = semi + 1
          continue
        } else if bodyLen == 2, bytes[bodyStart] == 108, bytes[bodyStart + 1] == 116 {
          out.append(60)  // &lt;
          i = semi + 1
          continue
        } else if bodyLen == 2, bytes[bodyStart] == 103, bytes[bodyStart + 1] == 116 {
          out.append(62)  // &gt;
          i = semi + 1
          continue
        } else if bodyLen == 4, bytes[bodyStart] == 113, bytes[bodyStart + 1] == 117,
          bytes[bodyStart + 2] == 111, bytes[bodyStart + 3] == 116
        {
          out.append(34)  // &quot;
          i = semi + 1
          continue
        } else if bodyLen == 4, bytes[bodyStart] == 97, bytes[bodyStart + 1] == 112,
          bytes[bodyStart + 2] == 111, bytes[bodyStart + 3] == 115
        {
          out.append(39)  // &apos;
          i = semi + 1
          continue
        }
        out.append(38)
        i += 1
      }
      return out
    }

    private static func parseNumericEntity(_ bytes: [UInt8], start: Int, end: Int) -> UInt32? {
      guard start < end else { return nil }
      var idx = start
      let isHex: Bool
      if bytes[idx] == 120 || bytes[idx] == 88 {  // 'x' / 'X'
        isHex = true
        idx += 1
      } else {
        isHex = false
      }
      guard idx < end else { return nil }
      var code: UInt32 = 0
      while idx < end {
        let b = bytes[idx]
        let digit: UInt32
        if b >= 48 && b <= 57 {
          digit = UInt32(b - 48)
        } else if isHex && b >= 65 && b <= 70 {
          digit = UInt32(b - 55)
        } else if isHex && b >= 97 && b <= 102 {
          digit = UInt32(b - 87)
        } else {
          return nil
        }
        let base: UInt32 = isHex ? 16 : 10
        if code > (0x10FFFF - digit) / base { return nil }
        code = code * base + digit
        idx += 1
      }
      guard code >= 1, code <= 0x10FFFF, !(code >= 0xD800 && code <= 0xDFFF) else { return nil }
      return code
    }

    private static func appendUTF8(_ scalar: UInt32, to out: inout [UInt8]) {
      if scalar < 0x80 {
        out.append(UInt8(scalar))
      } else if scalar < 0x800 {
        out.append(UInt8(0xC0 | (scalar >> 6)))
        out.append(UInt8(0x80 | (scalar & 0x3F)))
      } else if scalar < 0x10000 {
        out.append(UInt8(0xE0 | (scalar >> 12)))
        out.append(UInt8(0x80 | ((scalar >> 6) & 0x3F)))
        out.append(UInt8(0x80 | (scalar & 0x3F)))
      } else if scalar <= 0x10FFFF {
        out.append(UInt8(0xF0 | (scalar >> 18)))
        out.append(UInt8(0x80 | ((scalar >> 12) & 0x3F)))
        out.append(UInt8(0x80 | ((scalar >> 6) & 0x3F)))
        out.append(UInt8(0x80 | (scalar & 0x3F)))
      }
    }

    /// Decodes XML entities and splits a TEI pointer list (`facs`, `sameAs`,
    /// `corresp`) on ASCII whitespace, returning unique non-empty `#id`
    /// fragment identifiers in order.
    static func fragmentIdentifiers(in rawBytes: [UInt8]) -> [String] {
      let decoded = decodeXMLEntities(rawBytes)
      var ids: [String] = []
      let count = decoded.count
      var i = 0
      while i < count {
        while i < count, isSpace(decoded[i]) { i += 1 }
        let start = i
        while i < count, !isSpace(decoded[i]) { i += 1 }
        let len = i - start
        guard len > 1, decoded[start] == 35 else { continue }  // "#"
        let id = String(decoding: decoded[(start + 1)..<i], as: UTF8.self)
        if !ids.contains(where: { stringEquals($0, id) }) {
          ids.append(id)
        }
      }
      return ids
    }

    /// Resolves one or more `#id` pointers: a single pointer resolves to its
    /// zone (editable when defined in the document); multiple pointers resolve
    /// to a non-editable bounding union of all resolvable target zones.
    static func referencedPointers(_ ids: [String], in text: [UInt8], zones: String) -> Named {
      guard !ids.isEmpty else { return .nothing }
      if ids.count == 1 {
        return referenced(ids[0], in: text, zones: zones)
      }
      var regions: [MarkupRegion] = []
      for id in ids {
        if case .region(let region) = referenced(id, in: text, zones: zones) {
          regions.append(region)
        }
      }
      guard !regions.isEmpty else { return .invalid }
      var minX = regions[0].x
      var minY = regions[0].y
      var maxX = regions[0].x + regions[0].width
      var maxY = regions[0].y + regions[0].height
      var index = 1
      while index < regions.count {
        let region = regions[index]
        minX = min(minX, region.x)
        minY = min(minY, region.y)
        maxX = max(maxX, region.x + region.width)
        maxY = max(maxY, region.y + region.height)
        index += 1
      }
      return checked(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    /// A zone written plainly is editable on the scan where its corners
    /// stand in one kind of quote, or its `points` are valid: the span of
    /// the value the edit rewrites.
    static func editable(
      _ own: Named, _ attributes: [(name: [UInt8], value: Value?)], in text: [UInt8]
    ) -> Named {
      guard case .region(let region) = own else { return own }
      if region.rawPoints.isEmpty, let span = cornersSpan(attributes, in: text) {
        return .region(
          MarkupRegion(
            x: region.x, y: region.y, width: region.width, height: region.height, valueStart: span.start,
            valueEnd: span.end, quote: span.quote, surfaceULX: region.surfaceULX, surfaceULY: region.surfaceULY,
            surfaceLRX: region.surfaceLRX, surfaceLRY: region.surfaceLRY,
            rawULX: region.rawULX, rawULY: region.rawULY, rawLRX: region.rawLRX, rawLRY: region.rawLRY))
      }
      if !region.rawPoints.isEmpty, let points = value(of: "points", in: attributes), let points {
        return .region(
          MarkupRegion(
            x: region.x, y: region.y, width: region.width, height: region.height, valueStart: points.start,
            valueEnd: points.start + points.bytes.count, points: region.points, surfaceULX: region.surfaceULX,
            surfaceULY: region.surfaceULY, surfaceLRX: region.surfaceLRX, surfaceLRY: region.surfaceLRY,
            rawPoints: region.rawPoints))
      }
      return own
    }

    /// The zone `id` names: the one the code writes, with geometry, edited
    /// where it stands (a facsimile's zone in the same document); else the
    /// page's listed one, shown.
    static func referenced(_ id: String, in text: [UInt8], zones: String) -> Named {
      var stack: [Tag] = []
      var surfaces: [(depth: Int, surface: Surface)] = []
      for tag in tags(text) {
        if tag.kind == .close {
          if let index = stack.lastIndex(where: { sameName($0, tag, in: text) }) {
            stack.removeSubrange(index..<stack.count)
            while let last = surfaces.last, last.depth >= index {
              surfaces.removeLast()
            }
          }
          continue
        }
        let currentSurface = surfaces.last?.surface ?? .standard
        if tag.kind == .open {
          let depth = stack.count
          stack.append(tag)
          if isTag(tag, named: "surface", in: text) {
            surfaces.append((depth, parseSurface(of: tag, in: text)))
          }
        }
        guard isTag(tag, named: "zone", in: text) else { continue }
        let attributes = self.attributes(of: tag, in: text)
        guard let own = value(of: "xml:id", in: attributes), let own,
          stringEquals(String(decoding: decodeXMLEntities(own.bytes), as: UTF8.self), id),
          case .some(let geometry) = written(attributes, surface: currentSurface)
        else { continue }
        return editable(geometry, attributes, in: text)
      }
      return zone(id, in: zones)
    }

    /// Where a zone's four corner values stand when it writes `ulx uly lrx
    /// lry` one after another, each closed, in one kind of quote: the first
    /// value's start, the last value's end, and the quote.
    static func cornersSpan(
      _ attributes: [(name: [UInt8], value: Value?)], in text: [UInt8]
    ) -> (start: Int, end: Int, quote: UInt8)? {
      let names: [[UInt8]] = ["ulx", "uly", "lrx", "lry"].map { Array($0.utf8) }
      guard let first = attributes.firstIndex(where: { $0.name == names[0] }), first + 4 <= attributes.count
      else { return nil }
      var quote: UInt8 = 0
      var start = -1
      var end = -1
      for offset in 0..<4 {
        let attribute = attributes[first + offset]
        guard attribute.name == names[offset], let value = attribute.value, value.start > 0 else { return nil }
        let mark = text[value.start - 1]
        guard mark == 34 || mark == 39, quote == 0 || quote == mark else { return nil }
        quote = mark
        if offset == 0 { start = value.start }
        end = value.start + value.bytes.count
      }
      return (start, end, quote)
    }

    /// A zone's region as its tag writes it: its corners (`ulx uly lrx
    /// lry`), else the box around its `points` ("x,y x,y …"), validated
    /// against `surface` and normalized into the 0–1000 display space; nil
    /// where it writes neither.
    static func written(
      _ attributes: [(name: [UInt8], value: Value?)], surface: Surface = .standard
    ) -> Named? {
      if let ulxAttr = value(of: "ulx", in: attributes) {
        guard surface.isValid,
          let surfaceW = validSpan(surface.ulx, surface.lrx),
          let surfaceH = validSpan(surface.uly, surface.lry),
          let ulxAttr, let left = coordinate(ulxAttr.bytes),
          let ulyAttr = value(of: "uly", in: attributes), let ulyAttr, let top = coordinate(ulyAttr.bytes),
          let lrxAttr = value(of: "lrx", in: attributes), let lrxAttr, let right = coordinate(lrxAttr.bytes),
          let lryAttr = value(of: "lry", in: attributes), let lryAttr, let bottom = coordinate(lryAttr.bytes)
        else { return .invalid }
        return checkedOnSurface(
          left: left, top: top, right: right, bottom: bottom, surface: surface, surfaceW: surfaceW,
          surfaceH: surfaceH)
      }
      if let pointsAttr = value(of: "points", in: attributes) {
        // Each pair's comma read as a space: "x y x y …".
        guard surface.isValid,
          let surfaceW = validSpan(surface.ulx, surface.lrx),
          let surfaceH = validSpan(surface.uly, surface.lry),
          let pointsAttr,
          let rawValues = coordinates(pointsAttr.bytes.map { $0 == 44 ? 32 : $0 }),
          rawValues.count >= 6, rawValues.count % 2 == 0
        else { return .invalid }
        var left = rawValues[0]
        var top = rawValues[1]
        var right = rawValues[0]
        var bottom = rawValues[1]
        var normalizedPoints: [Int] = []
        normalizedPoints.reserveCapacity(rawValues.count)
        var index = 0
        while index + 1 < rawValues.count {
          let px = rawValues[index]
          let py = rawValues[index + 1]
          guard px >= surface.ulx, px <= surface.lrx, py >= surface.uly, py <= surface.lry else {
            return .invalid
          }
          left = min(left, px)
          right = max(right, px)
          top = min(top, py)
          bottom = max(bottom, py)
          let nx = max(0, min(1000, Int(((px - surface.ulx) / surfaceW * 1000.0).rounded())))
          let ny = max(0, min(1000, Int(((py - surface.uly) / surfaceH * 1000.0).rounded())))
          normalizedPoints.append(nx)
          normalizedPoints.append(ny)
          index += 2
        }
        return checkedOnSurface(
          left: left, top: top, right: right, bottom: bottom, surface: surface, surfaceW: surfaceW,
          surfaceH: surfaceH, points: normalizedPoints, rawPoints: rawValues)
      }
      return nil
    }

    static func checkedOnSurface(
      left: Double, top: Double, right: Double, bottom: Double,
      surface: Surface, surfaceW: Double, surfaceH: Double,
      points: [Int] = [], rawPoints: [Double] = []
    ) -> Named {
      guard left >= surface.ulx, top >= surface.uly, right <= surface.lrx, bottom <= surface.lry,
        right > left, bottom > top
      else { return .invalid }
      let normLeft = (left - surface.ulx) / surfaceW * 1000.0
      let normTop = (top - surface.uly) / surfaceH * 1000.0
      let normRight = (right - surface.ulx) / surfaceW * 1000.0
      let normBottom = (bottom - surface.uly) / surfaceH * 1000.0
      guard normLeft.isFinite, normTop.isFinite, normRight.isFinite, normBottom.isFinite else {
        return .invalid
      }
      let x = max(0, min(999, Int(normLeft.rounded())))
      let y = max(0, min(999, Int(normTop.rounded())))
      let xEnd = max(x + 1, min(1000, Int(normRight.rounded())))
      let yEnd = max(y + 1, min(1000, Int(normBottom.rounded())))
      return .region(
        MarkupRegion(
          x: x, y: y, width: xEnd - x, height: yEnd - y, points: points,
          surfaceULX: surface.ulx, surfaceULY: surface.uly, surfaceLRX: surface.lrx, surfaceLRY: surface.lry,
          rawPoints: rawPoints,
          rawULX: rawPoints.isEmpty ? left : nil, rawULY: rawPoints.isEmpty ? top : nil,
          rawLRX: rawPoints.isEmpty ? right : nil, rawLRY: rawPoints.isEmpty ? bottom : nil))
    }

    /// The zones the code writes, each with an id and a region: "id x y w h"
    /// a ";", as a page's `data-zones` lists them.
    static func writtenZones(_ text: [UInt8]) -> String {
      var entries: [String] = []
      var stack: [Tag] = []
      var surfaces: [(depth: Int, surface: Surface)] = []
      for tag in tags(text) {
        if tag.kind == .close {
          if let index = stack.lastIndex(where: { sameName($0, tag, in: text) }) {
            stack.removeSubrange(index..<stack.count)
            while let last = surfaces.last, last.depth >= index {
              surfaces.removeLast()
            }
          }
          continue
        }
        let currentSurface = surfaces.last?.surface ?? .standard
        if tag.kind == .open {
          let depth = stack.count
          stack.append(tag)
          if isTag(tag, named: "surface", in: text) {
            surfaces.append((depth, parseSurface(of: tag, in: text)))
          }
        }
        guard isTag(tag, named: "zone", in: text) else { continue }
        let attributes = self.attributes(of: tag, in: text)
        guard let id = value(of: "xml:id", in: attributes), let id, !id.bytes.isEmpty,
          case .some(.region(let region)) = written(attributes, surface: currentSurface)
        else { continue }
        entries.append(stringJoin(
          [String(decoding: decodeXMLEntities(id.bytes), as: UTF8.self), intToString(region.x), intToString(region.y),
           intToString(region.width), intToString(region.height)], separator: " "))
      }
      return stringJoin(entries, separator: ";")
    }

    /// A box inside the image, of some size; anything else names nothing.
    static func checked(x: Int, y: Int, width: Int, height: Int) -> Named {
      guard x >= 0, x < 1000, y >= 0, y < 1000,
        width > 0, height > 0,
        width <= 1000 - x, height <= 1000 - y
      else { return .invalid }
      return .region(MarkupRegion(x: x, y: y, width: width, height: height))
    }

    /// A zone the page names, from its `data-zones`.
    static func zone(_ id: String, in zones: String) -> Named {
      for entry in stringSplit(zones, separator: ";") {
        let fields = stringSplit(entry, separator: " ").filter { !stringIsEmpty($0) }
        guard fields.count == 5, stringEquals(fields[0], id) else { continue }
        guard let x = parseInt(fields[1]), let y = parseInt(fields[2]), let width = parseInt(fields[3]),
          let height = parseInt(fields[4])
        else { return .invalid }
        return checked(x: x, y: y, width: width, height: height)
      }
      return .invalid
    }

    /// The tag's attributes, each its name and its value (nil: a value
    /// still being typed, its quote not closed).
    static func attributes(of tag: Tag, in text: [UInt8]) -> [(name: [UInt8], value: Value?)] {
      var found: [(name: [UInt8], value: Value?)] = []
      var i = tag.nameEnd
      let end = min(tag.end + 1, text.count)
      while i < end {
        while i < end, isSpace(text[i]) || text[i] == 47 || text[i] == 62 { i += 1 }
        let nameStart = i
        while i < end, !isSpace(text[i]), text[i] != 61, text[i] != 62, text[i] != 47 { i += 1 }
        guard i > nameStart else { break }
        let name = Array(text[nameStart..<i])
        while i < end, isSpace(text[i]) { i += 1 }
        guard i < end, text[i] == 61 else {  // "="
          found.append((name, Value(bytes: [], start: i)))
          continue
        }
        i += 1
        while i < end, isSpace(text[i]) { i += 1 }
        guard i < end, text[i] == 34 || text[i] == 39 else {
          found.append((name, nil))
          continue
        }
        let quote = text[i]
        i += 1
        let valueStart = i
        while i < end, text[i] != quote { i += 1 }
        if i < end {
          found.append((name, Value(bytes: Array(text[valueStart..<i]), start: valueStart)))
          i += 1
        } else {
          found.append((name, nil))
        }
      }
      return found
    }

    /// An attribute's value: its bytes, and where the first stands.
    struct Value {
      let bytes: [UInt8]
      let start: Int
    }

    /// The attribute's value: absent (nil), being typed (`.some(nil)`), or
    /// its bytes.
    static func value(of name: StaticString, in attributes: [(name: [UInt8], value: Value?)]) -> Value?? {
      let wanted = name.withUTF8Buffer { Array($0) }
      for attribute in attributes where attribute.name == wanted {
        return .some(attribute.value)
      }
      return nil
    }

    /// Whole numbers separated by spaces; nil for anything else.
    static func numbers(_ bytes: [UInt8]) -> [Int]? {
      var values: [Int] = []
      var current = -1
      for byte in bytes {
        if byte >= 48 && byte <= 57 {
          current = (current < 0 ? 0 : current * 10) + Int(byte - 48)
          if current > 1_000_000 { return nil }
        } else if isSpace(byte) {
          if current >= 0 { values.append(current) }
          current = -1
        } else {
          return nil
        }
      }
      if current >= 0 { values.append(current) }
      return values
    }

    /// One finite, bounded coordinate from an attribute's bytes; nil for
    /// anything else.
    static func coordinate(_ bytes: [UInt8]) -> Double? {
      guard let values = coordinates(bytes), values.count == 1 else { return nil }
      return values[0]
    }

    /// Space-separated finite, bounded coordinates; nil for any invalid token.
    static func coordinates(_ bytes: [UInt8]) -> [Double]? {
      var values: [Double] = []
      let count = bytes.count
      var i = 0
      while i < count {
        while i < count, isSpace(bytes[i]) { i += 1 }
        let start = i
        while i < count, !isSpace(bytes[i]) { i += 1 }
        if i > start {
          let token = String(decoding: bytes[start..<i], as: UTF8.self)
          guard let value = parseDouble(token), isBounded(value) else { return nil }
          values.append(value)
        }
      }
      return values
    }
  }
