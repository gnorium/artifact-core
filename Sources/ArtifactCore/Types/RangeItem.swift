import EmbeddedSwiftUtilities

/// A reference to a IIIF or Web Annotation resource (URI string or object form).
public struct ResourceReference: Sendable {
  public let id: String
  public let type: String?
  public let label: LanguageMap?
  public let partOf: [ResourceReference]?

  public init(
    id: String,
    type: String? = nil,
    label: LanguageMap? = nil,
    partOf: [ResourceReference]? = nil
  ) {
    self.id = id
    self.type = type
    self.label = label
    self.partOf = partOf
  }
}

/// A W3C Web Annotation selector object (e.g. `FragmentSelector`, `PointSelector`, `SvgSelector`).
public struct ResourceSelector: Sendable {
  public let type: String?
  public let value: String?
  public let conformsTo: String?
  public let x: Double?
  public let y: Double?
  public let t: Double?

  public init(
    type: String? = nil,
    value: String? = nil,
    conformsTo: String? = nil,
    x: Double? = nil,
    y: Double? = nil,
    t: Double? = nil
  ) {
    self.type = type
    self.value = value
    self.conformsTo = conformsTo
    self.x = x
    self.y = y
    self.t = t
  }
}

/// A W3C selector value: a URI string, a single selector object, or an array of selector objects.
public enum Selector: Sendable {
  case uri(String)
  case object(ResourceSelector)
  case list([ResourceSelector])
}

/// A W3C `SpecificResource` selecting part of a canvas or external source.
public struct SpecificResource: Sendable {
  public let id: String?
  public let type: String
  public let source: ResourceReference
  public let selector: Selector?
  public let label: LanguageMap?

  public init(
    id: String? = nil,
    type: String = "SpecificResource",
    source: ResourceReference,
    selector: Selector? = nil,
    label: LanguageMap? = nil
  ) {
    self.id = id
    self.type = type
    self.source = source
    self.selector = selector
    self.label = label
  }
}

/// A IIIF Presentation 3 `Range.items` entry: nested `Range`, `Canvas`, or `SpecificResource`.
public indirect enum RangeItem: Sendable {
  case range(Range)
  case canvas(id: String, type: String, label: LanguageMap?)
  case specificResource(SpecificResource)

  public var id: String? {
    switch self {
    case .range(let range): return range.id
    case .canvas(let id, _, _): return id
    case .specificResource(let resource): return resource.id
    }
  }

  public var type: String {
    switch self {
    case .range(let range): return range.type
    case .canvas(_, let type, _): return type
    case .specificResource(let resource): return resource.type
    }
  }

  public var label: LanguageMap? {
    switch self {
    case .range(let range): return range.label
    case .canvas(_, _, let label): return label
    case .specificResource(let resource): return resource.label
    }
  }
}

#if SERVER
  extension ResourceSelector: Codable {}

  extension ResourceReference: Codable {
    private enum CodingKeys: String, CodingKey {
      case id
      case type
      case label
      case partOf
    }

    public init(from decoder: Decoder) throws {
      if let single = try? decoder.singleValueContainer(),
        let uri = try? single.decode(String.self)
      {
        self.init(id: uri)
        return
      }
      let container = try decoder.container(keyedBy: CodingKeys.self)
      self.init(
        id: try container.decode(String.self, forKey: .id),
        type: try container.decodeIfPresent(String.self, forKey: .type),
        label: try container.decodeIfPresent(LanguageMap.self, forKey: .label),
        partOf: try container.decodeIfPresent([ResourceReference].self, forKey: .partOf))
    }

    public func encode(to encoder: Encoder) throws {
      if type == nil && label == nil && partOf == nil {
        var single = encoder.singleValueContainer()
        try single.encode(id)
        return
      }
      var container = encoder.container(keyedBy: CodingKeys.self)
      try container.encode(id, forKey: .id)
      try container.encodeIfPresent(type, forKey: .type)
      try container.encodeIfPresent(label, forKey: .label)
      try container.encodeIfPresent(partOf, forKey: .partOf)
    }
  }

  extension Selector: Codable {
    public init(from decoder: Decoder) throws {
      let container = try decoder.singleValueContainer()
      if let uri = try? container.decode(String.self) {
        self = .uri(uri)
      } else if let list = try? container.decode([ResourceSelector].self) {
        self = .list(list)
      } else {
        self = .object(try container.decode(ResourceSelector.self))
      }
    }

    public func encode(to encoder: Encoder) throws {
      var container = encoder.singleValueContainer()
      switch self {
      case .uri(let uri): try container.encode(uri)
      case .object(let selector): try container.encode(selector)
      case .list(let selectors): try container.encode(selectors)
      }
    }
  }

  extension SpecificResource: Codable {
    private enum CodingKeys: String, CodingKey {
      case id
      case type
      case source
      case selector
      case label
    }

    public init(from decoder: Decoder) throws {
      let container = try decoder.container(keyedBy: CodingKeys.self)
      self.init(
        id: try container.decodeIfPresent(String.self, forKey: .id),
        type: try container.decodeIfPresent(String.self, forKey: .type) ?? "SpecificResource",
        source: try container.decode(ResourceReference.self, forKey: .source),
        selector: try container.decodeIfPresent(Selector.self, forKey: .selector),
        label: try container.decodeIfPresent(LanguageMap.self, forKey: .label))
    }
  }

  extension RangeItem: Codable {
    private enum CodingKeys: String, CodingKey {
      case id
      case type
      case label
    }

    public init(from decoder: Decoder) throws {
      let container = try decoder.container(keyedBy: CodingKeys.self)
      let type = try container.decode(String.self, forKey: .type)
      if stringEquals(type, "Range") {
        self = .range(try Range(from: decoder))
      } else if stringEquals(type, "SpecificResource") {
        self = .specificResource(try SpecificResource(from: decoder))
      } else if stringEquals(type, "Canvas") {
        self = .canvas(
          id: try container.decode(String.self, forKey: .id),
          type: type,
          label: try container.decodeIfPresent(LanguageMap.self, forKey: .label))
      } else {
        throw DecodingError.dataCorruptedError(
          forKey: .type,
          in: container,
          debugDescription: "Unsupported RangeItem type '\(type)'")
      }
    }

    public func encode(to encoder: Encoder) throws {
      switch self {
      case .range(let range):
        try range.encode(to: encoder)
      case .specificResource(let resource):
        try resource.encode(to: encoder)
      case .canvas(let id, let type, let label):
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(type, forKey: .type)
        try container.encodeIfPresent(label, forKey: .label)
      }
    }
  }
#endif
