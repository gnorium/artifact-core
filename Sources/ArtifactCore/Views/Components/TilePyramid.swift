import EmbeddedSwiftUtilities

/// The IIIF Image API major version advertised by an `info.json` document.
enum IIIFVersion: Sendable, Equatable {
  case v2
  case v3
}

/// An advertised whole-image size pair (`sizes[i].width`, `sizes[i].height`).
struct AdvertisedSize: Sendable, Equatable {
  let width: Int
  let height: Int
}

/// A single tile geometry group from `tiles[i]` in `info.json`.
struct TileConfig: Sendable, Equatable {
  let width: Int
  let height: Int
  let scaleFactors: [Int]
}

/// What an image service's `info.json` advertises (IIIF Image API 2 and
/// 3): the API version, the image's size, all tile configurations and scale
/// factors they are cut at, the whole-image `(width, height)` size pairs it
/// lists, the largest request it serves, whether arbitrary width-only sizes
/// are supported, and whether it serves WebP.
struct ServiceInfo: Sendable {
  let version: IIIFVersion
  let width: Int
  let height: Int
  /// Every valid tile configuration advertised in `tiles`.
  let tileConfigs: [TileConfig]
  /// Every valid whole-image `(width, height)` pair advertised in `sizes`.
  let advertisedSizes: [AdvertisedSize]
  /// The largest request it serves (`maxWidth`, `maxHeight`, `maxArea`).
  let maxWidth: Int?
  let maxHeight: Int?
  /// 64-bit area limit so values exceeding `Int32.max` (e.g. `2_500_000_000`)
  /// are enforced identically on 32-bit wasm32 and 64-bit servers.
  let maxArea: Int64?
  /// True when a `maxWidth`, `maxHeight`, or `maxArea` key was present in
  /// `info.json` but malformed, non-positive, null, or overflowing. Conservatively
  /// rejects requests instead of silently treating the cap as unlimited.
  let hasInvalidMaxLimit: Bool
  /// Whether the service accepts arbitrary `w,` size requests (IIIF level 1/2
  /// or explicit `sizeByW`). False on IIIF Image API 3.0 `level0` and on
  /// services advertising only `sizeByWh`.
  let supportsArbitrarySizes: Bool
  /// Whether the service accepts arbitrary `,h` proportional height requests
  /// (IIIF level 1/2 or explicit `sizeByH`).
  let supportsSizeByH: Bool
  /// Whether the service accepts arbitrary `w,h` size requests (IIIF level 2
  /// or explicit `sizeByWh`).
  let supportsSizeByWh: Bool
  let format: String

  /// The primary tile group's width; nil where it advertises none.
  var tileWidth: Int? { tileConfigs.first?.width }
  /// The primary tile group's height (defaults to `tileWidth` when omitted in
  /// `info.json`); nil where it advertises none.
  var tileHeight: Int? { tileConfigs.first?.height }
  /// The primary tile group's scale factors (`tiles[0].scaleFactors`).
  var scaleFactors: [Int] { tileConfigs.first?.scaleFactors ?? [] }
  /// The widths of the sizes it lists (`sizes`).
  var sizes: [Int] { advertisedSizes.map { $0.width } }

