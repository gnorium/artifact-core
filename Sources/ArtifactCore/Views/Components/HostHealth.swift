#if CLIENT
  import WebAPIs
#else
  import Foundation
#endif

/// What this page has learned of one image host from the requests it has
/// made it, so that a host that has gone bad (the Internet Archive's IIIF
/// answering every region request with a 504 a minute on, or hanging a size)
/// costs what its own answers say a request takes, not a minute a request.
///
/// A request is of one of three classes (`Kind`): a **tile** (a region of the
/// image), a **whole** image (a size of it, the reader's first copy, an
/// archived copy) or the service's **info** (`info.json`). A host can fail one
/// class and serve another.
///
/// Every value is measured or a named convention—no tuned constant:
///
/// - **Timeout** (`timeout`): a request still unanswered past Tukey's upper
///   fence over the class's answer times—the third quartile plus 1.5
///   interquartile ranges (`fenceReach`, the convention `type_scale.fence`
///   uses), taken on their logarithms, since answer times are positive and
///   skewed right—is abandoned (cancelled, so its connection is free). The
///   quartiles are linear between order statistics (Hyndman and Fan's type
///   7, R's and NumPy's default) and need a point in each quartile
///   (`fenceSamples`, 4); a class with fewer borrows the host's answers of
///   every class, and with fewer still no request is timed out by this page
///   (the browser's and the host's own limits stand). A fence is never
///   taken under one second (`minimumTimeout`, RFC 6298 §2.4's floor for a
///   measured timeout), so a host whose answers barely vary is not cut off
///   by its own jitter. A request that tests the host (a probe) is never
///   timed out: it runs to its end, so a slow but living host is learned,
///   not cut off.
/// - **Breaker** (`gate`): it opens after `tolerance` failures in a row—the
///   smallest run whose chance under the class's success rate is below the
///   conventional 5% (`significance`): `ceil(log 0.05 / log(1 − p))`, with `p`
///   by Laplace's rule of succession, `(answers + 1) / (requests + 2)`, over
///   the class's requests before the run. Open, no request of the class is
///   made for the **cool-down**: the class's fence (or, without one, the time
///   the failure took), doubled each time it opens again (binary exponential
///   backoff), with no cap but what that gives. Then one request is let
///   through to test the host (`.probe`): answered, the breaker closes;
///   failed, it opens again. A class with a fallback that has never been
///   answered (tiles, which whole images stand in for; the info, without
///   which whole images are asked for at the powers of two) starts as if its
///   cool-down were over: one request at a time until one is answered. Whole
///   images have nothing to fall back to and start closed.
/// - **Retries**: a failed request is asked again at once while its class's
///   breaker is closed; the breaker bounds them.
/// - **Concurrency**: none of this page's own—the browser keeps its own queue
///   per host. A request that goes out while `browserConnections` (6, what
///   Chrome, Safari and Firefox send to one host at once over HTTP/1.1) or
///   more are out may wait in that queue, not at the host: it is `suspect`,
///   and its first timeout is not counted as a failure.
/// - **Sizes** (`isBad`): a whole-image width that failed is not asked for
///   again for the whole images' fence (or the time the failure took),
///   doubled each time that width fails again.
///
/// Pure arithmetic over `now` (milliseconds): the client's compositor and the
/// tests share it.
final class HostHealth: @unchecked Sendable {
  enum Kind: Int {
    /// A region of the image.
    case tile = 0
    /// The whole image at a width.
    case whole = 1
    /// The service's `info.json`.
    case info = 2
  }

  enum Gate {
    /// Requests go out.
    case open
    /// One request may go out to test the host: the breaker's cool-down is
    /// over, or the class has never been answered.
    case probe
    /// None.
    case closed
  }

  enum Outcome {
    case answered(latency: Double)
    /// Failed (an error, or abandoned at the timeout) after `after`
    /// milliseconds.
    case failed(after: Double)
  }

