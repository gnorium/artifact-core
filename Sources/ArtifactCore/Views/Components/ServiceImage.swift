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
  /// Result of reading a service's `info.json`, separating permanent HTTP
  /// failures (`400`, `403`, `404`, `410`) from transient errors.
  enum InfoReadOutcome: Sendable {
    case success(ServiceInfo)
    case transientFailure
    case terminalFailure(status: Int)
  }

  /// Parses IIIF `info.json` strictly from a 2xx HTTP response; non-success
  /// responses return `nil` so callers neither cache them nor record a
  /// healthy host outcome.
  static func parseResponse(ok: Bool, body: String) -> ServiceInfo? {
    guard ok else { return nil }
    return parse(body)
  }

  /// Classifies an `info.json` HTTP response for retry and exhaustion policy.
  static func classifyResponse(status: Int, ok: Bool, body: String) -> InfoReadOutcome {
    if HostHealth.isTerminalHTTPStatus(status) {
      return .terminalFailure(status: status)
    }
    guard ok, let info = parse(body) else {
      return .transientFailure
    }
    return .success(info)
  }
}

/// A single whole-image request candidate for `ServiceImage`, carrying its
/// width/height exclusion key (`0` for proportional `w,` or `max`/`full`) and
/// IIIF path suffix.
struct ServiceImageCandidate: Sendable, Equatable {
  let width: Int
  let height: Int
  let path: String

  static func == (lhs: ServiceImageCandidate, rhs: ServiceImageCandidate) -> Bool {
    lhs.width == rhs.width && lhs.height == rhs.height && stringEquals(lhs.path, rhs.path)
  }

  /// Constructs ordered thumbnail candidates for `deviceWidth` using `info`
  /// when cached (narrowest legal width `>= deviceWidth`, else widest legal
  /// width, else legal `max`/`full`), or a speculative width-only fallback
  /// before `info.json` is known.
  static func thumbnailCandidates(info: ServiceInfo?, deviceWidth: Int) -> [ServiceImageCandidate] {
    let wanted = max(1, deviceWidth)
    guard let info else {
      return [
        ServiceImageCandidate(
          width: wanted,
          height: 0,
          path: stringJoin(["full/", intToString(wanted), ",/0/default.", ServiceInfo.defaultFormat], separator: ""))
      ]
    }
    let pyramid = TilePyramid(width: info.width, height: info.height, info: info)
    let format = info.format
    let ladder = pyramid.wholeSizeLadder
    var wide: [AdvertisedSize] = []
    for pair in ladder.reversed() where pair.width >= wanted { wide.append(pair) }
    let chosen = wide.isEmpty ? Array(ladder.prefix(1)) : wide
    if !chosen.isEmpty {
      return chosen.map {
        ServiceImageCandidate(
          width: $0.width,
          height: info.supportsArbitrarySizes ? 0 : $0.height,
          path: pyramid.wholePath(size: $0, format: format))
      }
    }
    if pyramid.canRequestWholeMax {
      return [ServiceImageCandidate(width: 0, height: 0, path: pyramid.wholeMaxPath(format: format))]
    }
    return []
  }

  /// Constructs ordered largest-image candidates from `info` (widest legal
  /// rung first, or `max`/`full` when no ladder rung exists), or halving
  /// width-only fallbacks from `fallbackWidth` when `info.json` is unavailable.
  static func largestCandidates(info: ServiceInfo?, fallbackWidth: Int) -> [ServiceImageCandidate] {
    if let info {
      let pyramid = TilePyramid(width: info.width, height: info.height, info: info)
      let format = info.format
      let ladder = pyramid.wholeSizeLadder
      if !ladder.isEmpty {
        return ladder.map {
          ServiceImageCandidate(
            width: $0.width,
            height: info.supportsArbitrarySizes ? 0 : $0.height,
            path: pyramid.wholePath(size: $0, format: format))
        }
      }
      if pyramid.canRequestWholeMax {
        return [ServiceImageCandidate(width: 0, height: 0, path: pyramid.wholeMaxPath(format: format))]
      }
      return []
    }
    var list: [ServiceImageCandidate] = []
    var width = max(1, fallbackWidth)
    while width >= 1 {
      list.append(
        ServiceImageCandidate(
          width: width,
          height: 0,
          path: stringJoin(["full/", intToString(width), ",/0/default.", ServiceInfo.defaultFormat], separator: "")))
      width /= 2
    }
    return list
  }
}

