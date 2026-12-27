public struct Canvas: Sendable {
  public let id: String
  public let type: String
  public let label: LanguageMap?
  public let width: Int?
  public let height: Int?
  public let duration: Double?
  public let items: [AnnotationPage]
  public let annotations: [AnnotationPage]?
  public let metadata: [MetadataEntry]?
  public let thumbnail: [Thumbnail]?
  public let rendering: [External]?
  public let seeAlso: [External]?

  public init(
    id: String,
    type: String = "Canvas",
    label: LanguageMap? = nil,
    width: Int? = nil,
    height: Int? = nil,
    duration: Double? = nil,
    items: [AnnotationPage] = [],
    annotations: [AnnotationPage]? = nil,
    metadata: [MetadataEntry]? = nil,
    thumbnail: [Thumbnail]? = nil,
    rendering: [External]? = nil,
    seeAlso: [External]? = nil
  ) {
    self.id = id
    self.type = type
    self.label = label
    self.width = width
    self.height = height
    self.duration = duration
    self.items = items
    self.annotations = annotations
    self.metadata = metadata
    self.thumbnail = thumbnail
    self.rendering = rendering
    self.seeAlso = seeAlso
  }
}

#if SERVER
  extension Canvas: Codable {}
#endif
