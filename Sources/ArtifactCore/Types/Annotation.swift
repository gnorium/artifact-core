import EmbeddedSwiftUtilities

/// A W3C / IIIF Presentation 3 annotation body: inline/external content resource, URI, or array of resources.
public enum AnnotationBody: Sendable {
  case resource(ContentResource)
  case uri(String)
  case list([ContentResource])

  public var primaryResource: ContentResource? {
    switch self {
    case .resource(let resource): return resource
    case .list(let resources): return resources.first
    case .uri: return nil
    }
  }
}

/// A W3C / IIIF Presentation 3 annotation target: URI string, `SpecificResource`, or resource reference.
public enum AnnotationTarget: Sendable {
  case uri(String)
  case specificResource(SpecificResource)
  case resource(ResourceReference)

  public var sourceID: String? {
    switch self {
    case .uri(let uri): return uri
    case .specificResource(let resource): return resource.source.id
    case .resource(let reference): return reference.id
    }
  }
}

public struct Annotation: Sendable {
  public let id: String?
  public let type: String
  public let motivation: String?
  public let body: AnnotationBody?
  public let target: AnnotationTarget?

  public init(
    id: String? = nil,
    type: String = "Annotation",
    motivation: String? = nil,
    body: AnnotationBody? = nil,
    target: AnnotationTarget? = nil
  ) {
    self.id = id
    self.type = type
    self.motivation = motivation
    self.body = body
    self.target = target
  }
}

#if SERVER
  extension AnnotationBody: Codable {
    public init(from decoder: Decoder) throws {
      let container = try decoder.singleValueContainer()
      if let uri = try? container.decode(String.self) {
        self = .uri(uri)
      } else if let list = try? container.decode([ContentResource].self) {
        self = .list(list)
      } else {
        self = .resource(try container.decode(ContentResource.self))
      }
    }

    public func encode(to encoder: Encoder) throws {
      var container = encoder.singleValueContainer()
      switch self {
      case .resource(let resource): try container.encode(resource)
      case .uri(let uri): try container.encode(uri)
      case .list(let resources): try container.encode(resources)
      }
    }
  }

  extension AnnotationTarget: Codable {
    private enum ProbeKeys: String, CodingKey {
      case type
      case source
    }

    public init(from decoder: Decoder) throws {
      if let single = try? decoder.singleValueContainer(),
        let uri = try? single.decode(String.self)
      {
        self = .uri(uri)
        return
      }
      let probe = try decoder.container(keyedBy: ProbeKeys.self)
      let type = try probe.decodeIfPresent(String.self, forKey: .type)
      if let type, stringEquals(type, "SpecificResource") {
        self = .specificResource(try SpecificResource(from: decoder))
      } else if probe.contains(.source) {
        self = .specificResource(try SpecificResource(from: decoder))
      } else {
        self = .resource(try ResourceReference(from: decoder))
      }
    }

    public func encode(to encoder: Encoder) throws {
      switch self {
      case .uri(let uri):
        var single = encoder.singleValueContainer()
        try single.encode(uri)
      case .specificResource(let resource):
        try resource.encode(to: encoder)
      case .resource(let reference):
        try reference.encode(to: encoder)
      }
    }
  }

  extension Annotation: Codable {}
#endif
