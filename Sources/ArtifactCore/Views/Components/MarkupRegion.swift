  import EmbeddedSwiftUtilities

  /// The region of the canvas a page's markup names where a caret stands
  /// (or a pointer rests) in its code, in the 0–1000 space over the whole
  /// image: x y its top-left corner, width and height its size.
  ///
  /// The element the caret is on (its start tag, its end tag, or its
  /// content), or the nearest element around it that names one, names it:
  /// by `bbox="x y w h"` (the explication prompt's rule: four whole numbers,
  /// inside the image), by `facs="#…"` (a zone of the document's facsimile,
  /// handed in as `zones`), or as a `<zone>` itself (its `xml:id` among
  /// `zones`, else its own corners). An element that names one wrongly (a
  /// partial or invalid bbox, typed as it is) names nothing, and the
  /// elements around it are not asked.
  ///
  /// Read from the code's UTF-8 bytes alone: no String comparison or
  /// normalization in the client.
  struct MarkupRegion {
    let x: Int
    let y: Int
    let width: Int
    let height: Int
    /// Where the `bbox` value that names it stands in the text (its first
    /// byte, and the byte after its last), when a bbox names it; -1 else.
    /// The region can be edited there.
    var valueStart = -1
    var valueEnd = -1
    /// For a `<zone>` that writes its corners as `ulx uly lrx lry` in that
    /// order, one after another and in one kind of quote: the quote, and the
    /// span `valueStart..<valueEnd` runs from the first value to the last
    /// (the attributes between are rewritten with them). 0 for a bbox.
    var quote: UInt8 = 0
    /// For a `<zone>` that writes `points`: its vertices, x y one after
    /// another in the 0–1000 space (empty for a box). The span
    /// `valueStart..<valueEnd` is the points value; the region is the box
    /// around them.
    var points: [Int] = []

    init(
      x: Int, y: Int, width: Int, height: Int, valueStart: Int = -1, valueEnd: Int = -1, quote: UInt8 = 0,
      points: [Int] = []
    ) {
      self.points = points
      self.quote = quote
      self.x = x
      self.y = y
      self.width = width
      self.height = height
      self.valueStart = valueStart
      self.valueEnd = valueEnd
    }

    /// Whether a bbox names it, so it can be edited where it is written.
    var editable: Bool { valueStart >= 0 }

    /// Whether a point of the text stands inside its bbox's value.
    func holds(_ caret: Int) -> Bool { editable && caret >= valueStart && caret <= valueEnd }

    /// As a bbox writes it: "x y w h".
    var bbox: String {
      stringJoin([intToString(x), intToString(y), intToString(width), intToString(height)], separator: " ")
    }

    /// What replaces `valueStart..<valueEnd` for a box of this region's
    /// kind: a bbox's "x y w h", or a zone's four corners with the
    /// attribute names between them kept, in its own quote.
    func writing(x: Int, y: Int, width: Int, height: Int) -> String {
      if !points.isEmpty { return MarkupRegion.pointsText(scaled(toX: x, y: y, width: width, height: height)) }
      guard quote != 0 else { return MarkupRegion(x: x, y: y, width: width, height: height).bbox }
      let q = String(decoding: [quote], as: UTF8.self)
      return stringJoin(
        [intToString(x), q, " uly=", q, intToString(y), q, " lrx=", q, intToString(x + width), q, " lry=", q,
         intToString(y + height)], separator: "")
    }

    /// Its vertices with the box around them moved and resized to the given
    /// one: each vertex keeps its place in the box, scaled with it.
    func scaled(toX nx: Int, y ny: Int, width nw: Int, height nh: Int) -> [Int] {
      var out: [Int] = []
      var index = 0
      while index + 1 < points.count {
        let px = nx + ((points[index] - x) * nw + width / 2) / max(1, width)
        let py = ny + ((points[index + 1] - y) * nh + height / 2) / max(1, height)
        out.append(max(0, min(1000, px)))
        out.append(max(0, min(1000, py)))
        index += 2
      }
      return out
    }

    /// What replaces the points value when vertex `vertex` is dragged to
    /// `px`, `py` (the others stay where they are).
    func writing(vertex: Int, toX px: Int, y py: Int) -> String {
      var moved = points
      if vertex >= 0, vertex * 2 + 1 < moved.count {
        moved[vertex * 2] = max(0, min(1000, px))
        moved[vertex * 2 + 1] = max(0, min(1000, py))
      }
      return MarkupRegion.pointsText(moved)
    }

    /// The box around vertices (x y x y …), as a region; nil for fewer
    /// than three or a box of no size.
    static func box(around values: [Int]) -> MarkupRegion? {
      guard values.count >= 6, values.count % 2 == 0 else { return nil }
      var left = values[0], top = values[1], right = values[0], bottom = values[1]
      var index = 2
      while index < values.count {
        left = min(left, values[index]); right = max(right, values[index])
        top = min(top, values[index + 1]); bottom = max(bottom, values[index + 1])
        index += 2
      }
      guard case .region(let region) = checked(x: left, y: top, width: right - left, height: bottom - top) else {
        return nil
      }
      return region
    }

    /// Vertices as `points` writes them: "x,y x,y …".
    static func pointsText(_ values: [Int]) -> String {
      var pairs: [String] = []
      var index = 0
      while index + 1 < values.count {
        pairs.append(stringJoin([intToString(values[index]), ",", intToString(values[index + 1])], separator: ""))
        index += 2
      }
      return stringJoin(pairs, separator: " ")
    }

    func isSame(as other: MarkupRegion) -> Bool {
      x == other.x && y == other.y && width == other.width && height == other.height
        && points == other.points
    }

    /// `zones`: "id x y w h" in the 0–1000 space, one a ";" (`TEIView`'s
    /// `data-zones` on a page).
    static func at(_ text: [UInt8], caret: Int, zones: String) -> MarkupRegion? {
      // The zones written in the code first, as they stand while edited
      // (user, 2026-10-16), then the page's.
      let written = writtenZones(text)
      let zones = stringIsEmpty(written) ? zones : stringJoin([written, zones], separator: ";")
      var stack: [Tag] = []
      var candidates: [Tag] = []
      var onTag = false
      for tag in tags(text) {
        // Touching a tag, either side of it, is being on it.
        if caret >= tag.start && caret <= tag.end + 1 {
          switch tag.kind {
          case .open, .empty:
            candidates = [tag] + stack.reversed()
          case .close:
            if let index = stack.lastIndex(where: { sameName($0, tag, in: text) }) {
              candidates = Array(stack[0...index].reversed())
            } else {
              candidates = stack.reversed()
            }
          }
          onTag = true
          break
        }
        if tag.start >= caret { break }
        switch tag.kind {
        case .open: stack.append(tag)
        case .empty: break
        case .close:
          if let index = stack.lastIndex(where: { sameName($0, tag, in: text) }) {
            stack.removeSubrange(index..<stack.count)
          }
        }
      }
      if !onTag { candidates = stack.reversed() }
      for tag in candidates {
        switch named(by: tag, in: text, zones: zones) {
        case .nothing: continue
        case .invalid: return nil
        case .region(let region): return region
        }
      }
      return nil
    }

    // MARK: - Tags

    struct Tag {
      enum Kind { case open, close, empty }
      let kind: Kind
      /// Its `<`, and its `>` (the text's last byte for a tag left open).
      let start: Int
      let end: Int
      let nameStart: Int
      let nameEnd: Int
    }

    /// The element tags of the text, in order; comments, CDATA sections,
    /// declarations and processing instructions passed over.
    static func tags(_ text: [UInt8]) -> [Tag] {
      var found: [Tag] = []
      let count = text.count
      var i = 0
      while i < count {
        guard text[i] == 60 else {  // "<"
          i += 1
          continue
        }
        let next = i + 1 < count ? text[i + 1] : 0
        if next == 63 {  // "?" — processing instruction: scan through "?>"
          var j = i + 2
          var resume = count
          while j + 1 < count {
            if text[j] == 63 && text[j + 1] == 62 {  // "?>"
              resume = j + 2
              break
            }
            j += 1
          }
          i = resume
          continue
        }
        if next == 33 {  // "!" — comment, CDATA section, or declaration
          if i + 3 < count, text[i + 2] == 45, text[i + 3] == 45 {  // "<!--"
            var j = i + 4
            var resume = count
            while j + 2 < count {
              if text[j] == 45 && text[j + 1] == 45 && text[j + 2] == 62 {  // "-->"
                resume = j + 3
                break
              }
              j += 1
            }
            i = resume
            continue
          }
          if i + 8 < count,
            text[i + 2] == 91, text[i + 3] == 67, text[i + 4] == 68, text[i + 5] == 65,
            text[i + 6] == 84, text[i + 7] == 65, text[i + 8] == 91  // "<![CDATA["
          {
            var j = i + 9
            var resume = count
            while j + 2 < count {
              if text[j] == 93 && text[j + 1] == 93 && text[j + 2] == 62 {  // "]]>"
                resume = j + 3
                break
              }
              j += 1
            }
            i = resume
            continue
          }
          // Declaration (e.g. <!DOCTYPE ...>, <!ENTITY ...>): quote- and
          // internal-subset-bracket-aware scan through its closing ">".
          var j = i + 2
          var quote: UInt8 = 0
          var bracketDepth = 0
          var resume = count
          while j < count {
            let byte = text[j]
            if quote != 0 {
              if byte == quote { quote = 0 }
            } else if bracketDepth > 0, byte == 60, j + 3 < count,
              text[j + 1] == 33, text[j + 2] == 45, text[j + 3] == 45
            {
              var k = j + 4
              while k + 2 < count {
                if text[k] == 45 && text[k + 1] == 45 && text[k + 2] == 62 { break }
                k += 1
              }
              j = k + 2 < count ? k + 3 : count
              continue
            } else if bracketDepth > 0, byte == 60, j + 1 < count, text[j + 1] == 63 {
              var k = j + 2
              while k + 1 < count {
                if text[k] == 63 && text[k + 1] == 62 { break }
                k += 1
              }
              j = k + 1 < count ? k + 2 : count
              continue
            } else if byte == 34 || byte == 39 {
              quote = byte
            } else if byte == 91 {  // "["
              bracketDepth += 1
            } else if byte == 93 {  // "]"
              if bracketDepth > 0 { bracketDepth -= 1 }
            } else if byte == 62 && bracketDepth == 0 {  // ">"
              resume = j + 1
              break
            }
            j += 1
          }
          i = resume
          continue
        }
        let closing = next == 47  // "/"
        let nameStart = closing ? i + 2 : i + 1
        var nameEnd = nameStart
        while nameEnd < count, !isSpace(text[nameEnd]), text[nameEnd] != 47, text[nameEnd] != 62, text[nameEnd] != 60 {
          nameEnd += 1
        }
        // The tag's end, past any quoted value; a "<" outside quotes ends a
        // tag left unfinished before it.
        var j = nameEnd
        var quote: UInt8 = 0
        var end = count - 1
        var resume = count
        while j < count {
          let byte = text[j]
          if quote != 0 {
            if byte == quote { quote = 0 }
          } else if byte == 34 || byte == 39 {
            quote = byte
          } else if byte == 62 {
            end = j
            resume = j + 1
            break
          } else if byte == 60 {
            end = j - 1
            resume = j
            break
          }
          j += 1
        }
        let kind: Tag.Kind =
          closing ? .close : (end > i && text[end] == 62 && text[end - 1] == 47 ? .empty : .open)
        found.append(Tag(kind: kind, start: i, end: end, nameStart: nameStart, nameEnd: nameEnd))
        i = resume
      }
      return found
    }

    static func sameName(_ a: Tag, _ b: Tag, in text: [UInt8]) -> Bool {
      guard a.nameEnd - a.nameStart == b.nameEnd - b.nameStart else { return false }
      var offset = 0
      while offset < a.nameEnd - a.nameStart {
        if text[a.nameStart + offset] != text[b.nameStart + offset] { return false }
        offset += 1
      }
      return true
    }

    static func isSpace(_ byte: UInt8) -> Bool {
      byte == 32 || byte == 9 || byte == 10 || byte == 13
    }

    // MARK: - What a tag names

    enum Named {
      case nothing
      case invalid
      case region(MarkupRegion)
    }

    static func named(by tag: Tag, in text: [UInt8], zones: String) -> Named {
      guard tag.kind != .close else { return .nothing }
      let attributes = self.attributes(of: tag, in: text)
      if let bbox = value(of: "bbox", in: attributes) {
        guard let bbox, let box = numbers(bbox.bytes), box.count == 4 else { return .invalid }
        let named = checked(x: box[0], y: box[1], width: box[2], height: box[3])
        guard case .region(let region) = named else { return named }
        return .region(
          MarkupRegion(
            x: region.x, y: region.y, width: region.width, height: region.height, valueStart: bbox.start,
            valueEnd: bbox.start + bbox.bytes.count))
      }
      if let facs = value(of: "facs", in: attributes) {
        // A page break's facs is its image, not a zone.
        guard let facs, !facs.bytes.isEmpty, facs.bytes[0] == 35 else { return .nothing }  // "#"
        return referenced(String(decoding: facs.bytes[1...], as: UTF8.self), in: text, zones: zones)
      }
      let name = String(decoding: text[tag.nameStart..<tag.nameEnd], as: UTF8.self)
      guard stringEquals(name, "zone") else { return .nothing }
      // As it is written now (user, 2026-10-16): its corners, else its
      // points; listed by its id only where it writes neither.
      if case .some(let own) = written(attributes) {
        return editable(own, attributes, in: text)
      }
      // Geometry written elsewhere: a zone that points at another
      // (`sameAs`, `corresp`, "#id"), else the zone of its own id the page
      // lists (the facsimile's). Edited where that lives, when it is in the
      // code; otherwise the region is shown.
      for name in ["sameAs", "corresp"] as [StaticString] {
        if let target = value(of: name, in: attributes), let target, !target.bytes.isEmpty, target.bytes[0] == 35 {
          let found = referenced(String(decoding: target.bytes[1...], as: UTF8.self), in: text, zones: zones)
          if case .region = found { return found }
        }
      }
      if let id = value(of: "xml:id", in: attributes), let id {
        let listed = referenced(String(decoding: id.bytes, as: UTF8.self), in: text, zones: zones)
        if case .region = listed { return listed }
      }
      return .invalid
    }

    /// A zone written plainly is editable on the scan where its corners
    /// stand in one kind of quote, or its `points` are valid: the span of
    /// the value the edit rewrites.
    static func editable(
      _ own: Named, _ attributes: [(name: [UInt8], value: Value?)], in text: [UInt8]
    ) -> Named {
      guard case .region(let region) = own else { return own }
      if let span = cornersSpan(attributes, in: text) {
        return .region(
          MarkupRegion(
            x: region.x, y: region.y, width: region.width, height: region.height, valueStart: span.start,
            valueEnd: span.end, quote: span.quote))
      }
      if let points = value(of: "points", in: attributes), let points,
        let values = numbers(points.bytes.map { $0 == 44 ? 32 : $0 })
      {
        return .region(
          MarkupRegion(
            x: region.x, y: region.y, width: region.width, height: region.height, valueStart: points.start,
            valueEnd: points.start + points.bytes.count, points: values))
      }
      return own
    }

    /// The zone `id` names: the one the code writes, with geometry, edited
    /// where it stands (a facsimile's zone in the same document); else the
    /// page's listed one, shown.
    static func referenced(_ id: String, in text: [UInt8], zones: String) -> Named {
      for tag in tags(text) where tag.kind != .close {
        let name = String(decoding: text[tag.nameStart..<tag.nameEnd], as: UTF8.self)
        guard stringEquals(name, "zone") else { continue }
        let attributes = self.attributes(of: tag, in: text)
        guard let own = value(of: "xml:id", in: attributes), let own,
          stringEquals(String(decoding: own.bytes, as: UTF8.self), id),
          case .some(let geometry) = written(attributes)
        else { continue }
        return editable(geometry, attributes, in: text)
      }
      return zone(id, in: zones)
    }

    /// Where a zone's four corner values stand when it writes `ulx uly lrx
    /// lry` one after another, each closed, in one kind of quote: the first
    /// value's start, the last value's end, and the quote.
    static func cornersSpan(
      _ attributes: [(name: [UInt8], value: Value?)], in text: [UInt8]
    ) -> (start: Int, end: Int, quote: UInt8)? {
      let names: [[UInt8]] = ["ulx", "uly", "lrx", "lry"].map { Array($0.utf8) }
      guard let first = attributes.firstIndex(where: { $0.name == names[0] }), first + 4 <= attributes.count
      else { return nil }
      var quote: UInt8 = 0
      var start = -1
      var end = -1
      for offset in 0..<4 {
        let attribute = attributes[first + offset]
        guard attribute.name == names[offset], let value = attribute.value, value.start > 0 else { return nil }
        let mark = text[value.start - 1]
        guard mark == 34 || mark == 39, quote == 0 || quote == mark else { return nil }
        quote = mark
        if offset == 0 { start = value.start }
        end = value.start + value.bytes.count
      }
      return (start, end, quote)
    }

    /// A zone's region as its tag writes it: its corners (`ulx uly lrx
    /// lry`), else the box around its `points` ("x,y x,y …"); nil where it
    /// writes neither.
    static func written(_ attributes: [(name: [UInt8], value: Value?)]) -> Named? {
      if let ulx = value(of: "ulx", in: attributes) {
        guard let ulx, let left = numbers(ulx.bytes), left.count == 1,
          let uly = value(of: "uly", in: attributes), let uly, let top = numbers(uly.bytes), top.count == 1,
          let lrx = value(of: "lrx", in: attributes), let lrx, let right = numbers(lrx.bytes), right.count == 1,
          let lry = value(of: "lry", in: attributes), let lry, let bottom = numbers(lry.bytes), bottom.count == 1
        else { return .invalid }
        return checked(x: left[0], y: top[0], width: right[0] - left[0], height: bottom[0] - top[0])
      }
      if let points = value(of: "points", in: attributes) {
        // Each pair's comma read as a space: "x y x y …".
        guard let points,
          let values = numbers(points.bytes.map { $0 == 44 ? 32 : $0 }), values.count >= 6, values.count % 2 == 0
        else { return .invalid }
        var left = values[0], top = values[1], right = values[0], bottom = values[1]
        var index = 2
        while index < values.count {
          left = min(left, values[index]); right = max(right, values[index])
          top = min(top, values[index + 1]); bottom = max(bottom, values[index + 1])
          index += 2
        }
        return checked(x: left, y: top, width: right - left, height: bottom - top)
      }
      return nil
    }

    /// The zones the code writes, each with an id and a region: "id x y w h"
    /// a ";", as a page's `data-zones` lists them.
    static func writtenZones(_ text: [UInt8]) -> String {
      var entries: [String] = []
      for tag in tags(text) where tag.kind != .close {
        let name = String(decoding: text[tag.nameStart..<tag.nameEnd], as: UTF8.self)
        guard stringEquals(name, "zone") else { continue }
        let attributes = self.attributes(of: tag, in: text)
        guard let id = value(of: "xml:id", in: attributes), let id, !id.bytes.isEmpty,
          case .some(.region(let region)) = written(attributes)
        else { continue }
        entries.append(stringJoin(
          [String(decoding: id.bytes, as: UTF8.self), intToString(region.x), intToString(region.y),
           intToString(region.width), intToString(region.height)], separator: " "))
      }
      return stringJoin(entries, separator: ";")
    }

    /// A box inside the image, of some size; anything else names nothing.
    static func checked(x: Int, y: Int, width: Int, height: Int) -> Named {
      guard x >= 0, y >= 0, width > 0, height > 0, x + width <= 1000, y + height <= 1000 else { return .invalid }
      return .region(MarkupRegion(x: x, y: y, width: width, height: height))
    }

    /// A zone the page names, from its `data-zones`.
    static func zone(_ id: String, in zones: String) -> Named {
      for entry in stringSplit(zones, separator: ";") {
        let fields = stringSplit(entry, separator: " ").filter { !stringIsEmpty($0) }
        guard fields.count == 5, stringEquals(fields[0], id) else { continue }
        guard let x = parseInt(fields[1]), let y = parseInt(fields[2]), let width = parseInt(fields[3]),
          let height = parseInt(fields[4])
        else { return .invalid }
        return checked(x: x, y: y, width: width, height: height)
      }
      return .invalid
    }

    /// The tag's attributes, each its name and its value (nil: a value
    /// still being typed, its quote not closed).
    static func attributes(of tag: Tag, in text: [UInt8]) -> [(name: [UInt8], value: Value?)] {
      var found: [(name: [UInt8], value: Value?)] = []
      var i = tag.nameEnd
      let end = min(tag.end + 1, text.count)
      while i < end {
        while i < end, isSpace(text[i]) || text[i] == 47 || text[i] == 62 { i += 1 }
        let nameStart = i
        while i < end, !isSpace(text[i]), text[i] != 61, text[i] != 62, text[i] != 47 { i += 1 }
        guard i > nameStart else { break }
        let name = Array(text[nameStart..<i])
        while i < end, isSpace(text[i]) { i += 1 }
        guard i < end, text[i] == 61 else {  // "="
          found.append((name, Value(bytes: [], start: i)))
          continue
        }
        i += 1
        while i < end, isSpace(text[i]) { i += 1 }
        guard i < end, text[i] == 34 || text[i] == 39 else {
          found.append((name, nil))
          continue
        }
        let quote = text[i]
        i += 1
        let valueStart = i
        while i < end, text[i] != quote { i += 1 }
        if i < end {
          found.append((name, Value(bytes: Array(text[valueStart..<i]), start: valueStart)))
          i += 1
        } else {
          found.append((name, nil))
        }
      }
      return found
    }

    /// An attribute's value: its bytes, and where the first stands.
    struct Value {
      let bytes: [UInt8]
      let start: Int
    }

    /// The attribute's value: absent (nil), being typed (`.some(nil)`), or
    /// its bytes.
    static func value(of name: StaticString, in attributes: [(name: [UInt8], value: Value?)]) -> Value?? {
      let wanted = name.withUTF8Buffer { Array($0) }
      for attribute in attributes where attribute.name == wanted {
        return .some(attribute.value)
      }
      return nil
    }

    /// Whole numbers separated by spaces; nil for anything else.
    static func numbers(_ bytes: [UInt8]) -> [Int]? {
      var values: [Int] = []
      var current = -1
      for byte in bytes {
        if byte >= 48 && byte <= 57 {
          current = (current < 0 ? 0 : current * 10) + Int(byte - 48)
          if current > 1_000_000 { return nil }
        } else if isSpace(byte) {
          if current >= 0 { values.append(current) }
          current = -1
        } else {
          return nil
        }
      }
      if current >= 0 { values.append(current) }
      return values
    }
  }