  /// The conventional significance level a run of failures is judged at.
  static let significance = 0.05
  /// Tukey's fence: the third quartile plus this many interquartile ranges.
  static let fenceReach = 1.5
  /// The answers a fence needs: one in each quartile.
  static let fenceSamples = 4
  /// What a browser sends to one host at once over HTTP/1.1.
  static let browserConnections = 6
  /// The least a measured timeout is, in milliseconds: RFC 6298's (§2.4)
  /// rounding of a computed retransmission timeout up to one second, so a
  /// host whose answers barely vary is not cut off by its own jitter.
  static let minimumTimeout = 1000.0
  /// The most a measured timeout or backoff wait is, in milliseconds (24 h):
  /// well below the browser 32-bit signed `setTimeout` limit (2_147_483_647 ms)
  /// so a timer never overflows and wraps to 0 ms.
  static let maximumTimeout = 86_400_000.0
  /// Rolling sample cap per request class so memory and fence sorting stay bounded.
  static let maxLatencySamples = 256
  /// Maximum distinct failed widths tracked per host.
  static let maxBadWidths = 64

  /// Classifies permanent HTTP client error codes that must not trigger retries.
  static func isTerminalHTTPStatus(_ status: Int) -> Bool {
    status == 400 || status == 403 || status == 404 || status == 410
  }

  static func clampedDelay(_ ms: Double) -> Double {
    guard ms.isFinite else { return maximumTimeout }
    return min(maximumTimeout, max(0, ms))
  }

  let name: String
  /// Requests out now, of every class.
  private(set) var inflight = 0

  private var latencies: [[Double]] = [[], [], []]
  private var answered = [0, 0, 0]
  private var failures = [0, 0, 0]
  private var streak = [0, 0, 0]
  private var openedAt = [-1.0, -1.0, -1.0]
  private var coolDowns = [0.0, 0.0, 0.0]
  private var opens = [0, 0, 0]
  private var probing = [false, false, false]
  private var badWidths: [(width: Int, until: Double, failures: Int)] = []
  private var nextListenerToken = 1
  private var listeners: [(token: Int, callback: () -> Void)] = []

  init(name: String) {
    self.name = name
  }

  /// Registers a gate-transition listener woken on probe completion, failure,
  /// cancellation, breaker change, or explicit reset. Returns a token
  /// for `unregisterListener(_:)`.
  @discardableResult
  func registerListener(_ callback: @escaping () -> Void) -> Int {
    let token = nextListenerToken
    nextListenerToken &+= 1
    if nextListenerToken <= 0 { nextListenerToken = 1 }
    listeners.append((token: token, callback: callback))
    return token
  }

  /// Removes a previously registered gate-transition listener.
  func unregisterListener(_ token: Int) {
    listeners.removeAll { $0.token == token }
  }

  /// Current count of registered gate-transition listeners.
  var listenerCount: Int { listeners.count }

  private func notifyListeners() {
    guard !listeners.isEmpty else { return }
    let snapshot = listeners
    for entry in snapshot {
      if listeners.contains(where: { $0.token == entry.token }) {
        entry.callback()
      }
    }
  }

  /// Whether the class has another to fall back to while it is unproven.
  private static func hasFallback(_ kind: Kind) -> Bool {
    kind != .whole
  }

  // MARK: - Measured

  /// The answer times a statistic of the class is taken over: its own, or,
  /// with fewer than `minimum`, the host's of every class; empty if those
  /// are fewer too.
  private func samples(_ kind: Kind, minimum: Int) -> [Double] {
    let own = latencies[kind.rawValue]
    if own.count >= minimum { return own }
    let pooled = latencies[0] + latencies[1] + latencies[2]
    return pooled.count >= minimum ? pooled : []
  }

  /// The quantile `p` of `sorted`, linear between order statistics (Hyndman
  /// and Fan's type 7).
  static func quantile(_ sorted: [Double], _ p: Double) -> Double {
    let position = Double(sorted.count - 1) * p
    let lower = Int(position)
    let upper = min(lower + 1, sorted.count - 1)
    return sorted[lower] + (position - Double(lower)) * (sorted[upper] - sorted[lower])
  }

