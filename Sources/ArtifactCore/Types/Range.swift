public struct Range: Sendable {
  public let id: String
  public let type: String
  public let label: LanguageMap?
  public let items: [RangeItem]?
  public let behavior: [String]?

  public init(
    id: String,
    type: String = "Range",
    label: LanguageMap? = nil,
    items: [RangeItem]? = nil,
    behavior: [String]? = nil
  ) {
    self.id = id
    self.type = type
    self.label = label
    self.items = items
    self.behavior = behavior
  }
}

#if SERVER
  extension Range: Codable {}
#endif
