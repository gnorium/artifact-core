import EmbeddedSwiftUtilities

/// Bounded LRU cache of parsed IIIF `ServiceInfo` documents, keyed by
/// normalized service base URL via `stringEquals` (Embedded-Swift / WASM-safe:
/// avoids `Dictionary<String, ...>` and `String.hashValue`).
///
/// Entries are ordered from least-recently-used (`index 0`) to
/// most-recently-used (last index). Both entry count (`maxEntries`) and total
/// entry weight (`maxWeight`) are capped so neither many distinct services nor
/// large `sizes`/`scaleFactors` payloads grow memory without bound.
struct ServiceInfoCache: Sendable {
  static let maxEntries = 128
  static let maxWeight = 8_192

  let maxEntries: Int
  let maxWeight: Int

  private struct Entry: Sendable {
    let service: String
    let info: ServiceInfo
    let weight: Int
  }

  private var entries: [Entry] = []
  private(set) var totalWeight = 0

  init(maxEntries: Int = ServiceInfoCache.maxEntries, maxWeight: Int = ServiceInfoCache.maxWeight) {
    self.maxEntries = max(1, maxEntries)
    self.maxWeight = max(1, maxWeight)
  }

  var count: Int { entries.count }

  static func weight(of info: ServiceInfo) -> Int {
    let (sum1, ov1) = 1.addingReportingOverflow(info.advertisedSizes.count)
    if ov1 { return Int.max }
    var total = sum1
    for config in info.tileConfigs {
      let (withConfig, ovConfig) = total.addingReportingOverflow(1)
      if ovConfig { return Int.max }
      let (withFactors, ovFactors) = withConfig.addingReportingOverflow(config.scaleFactors.count)
      if ovFactors { return Int.max }
      total = withFactors
    }
    return total
  }

  mutating func get(_ base: String) -> ServiceInfo? {
    for index in entries.indices where stringEquals(entries[index].service, base) {
      let entry = entries[index]
      if index + 1 < entries.count {
        entries.remove(at: index)
        entries.append(entry)
      }
      return entry.info
    }
    return nil
  }

  mutating func set(_ base: String, info: ServiceInfo) {
    for index in entries.indices where stringEquals(entries[index].service, base) {
      totalWeight -= entries[index].weight
      entries.remove(at: index)
      break
    }
    let entryWeight = Self.weight(of: info)
    guard entryWeight <= maxWeight else { return }
    while !entries.isEmpty && (entries.count >= maxEntries || totalWeight > maxWeight - entryWeight) {
      let evicted = entries.removeFirst()
      totalWeight -= evicted.weight
    }
    entries.append(Entry(service: base, info: info, weight: entryWeight))
    totalWeight += entryWeight
  }
}

/// Bounded LRU cache of `HostHealth` records, keyed by host name via
/// `stringEquals` (Embedded-Swift / WASM-safe).
///
/// Entries are ordered from least-recently-used (`index 0`) to
/// most-recently-used (last index). When over `maxEntries`, the oldest idle
/// host (`inflight == 0 && !isActive(host)`) is evicted; active hosts are
/// never evicted while requests or reads are in flight.
struct HostHealthCache: Sendable {
  static let maxEntries = 64

  let maxEntries: Int
  private var entries: [HostHealth] = []

  init(maxEntries: Int = HostHealthCache.maxEntries) {
    self.maxEntries = max(1, maxEntries)
  }

  var count: Int { entries.count }

  mutating func getOrCreate(
    _ host: String,
    isActive: (HostHealth) -> Bool = { _ in false }
  ) -> HostHealth {
    for index in entries.indices where stringEquals(entries[index].name, host) {
      let existing = entries[index]
      if index + 1 < entries.count {
        entries.remove(at: index)
        entries.append(existing)
      }
      if entries.count > maxEntries {
        evictIdleEntries(excludingLast: true, isActive: isActive)
      }
      return existing
    }
    let created = HostHealth(name: host)
    entries.append(created)
    evictIdleEntries(excludingLast: true, isActive: isActive)
    return created
  }

  private mutating func evictIdleEntries(excludingLast: Bool, isActive: (HostHealth) -> Bool) {
    while entries.count > maxEntries {
      let limit = excludingLast ? entries.count - 1 : entries.count
      var victimIndex: Int?
      for index in 0..<limit {
        let candidate = entries[index]
        if candidate.inflight == 0 && !isActive(candidate) {
          victimIndex = index
          break
        }
      }
      guard let victimIndex else { break }
      entries.remove(at: victimIndex)
    }
  }
}

