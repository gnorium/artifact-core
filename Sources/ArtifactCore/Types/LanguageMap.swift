import EmbeddedSwiftUtilities

public struct LanguageMap: Sendable {
  // Array instead of [String: [String]]—Dictionary<String, _> requires
  // String.hashValue, which pulls in Unicode normalization tables unavailable
  // in embedded Swift WASM. Entry counts here are always small (a handful of
  // languages), so a linear scan with stringEquals is the safe substitute.
  public struct Entry: Sendable {
    public let language: String
    public let values: [String]

    public init(language: String, values: [String]) {
      self.language = language
      self.values = values
    }
  }

  private var entries: [Entry]

  public init() {
    self.entries = []
  }

  public init(_ entries: [Entry]) {
    self.entries = Self.sortedEntries(entries)
  }

  private static func sortedEntries(_ raw: [Entry]) -> [Entry] {
    raw.sorted { stringCompare($0.language, $1.language) < 0 }
  }

  #if SERVER
    public init(_ storage: [String: [String]]) {
      self.entries = Self.sortedEntries(storage.map { Entry(language: $0.key, values: $0.value) })
    }

    public init(from decoder: Decoder) throws {
      let container = try decoder.singleValueContainer()
      let storage = try container.decode([String: [String]].self)
      entries = Self.sortedEntries(storage.map { Entry(language: $0.key, values: $0.value) })
    }

    public func encode(to encoder: Encoder) throws {
      var container = encoder.singleValueContainer()
      var storage: [String: [String]] = [:]
      for entry in entries { storage[entry.language] = entry.values }
      try container.encode(storage)
    }
  #endif

  private func firstNonEmptyValue(in entry: Entry) -> String? {
    for value in entry.values where !stringIsEmpty(value) {
      return value
    }
    return nil
  }

  private func entry(for lang: String) -> Entry? {
    for entry in entries where stringEquals(entry.language, lang) {
      return entry
    }
    let needle = stringLowercased(lang)
    for entry in entries where stringEquals(stringLowercased(entry.language), needle) {
      return entry
    }
    return nil
  }

  private func firstNonEmptyValue(for lang: String) -> String? {
    for entry in entries where stringEquals(entry.language, lang) {
      if let value = firstNonEmptyValue(in: entry) { return value }
    }
    let needle = stringLowercased(lang)
    for entry in entries where stringEquals(stringLowercased(entry.language), needle) {
      if let value = firstNonEmptyValue(in: entry) { return value }
    }
    return nil
  }

  public var best: String {
    if let en = firstNonEmptyValue(for: "en") { return en }
    if let none = firstNonEmptyValue(for: "none") { return none }
    for entry in entries {
      if let value = firstNonEmptyValue(in: entry) { return value }
    }
    return ""
  }

  public func best(for lang: String) -> String {
    firstNonEmptyValue(for: lang) ?? best
  }

  public subscript(lang: String) -> [String]? {
    entry(for: lang)?.values
  }

  public var allLanguages: [String] { entries.map { $0.language } }
}

#if SERVER
  extension LanguageMap: Codable {}
#endif