  /// Tukey's upper fence over the class's answer times (on their
  /// logarithms), in milliseconds; nil without enough answers.
  func fence(_ kind: Kind) -> Double? {
    let times = samples(kind, minimum: Self.fenceSamples)
    guard !times.isEmpty else { return nil }
    var logs: [Double] = []
    for time in times { logs.append(log(max(time.isFinite ? time : 1, 1))) }
    logs.sort()
    let first = Self.quantile(logs, 0.25)
    let third = Self.quantile(logs, 0.75)
    let raw = exp(third + Self.fenceReach * (third - first))
    return raw.isFinite ? min(raw, Self.maximumTimeout) : Self.maximumTimeout
  }

  /// How long a request of the class may go unanswered: its fence, never
  /// under `minimumTimeout` and never over `maximumTimeout`; nil for no limit
  /// of this page's.
  func timeout(_ kind: Kind) -> Double? {
    guard let fence = fence(kind) else { return nil }
    return min(Self.maximumTimeout, max(fence, Self.minimumTimeout))
  }

  /// The class's median answer time (the host's, where the class has none);
  /// nil before any answer.
  func typical(_ kind: Kind) -> Double? {
    var times = samples(kind, minimum: 1)
    guard !times.isEmpty else { return nil }
    times.sort()
    return Self.quantile(times, 0.5)
  }

  /// Failures in a row that open the breaker: the smallest run whose chance
  /// is below `significance` at the class's success rate before the run.
  func tolerance(_ kind: Kind) -> Int {
    let index = kind.rawValue
    let answers = Double(answered[index])
    let earlierFailures = Double(failures[index] - streak[index])
    let success = (answers + 1) / (answers + earlierFailures + 2)
    let run = ceil(log(Self.significance) / log(1 - success))
    return max(1, Int(run))
  }

  /// Whether the class has ever been answered by the host.
  func isProven(_ kind: Kind) -> Bool {
    answered[kind.rawValue] > 0
  }

  // MARK: - The breaker

  func gate(_ kind: Kind, now: Double) -> Gate {
    let index = kind.rawValue
    if openedAt[index] >= 0 {
      return now < openedAt[index] + coolDowns[index] || probing[index] ? .closed : .probe
    }
    if Self.hasFallback(kind) && answered[index] == 0 { return probing[index] ? .closed : .probe }
    return .open
  }

  /// When the breaker's cool-down is over; nil if it is not open.
  func reopensAt(_ kind: Kind) -> Double? {
    let index = kind.rawValue
    return openedAt[index] >= 0 ? openedAt[index] + coolDowns[index] : nil
  }

  // MARK: - Requests

  /// A request goes out; `probe` when it is the one that tests the host.
  /// Returns whether it is `suspect`: out with as many others as a browser
  /// sends to one host at once, it may be waiting in the browser's queue.
  @discardableResult
  func began(_ kind: Kind, probe: Bool) -> Bool {
    let suspect = inflight >= Self.browserConnections
    inflight += 1
    if probe { probing[kind.rawValue] = true }
    return suspect
  }

  /// A request is let go, cancelled, with no answer to learn from.
  func cancelled(_ kind: Kind, probe: Bool) {
    inflight = max(0, inflight - 1)
    let wasProbing = probe && probing[kind.rawValue]
    if probe { probing[kind.rawValue] = false }
    if wasProbing { notifyListeners() }
  }

