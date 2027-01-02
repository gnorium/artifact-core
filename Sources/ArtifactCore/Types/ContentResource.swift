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
  extension ContentResource: Codable {
    private enum CodingKeys: String, CodingKey {
      case id
      case type
      case value
      case format
      case width
      case height
      case duration
      case label
      case service
      case language
      case items
    }

    public init(from decoder: Decoder) throws {
      let container = try decoder.container(keyedBy: CodingKeys.self)
      self.id = try container.decodeIfPresent(String.self, forKey: .id)
      self.type = try container.decode(String.self, forKey: .type)
      self.value = try container.decodeIfPresent(String.self, forKey: .value)
      self.format = try container.decodeIfPresent(String.self, forKey: .format)
      self.width = try container.decodeIfPresent(Int.self, forKey: .width)
      self.height = try container.decodeIfPresent(Int.self, forKey: .height)
      self.duration = try container.decodeIfPresent(Double.self, forKey: .duration)
      self.label = try container.decodeIfPresent(LanguageMap.self, forKey: .label)
      if try !container.contains(.service) || container.decodeNil(forKey: .service) {
        self.service = nil
      } else if let list = try? container.decode([ImageService].self, forKey: .service) {
        self.service = list
      } else {
        let single = try container.decode(ImageService.self, forKey: .service)
        self.service = [single]
      }
      self.language = try container.decodeIfPresent(String.self, forKey: .language)
      self.items = try container.decodeIfPresent([ContentResource].self, forKey: .items)
    }

    public func encode(to encoder: Encoder) throws {
      var container = encoder.container(keyedBy: CodingKeys.self)
      try container.encodeIfPresent(id, forKey: .id)
      try container.encode(type, forKey: .type)
      try container.encodeIfPresent(value, forKey: .value)
      try container.encodeIfPresent(format, forKey: .format)
      try container.encodeIfPresent(width, forKey: .width)
      try container.encodeIfPresent(height, forKey: .height)
      try container.encodeIfPresent(duration, forKey: .duration)
      try container.encodeIfPresent(label, forKey: .label)
      try container.encodeIfPresent(service, forKey: .service)
      try container.encodeIfPresent(language, forKey: .language)
      try container.encodeIfPresent(items, forKey: .items)
    }
  }
#endif
