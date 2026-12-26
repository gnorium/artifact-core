import EmbeddedSwiftUtilities

/// What an image service's `info.json` advertises (IIIF Image API 2 and
/// 3): the image's size, its tiles' dimensions and the scale factors they are
/// cut at, the whole-image sizes it lists, the largest request it serves, and
/// whether it serves WebP.
struct ServiceInfo: Sendable {
  let width: Int
  let height: Int
  /// Its tiles' width; nil where it advertises none (whole images only).
  let tileWidth: Int?
  /// Its tiles' height (defaults to `tileWidth` when omitted in `info.json`);
  /// nil where it advertises none.
  let tileHeight: Int?
  /// The scale factors its tiles are cut at (`tiles[0].scaleFactors`).
  let scaleFactors: [Int]
  /// The widths of the sizes it lists (`sizes`).
  let sizes: [Int]
  /// The largest request it serves (`maxWidth`, `maxHeight`, `maxArea`).
  let maxWidth: Int?
  let maxHeight: Int?
  let maxArea: Int?
  let format: String

  /// The format every IIIF image service serves (the API requires `jpg`
  /// at every compliance level).
  static let defaultFormat = "jpg"
  /// Smallest sane IIIF tile dimension in pixels: refuses degenerate
  /// `width: 1` or `height: 1` feeds from external `info.json` documents that
  /// would blow up tile grids.
  static let minimumTileWidth = 64
  /// Maximum tiles `visibleTiles` will allocate in one pass (256 covers a 4K
  /// viewport at 256 px tiles with headroom while preventing OOM grids).
  static let maxVisibleTiles = 256

  /// What `json` advertises; nil where it is not an `info.json` (a refusal,
  /// a network error the fetch bridge answers with an error object).
  static func parse(_ json: String) -> ServiceInfo? {
    guard case .success(let members) = parseJSONObjectMembers(json) else { return nil }
    var width: Int?
    var height: Int?
    var seenWidth = false
    var seenHeight = false
    var sizesRaw: String?
    var tilesRaw: String?
    var maxWidth: Int?
    var maxHeight: Int?
    var maxArea: Int?
    var seenMaxWidth = false
    var seenMaxHeight = false
    var seenMaxArea = false
    var extraFormatsRaw: String?
    var profileRaw: String?
    for (key, raw) in members {
      if stringEquals(key, "width") {
        if !seenWidth {
          seenWidth = true
          width = parseInt(raw)
        }
      } else if stringEquals(key, "height") {
        if !seenHeight {
          seenHeight = true
          height = parseInt(raw)
        }
      } else if stringEquals(key, "sizes") {
        if case .none = sizesRaw { sizesRaw = raw }
      } else if stringEquals(key, "tiles") {
        if case .none = tilesRaw { tilesRaw = raw }
      } else if stringEquals(key, "maxWidth") {
        if !seenMaxWidth {
          seenMaxWidth = true
          maxWidth = parseInt(raw)
        }
      } else if stringEquals(key, "maxHeight") {
        if !seenMaxHeight {
          seenMaxHeight = true
          maxHeight = parseInt(raw)
        }
      } else if stringEquals(key, "maxArea") {
        if !seenMaxArea {
          seenMaxArea = true
          maxArea = parseInt(raw)
        }
      } else if stringEquals(key, "extraFormats") {
        if case .none = extraFormatsRaw { extraFormatsRaw = raw }
      } else if stringEquals(key, "profile") {
        if case .none = profileRaw { profileRaw = raw }
      }
    }
    guard let width, let height, width > 0, height > 0 else { return nil }

    var sizeWidths: [Int] = []
    if let sizesRaw {
      for entry in jsonArrayElements(sizesRaw) {
        if let value = extractJSONInt(entry, key: "width"), value > 0 {
          sizeWidths.append(value)
        }
      }
    }

    var tileWidth: Int?
    var tileHeight: Int?
    var factors: [Int] = []
    if let tilesRaw, let firstTile = jsonArrayElements(tilesRaw).first {
      var parsedWidth: Int?
      var seenTileWidth = false
      var hasHeightKey = false
      var parsedHeight: Int?
      var scaleFactorsRaw: String?
      for (key, raw) in jsonObjectMembers(firstTile) {
        if stringEquals(key, "width") {
          if !seenTileWidth {
            seenTileWidth = true
            parsedWidth = parseInt(raw)
          }
        } else if stringEquals(key, "height") {
          if !hasHeightKey {
            hasHeightKey = true
            parsedHeight = parseInt(raw)
          }
        } else if stringEquals(key, "scaleFactors") {
          if case .none = scaleFactorsRaw { scaleFactorsRaw = raw }
        }
      }
      if let side = parsedWidth, side >= Self.minimumTileWidth {
        let resolvedHeight: Int?
        if hasHeightKey {
          if let h = parsedHeight, h >= Self.minimumTileWidth {
            resolvedHeight = h
          } else {
            resolvedHeight = nil
          }
        } else {
          resolvedHeight = side
        }
        if let h = resolvedHeight {
          tileWidth = side
          tileHeight = h
          if let scaleFactorsRaw {
            for element in jsonArrayElements(scaleFactorsRaw) {
              if let value = parseInt(element), value > 0 { factors.append(value) }
            }
          }
        }
      }
    }

    let format = Self.supportsWebP(extraFormatsRaw: extraFormatsRaw, profileRaw: profileRaw)
      ? "webp" : defaultFormat
    return ServiceInfo(
      width: width, height: height, tileWidth: tileWidth, tileHeight: tileHeight, scaleFactors: factors,
      sizes: sizeWidths, maxWidth: maxWidth, maxHeight: maxHeight, maxArea: maxArea, format: format)
  }

