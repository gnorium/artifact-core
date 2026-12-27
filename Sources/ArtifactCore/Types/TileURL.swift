import EmbeddedSwiftUtilities

public enum TileURL {
  /// Splits a service identifier at its earliest `?` or `#` into path bytes
  /// (with at most one trailing `/` removed when the path is neither `"/"` nor
  /// `"scheme://"`) and the verbatim query/fragment tail.
  private static func splitService(_ serviceID: String) -> (bytes: [UInt8], pathEnd: Int, tailStart: Int) {
    let bytes = Array(serviceID.utf8)
    var tailStart = bytes.count
    for i in 0..<bytes.count {
      let b = bytes[i]
      if b == 0x3F || b == 0x23 {  // '?' or '#'
        tailStart = i
        break
      }
    }
    var pathEnd = tailStart
    if pathEnd > 0 && bytes[pathEnd - 1] == 0x2F {  // '/'
      let isOnlyRootSlash = pathEnd == 1
      let isSchemeSlash = pathEnd >= 3 && bytes[pathEnd - 2] == 0x2F && bytes[pathEnd - 3] == 0x3A  // "://"
      if !isOnlyRootSlash && !isSchemeSlash {
        pathEnd -= 1
      }
    }
    return (bytes, pathEnd, tailStart)
  }

  /// Normalizes a IIIF image service identifier for cache keying by removing a
  /// trailing path slash before any `?` query or `#` fragment while preserving
  /// the query and fragment verbatim.
  public static func normalizedServiceBase(_ serviceID: String) -> String {
    let (bytes, pathEnd, tailStart) = splitService(serviceID)
    if pathEnd == tailStart {
      return serviceID
    }
    var result: [UInt8] = []
    result.reserveCapacity(pathEnd + (bytes.count - tailStart))
    result.append(contentsOf: bytes[0..<pathEnd])
    if tailStart < bytes.count {
      result.append(contentsOf: bytes[tailStart..<bytes.count])
    }
    return String(decoding: result, as: UTF8.self)
  }

  /// Appends a IIIF path suffix to `serviceID` before any `?` query string or
  /// `#` fragment, preserving query and fragment components verbatim without
  /// re-encoding.
  public static func appendingPath(_ suffix: String, to serviceID: String) -> String {
    let (bytes, pathEnd, tailStart) = splitService(serviceID)
    let suffixBytes = Array(suffix.utf8)
    var suffixStart = 0
    while suffixStart < suffixBytes.count && suffixBytes[suffixStart] == 0x2F {  // trim leading '/'
      suffixStart += 1
    }
    let trimmedSuffixCount = suffixBytes.count - suffixStart
    let tailCount = bytes.count - tailStart
    if trimmedSuffixCount == 0 {
      if pathEnd == tailStart {
        return serviceID
      }
      var result: [UInt8] = []
      result.reserveCapacity(pathEnd + tailCount)
      result.append(contentsOf: bytes[0..<pathEnd])
      if tailCount > 0 {
        result.append(contentsOf: bytes[tailStart..<bytes.count])
      }
      return String(decoding: result, as: UTF8.self)
    }
    let needsSlash = pathEnd == 0 || bytes[pathEnd - 1] != 0x2F
    var result: [UInt8] = []
    result.reserveCapacity(pathEnd + (needsSlash ? 1 : 0) + trimmedSuffixCount + tailCount)
    result.append(contentsOf: bytes[0..<pathEnd])
    if needsSlash {
      result.append(0x2F)  // '/'
    }
    result.append(contentsOf: suffixBytes[suffixStart..<suffixBytes.count])
    if tailCount > 0 {
      result.append(contentsOf: bytes[tailStart..<bytes.count])
    }
    return String(decoding: result, as: UTF8.self)
  }

  public static func infoURL(from serviceID: String) -> String {
    appendingPath("info.json", to: serviceID)
  }

  public static func url(
    serviceID: String,
    region: Region = .full,
    size: TileSize,
    rotation: String = "0",
    quality: String = "default",
    format: String = "jpg"
  ) -> String {
    let suffix = stringJoin(
      [region.stringValue, "/", size.stringValue, "/", rotation, "/", quality, ".", format],
      separator: "")
    return appendingPath(suffix, to: serviceID)
  }

  public static func bestTile(
    serviceID: String,
    tileWidth: Int,
    tileHeight: Int? = nil,
    scaleFactor: Int,
    x: Int, y: Int,
    frameWidth: Int,
    frameHeight: Int,
    format: String = "jpg",
    includeHeight: Bool = false
  ) -> String? {
    let resolvedTileHeight = tileHeight ?? tileWidth
    guard tileWidth > 0, resolvedTileHeight > 0, scaleFactor > 0,
      x >= 0, y >= 0, frameWidth > 0, frameHeight > 0
    else { return nil }

    let (scaledW, scaledWOverflow) = tileWidth.multipliedReportingOverflow(by: scaleFactor)
    let (scaledH, scaledHOverflow) = resolvedTileHeight.multipliedReportingOverflow(by: scaleFactor)
    guard !scaledWOverflow, !scaledHOverflow, scaledW > 0, scaledH > 0 else { return nil }

    let (regionX, regionXOverflow) = x.multipliedReportingOverflow(by: scaledW)
    let (regionY, regionYOverflow) = y.multipliedReportingOverflow(by: scaledH)
    guard !regionXOverflow, !regionYOverflow, regionX >= 0, regionY >= 0,
      regionX < frameWidth, regionY < frameHeight
    else { return nil }

    let regionW = min(scaledW, frameWidth - regionX)
    let regionH = min(scaledH, frameHeight - regionY)
    guard regionW > 0, regionH > 0 else { return nil }

    // The tile at its level: the region dimensions over the scale factor,
    // rounded up (IIIF's canonical tile size), computed without overflow
    // (`1 + (dim - 1) / scaleFactor` for positive `dim`, `scaleFactor`).
    let sizeW = 1 + (regionW - 1) / scaleFactor
    let sizeH: Int? = includeHeight ? (1 + (regionH - 1) / scaleFactor) : nil
    return url(
      serviceID: serviceID,
      region: .xywh(regionX, regionY, regionW, regionH),
      size: .exact(sizeW, sizeH),
      quality: "default",
      format: format
    )
  }
}
