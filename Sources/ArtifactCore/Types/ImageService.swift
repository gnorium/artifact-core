public struct ImageService: Sendable {
  public let id: String
  public let type: String
  public let profile: String?
  public let width: Int?
  public let height: Int?
  public let tiles: [TileInfo]?
  public let maxWidth: Int?
  public let maxHeight: Int?
  public let sizes: [Size]?
  public let formats: [String]?
  public let qualities: [String]?
}

#if SERVER
  extension ImageService: Codable {
    private enum CodingKeys: String, CodingKey {
      case id
      case legacyID = "@id"
      case type
      case legacyType = "@type"
      case profile
      case width
      case height
      case tiles
      case maxWidth
      case maxHeight
      case sizes
      case formats
      case qualities
    }

    private struct ProfileDetails: Decodable {
      let maxWidth: Int?
      let maxHeight: Int?
      let formats: [String]?
      let qualities: [String]?
    }

    private enum ProfileEntry: Decodable {
      case uri(String)
      case details(ProfileDetails)
      case ignored

      init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let uri = try? container.decode(String.self) {
          self = .uri(uri)
        } else if let details = try? container.decode(ProfileDetails.self) {
          self = .details(details)
        } else {
          self = .ignored
        }
      }
    }

    public init(from decoder: Decoder) throws {
      let container = try decoder.container(keyedBy: CodingKeys.self)
      let decodedID: String
      if let v3ID = try container.decodeIfPresent(String.self, forKey: .id) {
        decodedID = v3ID
      } else if let v2ID = try container.decodeIfPresent(String.self, forKey: .legacyID) {
        decodedID = v2ID
      } else {
        throw DecodingError.keyNotFound(
          CodingKeys.id,
          DecodingError.Context(
            codingPath: container.codingPath,
            debugDescription: "Missing IIIF image service identifier ('id' or '@id')."
          )
        )
      }

      let decodedType: String
      if let v3Type = try container.decodeIfPresent(String.self, forKey: .type) {
        decodedType = v3Type
      } else if let v2Type = try container.decodeIfPresent(String.self, forKey: .legacyType) {
        decodedType = v2Type
      } else {
        throw DecodingError.keyNotFound(
          CodingKeys.type,
          DecodingError.Context(
            codingPath: container.codingPath,
            debugDescription: "Missing IIIF image service type ('type' or '@type')."
          )
        )
      }

      var decodedProfile: String?
      var profileMaxWidth: Int?
      var profileMaxHeight: Int?
      var profileFormats: [String]?
      var profileQualities: [String]?
      if container.contains(.profile) {
        if let single = try? container.decodeIfPresent(String.self, forKey: .profile) {
          decodedProfile = single
        } else if let entries = try? container.decode([ProfileEntry].self, forKey: .profile) {
          for entry in entries {
            switch entry {
            case .uri(let uri):
              if decodedProfile == nil { decodedProfile = uri }
            case .details(let details):
              if let w = details.maxWidth {
                profileMaxWidth = profileMaxWidth.map { min($0, w) } ?? w
              }
              if let h = details.maxHeight {
                profileMaxHeight = profileMaxHeight.map { min($0, h) } ?? h
              }
              if profileFormats == nil, let formats = details.formats {
                profileFormats = formats
              }
              if profileQualities == nil, let qualities = details.qualities {
                profileQualities = qualities
              }
            case .ignored:
              break
            }
          }
        }
      }

      self.id = decodedID
      self.type = decodedType
      self.profile = decodedProfile
      self.width = try container.decodeIfPresent(Int.self, forKey: .width)
      self.height = try container.decodeIfPresent(Int.self, forKey: .height)
      self.tiles = try container.decodeIfPresent([TileInfo].self, forKey: .tiles)
      self.maxWidth = try container.decodeIfPresent(Int.self, forKey: .maxWidth) ?? profileMaxWidth
      self.maxHeight = try container.decodeIfPresent(Int.self, forKey: .maxHeight) ?? profileMaxHeight
      self.sizes = try container.decodeIfPresent([Size].self, forKey: .sizes)
      self.formats = try container.decodeIfPresent([String].self, forKey: .formats) ?? profileFormats
      self.qualities = try container.decodeIfPresent([String].self, forKey: .qualities) ?? profileQualities
    }

    public func encode(to encoder: Encoder) throws {
      var container = encoder.container(keyedBy: CodingKeys.self)
      try container.encode(id, forKey: .id)
      try container.encode(type, forKey: .type)
      try container.encodeIfPresent(profile, forKey: .profile)
      try container.encodeIfPresent(width, forKey: .width)
      try container.encodeIfPresent(height, forKey: .height)
      try container.encodeIfPresent(tiles, forKey: .tiles)
      try container.encodeIfPresent(maxWidth, forKey: .maxWidth)
      try container.encodeIfPresent(maxHeight, forKey: .maxHeight)
      try container.encodeIfPresent(sizes, forKey: .sizes)
      try container.encodeIfPresent(formats, forKey: .formats)
      try container.encodeIfPresent(qualities, forKey: .qualities)
    }
  }
#endif