  /// Whether a JSON array literal contains an exact decoded string matching `target`.
  private static func jsonArrayContainsString(_ rawArray: String, _ target: String) -> Bool {
    for element in jsonArrayElements(rawArray) {
      if let decoded = jsonStringLiteral(element), stringEquals(decoded, target) {
        return true
      }
    }
    return false
  }

  /// Structural IIIF WebP capability check:
  /// - IIIF Image API 3.0: top-level `extraFormats` array containing `"webp"`.
  /// - IIIF Image API 2.x: top-level `profile` array containing an object with
  ///   a `formats` array containing `"webp"`.
  private static func supportsWebP(extraFormatsRaw: String?, profileRaw: String?) -> Bool {
    if let extraFormatsRaw, jsonArrayContainsString(extraFormatsRaw, "webp") {
      return true
    }
    if let profileRaw {
      for entry in jsonArrayElements(profileRaw) {
        for (key, raw) in jsonObjectMembers(entry) where stringEquals(key, "formats") {
          if jsonArrayContainsString(raw, "webp") {
            return true
          }
        }
      }
    }
    return false
  }

  private static func isWhitespace(_ byte: UInt8) -> Bool {
    byte == 32 || byte == 9 || byte == 10 || byte == 13
  }

  /// The whole number `text` begins with, ASCII whitespace before it skipped;
  /// nil if no digits or if the number overflows `Int`.
  static func leadingInt(_ text: String) -> Int? {
    leadingInt(in: Array(text.utf8), from: 0)
  }

  private static func leadingInt(in bytes: [UInt8], from start: Int) -> Int? {
    var cursor = start
    while cursor < bytes.count && isWhitespace(bytes[cursor]) { cursor += 1 }
    var value = 0
    var digits = 0
    while cursor < bytes.count {
      let byte = bytes[cursor]
      guard byte >= 48 && byte <= 57 else { break }
      let (timesTen, mulOverflow) = value.multipliedReportingOverflow(by: 10)
      if mulOverflow { return nil }
      let (next, addOverflow) = timesTen.addingReportingOverflow(Int(byte - 48))
      if addOverflow { return nil }
      value = next
      digits += 1
      cursor += 1
    }
    return digits > 0 ? value : nil
  }
}

/// An image service's image as IIIF lays it out: tiles cut at the scale
/// factors the service advertises (a tile at scale factor `s` covers
/// `tileWidth · s` pixels of the full image and is asked for at
/// `ceil(width / s)` wide), and whole images at the sizes it lists. Every
/// URL it makes is one the service's `info.json` describes, so a tile asked
/// for twice—while preloading, after a zoom, by the next reader—is one
/// cached response, not a fresh crop the server renders again.
///
/// Nothing here is a tuned constant: the levels, the sizes and the limits
/// are the service's own, and where its `info.json` is not read, the whole
/// image is asked for at the powers of two of its width (the convention
/// IIIF pyramids are cut by), with no tiles.
///
/// Pure arithmetic, shared by the client's compositor and its tests.
struct TilePyramid: Sendable {
  /// The full image, in pixels.
  let width: Int
  let height: Int
  /// What its service advertises; nil before (or without) its `info.json`.
  let info: ServiceInfo?
  /// Its scale factors, finest first: the service's own (sorted and
  /// deduplicated), else the powers of two down to a level one pixel wide.
  let scaleFactors: [Int]
  /// The widths the whole image is asked for at, widest first: the sizes
  /// the service lists, else its levels' widths; only those it serves.
  let wholeLadder: [Int]

