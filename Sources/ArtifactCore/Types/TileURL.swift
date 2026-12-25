import EmbeddedSwiftUtilities

public enum TileURL {
  public static func infoURL(from serviceID: String) -> String {
    stringEndsWith(serviceID, "/") ? "\(serviceID)info.json" : "\(serviceID)/info.json"
  }

  public static func url(
    serviceID: String,
    region: Region = .full,
    size: TileSize,
    rotation: String = "0",
    quality: String = "default",
    format: String = "jpg"
  ) -> String {
    let base = stringEndsWith(serviceID, "/") ? stringRemoveSuffix(serviceID, "/") : serviceID
    return "\(base)/\(region.stringValue)/\(size.stringValue)/\(rotation)/\(quality).\(format)"
  }

  public static func bestTile(
    serviceID: String,
    tileWidth: Int,
    tileHeight: Int? = nil,
    scaleFactor: Int,
    x: Int, y: Int,
    frameWidth: Int,
    frameHeight: Int,
    format: String = "jpg"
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

    // The tile at its level: the region's width over the scale factor,
    // rounded up (IIIF's canonical tile size), computed without overflow
    // (`1 + (regionW - 1) / scaleFactor` for positive `regionW`, `scaleFactor`).
    let sizeW = 1 + (regionW - 1) / scaleFactor
    return url(
      serviceID: serviceID,
      region: .xywh(regionX, regionY, regionW, regionH),
      size: .exact(sizeW, nil),
      quality: "default",
      format: format
    )
  }
}