/// Bounded attempt and terminal-failure state machine for `ServiceImage`.
/// Ensures every load terminates within `maxAttemptsPerLoad` attempts, classifies
/// permanent HTTP errors (`400`, `403`, `404`, `410`) as non-retryable terminal
/// failures, signals exhaustion strictly once, and requires explicit retry to restart.
struct ServiceImageLoadState: Sendable {
  static let defaultMaxAttemptsPerLoad = 8

  enum FailureKind: Sendable, Equatable {
    case transient
    case terminal(status: Int)
  }

  enum Step: Sendable, Equatable {
    case loadCandidate(index: Int)
    case wait(delayMs: Double)
    case waitForTransition
    case exhausted
    case idle
  }

  let maxAttemptsPerLoad: Int
  private(set) var candidateCount = 0
  private(set) var nextIndex = 0
  private(set) var attemptsUsed = 0
  private(set) var cooldownRestarts = 0
  private(set) var hasLoaded = false
  private(set) var terminated = false
  private(set) var hasExhausted = false
  private(set) var generation = 0
  private var waitingForWidth = false

  /// Invalidates callbacks already queued by a shared info read or an
  /// earlier image request, even if retry has cleared the stopped flag.
  mutating func invalidateCallbacks() {
    generation &+= 1
  }

  func accepts(_ ticket: Int) -> Bool {
    ticket == generation && !hasLoaded && !hasExhausted
  }

  init(maxAttemptsPerLoad: Int = ServiceImageLoadState.defaultMaxAttemptsPerLoad) {
    self.maxAttemptsPerLoad = max(1, maxAttemptsPerLoad)
  }

  mutating func configure(candidateCount: Int) {
    self.candidateCount = max(0, candidateCount)
    nextIndex = 0
    attemptsUsed = 0
    cooldownRestarts = 0
    waitingForWidth = false
    hasLoaded = false
    terminated = false
    hasExhausted = false
  }

  mutating func beginExplicitRetry() {
    invalidateCallbacks()
    nextIndex = 0
    attemptsUsed = 0
    cooldownRestarts = 0
    waitingForWidth = false
    hasLoaded = false
    terminated = false
    hasExhausted = false
  }

  mutating func nextStep(
    measured: Bool,
    isBad: (Int) -> Bool,
    gateClosed: Bool,
    nextChangeDelay: Double?
  ) -> Step {
    guard !hasLoaded, !terminated, !hasExhausted else { return .idle }
    guard attemptsUsed < maxAttemptsPerLoad else {
      return markExhausted()
    }
    while nextIndex < candidateCount, isBad(nextIndex) {
      nextIndex += 1
    }
    if nextIndex >= candidateCount {
      // Allow at most one cooldown pass on transient failures (and always wait
      // before exhausting a fresh load that has not yet made a single attempt)
      // so a permanently unavailable single-size service cannot restart forever
      // while a brand-new thumbnail cannot exhaust without trying.
      if (measured || attemptsUsed == 0), candidateCount > 0, cooldownRestarts == 0 || waitingForWidth,
        let delay = nextChangeDelay, delay.isFinite, delay >= 0
      {
        // Another viewer may have cooled every width before this load
        // began. Waiting for its first attempt is not a restart.
        waitingForWidth = true
        if attemptsUsed > 0 { cooldownRestarts = 1 }
        nextIndex = 0
        return .wait(delayMs: delay)
      }
      return markExhausted()
    }
    if measured && gateClosed {
      // Host listeners also wake for unrelated tile and info transitions.
      // A wake without a request consumes neither a retry nor an attempt.
      if let delay = nextChangeDelay, delay.isFinite, delay >= 0 {
        return .wait(delayMs: delay)
      }
      return .waitForTransition
    }
    return .loadCandidate(index: nextIndex)
  }

  mutating func recordAttemptStarted() {
    waitingForWidth = false
    attemptsUsed += 1
  }

  mutating func recordSuccess() {
    hasLoaded = true
  }

  /// Advances after a failure; returns `true` iff the load transitions to
  /// exhausted on this call (caller emits `onExhausted` strictly once).
  mutating func recordFailure(_ kind: FailureKind) -> Bool {
    switch kind {
    case .terminal:
      terminated = true
      return markExhausted() == .exhausted
    case .transient:
      nextIndex += 1
      if attemptsUsed >= maxAttemptsPerLoad {
        return markExhausted() == .exhausted
      }
      return false
    }
  }