  init(width: Int, height: Int, info: ServiceInfo? = nil) {
    let clampedWidth = max(1, width)
    let clampedHeight = max(1, height)
    self.width = clampedWidth
    self.height = clampedHeight
    self.info = info
    let computedFactors = Self.computeScaleFactors(width: clampedWidth, info: info)
    self.scaleFactors = computedFactors
    self.wholeLadder = Self.computeWholeLadder(
      width: clampedWidth, height: clampedHeight, info: info, scaleFactors: computedFactors)
  }

  /// `ceil(value / factor)`.
  static func scaled(_ value: Int, by factor: Int) -> Int {
    let f = Int64(max(1, factor))
    let v = Int64(max(0, value))
    if v == 0 { return 0 }
    let result = 1 + (v - 1) / f
    return Int(min(result, Int64(Int.max)))
  }

  /// The width of its tiles; 0 where the service advertises none.
  var tileWidth: Int { info?.tileWidth ?? 0 }

  /// The height of its tiles (defaults to `tileWidth` when omitted); 0 where
  /// the service advertises none.
  var tileHeight: Int {
    guard tileWidth > 0 else { return 0 }
    return info?.tileHeight ?? tileWidth
  }

  /// Whether the service advertises tiles.
  var hasTiles: Bool { tileWidth > 0 && tileHeight > 0 }

  private static func computeScaleFactors(width: Int, info: ServiceInfo?) -> [Int] {
    if let info, !info.scaleFactors.isEmpty {
      let sorted = info.scaleFactors.sorted()
      var deduped: [Int] = []
      deduped.reserveCapacity(sorted.count)
      var lastSeen: Int?
      for factor in sorted where factor > 0 {
        if lastSeen != factor {
          deduped.append(factor)
          lastSeen = factor
        }
      }
      if !deduped.isEmpty { return deduped }
    }
    var factors = [1]
    while Self.scaled(width, by: factors[factors.count - 1]) > 1 {
      let (next, overflow) = factors[factors.count - 1].multipliedReportingOverflow(by: 2)
      if overflow || next <= 0 { break }
      factors.append(next)
    }
    return factors
  }

  private static func height(atWidth w: Int, imageWidth: Int, imageHeight: Int) -> Int {
    let (prod, overflow) = Int64(imageHeight).multipliedReportingOverflow(by: Int64(max(0, w)))
    if overflow { return Int.max }
    if prod == 0 { return 0 }
    let result = 1 + (prod - 1) / Int64(imageWidth)
    return Int(min(result, Int64(Int.max)))
  }

  /// The height of the image shown `w` wide.
  func height(atWidth w: Int) -> Int {
    Self.height(atWidth: w, imageWidth: width, imageHeight: height)
  }

  private static func serves(width w: Int, imageWidth: Int, imageHeight: Int, info: ServiceInfo?) -> Bool {
    guard w > 0, w <= imageWidth else { return false }
    let h = Self.height(atWidth: w, imageWidth: imageWidth, imageHeight: imageHeight)
    if let most = info?.maxWidth, w > most { return false }
    if let most = info?.maxHeight, h > most { return false }
    if let most = info?.maxArea {
      let (area, overflow) = Int64(w).multipliedReportingOverflow(by: Int64(h))
      if overflow || area > Int64(most) { return false }
    }
    return true
  }

  /// Whether the service serves the whole image `w` wide: no wider than the
  /// image (no upscaling) and within the largest request it advertises.
  func serves(width w: Int) -> Bool {
    Self.serves(width: w, imageWidth: width, imageHeight: height, info: info)
  }

  private static func computeWholeLadder(
    width: Int, height: Int, info: ServiceInfo?, scaleFactors: [Int]
  ) -> [Int] {
    var widths: [Int] = []
    if let info, !info.sizes.isEmpty {
      widths = info.sizes
    } else {
      widths.reserveCapacity(scaleFactors.count)
      for factor in scaleFactors { widths.append(Self.scaled(width, by: factor)) }
    }
    widths.sort(by: >)
    var ladder: [Int] = []
    ladder.reserveCapacity(widths.count)
    var lastSeen: Int?
    for candidate in widths {
      if lastSeen == candidate { continue }
      lastSeen = candidate
      if Self.serves(width: candidate, imageWidth: width, imageHeight: height, info: info) {
        ladder.append(candidate)
      }
    }
    return ladder
  }

