public struct Manifest: Sendable {
  public let id: String
  public let type: String
  public let label: LanguageMap?
  public let metadata: [MetadataEntry]?
  public let summary: LanguageMap?
  public let requiredStatement: RequiredStatement?
  public let rights: String?
  public let thumbnail: [Thumbnail]?
  public let provider: [Agent]?
  public let seeAlso: [External]?
  public let homepage: [External]?
  public let rendering: [External]?
  public let service: [Service]?
  public let items: [Canvas]?
  public let structures: [Range]?
  public let annotations: [AnnotationPage]?
  public let viewingDirection: String?
  public let behavior: [String]?

  public init(
    id: String,
    type: String = "Manifest",
    label: LanguageMap? = nil,
    metadata: [MetadataEntry]? = nil,
    summary: LanguageMap? = nil,
    requiredStatement: RequiredStatement? = nil,
    rights: String? = nil,
    thumbnail: [Thumbnail]? = nil,
    provider: [Agent]? = nil,
    seeAlso: [External]? = nil,
    homepage: [External]? = nil,
    rendering: [External]? = nil,
    service: [Service]? = nil,
    items: [Canvas]? = nil,
    structures: [Range]? = nil,
    annotations: [AnnotationPage]? = nil,
    viewingDirection: String? = nil,
    behavior: [String]? = nil
  ) {
    self.id = id
    self.type = type
    self.label = label
    self.metadata = metadata
    self.summary = summary
    self.requiredStatement = requiredStatement
    self.rights = rights
    self.thumbnail = thumbnail
    self.provider = provider
    self.seeAlso = seeAlso
    self.homepage = homepage
    self.rendering = rendering
    self.service = service
    self.items = items
    self.structures = structures
    self.annotations = annotations
    self.viewingDirection = viewingDirection
    self.behavior = behavior
  }
}

#if SERVER
  extension Manifest: Codable {}
#endif