  private mutating func markExhausted() -> Step {
    guard !hasExhausted else { return .idle }
    hasExhausted = true
    return .exhausted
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
    private nonisolated(unsafe) static var reading:
      [(service: String, waiting: [@Sendable (ServiceInfo.InfoReadOutcome) -> Void])] = []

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

    /// Reads a service's `info.json` once, preserving terminal HTTP failures
    /// (`400`, `403`, `404`, `410`) without poisoning the host-wide breaker.
    static func readOutcome(
      _ service: String, completion: @escaping @Sendable (ServiceInfo.InfoReadOutcome) -> Void
    ) {
      let base = TilePyramid.base(service)
      if let known = info(of: base) {
        completion(.success(known))
        return
      }
      for index in reading.indices where stringEquals(reading[index].service, base) {
        reading[index].waiting.append(completion)
        return
      }
      let health = health(forURL: base)
      let gate = health.gate(.info, now: now)
      guard gate != .closed else {
        completion(.transientFailure)
        return
      }
      let probe = gate == .probe
      let started = now
      let reservation = health.beginRequest(.info, probe: probe, now: started)
      reading.append((base, [completion]))
      final class Settled: @unchecked Sendable {
        var done = false
        var timeoutID: Int32 = -1
      }
      let state = Settled()
      let finish: @Sendable (ServiceInfo.InfoReadOutcome) -> Void = { outcome in
        guard !state.done else { return }
        state.done = true
        if state.timeoutID >= 0 {
          window.clearTimeout(state.timeoutID)
          state.timeoutID = -1
        }
        let elapsed = now - started
        switch outcome {
        case .success(let parsed):
          infoCache.set(base, info: parsed)
          health.finishRequest(reservation, outcome: .answered(latency: elapsed), now: now)
        case .terminalFailure:
          // A single missing/forbidden item must not trip the host-wide breaker.
          health.cancelRequest(reservation)
        case .transientFailure:
          health.finishRequest(reservation, outcome: .failed(after: elapsed), now: now)
        }
        var waiting: [@Sendable (ServiceInfo.InfoReadOutcome) -> Void] = []
        var kept: [(service: String, waiting: [@Sendable (ServiceInfo.InfoReadOutcome) -> Void])] = []
        for entry in reading {
          if stringEquals(entry.service, base) {
            waiting = entry.waiting
          } else {
            kept.append(entry)
          }
        }
        reading = kept
        for callback in waiting { callback(outcome) }
      }
      let timeoutMs = HostHealth.clampedDelay(reservation.timeoutMs)
      state.timeoutID = window.setTimeout(timeoutMs) {
        state.timeoutID = -1
        finish(.transientFailure)
      }
      window.fetch(TileURL.infoURL(from: base)) { response in
        finish(ServiceInfo.classifyResponse(status: response.status, ok: response.ok, body: response.jsonString))
      }
    }

    /// Reads a service's `info.json` once, as its host's breaker for that
    /// class lets it, and tells `completion` what it advertises—nil where it
    /// is not read (refused, failed, or held back by the breaker).
    static func read(_ service: String, completion: @escaping @Sendable (ServiceInfo?) -> Void) {
      readOutcome(service) { outcome in
        switch outcome {
        case .success(let info): completion(info)
        case .transientFailure, .terminalFailure: completion(nil)
        }
      }
    }
  }

  /// An `<img>` showing an image service's image whole, at a size the
  /// service advertises, through its host's health (`HostHealth`): never a
  /// region and never `max`, which a host such as the Internet Archive hangs
  /// on. A width that fails is let go for the next; loads terminate cleanly
  /// after at most `maxAttemptsPerLoad` attempts or on terminal HTTP errors,
  /// firing `onExhausted` strictly once until explicit `retry()`.
  public final class ServiceImage: @unchecked Sendable {
    public static let maxAttemptsPerLoad = ServiceImageLoadState.defaultMaxAttemptsPerLoad

    private let image: DOM.Element
    private let base: String
    /// Whether its requests are timed and counted against the host: not a
    /// thumbnail's, which the browser may hold back until it is seen
    /// (`loading="lazy"`).
    private let measured: Bool
    private let fallbackWidth: Int
    private let isThumbnail: Bool
    private var candidates: [ServiceImageCandidate] = []
    private var activeCandidateIndex = -1
    private var loadState: ServiceImageLoadState
    private var started: Double = 0
    private var probe = false
    private var activeReservation: HostHealth.RequestReservation?
    private var active = false
    private var stopped = false
    private var exhaustedEmitted = false
    private var loadListener: Int32 = -1
    private var errorListener: Int32 = -1
    private var timer: Int32 = -1
    private var healthListenerHost: HostHealth?
    private var healthListenerToken = -1
    private let onExhausted: (@Sendable () -> Void)?