/// Extracts the authority/host portion of an image service URL for `HostHealth`
/// keying. Returns `""` for relative addresses (same-origin copies) and
/// terminates host extraction at the earliest `/`, `?`, or `#` delimiter.
func imageServiceHost(of url: String) -> String {
  // A relative address (the copy Gnorium kept, under the page's own
  // origin) is the page's own host, one for all of them.
  let bytes = Array(url.utf8)
  guard !bytes.isEmpty else { return "" }
  if bytes[0] == 0x2F && (bytes.count == 1 || bytes[1] != 0x2F) {
    return ""
  }
  var authorityStart: Int?
  var i = 0
  while i < bytes.count {
    let b = bytes[i]
    if b == 0x3F || b == 0x23 {  // '?' or '#'
      return ""
    }
    if b == 0x2F {  // '/'
      if i + 1 < bytes.count && bytes[i + 1] == 0x2F {
        authorityStart = i + 2
        break
      }
      return ""
    }
    i += 1
  }
  guard let start = authorityStart else { return "" }
  var end = start
  while end < bytes.count {
    let b = bytes[end]
    if b == 0x2F || b == 0x3F || b == 0x23 {  // '/', '?', or '#'
      break
    }
    end += 1
  }
  return String(decoding: bytes[start..<end], as: UTF8.self)
}

extension ServiceInfo {
  /// Parses IIIF `info.json` strictly from a 2xx HTTP response; non-success
  /// responses return `nil` so callers neither cache them nor record a
  /// healthy host outcome.
  static func parseResponse(ok: Bool, body: String) -> ServiceInfo? {
    guard ok else { return nil }
    return parse(body)
  }
}