  /// A request answered or failed. Returns whether the breaker opened or
  /// closed with it (what to ask for has changed).
  @discardableResult
  func finished(_ kind: Kind, outcome: Outcome, probe: Bool, now: Double) -> Bool {
    let index = kind.rawValue
    inflight = max(0, inflight - 1)
    let wasProbing = probe && probing[index]
    if probe { probing[index] = false }
    switch outcome {
    case let .answered(latency):
      let first = answered[index] == 0
      answered[index] += 1
      streak[index] = 0
      let changed: Bool
      if openedAt[index] >= 0 {
        // The host answers again: what was measured while it failed is
        // let go, and failure/answer counts reset to a clean baseline so
        // earlier outages do not inflate post-recovery tolerance.
        openedAt[index] = -1
        opens[index] = 0
        failures[index] = 0
        answered[index] = 1
        latencies[index] = [latency]
        changed = true
      } else {
        latencies[index].append(latency)
        if latencies[index].count > Self.maxLatencySamples * 2 {
          latencies[index].removeFirst(latencies[index].count - Self.maxLatencySamples)
        }
        changed = first && Self.hasFallback(kind)
      }
      if changed || wasProbing { notifyListeners() }
      return changed
    case let .failed(after):
      failures[index] += 1
      streak[index] += 1
      if openedAt[index] >= 0 {
        // A late failure from before it opened changes nothing; the probe's
        // own opens it again.
        guard probe else { return false }
        open(kind, now: now, after: after)
        notifyListeners()
        return true
      }
      if probe || streak[index] >= tolerance(kind) {
        open(kind, now: now, after: after)
        notifyListeners()
        return true
      }
      if wasProbing { notifyListeners() }
      return false
    }
  }

  private func open(_ kind: Kind, now: Double, after: Double) {
    let index = kind.rawValue
    opens[index] += 1
    let fallback = after.isFinite ? max(after, 1) : Self.minimumTimeout
    var coolDown = min(Self.maximumTimeout, fence(kind) ?? fallback)
    var doublings = opens[index] - 1
    while doublings > 0 && coolDown < Self.maximumTimeout {
      coolDown = min(Self.maximumTimeout, coolDown * 2)
      doublings -= 1
    }
    coolDowns[index] = coolDown
    openedAt[index] = now
  }

  // MARK: - Sizes

  /// A whole-image width that failed after `after` milliseconds: not asked
  /// for again for the whole images' fence (or that time), doubled each time
  /// it fails again.
  func markBad(width: Int, now: Double, after: Double) {
    badWidths.removeAll { $0.width != width && $0.until <= now }
    let fallback = after.isFinite ? max(after, 1) : Self.minimumTimeout
    let base = min(Self.maximumTimeout, fence(.whole) ?? fallback)
    for index in badWidths.indices where badWidths[index].width == width {
      let failures = badWidths[index].failures + 1
      var wait = base
      var doublings = failures - 1
      while doublings > 0 && wait < Self.maximumTimeout {
        wait = min(Self.maximumTimeout, wait * 2)
        doublings -= 1
      }
      badWidths[index].failures = failures
      badWidths[index].until = now + wait
      return
    }
    if badWidths.count >= Self.maxBadWidths {
      var oldestIndex = 0
      for i in 1..<badWidths.count where badWidths[i].until < badWidths[oldestIndex].until {
        oldestIndex = i
      }
      badWidths.remove(at: oldestIndex)
    }
    badWidths.append((width, now + base, 1))
  }

  func isBad(width: Int, now: Double) -> Bool {
    for entry in badWidths where entry.width == width && entry.until > now { return true }
    return false
  }

  /// A width the host served after all.
  func clearBad(width: Int) {
    let before = badWidths.count
    badWidths.removeAll { $0.width == width }
    if badWidths.count != before { notifyListeners() }
  }

  /// Clears breaker cooldowns and bad widths for an explicit reader retry.
  func reset() {
    let hadState = openedAt[0] >= 0 || openedAt[1] >= 0 || openedAt[2] >= 0
      || probing[0] || probing[1] || probing[2]
      || !badWidths.isEmpty
    streak = [0, 0, 0]
    openedAt = [-1.0, -1.0, -1.0]
    coolDowns = [0.0, 0.0, 0.0]
    opens = [0, 0, 0]
    probing = [false, false, false]
    badWidths = []
    if hadState { notifyListeners() }
  }

  /// Whether a class currently has an in-flight probe request.
  func isProbing(_ kind: Kind) -> Bool {
    probing[kind.rawValue]
  }