    public var isExhausted: Bool { loadState.hasExhausted }

    private init(
      image: DOM.Element, service: String, measured: Bool, fallbackWidth: Int, isThumbnail: Bool,
      maxAttempts: Int, onExhausted: (@Sendable () -> Void)? = nil
    ) {
      self.image = image
      self.base = TilePyramid.base(service)
      self.measured = measured
      self.fallbackWidth = fallbackWidth
      self.isThumbnail = isThumbnail
      self.loadState = ServiceImageLoadState(maxAttemptsPerLoad: maxAttempts)
      self.onExhausted = onExhausted
    }

    /// A thumbnail `deviceWidth` device pixels wide: the narrowest size the
    /// service advertises at least that wide, where the page has read what
    /// it advertises (the reader reads it for the page on screen); else that
    /// width itself, which any service past IIIF's level 0 answers.
    @discardableResult
    public static func showThumbnail(
      _ image: DOM.Element, service: String, deviceWidth: Int,
      maxAttempts: Int = ServiceImage.maxAttemptsPerLoad,
      onExhausted: (@Sendable () -> Void)? = nil
    ) -> ServiceImage {
      let wanted = max(1, deviceWidth)
      let shown = ServiceImage(
        image: image, service: service, measured: false, fallbackWidth: wanted, isThumbnail: true,
        maxAttempts: maxAttempts, onExhausted: onExhausted)
      shown.configureThumbnailCandidates()
      shown.next()
      return shown
    }

    private func configureThumbnailCandidates() {
      let list = ServiceImageCandidate.thumbnailCandidates(
        info: ImageServices.info(of: base), deviceWidth: fallbackWidth)
      candidates = list
      loadState.configure(candidateCount: list.count)
    }

    /// The widest size the service advertises that answers, a narrower one
    /// each time one fails; where what it advertises cannot be read,
    /// `fallbackWidth` (the device pixels it is shown across) and its halves.
    /// Terminal HTTP errors on `info.json` (`400`, `403`, `404`, `410`) stop
    /// immediately and invoke `onExhausted` once.
    @discardableResult
    public static func showLargest(
      _ image: DOM.Element, service: String, fallbackWidth: Int,
      maxAttempts: Int = ServiceImage.maxAttemptsPerLoad,
      onExhausted: (@Sendable () -> Void)? = nil
    ) -> ServiceImage {
      let shown = ServiceImage(
        image: image, service: service, measured: true, fallbackWidth: max(1, fallbackWidth), isThumbnail: false,
        maxAttempts: maxAttempts, onExhausted: onExhausted)
      shown.beginLargestLoad()
      return shown
    }

    private func beginLargestLoad() {
      let ticket = loadState.generation
      ImageServices.readOutcome(base) { [self] outcome in
        guard !stopped, loadState.accepts(ticket) else { return }
        switch outcome {
        case .terminalFailure(let status):
          if loadState.recordFailure(.terminal(status: status)) {
            emitExhausted()
          }
          return
        case .success(let info):
          let list = ServiceImageCandidate.largestCandidates(info: info, fallbackWidth: fallbackWidth)
          candidates = list
          loadState.configure(candidateCount: list.count)
        case .transientFailure:
          let list = ServiceImageCandidate.largestCandidates(info: nil, fallbackWidth: fallbackWidth)
          candidates = list
          loadState.configure(candidateCount: list.count)
        }
        next()
      }
    }

    /// Explicit retry after exhaustion or terminal failure.
    public func retry() {
      stop()
      stopped = false
      exhaustedEmitted = false
      loadState.beginExplicitRetry()
      let health = ImageServices.health(forURL: base)
      for candidate in candidates where candidate.width > 0 {
        health.clearBad(service: base, width: candidate.width, height: candidate.height)
      }
      if isThumbnail {
        configureThumbnailCandidates()
        next()
      } else {
        beginLargestLoad()
      }
    }

    /// Lets go of its request, its listeners and its timer.
    public func stop() {
      stopped = true
      loadState.invalidateCallbacks()
      if active {
        active = false
        if let reservation = activeReservation {
          activeReservation = nil
          ImageServices.health(forURL: base).cancelRequest(reservation)
        }
        probe = false
        image.removeAttribute("src")
      }
      unlisten()
      unobserveHealth()
      if timer >= 0 {
        window.clearTimeout(timer)
        timer = -1
      }
    }

