public struct AnnotationPage: Sendable {
  public let id: String?
  public let type: String
  public let label: LanguageMap?
  public let items: [Annotation]?

  public init(
    id: String? = nil,
    type: String = "AnnotationPage",
    label: LanguageMap? = nil,
    items: [Annotation]? = nil
  ) {
    self.id = id
    self.type = type
    self.label = label
    self.items = items
  }
}

#if SERVER
  extension AnnotationPage: Codable {}
#endif
