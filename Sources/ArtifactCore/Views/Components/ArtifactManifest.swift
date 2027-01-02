import EmbeddedSwiftUtilities

/// A manifest answer as the reader reads it (the viewer's shape,
/// `{"label":…,"canvases":[{"id":…,"w":…,"h":…,"l":…}]}`): its pages, why
/// there are none when the server said, and whether it was read at all.
///
/// Shared by the reader (client) and its tests (server), so the switch's
/// rule is one rule.
struct ArtifactManifest {
  struct Page {
    let serviceID: String
    let width: Int
    let height: Int
    let label: String
    /// Plain images shown for the canvas in place of its image service,
    /// tried in order, the next where one does not load: for a page changed
    /// at its source, the archived copy of the image a run was sent—Gnorium
    /// keeps no copy of a source's image (`"imgs"`, user 2026-10-11,
    /// 2026-10-17); empty for the live service.
    var images: [String] = []
    /// Whether the image service may stand in where no plain image loads
    /// (`"live":false` where it may not): never for a page changed at its
    /// source, whose image now is not what was sent (user, 2026-10-17)—it
    /// shows a copy of what was sent or none.
    var live = true
    /// Whether the canvas is shown with no image (`"blank":true`): a page
    /// changed at its source with no copy of what a run was sent kept, whose
    /// image now is not what was sent (user, 2026-10-17). Its size stays, for
    /// the text's page box.
    var blank = false

    /// Whether this canvas can draw an image (valid dimensions, non-empty
    /// identifier, not blank, and either an allowed live service or at least
    /// one usable copy).
    var isDrawable: Bool {
      ArtifactManifest.isDrawablePage(
        serviceID: serviceID, width: width, height: height,
        blank: blank, live: live, hasImages: !images.isEmpty)
    }
  }

  /// Upper bound on dense canvas arrays accepted from an authoritative
  /// manifest so adversarial or malformed payloads cannot exhaust wasm32 memory.
  static let maxCanvasCount = 100_000

  /// Shared eligibility predicate for a drawable canvas used by both the
  /// manifest switch confirmation and the viewer's per-page image display.
  static func isDrawablePage(
    serviceID: String, width: Int, height: Int, blank: Bool, live: Bool, hasImages: Bool
  ) -> Bool {
    !blank && !stringIsEmpty(serviceID) && width > 0 && height > 0 && (live || hasImages)
  }

  /// What the page-images switch does with an answer (user, 2026-10-10):
  /// never offered for an image not confirmed.
  enum CanvasSwitch {
    /// The manifest names an image: the switch shows.
    case confirmed
    /// The manifest answers with no image: the switch stays hidden for good.
    case none
    /// No answer, or the server's `"unread"` (a timeout, too many reads):
    /// the switch stays hidden while the reader asks again.
    case pending
  }

  var pages: [Page] = []
  var error: String?
  var unread = false
  /// True when the response payload is permanently invalid (malformed JSON or
  /// wrong top-level shape such as a raw IIIF Presentation manifest or non-array
  /// `canvases`), distinguishing permanent schema errors from transient unread
  /// fetch failures so callers do not enter retry loops.
  var schemaError = false

  /// Whether the reader should retry fetching the manifest later.
  var isRetryable: Bool { unread && !schemaError }

  /// Strict Embedded-safe URL guard for canvas `id` and `imgs` entries before
  /// they reach `window.fetch` or SVG `<image href>`: allows only same-origin
  /// absolute paths (`/...`, rejecting protocol-relative `//...`) or explicit
  /// `http://` / `https://` URLs with a non-empty host and no control/space bytes.
  static func isSafeImageURL(_ url: String) -> Bool {
    let bytes = Array(url.utf8)
    guard !bytes.isEmpty else { return false }
    for b in bytes {
      if b <= 0x20 || b == 0x7F { return false }
    }
    if bytes[0] == 47 {  // '/'
      return bytes.count == 1 || (bytes[1] != 47 && bytes[1] != 92)  // reject protocol-relative "//" and "/\"
    }
    func asciiLower(_ b: UInt8) -> UInt8 {
      (b >= 65 && b <= 90) ? (b + 32) : b
    }
    func hasScheme(_ prefix: [UInt8]) -> Bool {
      guard bytes.count > prefix.count else { return false }
      for i in 0..<prefix.count {
        if asciiLower(bytes[i]) != prefix[i] { return false }
      }
      let next = bytes[prefix.count]
      // Host must not start with '/', '\', '?', or '#'
      return next != 47 && next != 92 && next != 63 && next != 35
    }
    // "http://" or "https://"
    return hasScheme([104, 116, 116, 112, 58, 47, 47])
      || hasScheme([104, 116, 116, 112, 115, 58, 47, 47])
  }

  /// Gates raw HTTP responses for `ManifestReads`: non-2xx responses yield
  /// `nil` so callers treat them as unread/retryable and never populate the
  /// shared manifest cache with transient 5xx/error JSON bodies.
  static func responsePayload(ok: Bool, body: String) -> String? {
    ok ? body : nil
  }

  /// Whether a manifest payload may enter the shared cache: strictly 2xx,
  /// settled (`canvasSwitch != .pending`), and free of permanent schema errors.
  static func shouldCacheResponse(ok: Bool, body: String) -> Bool {
    guard let payload = responsePayload(ok: ok, body: body) else { return false }
    let parsed = parse(payload)
    return parsed.canvasSwitch != .pending && !parsed.schemaError
  }