#if CLIENT
  import DOMBuilder
  import WebAPIs
  import WebTypes

  /// What this page knows of the image services and the hosts it reads:
  /// each host's measured health (`HostHealth`) and each service's
  /// `info.json`, read once and shared by every canvas, thumbnail and
  /// lightbox that shows it.
  enum ImageServices {
    private nonisolated(unsafe) static var healthCache = HostHealthCache()
    private nonisolated(unsafe) static var infoCache = ServiceInfoCache()
    /// Services whose `info.json` is being read, and who waits for it.
    private nonisolated(unsafe) static var reading: [(service: String, waiting: [@Sendable (ServiceInfo?) -> Void])] =
      []

    static var now: Double { window.performance.now() }

    /// The host of a URL, which keys what a host serves.
    static func host(of url: String) -> String {
      imageServiceHost(of: url)
    }

    private static func hasActiveReading(forHost hostName: String) -> Bool {
      for entry in reading where stringEquals(host(of: entry.service), hostName) {
        return true
      }
      return false
    }

    /// What this page knows of the host of `url`.
    static func health(forURL url: String) -> HostHealth {
      let name = host(of: url)
      return healthCache.getOrCreate(name) { candidate in
        hasActiveReading(forHost: candidate.name)
      }
    }

    /// What a service advertises, if its `info.json` has been read.
    static func info(of service: String) -> ServiceInfo? {
      let base = TilePyramid.base(service)
      return infoCache.get(base)
    }

    /// Reads a service's `info.json` once, as its host's breaker for that
    /// class lets it, and tells `completion` what it advertises—nil where it
    /// is not read (refused, failed, or held back by the breaker).
    static func read(_ service: String, completion: @escaping @Sendable (ServiceInfo?) -> Void) {
      let base = TilePyramid.base(service)
      if let known = info(of: base) {
        completion(known)
        return
      }
      for index in reading.indices where stringEquals(reading[index].service, base) {
        reading[index].waiting.append(completion)
        return
      }
      let health = health(forURL: base)
      let gate = health.gate(.info, now: now)
      guard gate != .closed else {
        completion(nil)
        return
      }
      let probe = gate == .probe
      health.began(.info, probe: probe)
      reading.append((base, [completion]))
      let started = now
      final class Settled: @unchecked Sendable {
        var done = false
        var timeoutID: Int32 = -1
      }
      let state = Settled()
      let finish: @Sendable (ServiceInfo?) -> Void = { parsed in
        guard !state.done else { return }
        state.done = true
        if state.timeoutID >= 0 {
          window.clearTimeout(state.timeoutID)
          state.timeoutID = -1
        }
        let elapsed = now - started
        if let parsed {
          infoCache.set(base, info: parsed)
          health.finished(.info, outcome: .answered(latency: elapsed), probe: probe, now: now)
        } else {
          health.finished(.info, outcome: .failed(after: elapsed), probe: probe, now: now)
        }
        var waiting: [@Sendable (ServiceInfo?) -> Void] = []
        var kept: [(service: String, waiting: [@Sendable (ServiceInfo?) -> Void])] = []
        for entry in reading {
          if stringEquals(entry.service, base) {
            waiting = entry.waiting
          } else {
            kept.append(entry)
          }
        }
        reading = kept
        for callback in waiting { callback(parsed) }
      }
      let timeoutMs = HostHealth.clampedDelay(health.timeout(.info) ?? 15_000)
      state.timeoutID = window.setTimeout(timeoutMs) {
        state.timeoutID = -1
        finish(nil)
      }
      window.fetch(TileURL.infoURL(from: base)) { response in
        finish(ServiceInfo.parseResponse(ok: response.ok, body: response.jsonString))
      }
    }
  }

  /// An `<img>` showing an image service's image whole, at a size the
  /// service advertises, through its host's health (`HostHealth`): never a
  /// region and never `max`, which a host such as the Internet Archive hangs
  /// on. A width that fails is let go for the next.
  public final class ServiceImage: @unchecked Sendable {
    private let image: DOM.Element
    private let base: String
    /// Whether its requests are timed and counted against the host: not a
    /// thumbnail's, which the browser may hold back until it is seen
    /// (`loading="lazy"`).
    private let measured: Bool
    private struct RequestCandidate {
      let width: Int
      let path: String
    }

    private var candidates: [RequestCandidate] = []
    private var index = 0
    private var started: Double = 0
    private var probe = false
    private var active = false
    private var stopped = false
    private var loadListener: Int32 = -1
    private var errorListener: Int32 = -1
    private var timer: Int32 = -1
    private let onExhausted: (@Sendable () -> Void)?

    private init(
      image: DOM.Element, service: String, measured: Bool, onExhausted: (@Sendable () -> Void)? = nil
    ) {
      self.image = image
      self.base = TilePyramid.base(service)
      self.measured = measured
      self.onExhausted = onExhausted
    }

    /// A thumbnail `deviceWidth` device pixels wide: the narrowest size the
    /// service advertises at least that wide, where the page has read what
    /// it advertises (the reader reads it for the page on screen); else that
    /// width itself, which any service past IIIF's level 0 answers.
    @discardableResult
    public static func showThumbnail(
      _ image: DOM.Element, service: String, deviceWidth: Int, onExhausted: (@Sendable () -> Void)? = nil
    ) -> ServiceImage {
      let shown = ServiceImage(image: image, service: service, measured: false, onExhausted: onExhausted)
      let wanted = max(1, deviceWidth)
      if let info = ImageServices.info(of: service) {
        let pyramid = TilePyramid(width: info.width, height: info.height, info: info)
        let format = info.format
        let ladder = pyramid.wholeSizeLadder
        var wide: [AdvertisedSize] = []
        for pair in ladder.reversed() where pair.width >= wanted { wide.append(pair) }
        let chosen = wide.isEmpty ? Array(ladder.prefix(1)) : wide
        if !chosen.isEmpty {
          shown.candidates = chosen.map {
            RequestCandidate(width: $0.width, path: pyramid.wholePath(size: $0, format: format))
          }
        } else if !info.hasInvalidMaxLimit && info.version == .v3 && !info.supportsArbitrarySizes
          && pyramid.serves(width: info.width)
        {
          shown.candidates = [RequestCandidate(width: 0, path: pyramid.wholeMaxPath(format: format))]
        }
      } else {
        shown.candidates = [
          RequestCandidate(
            width: wanted,
            path: stringJoin(["full/", intToString(wanted), ",/0/default.", ServiceInfo.defaultFormat], separator: ""))
        ]
      }
      shown.next()
      return shown
    }

    /// The widest size the service advertises that answers, a narrower one
    /// each time one fails; where what it advertises cannot be read,
    /// `fallbackWidth` (the device pixels it is shown across) and its halves.
    @discardableResult
    public static func showLargest(
      _ image: DOM.Element, service: String, fallbackWidth: Int, onExhausted: (@Sendable () -> Void)? = nil
    ) -> ServiceImage {
      let shown = ServiceImage(image: image, service: service, measured: true, onExhausted: onExhausted)
      ImageServices.read(service) { info in
        guard !shown.stopped else { return }
        if let info {
          let pyramid = TilePyramid(width: info.width, height: info.height, info: info)
          let format = info.format
          let ladder = pyramid.wholeSizeLadder
          if !ladder.isEmpty {
            shown.candidates = ladder.map {
              RequestCandidate(width: $0.width, path: pyramid.wholePath(size: $0, format: format))
            }
          } else if !info.hasInvalidMaxLimit && info.version == .v3 && !info.supportsArbitrarySizes
            && pyramid.serves(width: info.width)
          {
            shown.candidates = [RequestCandidate(width: 0, path: pyramid.wholeMaxPath(format: format))]
          }
        } else {
          var list: [RequestCandidate] = []
          var width = max(1, fallbackWidth)
          while width >= 1 {
            list.append(
              RequestCandidate(
                width: width,
                path: stringJoin(
                  ["full/", intToString(width), ",/0/default.", ServiceInfo.defaultFormat], separator: "")))
            width /= 2
          }
          shown.candidates = list
        }
        shown.next()
      }
      return shown
    }

    /// Lets go of its request, its listeners and its timer.
    public func stop() {
      stopped = true
      if active {
        active = false
        if measured { ImageServices.health(forURL: base).cancelled(.whole, probe: probe) }
        probe = false
        image.removeAttribute("src")
      }
      unlisten()
      if timer >= 0 {
        window.clearTimeout(timer)
        timer = -1
      }
    }

    private func next() {
      guard !stopped else { return }
      // Stop cleanly if the `<img>` was removed from the DOM so recursive retry
      // timers and event listeners do not retain `self` indefinitely.
      guard document.body.contains(image) else {
        stop()
        return
      }
      unlisten()
      if timer >= 0 {
        window.clearTimeout(timer)
        timer = -1
      }
      let health = ImageServices.health(forURL: base)
      let now = ImageServices.now
      while index < candidates.count,
        candidates[index].width > 0 && health.isBad(width: candidates[index].width, now: now)
      {
        index += 1
      }
      guard index < candidates.count else {
        // None left to try now: asked again when the host's next wait is
        // over (a thumbnail, not measured, is left empty).
        if measured, let then = health.nextChange(now: now) {
          index = 0
          timer = window.setTimeout(HostHealth.clampedDelay(then - now)) { [self] in
            timer = -1
            next()
          }
        } else {
          onExhausted?()
        }
        return
      }
      if measured {
        switch health.gate(.whole, now: now) {
        case .closed:
          let delay = health.nextChange(now: now).map { HostHealth.clampedDelay($0 - now) } ?? HostHealth.minimumTimeout
          timer = window.setTimeout(delay) { [self] in
            timer = -1
            next()
          }
          return
        case .probe: probe = true
        case .open: probe = false
        }
        started = now
        active = true
        health.began(.whole, probe: probe)
        if !probe, let limit = health.timeout(.whole) {
          timer = window.setTimeout(HostHealth.clampedDelay(limit)) { [self] in
            timer = -1
            guard !stopped, active else { return }
            image.removeAttribute("src")
            finish(answered: false)
          }
        }
      } else {
        active = true
      }
      loadListener = image.addEventListener(.load) { [self] _ in finish(answered: true) }
      errorListener = image.addEventListener(.error) { [self] _ in finish(answered: false) }
      image.setAttribute("src", TileURL.appendingPath(candidates[index].path, to: base))
    }

    private func unlisten() {
      if loadListener >= 0 { image.removeEventListener(.load, loadListener) }
      if errorListener >= 0 { image.removeEventListener(.error, errorListener) }
      loadListener = -1
      errorListener = -1
    }

    private func finish(answered: Bool) {
      guard !stopped, loadListener >= 0 else { return }
      active = false
      unlisten()
      if timer >= 0 {
        window.clearTimeout(timer)
        timer = -1
      }
      let health = ImageServices.health(forURL: base)
      let now = ImageServices.now
      let width = candidates[index].width
      let wasProbe = probe
      probe = false
      if answered {
        if width > 0 { health.clearBad(width: width) }
        if measured { health.finished(.whole, outcome: .answered(latency: now - started), probe: wasProbe, now: now) }
        return
      }
      if measured {
        let elapsed = now - started
        health.finished(.whole, outcome: .failed(after: elapsed), probe: wasProbe, now: now)
        if width > 0 { health.markBad(width: width, now: now, after: elapsed) }
      }
      index += 1
      next()
    }
  }
#endif