  /// When the next of its waits is over—a breaker's cool-down, a width
  /// left alone—nil if none is under way: when to ask again.
  func nextChange(now: Double) -> Double? {
    var soonest: Double?
    func consider(_ time: Double) {
      guard time.isFinite, time > now else { return }
      if let current = soonest, current <= time { return }
      soonest = time
    }
    for index in 0..<3 where openedAt[index] >= 0 { consider(openedAt[index] + coolDowns[index]) }
    for entry in badWidths { consider(entry.until) }
    return soonest
  }

  /// Earliest finite `nextChange(now:)` across a primary host and any
  /// additional observed hosts (such as multi-host deferred archived copies).
  static func soonestChange(primary: HostHealth?, additional: [HostHealth], now: Double) -> Double? {
    var soonest: Double?
    func consider(_ time: Double?) {
      guard let time, time.isFinite, time > now else { return }
      if let current = soonest, current <= time { return }
      soonest = time
    }
    consider(primary?.nextChange(now: now))
    for host in additional {
      consider(host.nextChange(now: now))
    }
    return soonest
  }
}

/// Retains archived plain-image copies whose hosts are temporarily cooling down
/// or probing instead of discarding them while another copy is tried.
struct ArchiveCopyQueue: Sendable {
  enum Next: Sendable, Equatable {
    case immediate(String)
    case deferred(String, observed: [String])
    case exhausted
  }

  private(set) var active: [String] = []
  private(set) var deferred: [String] = []

  init(_ copies: [String] = []) {
    self.active = copies
    self.deferred = []
  }

  mutating func reset(_ copies: [String]) {
    active = copies
    deferred = []
  }

  mutating func requeue(_ copy: String) {
    deferred.insert(copy, at: 0)
  }

  func hasEligibleDeferred(now: Double, gate: (String, Double) -> HostHealth.Gate) -> Bool {
    for candidate in deferred where gate(candidate, now) != .closed {
      return true
    }
    return false
  }

  /// Selects the next copy to attempt:
  /// 1. First ready copy from `active` (`.open` or `.probe`), moving skipped
  ///    `.closed` copies into `deferred` without dropping them.
  /// 2. If `active` is empty and `deferred` is non-empty, promotes `deferred`
  ///    and picks an eligible copy immediately if any reopened; otherwise waits
  ///    on the copy with the earliest wake-up (`nextChange`), returning all
  ///    deferred URLs so listeners wake on whichever host transitions first.
  /// 3. Returns `.exhausted` only when both `active` and `deferred` are empty.
  mutating func next(
    now: Double,
    gate: (String, Double) -> HostHealth.Gate,
    nextChange: (String, Double) -> Double?
  ) -> Next {
    while !active.isEmpty {
      let candidate = active.removeFirst()
      if gate(candidate, now) != .closed {
        return .immediate(candidate)
      }
      deferred.append(candidate)
    }
    guard !deferred.isEmpty else { return .exhausted }

    let waiting = deferred
    deferred = []
    for index in waiting.indices {
      if gate(waiting[index], now) != .closed {
        let chosen = waiting[index]
        for otherIndex in waiting.indices where otherIndex != index {
          deferred.append(waiting[otherIndex])
        }
        return .immediate(chosen)
      }
    }

    // All remaining copies are currently `.closed`: pick the earliest waking
    // host (preferring hosts with `nextChange == nil`, i.e. blocked behind an
    // active probe that notifies listeners on completion/cancellation).
    var bestIndex = 0
    var bestTime = nextChange(waiting[0], now)
    for index in 1..<waiting.count {
      let candidateTime = nextChange(waiting[index], now)
      switch (bestTime, candidateTime) {
      case (.some(let current), .some(let proposed)) where proposed < current:
        bestIndex = index
        bestTime = proposed
      case (.some, .none):
        bestIndex = index
        bestTime = nil
      default:
        break
      }
    }
    let chosen = waiting[bestIndex]
    for otherIndex in waiting.indices where otherIndex != bestIndex {
      deferred.append(waiting[otherIndex])
    }
    return .deferred(chosen, observed: waiting)
  }
}