  /// No answer at all (`nil`), empty string, or `"null"` reads as unread.
  /// Error-only JSON objects (`{"error":"..."}` / `{"unread":true}`) remain
  /// retryable `.pending`. Malformed JSON or objects missing `canvases` and
  /// error/unread flags are classified as permanent schema errors (`schemaError = true`).
  static func parse(_ json: String?) -> ArtifactManifest {
    var manifest = ArtifactManifest()
    guard let json else {
      manifest.unread = true
      return manifest
    }
    let trimmed = stringTrim(json)
    if stringIsEmpty(trimmed) || stringEquals(trimmed, "null") {
      manifest.unread = true
      return manifest
    }
    guard case .success(let members) = parseJSONObjectMembers(json) else {
      manifest.error = "Invalid manifest format."
      manifest.unread = false
      manifest.schemaError = true
      return manifest
    }
    // The manifest's free-text label is shown nowhere: the reader has no
    // title (the page heads it).
    var sawCanvases = false
    var canvasesRaw: String?
    var errorText: String?
    var sawError = false
    var unreadFlag = false
    var sawUnread = false
    for (key, raw) in members {
      if stringEquals(key, "canvases") {
        if !sawCanvases {
          sawCanvases = true
          canvasesRaw = raw
        }
      } else if stringEquals(key, "error") {
        if !sawError {
          sawError = true
          errorText = jsonStringLiteral(raw)
        }
      } else if stringEquals(key, "unread") {
        if !sawUnread {
          sawUnread = true
          unreadFlag = stringEquals(raw, "true")
        }
      }
    }
    guard sawCanvases else {
      // The fetch bridge returns an error-only object on network failure.
      // Any other object shape (such as a raw IIIF Presentation manifest) is
      // a permanent schema error that must not enter repeated retries.
      if sawError || sawUnread {
        manifest.error = errorText
        manifest.unread = true
      } else {
        manifest.error = "Invalid manifest format."
        manifest.unread = false
        manifest.schemaError = true
      }
      return manifest
    }
    guard let canvasesRaw, case .success(let entries) = parseJSONArrayElements(canvasesRaw) else {
      manifest.error = errorText ?? "Invalid manifest format."
      manifest.unread = false
      manifest.schemaError = true
      return manifest
    }
    guard entries.count <= Self.maxCanvasCount else {
      manifest.error = "Invalid manifest format."
      manifest.unread = false
      manifest.schemaError = true
      return manifest
    }
    manifest.pages.reserveCapacity(entries.count)
    for entry in entries {
      var safeID = ""
      if let id = extractJSONString(entry, key: "id"), Self.isSafeImageURL(id) {
        safeID = id
      }
      let width = extractJSONInt(entry, key: "w") ?? 0
      let height = extractJSONInt(entry, key: "h") ?? 0
      var label = ""
      var pageImages: [String] = []
      var live = true
      var blank = false
      var sawLabel = false
      var sawImgs = false
      var sawLive = false
      var sawBlank = false
      for (key, raw) in jsonObjectMembers(entry) {
        if stringEquals(key, "l") {
          if !sawLabel {
            sawLabel = true
            label = jsonStringLiteral(raw) ?? ""
          }
        } else if stringEquals(key, "imgs") {
          if !sawImgs {
            sawImgs = true
            if case .success(let imgElements) = parseJSONArrayElements(raw) {
              for element in imgElements {
                if let image = jsonStringLiteral(element), Self.isSafeImageURL(image) {
                  pageImages.append(image)
                }
              }
            }
          }
        } else if stringEquals(key, "live") {
          if !sawLive {
            sawLive = true
            live = stringEquals(raw, "true")
          }
        } else if stringEquals(key, "blank") {
          if !sawBlank {
            sawBlank = true
            blank = stringEquals(raw, "true")
          }
        }
      }
      // Malformed canvases (missing or unsafe service id, or missing, zero, or
      // negative dimensions) cannot be rendered; normalize them as unavailable
      // (blank) placeholders at the same index so subsequent pages never shift.
      // Explicit blank canvases never keep service access enabled or retain images.
      let validCanvas = !stringIsEmpty(safeID) && width > 0 && height > 0
      let isBlank = blank || !validCanvas
      let effectiveImages = isBlank ? [] : pageImages
      let effectiveLive = isBlank ? false : live
      manifest.pages.append(
        Page(
          serviceID: safeID,
          width: validCanvas ? width : 0,
          height: validCanvas ? height : 0,
          label: label,
          images: effectiveImages,
          live: effectiveLive,
          blank: isBlank))
    }
    if manifest.pages.isEmpty {
      manifest.error = errorText
      manifest.unread = unreadFlag
    }
    return manifest
  }

  var canvasSwitch: CanvasSwitch {
    for page in pages where page.isDrawable {
      return .confirmed
    }
    return unread ? .pending : .none
  }

  /// The waits, in milliseconds, before each read again of an unread
  /// manifest: the first, then twice the one before each time, while the
  /// reader is attached (user, 2026-11-11: a plain doubling, no list).
  static let firstRetryDelay: Double = 2000
  static let maxRetryDelay: Double = 300_000

  static func retryDelay(after attempts: Int) -> Double {
    var delay = firstRetryDelay
    var doubled = 0
    while doubled < attempts && delay < maxRetryDelay {
      delay *= 2
      doubled += 1
    }
    return min(delay, maxRetryDelay)
  }
}