  /// The width to ask for to show `needed` pixels across: the narrowest
  /// the service serves that is at least that wide and is not `unusable`,
  /// else the widest that is not; nil if every one is. Only widths under
  /// `below` when it is given.
  func wholeWidth(atLeast needed: Int, below: Int = Int.max, unusable: (Int) -> Bool) -> Int? {
    var enough: Int?
    var widest: Int?
    for rung in wholeLadder where rung < below && !unusable(rung) {
      if widest == nil { widest = rung }
      if rung >= needed { enough = rung }
    }
    return enough ?? widest
  }

  /// The scale factor the tiles are asked for at to show `needed` pixels
  /// across: the coarsest at which the image is at least that wide—never
  /// coarser than the screen—else the finest.
  func tileScale(needed: Int) -> Int {
    var chosen = scaleFactors.first ?? 1
    for factor in scaleFactors where Self.scaled(width, by: factor) >= needed && factor > chosen { chosen = factor }
    return chosen
  }

  /// The tile grid at a scale factor.
  func columns(scale: Int) -> Int {
    guard hasTiles, scale > 0 else { return 0 }
    let (span, overflow) = Int64(tileWidth).multipliedReportingOverflow(by: Int64(scale))
    guard !overflow, span > 0 else { return 0 }
    let result = 1 + (Int64(width) - 1) / span
    return Int(min(result, Int64(Int.max)))
  }

  func rows(scale: Int) -> Int {
    guard hasTiles, scale > 0 else { return 0 }
    let (span, overflow) = Int64(tileHeight).multipliedReportingOverflow(by: Int64(scale))
    guard !overflow, span > 0 else { return 0 }
    let result = 1 + (Int64(height) - 1) / span
    return Int(min(result, Int64(Int.max)))
  }

  /// A tile's region of the full image (the last row and column are cut
  /// at its edge).
  func region(scale: Int, column: Int, row: Int) -> (x: Int, y: Int, width: Int, height: Int) {
    guard hasTiles else { return (0, 0, 0, 0) }
    let safeScale = Int64(max(1, scale))
    let (spanX, spanXOverflow) = Int64(tileWidth).multipliedReportingOverflow(by: safeScale)
    let (spanY, spanYOverflow) = Int64(tileHeight).multipliedReportingOverflow(by: safeScale)
    guard !spanXOverflow, !spanYOverflow, spanX > 0, spanY > 0 else { return (0, 0, 0, 0) }
    let (x, xOverflow) = Int64(max(0, column)).multipliedReportingOverflow(by: spanX)
    let (y, yOverflow) = Int64(max(0, row)).multipliedReportingOverflow(by: spanY)
    guard !xOverflow, !yOverflow else { return (0, 0, 0, 0) }
    let w = max(0, min(spanX, Int64(width) - x))
    let h = max(0, min(spanY, Int64(height) - y))
    return (
      Int(min(x, Int64(Int.max))),
      Int(min(y, Int64(Int.max))),
      Int(min(w, Int64(Int.max))),
      Int(min(h, Int64(Int.max)))
    )
  }

  /// A tile's URL from a precomputed region box: its region in full-image
  /// pixels, its width at its scale.
  func tileURL(
    service: String, scale: Int, box: (x: Int, y: Int, width: Int, height: Int), format: String
  ) -> String {
    TileURL.appendingPath(
      stringJoin(
        [
          intToString(box.x), ",", intToString(box.y), ",", intToString(box.width), ",",
          intToString(box.height), "/", intToString(Self.scaled(box.width, by: scale)), ",/0/default.", format,
        ], separator: ""),
      to: service)
  }

  /// A tile's URL: its region in full-image pixels, its width at its scale.
  func tileURL(service: String, scale: Int, column: Int, row: Int, format: String) -> String {
    tileURL(service: service, scale: scale, box: region(scale: scale, column: column, row: row), format: format)
  }

  /// The whole image at a width, in one request.
  func wholeURL(service: String, width: Int, format: String) -> String {
    TileURL.appendingPath(
      stringJoin(["full/", intToString(width), ",/0/default.", format], separator: ""),
      to: service)
  }

  private static func clampedFloorInt(_ value: Double, min lower: Int, max upper: Int) -> Int {
    guard value.isFinite else { return value < 0 ? lower : upper }
    let rounded = value.rounded(.down)
    if rounded <= Double(lower) { return lower }
    if rounded >= Double(upper) { return upper }
    return Int(rounded)
  }

  private static func clampedCeilInt(_ value: Double, min lower: Int, max upper: Int) -> Int {
    guard value.isFinite else { return value < 0 ? lower : upper }
    let rounded = value.rounded(.up)
    if rounded <= Double(lower) { return lower }
    if rounded >= Double(upper) { return upper }
    return Int(rounded)
  }