  init(
    version: IIIFVersion = .v2,
    width: Int,
    height: Int,
    tileWidth: Int? = nil,
    tileHeight: Int? = nil,
    scaleFactors: [Int] = [],
    sizes: [Int] = [],
    advertisedSizes: [AdvertisedSize]? = nil,
    tileConfigs: [TileConfig]? = nil,
    maxWidth: Int? = nil,
    maxHeight: Int? = nil,
    maxArea: Int64? = nil,
    hasInvalidMaxLimit: Bool = false,
    supportsArbitrarySizes: Bool = true,
    supportsSizeByH: Bool? = nil,
    supportsSizeByWh: Bool = false,
    format: String = ServiceInfo.defaultFormat
  ) {
    self.version = version
    self.width = width
    self.height = height
    if let tileConfigs {
      self.tileConfigs = tileConfigs
    } else if let tileWidth {
      self.tileConfigs = [TileConfig(width: tileWidth, height: tileHeight ?? tileWidth, scaleFactors: scaleFactors)]
    } else {
      self.tileConfigs = []
    }
    if let advertisedSizes {
      self.advertisedSizes = advertisedSizes
    } else {
      let safeW = max(1, width)
      var pairs: [AdvertisedSize] = []
      pairs.reserveCapacity(sizes.count)
      for w in sizes where w > 0 {
        pairs.append(
          AdvertisedSize(
            width: w,
            height: TilePyramid.computedHeight(atWidth: w, imageWidth: safeW, imageHeight: max(1, height))))
      }
      self.advertisedSizes = pairs
    }
    self.maxWidth = maxWidth
    self.maxHeight = maxHeight
    self.maxArea = maxArea
    self.hasInvalidMaxLimit = hasInvalidMaxLimit
    self.supportsArbitrarySizes = supportsArbitrarySizes
    self.supportsSizeByH = supportsSizeByH ?? supportsArbitrarySizes
    self.supportsSizeByWh = supportsSizeByWh
    self.format = format
  }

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
    var contextRaw: String?
    var typeRaw: String?
    var sizesRaw: String?
    var tilesRaw: String?
    var maxWidth: Int?
    var maxHeight: Int?
    var maxArea: Int64?
    var seenMaxWidth = false
    var seenMaxHeight = false
    var seenMaxArea = false
    var hasInvalidMaxLimit = false
    var extraFormatsRaw: String?
    var extraFeaturesRaw: String?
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
      } else if stringEquals(key, "@context") {
        if case .none = contextRaw { contextRaw = raw }
      } else if stringEquals(key, "type") {
        if case .none = typeRaw { typeRaw = raw }
      } else if stringEquals(key, "sizes") {
        if case .none = sizesRaw { sizesRaw = raw }
      } else if stringEquals(key, "tiles") {
        if case .none = tilesRaw { tilesRaw = raw }
      } else if stringEquals(key, "maxWidth") {
        if !seenMaxWidth {
          seenMaxWidth = true
          if let parsed = Self.parsePositiveIntCapped(raw) {
            maxWidth = parsed
          } else {
            hasInvalidMaxLimit = true
          }
        }
      } else if stringEquals(key, "maxHeight") {
        if !seenMaxHeight {
          seenMaxHeight = true
          if let parsed = Self.parsePositiveIntCapped(raw) {
            maxHeight = parsed
          } else {
            hasInvalidMaxLimit = true
          }
        }
      } else if stringEquals(key, "maxArea") {
        if !seenMaxArea {
          seenMaxArea = true
          if let parsed = parseInt64(raw), parsed > 0 {
            maxArea = parsed
          } else {
            hasInvalidMaxLimit = true
          }
        }
      } else if stringEquals(key, "extraFormats") {
        if case .none = extraFormatsRaw { extraFormatsRaw = raw }
      } else if stringEquals(key, "extraFeatures") {
        if case .none = extraFeaturesRaw { extraFeaturesRaw = raw }
      } else if stringEquals(key, "profile") {
        if case .none = profileRaw { profileRaw = raw }
      }
    }
    guard let width, let height, width > 0, height > 0 else { return nil }

    let version = Self.detectVersion(contextRaw: contextRaw, typeRaw: typeRaw, profileRaw: profileRaw)
    // IIIF Image API 2.1 profile objects may declare `maxWidth`, `maxHeight`,
    // and `maxArea` inside the `profile` array. Merge with `min` so
    // no advertised limit is ever relaxed.
    if version == .v2, let profileRaw {
      for entry in jsonArrayElements(profileRaw) {
        for (key, raw) in jsonObjectMembers(entry) {
          if stringEquals(key, "maxWidth") {
            if let parsed = Self.parsePositiveIntCapped(raw) {
              maxWidth = maxWidth.map { min($0, parsed) } ?? parsed
            } else {
              hasInvalidMaxLimit = true
            }
          } else if stringEquals(key, "maxHeight") {
            if let parsed = Self.parsePositiveIntCapped(raw) {
              maxHeight = maxHeight.map { min($0, parsed) } ?? parsed
            } else {
              hasInvalidMaxLimit = true
            }
          } else if stringEquals(key, "maxArea") {
            if let parsed = parseInt64(raw), parsed > 0 {
              maxArea = maxArea.map { min($0, parsed) } ?? parsed
            } else {
              hasInvalidMaxLimit = true
            }
          }
        }
      }
    }
    let sizeSupport = Self.detectSizeSupport(
      version: version, profileRaw: profileRaw, extraFeaturesRaw: extraFeaturesRaw)

    var sizePairs: [AdvertisedSize] = []
    if let sizesRaw {
      for entry in jsonArrayElements(sizesRaw) {
        var parsedW: Int?
        var parsedH: Int?
        var seenW = false
        var seenH = false
        for (key, raw) in jsonObjectMembers(entry) {
          if stringEquals(key, "width") {
            if !seenW {
              seenW = true
              parsedW = parseInt(raw)
            }
          } else if stringEquals(key, "height") {
            if !seenH {
              seenH = true
              parsedH = parseInt(raw)
            }
          }
        }
        guard let w = parsedW, w > 0 else { continue }
        let h: Int
        if let explicitH = parsedH, explicitH > 0 {
          h = explicitH
        } else if seenH {
          continue
        } else {
          h = TilePyramid.computedHeight(atWidth: w, imageWidth: width, imageHeight: height)
        }
        sizePairs.append(AdvertisedSize(width: w, height: h))
      }
    }

    var configs: [TileConfig] = []
    if let tilesRaw {
      for tileEntry in jsonArrayElements(tilesRaw) {
        var parsedWidth: Int?
        var seenTileWidth = false
        var hasHeightKey = false
        var parsedHeight: Int?
        var scaleFactorsRaw: String?
        for (key, raw) in jsonObjectMembers(tileEntry) {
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
        guard let side = parsedWidth, side >= Self.minimumTileWidth else { continue }
        let resolvedHeight: Int
        if hasHeightKey {
          guard let h = parsedHeight, h >= Self.minimumTileWidth else { continue }
          resolvedHeight = h
        } else {
          resolvedHeight = side
        }
        var factors: [Int] = []
        if let scaleFactorsRaw {
          for element in jsonArrayElements(scaleFactorsRaw) {
            if let value = parseInt(element), value > 0 { factors.append(value) }
          }
        }
        configs.append(TileConfig(width: side, height: resolvedHeight, scaleFactors: factors))
      }
    }

    let format = Self.supportsWebP(extraFormatsRaw: extraFormatsRaw, profileRaw: profileRaw)
      ? "webp" : defaultFormat
    return ServiceInfo(
      version: version,
      width: width,
      height: height,
      advertisedSizes: sizePairs,
      tileConfigs: configs,
      maxWidth: maxWidth,
      maxHeight: maxHeight,
      maxArea: maxArea,
      hasInvalidMaxLimit: hasInvalidMaxLimit,
      supportsArbitrarySizes: sizeSupport.sizeByW,
      supportsSizeByH: sizeSupport.sizeByH,
      supportsSizeByWh: sizeSupport.sizeByWh,
      format: format)
  }

  /// Parses a positive integer cap via 64-bit `parseInt64`, saturating values
  /// above `Int.max` on WASI32 to `Int.max` so valid caps never misreport as
  /// malformed.
  private static func parsePositiveIntCapped(_ raw: String) -> Int? {
    guard let parsed = parseInt64(raw), parsed > 0 else { return nil }
    return parsed > Int64(Int.max) ? Int.max : Int(parsed)
  }

  /// Detects IIIF Image API 2 vs 3 from `type`, `@context`, and `profile`.
  private static func detectVersion(
    contextRaw: String?, typeRaw: String?, profileRaw: String?
  ) -> IIIFVersion {
    if let typeRaw, let decodedType = jsonStringLiteral(typeRaw), stringEquals(decodedType, "ImageService3") {
      return .v3
    }
    if let contextRaw {
      if let decoded = jsonStringLiteral(contextRaw) {
        if stringContains(decoded, "/api/image/3/") { return .v3 }
        if stringContains(decoded, "/api/image/2/") { return .v2 }
      } else {
        for element in jsonArrayElements(contextRaw) {
          if let decoded = jsonStringLiteral(element) {
            if stringContains(decoded, "/api/image/3/") { return .v3 }
            if stringContains(decoded, "/api/image/2/") { return .v2 }
          }
        }
      }
    }
    if let profileRaw, let decodedProfile = jsonStringLiteral(profileRaw) {
      if stringEquals(decodedProfile, "level0")
        || stringEquals(decodedProfile, "level1")
        || stringEquals(decodedProfile, "level2")
      {
        return .v3
      }
    }
    return .v2
  }

  /// Whether the service supports arbitrary width-only (`w,`), height-only
  /// (`,h`), and exact (`w,h`) size requests. IIIF Image API 3.0 `level0` (and
  /// v2 `level0`) only guarantee advertised size pairs unless features are
  /// explicitly advertised. `sizeByWh` alone does NOT enable bare `w,` requests.
  private static func detectSizeSupport(
    version: IIIFVersion, profileRaw: String?, extraFeaturesRaw: String?
  ) -> (sizeByW: Bool, sizeByH: Bool, sizeByWh: Bool) {
    let extraW = extraFeaturesRaw.map { jsonArrayContainsString($0, "sizeByW") } ?? false
    let extraH = extraFeaturesRaw.map { jsonArrayContainsString($0, "sizeByH") } ?? false
    let extraWh = extraFeaturesRaw.map { jsonArrayContainsString($0, "sizeByWh") } ?? false
    switch version {
    case .v3:
      guard let profileRaw, let decoded = jsonStringLiteral(profileRaw) else {
        return (sizeByW: extraW, sizeByH: extraH, sizeByWh: extraWh)
      }
      if stringEquals(decoded, "level2") {
        return (sizeByW: true, sizeByH: true, sizeByWh: true)
      }
      if stringEquals(decoded, "level1") {
        return (sizeByW: true, sizeByH: true, sizeByWh: extraWh)
      }
      return (sizeByW: extraW, sizeByH: extraH, sizeByWh: extraWh)
    case .v2:
      guard let profileRaw else { return (sizeByW: true, sizeByH: true, sizeByWh: extraWh) }
      if let decoded = jsonStringLiteral(profileRaw) {
        let isLevel0 = stringContains(decoded, "level0")
        let isLevel2 = stringContains(decoded, "level2")
        return (sizeByW: !isLevel0 || extraW, sizeByH: !isLevel0 || extraH, sizeByWh: isLevel2 || extraWh)
      }
      var isLevel0 = false
      var isLevel2 = false
      var hasW = extraW
      var hasH = extraH
      var hasWh = extraWh
      for entry in jsonArrayElements(profileRaw) {
        if let decoded = jsonStringLiteral(entry) {
          if stringContains(decoded, "level0") { isLevel0 = true }
          if stringContains(decoded, "level2") { isLevel2 = true }
        }
        for (key, raw) in jsonObjectMembers(entry) where stringEquals(key, "supports") {
          if jsonArrayContainsString(raw, "sizeByW") { hasW = true }
          if jsonArrayContainsString(raw, "sizeByH") { hasH = true }
          if jsonArrayContainsString(raw, "sizeByWh") { hasWh = true }
        }
      }
      return (sizeByW: isLevel0 ? hasW : true, sizeByH: isLevel0 ? hasH : true, sizeByWh: isLevel2 || hasWh)
    }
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
  /// A tile's destination rectangle transformed into canvas coordinates.
  struct CanvasRect: Sendable, Equatable {
    let x: Double
    let y: Double
    let width: Double
    let height: Double
  }

  /// The full image service's native dimensions, in pixels.
  let width: Int
  let height: Int
  /// The canvas dimensions the image paints onto, in canvas units.
  /// Equal to `(width, height)` when constructed without separate canvas dims.
  let canvasWidth: Int
  let canvasHeight: Int
  /// What its service advertises; nil before (or without) its `info.json`.
  let info: ServiceInfo?
  /// Its scale factors across all advertised tile groups, finest first
  /// (sorted and deduplicated), else the powers of two down to a level one
  /// pixel wide.
  let scaleFactors: [Int]
  /// The advertised `(width, height)` size pairs the service serves, widest
  /// first (deduplicated).
  let wholeSizeLadder: [AdvertisedSize]
  /// The widths the whole image is asked for at, widest first: derived from
  /// `wholeSizeLadder`.
  let wholeLadder: [Int]

  init(width: Int, height: Int, info: ServiceInfo? = nil) {
    let clampedWidth = max(1, width)
    let clampedHeight = max(1, height)
    self.width = clampedWidth
    self.height = clampedHeight
    self.canvasWidth = clampedWidth
    self.canvasHeight = clampedHeight
    self.info = info
    let computedFactors = Self.computeScaleFactors(width: clampedWidth, info: info)
    self.scaleFactors = computedFactors
    let computedSizes = Self.computeWholeSizeLadder(
      width: clampedWidth, height: clampedHeight, info: info, scaleFactors: computedFactors)
    self.wholeSizeLadder = computedSizes
    var widths: [Int] = []
    widths.reserveCapacity(computedSizes.count)
    var lastW: Int?
    for pair in computedSizes where lastW != pair.width {
      lastW = pair.width
      widths.append(pair.width)
    }
    self.wholeLadder = widths
  }

  /// Constructs a pyramid mapping a service image's native dimensions
  /// (`info.width` × `info.height`) onto a canvas of `(canvasWidth, canvasHeight)`
  /// so tile regions always cover the full service image.
  init(canvasWidth: Int, canvasHeight: Int, info: ServiceInfo?) {
    let safeCanvasW = max(1, canvasWidth)
    let safeCanvasH = max(1, canvasHeight)
    let nativeW: Int
    let nativeH: Int
    if let info, info.width > 0, info.height > 0 {
      nativeW = info.width
      nativeH = info.height
    } else {
      nativeW = safeCanvasW
      nativeH = safeCanvasH
    }
    self.width = nativeW
    self.height = nativeH
    self.canvasWidth = safeCanvasW
    self.canvasHeight = safeCanvasH
    self.info = info
    let computedFactors = Self.computeScaleFactors(width: nativeW, info: info)
    self.scaleFactors = computedFactors
    let computedSizes = Self.computeWholeSizeLadder(
      width: nativeW, height: nativeH, info: info, scaleFactors: computedFactors)
    self.wholeSizeLadder = computedSizes
    var widths: [Int] = []
    widths.reserveCapacity(computedSizes.count)
    var lastW: Int?
    for pair in computedSizes where lastW != pair.width {
      lastW = pair.width
      widths.append(pair.width)
    }
    self.wholeLadder = widths
  }

  /// Maps a native image-pixel tile region (with optional overlap) into canvas
  /// coordinates.
  func canvasRect(
    for box: (x: Int, y: Int, width: Int, height: Int), overlapX: Int = 0, overlapY: Int = 0
  ) -> CanvasRect {
    let scaleX = Double(canvasWidth) / Double(width)
    let scaleY = Double(canvasHeight) / Double(height)
    let (rawW, wOverflow) = box.width.addingReportingOverflow(overlapX)
    let (rawH, hOverflow) = box.height.addingReportingOverflow(overlapY)
    let tileW = Double(wOverflow ? box.width : rawW)
    let tileH = Double(hOverflow ? box.height : rawH)
    return CanvasRect(
      x: Double(box.x) * scaleX,
      y: Double(box.y) * scaleY,
      width: tileW * scaleX,
      height: tileH * scaleY)
  }

  /// `ceil(value / factor)`.
  static func scaled(_ value: Int, by factor: Int) -> Int {
    let f = Int64(max(1, factor))
    let v = Int64(max(0, value))
    if v == 0 { return 0 }
    let result = 1 + (v - 1) / f
    return Int(min(result, Int64(Int.max)))
  }

  /// The primary tile group's width; 0 where the service advertises none or
  /// declared an invalid size limit.
  var tileWidth: Int {
    guard let info, !info.hasInvalidMaxLimit else { return 0 }
    return info.tileWidth ?? 0
  }

  /// The primary tile group's height (defaults to `tileWidth` when omitted);
  /// 0 where the service advertises none or declared an invalid size limit.
  var tileHeight: Int {
    guard tileWidth > 0 else { return 0 }
    return info?.tileHeight ?? tileWidth
  }

  /// Whether the service advertises usable tiles (at least one tile group with
  /// positive scale factors).
  var hasTiles: Bool {
    guard let info, !info.hasInvalidMaxLimit else { return false }
    return info.tileConfigs.contains { config in
      config.scaleFactors.contains { $0 > 0 }
    }
  }

  /// The tile geometry group serving `scale`, searching every advertised
  /// entry in `info.tileConfigs` (not only `tiles[0]`).
  func tileConfig(forScale scale: Int) -> TileConfig? {
    guard let info, !info.hasInvalidMaxLimit, scale > 0 else { return nil }
    for config in info.tileConfigs {
      for factor in config.scaleFactors where factor == scale {
        return config
      }
    }
    return nil
  }

  private static func computeScaleFactors(width: Int, info: ServiceInfo?) -> [Int] {
    if let info, !info.tileConfigs.isEmpty {
      var allFactors: [Int] = []
      for config in info.tileConfigs {
        for factor in config.scaleFactors where factor > 0 {
          allFactors.append(factor)
        }
      }
      if !allFactors.isEmpty {
        let sorted = allFactors.sorted()
        var deduped: [Int] = []
        deduped.reserveCapacity(sorted.count)
        var lastSeen: Int?
        for factor in sorted {
          if lastSeen != factor {
            deduped.append(factor)
            lastSeen = factor
          }
        }
        return deduped
      }
    }
    var factors = [1]
    while Self.scaled(width, by: factors[factors.count - 1]) > 1 {
      let (next, overflow) = factors[factors.count - 1].multipliedReportingOverflow(by: 2)
      if overflow || next <= 0 { break }
      factors.append(next)
    }
    return factors
  }

  static func computedHeight(atWidth w: Int, imageWidth: Int, imageHeight: Int) -> Int {
    let (prod, overflow) = Int64(imageHeight).multipliedReportingOverflow(by: Int64(max(0, w)))
    if overflow { return Int.max }
    if prod == 0 { return 0 }
    let result = 1 + (prod - 1) / Int64(imageWidth)
    return Int(min(result, Int64(Int.max)))
  }

  /// The height of the image shown `w` wide.
  func height(atWidth w: Int) -> Int {
    Self.computedHeight(atWidth: w, imageWidth: width, imageHeight: height)
  }

  private static func serves(
    width w: Int, height h: Int, imageWidth: Int, imageHeight: Int, info: ServiceInfo?
  ) -> Bool {
    guard w > 0, h > 0, w <= imageWidth, h <= imageHeight else { return false }
    if let info {
      if info.hasInvalidMaxLimit { return false }
      if let maxW = info.maxWidth {
        if w > maxW { return false }
        // IIIF Image API 3.0 §4.2: maxWidth without maxHeight constrains height to maxWidth.
        let effectiveMaxH = info.maxHeight ?? maxW
        if h > effectiveMaxH { return false }
      } else if let maxH = info.maxHeight {
        if h > maxH { return false }
      }
      if let maxA = info.maxArea {
        guard maxA > 0 else { return false }
        let (area, overflow) = Int64(w).multipliedReportingOverflow(by: Int64(h))
        if overflow || area > maxA { return false }
      }
    }
    return true
  }

  /// Whether the service serves the whole image `w` wide: no wider than the
  /// image (no upscaling) and within the largest request it advertises
  /// (including `maxHeight ?? maxWidth` and 64-bit `maxArea`).
  func serves(width w: Int) -> Bool {
    guard w > 0 else { return false }
    let h = Self.computedHeight(atWidth: w, imageWidth: width, imageHeight: height)
    return Self.serves(width: w, height: h, imageWidth: width, imageHeight: height, info: info)
  }

  /// Whether the service serves an explicit `(width, height)` size pair.
  func serves(size: AdvertisedSize) -> Bool {
    Self.serves(width: size.width, height: size.height, imageWidth: width, imageHeight: height, info: info)
  }

  /// Largest proportional whole-image width `w` (`1...width`) permitted by
  /// `info`'s `maxWidth`, `maxHeight` (or implicit `maxWidth`), and 64-bit
  /// `maxArea` limits, computed independently of tile scale factors.
  static func maxLegalWholeWidth(width: Int, height: Int, info: ServiceInfo?) -> Int? {
    guard width > 0, height > 0 else { return nil }
    if let info, info.hasInvalidMaxLimit { return nil }
    var hi = width
    if let maxW = info?.maxWidth {
      hi = min(hi, maxW)
    }
    guard hi >= 1 else { return nil }
    let minH = Self.computedHeight(atWidth: 1, imageWidth: width, imageHeight: height)
    guard Self.serves(width: 1, height: minH, imageWidth: width, imageHeight: height, info: info) else {
      return nil
    }
    let hiH = Self.computedHeight(atWidth: hi, imageWidth: width, imageHeight: height)
    if Self.serves(width: hi, height: hiH, imageWidth: width, imageHeight: height, info: info) {
      return hi
    }
    var low = 1
    var high = hi
    while low < high {
      let mid = low + (high - low + 1) / 2
      let h = Self.computedHeight(atWidth: mid, imageWidth: width, imageHeight: height)
      if Self.serves(width: mid, height: h, imageWidth: width, imageHeight: height, info: info) {
        low = mid
      } else {
        high = mid - 1
      }
    }
    return low
  }

  private static func computeWholeSizeLadder(
    width: Int, height: Int, info: ServiceInfo?, scaleFactors: [Int]
  ) -> [AdvertisedSize] {
    let supportsArbitrary = info.map { $0.supportsArbitrarySizes || $0.supportsSizeByWh } ?? true
    var candidates: [AdvertisedSize] = []
    if let info, !info.advertisedSizes.isEmpty {
      candidates = info.advertisedSizes
    } else if !supportsArbitrary {
      // Level-0 without either sizing feature requires a listed pair or full/max.
      return []
    } else {
      candidates.reserveCapacity(scaleFactors.count)
      for factor in scaleFactors {
        let w = Self.scaled(width, by: factor)
        let h = Self.computedHeight(atWidth: w, imageWidth: width, imageHeight: height)
        candidates.append(AdvertisedSize(width: w, height: h))
      }
    }
    candidates.sort { lhs, rhs in
      if lhs.width != rhs.width { return lhs.width > rhs.width }
      return lhs.height > rhs.height
    }
    var ladder: [AdvertisedSize] = []
    ladder.reserveCapacity(candidates.count)
    var lastSeen: AdvertisedSize?
    for candidate in candidates {
      if let lastSeen, lastSeen == candidate { continue }
      lastSeen = candidate
      if Self.serves(width: candidate.width, height: candidate.height, imageWidth: width, imageHeight: height, info: info) {
        ladder.append(candidate)
      }
    }
    // When every tile-factor-derived (or advertised) size exceeds the service's
    // maxWidth/maxHeight/maxArea caps on an arbitrary-sizing service, synthesize
    // a legal halving ladder starting at the largest legal proportional width.
    if ladder.isEmpty, supportsArbitrary,
      let legalMax = Self.maxLegalWholeWidth(width: width, height: height, info: info)
    {
      var factor = 1
      while true {
        let w = Self.scaled(legalMax, by: factor)
        let h = Self.computedHeight(atWidth: w, imageWidth: width, imageHeight: height)
        let pair = AdvertisedSize(width: w, height: h)
        if ladder.last != pair,
          Self.serves(width: w, height: h, imageWidth: width, imageHeight: height, info: info)
        {
          ladder.append(pair)
        }
        if w <= 1 { break }
        let (nextFactor, overflow) = factor.multipliedReportingOverflow(by: 2)
        if overflow || nextFactor <= 0 { break }
        factor = nextFactor
      }
    }
    return ladder
  }

  /// Whether the service can legally serve a whole-image `max` (IIIF 3) or
  /// native `full` (IIIF 2) request when no `wholeSizeLadder` rung is usable.
  /// On IIIF Image API 3.0, `max` is server-constrained by `maxWidth`,
  /// `maxHeight`, and `maxArea`, so constrained level-0 services without
  /// advertised sizes remain legally requestable.
  var canRequestWholeMax: Bool {
    guard let info, !info.hasInvalidMaxLimit, wholeSizeLadder.isEmpty else { return false }
    if info.version == .v3 {
      return true
    }
    guard !info.supportsArbitrarySizes else { return false }
    return serves(width: width)
  }

  /// A failed guess while info.json is outstanding cannot establish
  /// that the advertised size is bad. Retry it once discovery settles.
  func awaitDiscovery(wholeWidth: Int, readingInfo: Bool) -> Bool {
    guard readingInfo, wholeWidth > 0, case .none = info else { return false }
    return true
  }

  /// Before info.json arrives we speculate with width-only JPEGs. The
  /// same width can name a different request once the service is known.
  func matchesWholeRequest(service: String, width: Int, url: String) -> Bool {
    guard let info, let pair = advertisedSize(forWidth: width) else { return false }
    return stringEquals(url, wholeURL(service: service, size: pair, format: info.format))
  }

  /// A display change can leave the CSS viewport exactly the same size.
  struct DisplayDensity {
    private(set) var value = 1.0

    @discardableResult
    mutating func update(_ density: Double) -> Bool {
      let previous = value
      value = density.isFinite && density > 0 ? density : 1
      return previous != value
    }
  }

  /// Express both displayed axes in native-width pixels. On a canvas
  /// stretched vertically, using its width alone undersamples the image.
  func neededWidth(zoom: Double, density: Double) -> Int {
    guard zoom.isFinite, zoom > 0 else { return 0 }
    let ratio = density.isFinite && density > 0 ? density : 1
    let across = Double(canvasWidth)
    let down = Double(canvasHeight) * Double(width) / Double(height)
    let pixels = (max(across, down) * zoom * ratio).rounded(.up)
    return pixels >= Double(Int.max) ? Int.max : Int(pixels)
  }

  /// The matching advertised `(width, height)` pair for `w` if present in `wholeSizeLadder`.
  func advertisedSize(forWidth w: Int) -> AdvertisedSize? {
    for pair in wholeSizeLadder where pair.width == w {
      return pair
    }
    return nil
  }

  /// The width to ask for to show `needed` pixels across: the narrowest
  /// the service serves that is at least that wide and is not `unusable`,
  /// else the widest that is not; nil if every one is. Only widths strictly
  /// under `below` when `below` is given (avoids exclusive `Int.max` sentinel).
  func wholeWidth(atLeast needed: Int, below: Int? = nil, unusable: (Int) -> Bool) -> Int? {
    var enough: Int?
    var widest: Int?
    for rung in wholeLadder where (below.map { rung < $0 } ?? true) && !unusable(rung) {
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

  /// The tile grid at a scale factor, using the matching tile group's dimensions.
  func columns(scale: Int) -> Int {
    guard let config = tileConfig(forScale: scale), scale > 0 else { return 0 }
    let (span, overflow) = Int64(config.width).multipliedReportingOverflow(by: Int64(scale))
    guard !overflow, span > 0 else { return 0 }
    let result = 1 + (Int64(width) - 1) / span
    return Int(min(result, Int64(Int.max)))
  }

  func rows(scale: Int) -> Int {
    guard let config = tileConfig(forScale: scale), scale > 0 else { return 0 }
    let (span, overflow) = Int64(config.height).multipliedReportingOverflow(by: Int64(scale))
    guard !overflow, span > 0 else { return 0 }
    let result = 1 + (Int64(height) - 1) / span
    return Int(min(result, Int64(Int.max)))
  }

  /// A tile's region of the full image (the last row and column are cut
  /// at its edge), using the tile group matching `scale`.
  func region(scale: Int, column: Int, row: Int) -> (x: Int, y: Int, width: Int, height: Int) {
    guard let config = tileConfig(forScale: scale), scale > 0 else { return (0, 0, 0, 0) }
    let safeScale = Int64(max(1, scale))
    let (spanX, spanXOverflow) = Int64(config.width).multipliedReportingOverflow(by: safeScale)
    let (spanY, spanYOverflow) = Int64(config.height).multipliedReportingOverflow(by: safeScale)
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

  /// Largest proportional width `w <= limitW` for a tile region `(regionW, regionH)`
  /// whose resulting `(w, ceil(regionH * w / regionW))` respects `info`'s output limits.
  private static func clampedProportionalWidth(
    desired: Int, regionW: Int, regionH: Int, info: ServiceInfo?
  ) -> Int {
    guard desired > 1, regionW > 0, regionH > 0, let info else { return max(1, desired) }
    let h0 = Self.computedHeight(atWidth: desired, imageWidth: regionW, imageHeight: regionH)
    if Self.serves(width: desired, height: h0, imageWidth: regionW, imageHeight: regionH, info: info) {
      return desired
    }
    let minH = Self.computedHeight(atWidth: 1, imageWidth: regionW, imageHeight: regionH)
    guard Self.serves(width: 1, height: minH, imageWidth: regionW, imageHeight: regionH, info: info) else {
      return 1
    }
    var low = 1
    var high = desired - 1
    while low < high {
      let mid = low + (high - low + 1) / 2
      let h = Self.computedHeight(atWidth: mid, imageWidth: regionW, imageHeight: regionH)
      if Self.serves(width: mid, height: h, imageWidth: regionW, imageHeight: regionH, info: info) {
        low = mid
      } else {
        high = mid - 1
      }
    }
    return low
  }

  /// Largest proportional height `h <= desired` for a tile region `(regionW, regionH)`
  /// whose resulting `(ceil(regionW * h / regionH), h)` respects `info`'s output limits.
  private static func clampedProportionalHeight(
    desired: Int, regionW: Int, regionH: Int, info: ServiceInfo?
  ) -> Int {
    guard desired > 1, regionW > 0, regionH > 0, let info else { return max(1, desired) }
    let w0 = Self.computedHeight(atWidth: desired, imageWidth: regionH, imageHeight: regionW)
    if Self.serves(width: w0, height: desired, imageWidth: regionW, imageHeight: regionH, info: info) {
      return desired
    }
    let minW = Self.computedHeight(atWidth: 1, imageWidth: regionH, imageHeight: regionW)
    guard Self.serves(width: minW, height: 1, imageWidth: regionW, imageHeight: regionH, info: info) else {
      return 1
    }
    var low = 1
    var high = desired - 1
    while low < high {
      let mid = low + (high - low + 1) / 2
      let w = Self.computedHeight(atWidth: mid, imageWidth: regionH, imageHeight: regionW)
      if Self.serves(width: w, height: mid, imageWidth: regionW, imageHeight: regionH, info: info) {
        low = mid
      } else {
        high = mid - 1
      }
    }
    return low
  }

  /// Version-appropriate IIIF size parameter for a tile region.
  /// - Emits exact `w,h` on level-0 services without arbitrary sizing, and on
  ///   `sizeByWh`-capable services whenever clipped edge rounding would make a
  ///   proportional `w,` request produce an unintended height (e.g. a 1×512 edge
  ///   region at scale 2 where `1,` returns 1×512 instead of 1×256).
  /// - On proportional-only services, chooses the sizing axis (`w,` or `,h`)
  ///   that avoids overshooting the intended tile dimensions and respects
  ///   advertised output limits (`maxWidth`, `maxHeight`, `maxArea`).
  func tileSizeParameter(scale: Int, box: (x: Int, y: Int, width: Int, height: Int)) -> String {
    let config = tileConfig(forScale: scale)
    let rawW = max(1, Self.scaled(box.width, by: scale))
    let rawH = max(1, Self.scaled(box.height, by: scale))
    let exactW = config.map { min($0.width, rawW) } ?? rawW
    let exactH = config.map { min($0.height, rawH) } ?? rawH

    if let info, !info.supportsArbitrarySizes {
      return stringJoin([intToString(exactW), ",", intToString(exactH)], separator: "")
    }

    let lhs = Int64(exactW).multipliedReportingOverflow(by: Int64(max(1, box.height)))
    let rhs = Int64(exactH).multipliedReportingOverflow(by: Int64(max(1, box.width)))
    let proportionalExact = !lhs.overflow && !rhs.overflow && lhs.partialValue == rhs.partialValue

    if proportionalExact {
      if let info, !Self.serves(width: exactW, height: exactH, imageWidth: box.width, imageHeight: box.height, info: info) {
        let safeW = Self.clampedProportionalWidth(
          desired: exactW, regionW: box.width, regionH: box.height, info: info)
        return stringJoin([intToString(safeW), ","], separator: "")
      }
      return stringJoin([intToString(exactW), ","], separator: "")
    }

    if let info, info.supportsSizeByWh {
      return stringJoin([intToString(exactW), ",", intToString(exactH)], separator: "")
    }

    // Proportional-only service with non-exact clipped edge ratio:
    // If `exactW / box.width > exactH / box.height`, width-only `w,` would
    // overshoot `exactH` (and risk breaching maxHeight/maxArea); select `,h`
    // when `sizeByH` is supported so the requested height is exact and output
    // dimensions stay within tile and service limits.
    let widthOvershootsHeight = !lhs.overflow && !rhs.overflow && lhs.partialValue > rhs.partialValue
    if widthOvershootsHeight, (info?.supportsSizeByH ?? true) {
      let safeH = Self.clampedProportionalHeight(
        desired: exactH, regionW: box.width, regionH: box.height, info: info)
      return stringJoin([",", intToString(safeH)], separator: "")
    }

    let safeW = Self.clampedProportionalWidth(
      desired: exactW, regionW: box.width, regionH: box.height, info: info)
    return stringJoin([intToString(safeW), ","], separator: "")
  }

  /// A tile's URL from a precomputed region box: its region in full-image
  /// pixels, its size at its scale.
  func tileURL(
    service: String, scale: Int, box: (x: Int, y: Int, width: Int, height: Int), format: String
  ) -> String {
    TileURL.appendingPath(
      stringJoin(
        [
          intToString(box.x), ",", intToString(box.y), ",", intToString(box.width), ",",
          intToString(box.height), "/", tileSizeParameter(scale: scale, box: box), "/0/default.", format,
        ], separator: ""),
      to: service)
  }

  /// A tile's URL: its region in full-image pixels, its size at its scale.
  func tileURL(service: String, scale: Int, column: Int, row: Int, format: String) -> String {
    tileURL(service: service, scale: scale, box: region(scale: scale, column: column, row: row), format: format)
  }

  /// The whole image path suffix (`full/<size>/0/default.<format>`) for an
  /// advertised `(width, height)` size pair.
  func wholePath(size: AdvertisedSize, format: String) -> String {
    let sizeParam: String
    if let info, !info.supportsArbitrarySizes {
      sizeParam = stringJoin([intToString(size.width), ",", intToString(size.height)], separator: "")
    } else {
      sizeParam = stringJoin([intToString(size.width), ","], separator: "")
    }
    return stringJoin(["full/", sizeParam, "/0/default.", format], separator: "")
  }

  /// The whole image path suffix when no advertised size pair matches:
  /// `full/max/0/default.<format>` on IIIF v3, `full/full/0/default.<format>` on v2.
  func wholeMaxPath(format: String) -> String {
    let token = (info?.version == .v3) ? "max" : "full"
    return stringJoin(["full/", token, "/0/default.", format], separator: "")
  }

  /// The whole image at an advertised `(width, height)` pair.
  func wholeURL(service: String, size: AdvertisedSize, format: String) -> String {
    TileURL.appendingPath(wholePath(size: size, format: format), to: service)
  }

  /// The whole image at the service's maximum supported size (`max` on v3,
  /// `full` on v2).
  func wholeMaxURL(service: String, format: String) -> String {
    TileURL.appendingPath(wholeMaxPath(format: format), to: service)
  }

  /// The whole image at a width, in one request. On services without arbitrary
  /// `w,` support, resolves the matching advertised `(width, height)` pair and
  /// emits exact `w,h` (or computed `w,h` when `sizeByWh` is advertised), or
  /// `max`/`full` if no matching pair exists.
  func wholeURL(service: String, width: Int, format: String) -> String {
    if let info, !info.supportsArbitrarySizes {
      if let pair = advertisedSize(forWidth: width) {
        return wholeURL(service: service, size: pair, format: format)
      }
      if info.supportsSizeByWh {
        let computedH = height(atWidth: width)
        return TileURL.appendingPath(
          stringJoin(["full/", intToString(width), ",", intToString(computedH), "/0/default.", format], separator: ""),
          to: service)
      }
      return wholeMaxURL(service: service, format: format)
    }
    return TileURL.appendingPath(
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
    guard let config = tileConfig(forScale: scale), scale > 0, zoom > 0, zoom.isFinite, panX.isFinite, panY.isFinite,
      viewportWidth > 0, viewportWidth.isFinite, viewportHeight > 0, viewportHeight.isFinite
    else { return .empty }
    // Transform viewport culling and distance ordering between canvas space
    // and the image service's native pixel space.
    let imageZoomX = zoom * (Double(canvasWidth) / Double(width))
    let imageZoomY = zoom * (Double(canvasHeight) / Double(height))
    let spanX = Double(config.width) * Double(scale) * imageZoomX
    let spanY = Double(config.height) * Double(scale) * imageZoomY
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
        let dx = (Double(box.x) + Double(box.width) / 2) * imageZoomX - middleX
        let dy = (Double(box.y) + Double(box.height) / 2) * imageZoomY - middleY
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