    private func observeHealth(_ target: HostHealth) {
      if let previous = healthListenerHost, previous === target { return }
      unobserveHealth()
      healthListenerHost = target
      let ticket = loadState.generation
      healthListenerToken = target.registerListener { [self] in
        guard !stopped, !active, loadState.accepts(ticket) else { return }
        if timer >= 0 {
          window.clearTimeout(timer)
          timer = -1
        }
        next()
      }
    }

    private func unobserveHealth() {
      if let previous = healthListenerHost, healthListenerToken >= 0 {
        previous.unregisterListener(healthListenerToken)
      }
      healthListenerHost = nil
      healthListenerToken = -1
    }

    private func emitExhausted() {
      guard !exhaustedEmitted else { return }
      exhaustedEmitted = true
      stopped = true
      unlisten()
      unobserveHealth()
      if timer >= 0 {
        window.clearTimeout(timer)
        timer = -1
      }
      onExhausted?()
    }

    private func next() {
      guard !stopped, !active else { return }
      loadState.invalidateCallbacks()
      let ticket = loadState.generation
      // Stop cleanly if the `<img>` was removed from the DOM so recursive retry
      // timers and event listeners do not retain `self` indefinitely.
      guard document.body.contains(image) else {
        stop()
        return
      }
      unlisten()
      unobserveHealth()
      if timer >= 0 {
        window.clearTimeout(timer)
        timer = -1
      }
      let health = ImageServices.health(forURL: base)
      let now = ImageServices.now
      let gate = health.gate(.whole, now: now)
      let nextDelay = health.nextChange(now: now, service: base).map { HostHealth.clampedDelay($0 - now) }
      let step = loadState.nextStep(
        measured: measured,
        isBad: { idx in
          let c = candidates[idx]
          return c.width > 0 && health.isBad(service: base, width: c.width, height: c.height, now: now)
        },
        gateClosed: gate == .closed,
        nextChangeDelay: nextDelay)
      let candidateIndex: Int
      switch step {
      case .idle:
        return
      case .exhausted:
        emitExhausted()
        return
      case .wait(let delayMs):
        observeHealth(health)
        timer = window.setTimeout(HostHealth.clampedDelay(delayMs)) { [self] in
          guard loadState.accepts(ticket) else { return }
          timer = -1
          next()
        }
        return
      case .waitForTransition:
        observeHealth(health)
        return
      case .loadCandidate(let index):
        candidateIndex = index
      }
      let timeoutMs: Double
      if measured {
        probe = (gate == .probe)
        started = now
        active = true
        let reservation = health.beginRequest(.whole, probe: probe, now: now)
        activeReservation = reservation
        timeoutMs = reservation.timeoutMs
      } else {
        probe = false
        activeReservation = nil
        active = true
        timeoutMs = health.requestTimeout(.whole, probe: false)
      }
      timer = window.setTimeout(HostHealth.clampedDelay(timeoutMs)) { [self] in
        guard !stopped, active, loadState.accepts(ticket) else { return }
        timer = -1
        image.removeAttribute("src")
        finish(answered: false)
      }
      loadState.recordAttemptStarted()
      activeCandidateIndex = candidateIndex
      loadListener = image.addEventListener(.load) { [self] _ in
        if loadState.accepts(ticket) { finish(answered: true) }
      }
      errorListener = image.addEventListener(.error) { [self] _ in
        if loadState.accepts(ticket) { finish(answered: false) }
      }
      image.setAttribute("src", TileURL.appendingPath(candidates[candidateIndex].path, to: base))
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
      let candidate: ServiceImageCandidate? =
        (activeCandidateIndex >= 0 && activeCandidateIndex < candidates.count)
        ? candidates[activeCandidateIndex]
        : nil
      activeCandidateIndex = -1
      let reservation = activeReservation
      activeReservation = nil
      probe = false
      if answered {
        loadState.recordSuccess()
        if let candidate, candidate.width > 0 {
          health.clearBad(service: base, width: candidate.width, height: candidate.height)
        }
        if let reservation {
          health.finishRequest(reservation, outcome: .answered(latency: now - started), now: now)
        }
        return
      }
      if measured {
        let elapsed = now - started
        if let reservation {
          health.finishRequest(reservation, outcome: .failed(after: elapsed), now: now)
        }
        if let candidate, candidate.width > 0 {
          health.markBad(
            service: base, width: candidate.width, height: candidate.height, now: now, after: elapsed)
        }
      }
      if loadState.recordFailure(.transient) {
        emitExhausted()
        return
      }
      next()
    }
  }
#endif
