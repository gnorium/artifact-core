public struct ContentResource: Sendable {
  public let id: String?
  public let type: String
  public let value: String?
  public let format: String?
  public let width: Int?
  public let height: Int?
  public let duration: Double?
  public let label: LanguageMap?
  public let service: [ImageService]?
  public let language: String?
  public let items: [ContentResource]?

  public init(
    id: String? = nil,
    type: String,
    value: String? = nil,
    format: String? = nil,
    width: Int? = nil,
    height: Int? = nil,
    duration: Double? = nil,
    label: LanguageMap? = nil,
    service: [ImageService]? = nil,
    language: String? = nil,
    items: [ContentResource]? = nil
  ) {
    self.id = id
    self.type = type
    self.value = value
    self.format = format
    self.width = width
    self.height = height
    self.duration = duration
    self.label = label
    self.service = service
    self.language = language
    self.items = items
  }
}

#if SERVER
  extension ContentResource: Codable {}
#endif