  private enum VisibleTilesResult {
    case empty
    case exceedsCap
    case tiles([(column: Int, row: Int)])
  }

  private func computeVisibleTiles(
    scale: Int, panX: Double, panY: Double, zoom: Double, viewportWidth: Double, viewportHeight: Double
  ) -> VisibleTilesResult {
    guard hasTiles, scale > 0, zoom > 0, zoom.isFinite, panX.isFinite, panY.isFinite,
      viewportWidth > 0, viewportWidth.isFinite, viewportHeight > 0, viewportHeight.isFinite
    else { return .empty }
    let spanX = Double(tileWidth) * Double(scale) * zoom
    let spanY = Double(tileHeight) * Double(scale) * zoom
    guard spanX > 0, spanX.isFinite, spanY > 0, spanY.isFinite else { return .empty }
    let columns = columns(scale: scale)
    let rows = rows(scale: scale)
    guard columns > 0, rows > 0 else { return .empty }
    let firstColumn = Self.clampedFloorInt((0 - panX) / spanX, min: 0, max: columns)
    let lastColumn = Self.clampedCeilInt((viewportWidth - panX) / spanX, min: 0, max: columns) - 1
    let firstRow = Self.clampedFloorInt((0 - panY) / spanY, min: 0, max: rows)
    let lastRow = Self.clampedCeilInt((viewportHeight - panY) / spanY, min: 0, max: rows) - 1
    guard firstColumn <= lastColumn, firstRow <= lastRow else { return .empty }
    let colCount = lastColumn - firstColumn + 1
    let rowCount = lastRow - firstRow + 1
    let (tileCount, overflow) = colCount.multipliedReportingOverflow(by: rowCount)
    guard !overflow, tileCount <= ServiceInfo.maxVisibleTiles else { return .exceedsCap }
    let middleX = viewportWidth / 2 - panX
    let middleY = viewportHeight / 2 - panY
    var found: [(column: Int, row: Int, distance: Double)] = []
    for row in firstRow...lastRow {
      for column in firstColumn...lastColumn {
        let box = region(scale: scale, column: column, row: row)
        let dx = (Double(box.x) + Double(box.width) / 2) * zoom - middleX
        let dy = (Double(box.y) + Double(box.height) / 2) * zoom - middleY
        found.append((column, row, dx * dx + dy * dy))
      }
    }
    found.sort { $0.distance < $1.distance }
    return .tiles(found.map { ($0.column, $0.row) })
  }

  /// The tiles at a scale factor the view shows (`panX`, `panY`: where the
  /// image's corner is in the viewport; `zoom`: viewport pixels to one image
  /// pixel), nearest its middle first: the order they are asked for, so
  /// what the reader looks at arrives first.
  func visibleTiles(
    scale: Int, panX: Double, panY: Double, zoom: Double, viewportWidth: Double, viewportHeight: Double
  ) -> [(column: Int, row: Int)] {
    switch computeVisibleTiles(
      scale: scale, panX: panX, panY: panY, zoom: zoom,
      viewportWidth: viewportWidth, viewportHeight: viewportHeight)
    {
    case .tiles(let tiles): return tiles
    case .empty, .exceedsCap: return []
    }
  }

  /// Selects visible tiles starting at `tileScale(needed:)` and stepping
  /// through progressively coarser advertised `scaleFactors` whenever the
  /// visible grid exceeds `ServiceInfo.maxVisibleTiles`, preserving the
  /// allocation cap while avoiding blank viewports on high-res displays.
  func fittedVisibleTiles(
    needed: Int,
    panX: Double, panY: Double, zoom: Double,
    viewportWidth: Double, viewportHeight: Double
  ) -> (scale: Int, tiles: [(column: Int, row: Int)])? {
    guard hasTiles else { return nil }
    let ideal = tileScale(needed: needed)
    for factor in scaleFactors where factor >= ideal {
      switch computeVisibleTiles(
        scale: factor, panX: panX, panY: panY, zoom: zoom,
        viewportWidth: viewportWidth, viewportHeight: viewportHeight)
      {
      case .tiles(let tiles):
        return (factor, tiles)
      case .exceedsCap:
        continue
      case .empty:
        return nil
      }
    }
    return nil
  }

  /// The service's base: its id with a trailing path slash removed while
  /// preserving any query string or fragment.
  static func base(_ service: String) -> String {
    TileURL.normalizedServiceBase(service)
  }
}
