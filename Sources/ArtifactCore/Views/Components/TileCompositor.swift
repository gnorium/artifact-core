import EmbeddedSwiftUtilities

/// Outcome when `TileCompositor` exhausts its direct-image queue (`ArchiveCopyQueue`).
/// Preserves retryable `loadFailure` whenever archived copies existed (`hasDirectImages`),
/// reserving permanent `noImage` strictly for genuinely media-less or blank canvases.
enum DirectImageExhaustionOutcome: Sendable, Equatable {
  case useLiveService
  case loadFailure
  case noImage

  static func resolve(
    hasDirectImages: Bool, serviceAllowed: Bool, isBlank: Bool, hasValidService: Bool
  ) -> DirectImageExhaustionOutcome {
    if serviceAllowed && !isBlank && hasValidService {
      return .useLiveService
    }
    if hasDirectImages && !isBlank {
      return .loadFailure
    }
    return .noImage
  }
}

/// Pure request-selection planner shared by `TileCompositor.flush`,
/// `TileCompositor.openingURLs`, and server-side unit tests.
struct CompositorRequestPlan: Sendable, Equatable {
  enum Mode: Sendable, Equatable {
    case whole(width: Int)
    case wholeMax
    case tiles(scale: Int, tileCount: Int, degraded: Bool)
    case none
  }

  let copyWidths: [Int]
  let copyWholeMax: Bool
  let mode: Mode
  let degraded: Bool
  let hasProbeTile: Bool
  let probeScale: Int

  static func badWidthHeight(pyramid: TilePyramid, width: Int) -> Int {
    guard let info = pyramid.info, !info.supportsArbitrarySizes else { return 0 }
    return pyramid.advertisedSize(forWidth: width)?.height ?? pyramid.height(atWidth: width)
  }

  static func copyWidths(
    pyramid: TilePyramid, viewportW: Double, viewportH: Double, density: Double,
    unusable: (Int, Int) -> Bool
  ) -> [Int] {
    let fit = min(viewportW / Double(pyramid.canvasWidth), viewportH / Double(pyramid.canvasHeight))
    let fitNeeded = pyramid.neededWidth(zoom: fit, density: density)
    guard
      let fitWidth = pyramid.wholeWidth(
        atLeast: fitNeeded,
        unusable: { unusable($0, badWidthHeight(pyramid: pyramid, width: $0)) })
    else { return [] }
    var widths = [fitWidth]
    if let below = pyramid.wholeWidth(
      atLeast: Int.max, below: fitWidth,
      unusable: { unusable($0, badWidthHeight(pyramid: pyramid, width: $0)) })
    {
      widths.insert(below, at: 0)
    }
    return widths
  }

  static func openingURLs(
    serviceID: String, pyramid: TilePyramid, viewportW: Double, viewportH: Double,
    density: Double, format: String, unusable: (Int, Int) -> Bool
  ) -> [String] {
    let base = TilePyramid.base(serviceID)
    let widths = copyWidths(
      pyramid: pyramid, viewportW: viewportW, viewportH: viewportH, density: density,
      unusable: unusable)
    if !widths.isEmpty {
      return widths.map { pyramid.wholeURL(service: base, width: $0, format: format) }
    }
    if pyramid.canRequestWholeMax {
      return [pyramid.wholeMaxURL(service: base, format: format)]
    }
    return []
  }

  static func plan(
    pyramid: TilePyramid,
    viewportW: Double, viewportH: Double,
    panX: Double, panY: Double, zoom: Double, density: Double,
    tileGate: HostHealth.Gate, wholeGate: HostHealth.Gate,
    unusable: (Int, Int) -> Bool
  ) -> CompositorRequestPlan {
    let copies = copyWidths(
      pyramid: pyramid, viewportW: viewportW, viewportH: viewportH, density: density,
      unusable: unusable)
    let copyMax = copies.isEmpty && pyramid.canRequestWholeMax
    let neededWidth = pyramid.neededWidth(zoom: zoom, density: density)
    let inView =
      (Double(pyramid.canvasWidth) * zoom).rounded() <= viewportW.rounded()
      && (Double(pyramid.canvasHeight) * zoom).rounded() <= viewportH.rounded()
    let whole = pyramid.wholeWidth(
      atLeast: neededWidth,
      unusable: { unusable($0, badWidthHeight(pyramid: pyramid, width: $0)) })
    let wholeEnough = whole.map { $0 >= neededWidth } ?? false

    if (inView && wholeEnough) || !pyramid.hasTiles {
      if let whole {
        return CompositorRequestPlan(
          copyWidths: copies, copyWholeMax: copyMax, mode: .whole(width: whole),
          degraded: false, hasProbeTile: false, probeScale: 0)
      }
      if pyramid.canRequestWholeMax {
        return CompositorRequestPlan(
          copyWidths: copies, copyWholeMax: copyMax, mode: .wholeMax,
          degraded: false, hasProbeTile: false, probeScale: 0)
      }
      return CompositorRequestPlan(
        copyWidths: copies, copyWholeMax: copyMax, mode: .none,
        degraded: false, hasProbeTile: false, probeScale: 0)
    }

    if tileGate == .open {
      let idealScale = pyramid.tileScale(needed: neededWidth)
      if let fitted = pyramid.fittedVisibleTiles(
        needed: neededWidth, panX: panX, panY: panY, zoom: zoom,
        viewportWidth: viewportW, viewportHeight: viewportH)
      {
        let isDegraded = fitted.scale > idealScale
        return CompositorRequestPlan(
          copyWidths: copies, copyWholeMax: copyMax,
          mode: .tiles(scale: fitted.scale, tileCount: fitted.tiles.count, degraded: isDegraded),
          degraded: isDegraded, hasProbeTile: false, probeScale: 0)
      }
      if wholeGate != .closed {
        if let whole {
          return CompositorRequestPlan(
            copyWidths: copies, copyWholeMax: copyMax, mode: .whole(width: whole),
            degraded: true, hasProbeTile: false, probeScale: 0)
        }
        if pyramid.canRequestWholeMax {
          return CompositorRequestPlan(
            copyWidths: copies, copyWholeMax: copyMax, mode: .wholeMax,
            degraded: true, hasProbeTile: false, probeScale: 0)
        }
      }
      return CompositorRequestPlan(
        copyWidths: copies, copyWholeMax: copyMax, mode: .none,
        degraded: true, hasProbeTile: false, probeScale: 0)
    }

    let mode: Mode
    if wholeGate != .closed {
      if let whole {
        mode = .whole(width: whole)
      } else if pyramid.canRequestWholeMax {
        mode = .wholeMax
      } else {
        mode = .none
      }
    } else {
      mode = .none
    }
    var hasProbe = false
    var probeScale = 0
    if tileGate == .probe,
      let fitted = pyramid.fittedVisibleTiles(
        needed: neededWidth, panX: panX, panY: panY, zoom: zoom,
        viewportWidth: viewportW, viewportHeight: viewportH),
      !fitted.tiles.isEmpty
    {
      hasProbe = true
      probeScale = fitted.scale
    }
    return CompositorRequestPlan(
      copyWidths: copies, copyWholeMax: copyMax, mode: mode,
      degraded: true, hasProbeTile: hasProbe, probeScale: probeScale)
  }
}

/// Bounded loaded-tile retention and decoded-pixel eviction policy executed on
/// every `TileCompositor.flush()` and `settle()`.
struct TileRetentionPolicy: Sendable {
  /// Maximum retained tiles across pinned selection and transition coverage.
  static let defaultMaxTiles = 384
  /// Maximum estimated decoded pixels (~128 MiB RGBA) retained across tiles.
  static let defaultMaxPixels: Int64 = 33_554_432

  struct Viewport: Sendable, Equatable {
    let panX: Double
    let panY: Double
    let zoom: Double
    let width: Double
    let height: Double

    func intersects(x: Double, y: Double, width w: Double, height h: Double) -> Bool {
      guard zoom.isFinite, zoom > 0, panX.isFinite, panY.isFinite,
        width.isFinite, width > 0, height.isFinite, height > 0,
        x.isFinite, y.isFinite, w.isFinite, h.isFinite, w > 0, h > 0
      else { return false }
      let visLeft = -panX / zoom
      let visTop = -panY / zoom
      let visRight = (width - panX) / zoom
      let visBottom = (height - panY) / zoom
      return x < visRight && (x + w) > visLeft && y < visBottom && (y + h) > visTop
    }
  }

  struct Entry: Sendable {
    let index: Int
    let rank: Int
    let x: Double
    let y: Double
    let width: Double
    let height: Double
    let decodedPixels: Int64
    let loaded: Bool
    let pinned: Bool
    let lastUsed: Int
  }

  let maxTiles: Int
  let maxPixels: Int64

  init(
    maxTiles: Int = TileRetentionPolicy.defaultMaxTiles,
    maxPixels: Int64 = TileRetentionPolicy.defaultMaxPixels
  ) {
    self.maxTiles = max(1, maxTiles)
    self.maxPixels = max(1, maxPixels)
  }

  static func estimatedPixels(width: Int, height: Int) -> Int64 {
    let w = Int64(max(1, width))
    let h = Int64(max(1, height))
    let (prod, overflow) = w.multipliedReportingOverflow(by: h)
    return overflow ? Int64.max : prod
  }

  private static func saturatingAdd(_ a: Int64, _ b: Int64) -> Int64 {
    let (sum, overflow) = a.addingReportingOverflow(b)
    return overflow ? Int64.max : sum
  }

  /// Returns indices of `entries` to evict during `flush()`:
  /// 1. Every unloaded non-pinned entry.
  /// 2. While retained count exceeds `maxTiles` or estimated decoded pixels
  ///    exceed `maxPixels`, evicts non-pinned loaded entries—offscreen tiles
  ///    first (LRU by `lastUsed`), then visible transition coverage furthest
  ///    from `neededRank` (LRU by `lastUsed`). Pinned entries are never evicted.
  func evictionsForFlush(
    entries: [Entry], viewport: Viewport, neededRank: Int
  ) -> [Int] {
    var evicted: [Int] = []
    var offscreenCandidates: [Entry] = []
    var visibleCandidates: [Entry] = []
    var retainedCount = 0
    var retainedPixels: Int64 = 0

    for entry in entries {
      if !entry.pinned && !entry.loaded {
        evicted.append(entry.index)
        continue
      }
      retainedCount += 1
      retainedPixels = Self.saturatingAdd(retainedPixels, max(0, entry.decodedPixels))
      if !entry.pinned {
        if viewport.intersects(x: entry.x, y: entry.y, width: entry.width, height: entry.height) {
          visibleCandidates.append(entry)
        } else {
          offscreenCandidates.append(entry)
        }
      }
    }

    guard retainedCount > maxTiles || retainedPixels > maxPixels else {
      return evicted
    }

    offscreenCandidates.sort { lhs, rhs in
      if lhs.lastUsed != rhs.lastUsed { return lhs.lastUsed < rhs.lastUsed }
      return lhs.index < rhs.index
    }
    for entry in offscreenCandidates {
      if retainedCount <= maxTiles && retainedPixels <= maxPixels { break }
      evicted.append(entry.index)
      retainedCount -= 1
      retainedPixels = max(0, retainedPixels - max(0, entry.decodedPixels))
    }

    guard retainedCount > maxTiles || retainedPixels > maxPixels else {
      return evicted
    }

    visibleCandidates.sort { lhs, rhs in
      let distL = abs(Int64(lhs.rank) - Int64(neededRank))
      let distR = abs(Int64(rhs.rank) - Int64(neededRank))
      if distL != distR { return distL > distR }
      if lhs.lastUsed != rhs.lastUsed { return lhs.lastUsed < rhs.lastUsed }
      return lhs.index < rhs.index
    }
    for entry in visibleCandidates {
      if retainedCount <= maxTiles && retainedPixels <= maxPixels { break }
      evicted.append(entry.index)
      retainedCount -= 1
      retainedPixels = max(0, retainedPixels - max(0, entry.decodedPixels))
    }

    return evicted
  }

  /// Whether a finer loaded non-pinned tile should remain during degraded
  /// settlement: requires it to intersect the current viewport so offscreen
  /// finer tiles cannot accumulate unboundedly across pans.
  static func keepFinerOnDegradedSettle(
    rank: Int, neededRank: Int,
    x: Double, y: Double, width: Double, height: Double,
    viewport: Viewport
  ) -> Bool {
    rank > neededRank && viewport.intersects(x: x, y: y, width: width, height: height)
  }
}

#if CLIENT
  import CSSBuilder
  import DOMBuilder
  import WebAPIs
  import WebTypes

  /// The tiles of one canvas. One per canvas, like its reader: the image,
  /// its tiles and their loads belong to one viewport.
  ///
  /// The image is read as its service advertises it (`TilePyramid`): first
  /// the whole image at the size its fit shows and the size below that, kept
  /// under everything; then what the zoom asks for—the whole image at the
  /// size it shows, while it all lies in view, else the tiles the view
  /// shows at the coarsest scale no coarser than the screen, nearest its
  /// middle first. A level stays over the coarser ones until the next has
  /// every tile the view needs, so a zoom never drops to a blurred copy; a
  /// tile the view has left before it arrived is let go, its request with
  /// it.
  ///
  /// A host that goes bad does not stall it (`HostHealth`): a request is
  /// abandoned at a timeout measured from the host's own answers, a failed
  /// one is asked again only while its class of request still works, and
  /// while tiles do not, the widest whole image the host serves stands in—
  /// zoomed in past it, the image is that image, larger, never a blank tile.
  final class TileCompositor: @unchecked Sendable {
    /// Keys: a tile's by its scale factor, column and row; a whole image's
    /// by its width; a plain image's alone. Pure `Int` payloads avoid both
    /// WASM32 integer overflow/collisions and `String` hashing.
    private enum TileKey: Hashable {
      case plain
      case whole(Int)
      case tile(scale: Int, column: Int, row: Int)
    }

    /// One image on the surface: a tile, the whole image at a width, or
    /// a plain image (a copy of what was sent).
    private final class Tile: @unchecked Sendable {
      let key: TileKey
      /// Pixels across the whole image it gives; the higher, the nearer the
      /// top.
      let rank: Int
      let kind: HostHealth.Kind
      let health: HostHealth
      let url: String
      /// Its place on the canvas, overlap included.
      let x: Double
      let y: Double
      let width: Double
      let height: Double
      /// The width of the whole image it asks for, 0 for any other.
      let wholeWidth: Int
      /// Exact height exclusion key for non-arbitrary whole-image requests (0 otherwise).
      let wholeHeight: Int
      /// Estimated decoded image pixels for bounded retention eviction.
      let decodedPixels: Int64
      /// One of the canvas's first copies (the fit's size and the one
      /// below), kept under everything until the canvas is put away.
      let isCopy: Bool
      var element: DOM.Element?
      /// Out to the host and not answered.
      var started = false
      var loaded = false
      /// Given up on; made again if a later view asks for it.
      var failed = false
      var attempts = 0
      var startedAt: Double = 0
      /// Monotonic flush tick when this tile was last pinned/used.
      var lastUsed = 0
      /// The one request that tests the host.
      var probe = false
      /// Out with as many others as a browser sends to a host at once.
      var suspect = false
      /// Single-use host health reservation for the currently active request.
      var reservation: HostHealth.RequestReservation?
      /// Generation counter rejecting late DOM/timer callbacks after retry or release.
      var requestGeneration = 0
      var loadListener: Int32 = -1
      var errorListener: Int32 = -1
      var timeoutTimer: Int32 = -1

      init(
        key: TileKey, rank: Int, kind: HostHealth.Kind, health: HostHealth, url: String, x: Double, y: Double,
        width: Double, height: Double, wholeWidth: Int, wholeHeight: Int = 0, decodedPixels: Int64, isCopy: Bool
      ) {
        self.key = key
        self.rank = rank
        self.kind = kind
        self.health = health
        self.url = url
        self.x = x
        self.y = y
        self.width = width
        self.height = height
        self.wholeWidth = wholeWidth
        self.wholeHeight = wholeHeight
        self.decodedPixels = decodedPixels
        self.isCopy = isCopy
      }
    }

    private var pyramid = TilePyramid(width: 1, height: 1)
    private var health: HostHealth?
    private var imageFormat = ServiceInfo.defaultFormat

    /// Every image on the surface, by key.
    private var tiles: [TileKey: Tile] = [:]
    /// The first copies' keys (fixed once asked for, but for one that
    /// fails).
    private var copyKeys: [TileKey] = []
    /// The keys the view needs to be settled, and the rank they are.
    private var needed: [TileKey] = []
    private var neededRank = -1
    /// Whether the last view stood in a whole image for tiles the host is
    /// not answering: the finer images already shown stay over it.
    private var degraded = false
    /// The keys waiting for the host's breaker, in the order to ask.
    private var queue: [TileKey] = []
    /// One group a rank, finer over coarser.
    private var rankGroups: [(rank: Int, group: DOM.Element)] = []

    private var container: DOM.Element?
    private var surface: DOM.Element?
    /// The rectangle of the image in its own pixels, which the group of
    /// tiles is clipped to.
    private var clipRect: DOM.Element?
    private var spinnerEl: DOM.Element?
    private nonisolated(unsafe) static var surfaces = 0

    private var serviceID: String = ""
    /// A plain image shown whole in place of the service—the archived copy
    /// of what was sent: no tiles.
    private var plainImage: String = ""
    /// Whether `setCanvas` was configured with at least one direct/archived
    /// plain image URL (separating transient archive failure from blank pages).
    private var hasDirectImages = false
    /// Retained direct image URLs so `resetHealth()` resets their hosts on retry.
    private var directImageURLs: [String] = []
    /// Bounded loaded-tile retention policy applied on every flush.
    private let retentionPolicy = TileRetentionPolicy()
    private var flushTick = 0
    /// Deferred-aware queue retaining cooling archived copies until eligible.
    private var copyQueue = ArchiveCopyQueue()
    /// Archived copy currently waiting on a closed host gate before starting.
    private var waitingOnDeferredCopy: String?
    /// Whether the service's own image may stand in where no plain image
    /// loads: never for a page changed at its source, whose image now is
    /// not what was sent (`ArtifactManifest.Page.live`, user, 2026-10-17).
    private var serviceAllowed = true
    /// Whether this canvas is explicitly media-less (`ArtifactManifest.Page.blank`).
    private var isBlank = false
    /// Registered `HostHealth` gate-transition listener state.
    private var healthListenerHost: HostHealth?
    private var healthListenerToken = -1
    private var deferredHealthListeners: [(host: HostHealth, token: Int)] = []
    private var isHandlingOutcome = false
    private var inHostTransition = false
    /// Whether `info.json` returned a permanent terminal HTTP status.
    private var infoTerminal = false
    /// Told when the canvas is left with no image: every plain image failed
    /// to load, and the service's own may not stand in.
    var onNoImage: (() -> Void)?
    /// Told when a live image service settles with nothing loaded (`true`),
    /// or recovers / starts loading again (`false`).
    var onLoadFailure: ((Bool) -> Void)?
    /// Whether a canvas is shown: an answer that arrives after it was put
    /// away draws nothing.
    private var showing = false
    private var frameW: Int = 0
    private var frameH: Int = 0

    // The view as last told; whether its images have been asked for since
    // the canvas was shown; the frame the next ask waits on.
    private var flushed = false
    private var frameRequest: Int32 = -1
    private var density = TilePyramid.DisplayDensity()
    private var densityListener: Int32 = -1
    private var movedThisFrame = false
    /// When the view began the move whose images are still to be asked
    /// for; negative at rest.
    private var movingSince: Double = -1
    /// When the host's next wait is over, asked again then.
    private var changeTimer: Int32 = -1
    private var changeAt: Double = -1
    private var pendingPanX: Double = 0
    private var pendingPanY: Double = 0
    private var pendingZoom: Double = 1
    private var pendingVW: Double = 0
    private var pendingVH: Double = 0
    /// Told once, the next time the view has all it needs.
    private var settledCallbacks: [() -> Void] = []
    private var spinnerShown = false

    // MARK: - Public API

    init(viewport: DOM.Element, spinner: DOM.Element) {
      spinnerEl = spinner
      let svgNamespace = "http://www.w3.org/2000/svg"
      // The viewport's own size, user units its CSS pixels (`FrameView`'s
      // styles); its one group carries the pan and zoom, and is clipped to
      // the image's rectangle in the group's own units: whatever is drawn
      // lies on the image, at any zoom, and a stale strip of an earlier
      // zoom has no place to be drawn beside it.
      let svg = document.createElementNS(svgNamespace, "svg")
      svg.setAttribute(.class, "frame-tile-surface")
      Self.surfaces += 1
      let clipID = "frame-tile-clip-\(intToString(Self.surfaces))"
      let defs = document.createElementNS(svgNamespace, "defs")
      let clip = document.createElementNS(svgNamespace, "clipPath")
      clip.setAttribute("id", clipID)
      let rect = document.createElementNS(svgNamespace, "rect")
      rect.setAttribute("x", "0")
      rect.setAttribute("y", "0")
      clip.appendChild(rect)
      defs.appendChild(clip)
      svg.appendChild(defs)
      let c = document.createElementNS(svgNamespace, "g")
      c.setAttribute(.class, "frame-tile-compositor")
      c.setAttribute("clip-path", "url(#\(clipID))")
      svg.appendChild(c)
      viewport.insertBefore(svg, spinner)
      surface = svg
      container = c
      clipRect = rect
    }

    /// The canvas, `width` by `height`: the first of `images` that loads,
    /// shown whole in place of its service; the service's own image where
    /// there are none, or where none loads and `live` lets it stand in;
    /// else no image (`onNoImage`). Blank canvases never issue `info.json`
    /// or image requests.
    func setCanvas(
      serviceID: String, width: Int, height: Int, images: [String] = [], live: Bool = true, blank: Bool = false
    ) {
      clear()
      onLoadFailure?(false)
      setSpinner(true)
      self.serviceID = serviceID
      plainImage = ""
      hasDirectImages = !images.isEmpty
      directImageURLs = images
      copyQueue.reset(images)
      waitingOnDeferredCopy = nil
      serviceAllowed = live && !blank
      isBlank = blank
      infoTerminal = false
      showing = true
      frameW = width
      frameH = height
      clipRect?.setAttribute("width", intToString(width))
      clipRect?.setAttribute("height", intToString(height))
      if blank {
        setSpinner(false)
        settle()
        onNoImage?()
        return
      }
      density.update(window.devicePixelRatio)
      densityListener = window.addEventListener("resize") { [self] _ in
        guard showing, pendingVW > 0, pendingVH > 0, density.update(window.devicePixelRatio) else { return }
        update(panX: pendingPanX, panY: pendingPanY, zoom: pendingZoom, viewportW: pendingVW, viewportH: pendingVH)
      }
      if !images.isEmpty || !live {
        showNextImage()
        return
      }
      guard width > 0, height > 0, !stringIsEmpty(serviceID) else {
        setSpinner(false)
        settle()
        onNoImage?()
        return
      }
      beginService()
    }

    /// Whether the canvas reads its image service: no plain image in its
    /// place, not blank, non-empty service ID, and the service allowed to stand in.
    private var drawsService: Bool {
      stringIsEmpty(plainImage) && serviceAllowed && !isBlank && !stringIsEmpty(serviceID)
    }

    /// The service's own image: what it advertises, as far as this page has
    /// read it, and its `info.json` read for the rest; read, the view asks
    /// again on what it says.
    private func beginService() {
      let base = TilePyramid.base(serviceID)
      let host = ImageServices.health(forURL: base)
      health = host
      observeHealth(host)
      let known = ImageServices.info(of: base)
      imageFormat = known?.format ?? ServiceInfo.defaultFormat
      pyramid = TilePyramid(canvasWidth: frameW, canvasHeight: frameH, info: known)
      readInfo()
    }

    private func adopt(_ info: ServiceInfo) {
      imageFormat = info.format
      pyramid = TilePyramid(canvasWidth: frameW, canvasHeight: frameH, info: info)
      // A guessed w, URL must not occupy the key for the advertised
      // w,h URL or count its failure against that width after discovery.
      isHandlingOutcome = true
      dropTiles { [self] tile in
        !tile.loaded && tile.wholeWidth > 0 && !pyramid.matchesWholeRequest(
          service: serviceID, width: tile.wholeWidth, url: tile.url)
      }
      isHandlingOutcome = false
      copyKeys = copyKeys.filter { tiles[$0] != nil }
    }

    /// Whether this canvas's `info.json` is being read, and the generation it
    /// belongs to so a stale callback never clears a newer canvas's read.
    private var readingInfo = false
    private var infoGeneration = 0

    /// Reads the service's `info.json` where it is not yet read and no read
    /// is under way—again at a later view where its host's breaker held the
    /// last back. Stops retrying after a terminal HTTP status.
    private func readInfo() {
      guard showing, drawsService, !readingInfo, !infoTerminal else { return }
      if case .some = pyramid.info { return }
      let base = TilePyramid.base(serviceID)
      // Read by another canvas or view already: taken as it is.
      if let known = ImageServices.info(of: base) {
        adopt(known)
        return
      }
      readingInfo = true
      let generation = infoGeneration
      ImageServices.readOutcome(base) { [self] outcome in
        guard self.infoGeneration == generation else { return }
        readingInfo = false
        guard showing, stringEquals(TilePyramid.base(self.serviceID), base) else { return }
        switch outcome {
        case .success(let info):
          adopt(info)
          if flushed { flush() }
        case .terminalFailure:
          infoTerminal = true
          retryFailedGuesses()
        case .transientFailure:
          retryFailedGuesses()
        }
      }
    }

    private func retryFailedGuesses() {
      guard flushed, tiles.values.contains(where: { $0.wholeWidth > 0 && $0.failed }) else { return }
      // Discovery failed. Allow one normal fallback attempt without
      // recursively starting another read on a closed metadata gate.
      flush(readMetadata: false)
    }

    /// The next plain image, retaining temporarily cooling copies in `copyQueue`
    /// so a later failure on an open copy never discards an earlier cooling copy.
    /// Past the last, uses the service's image only where `serviceAllowed`.
    private func showNextImage() {
      guard showing else { return }
      unobserveDeferredHosts()
      waitingOnDeferredCopy = nil
      if changeTimer >= 0 {
        window.clearTimeout(changeTimer)
        changeTimer = -1
      }
      changeAt = -1
      dropTiles { _ in true }
      copyKeys = []
      queue = []
      let now = ImageServices.now
      let selection = copyQueue.next(
        now: now,
        gate: { url, t in ImageServices.health(forURL: url).gate(.whole, now: t) },
        nextChange: { url, t in ImageServices.health(forURL: url).nextChange(now: t) })
      switch selection {
      case .immediate(let image):
        let host = ImageServices.health(forURL: image)
        plainImage = image
        health = host
        observeHealth(host)
        let tile = Tile(
          key: .plain, rank: 0, kind: .whole, health: host, url: image, x: 0, y: 0, width: Double(frameW),
          height: Double(frameH), wholeWidth: 0,
          decodedPixels: TileRetentionPolicy.estimatedPixels(width: frameW, height: frameH), isCopy: true)
        tiles[.plain] = tile
        copyKeys = [.plain]
        queue = [.plain]
        pump()
        return
      case .deferred(let image, let observed):
        let host = ImageServices.health(forURL: image)
        plainImage = image
        health = host
        waitingOnDeferredCopy = image
        observeHealth(host)
        observeDeferredHosts(observed)
        let tile = Tile(
          key: .plain, rank: 0, kind: .whole, health: host, url: image, x: 0, y: 0, width: Double(frameW),
          height: Double(frameH), wholeWidth: 0,
          decodedPixels: TileRetentionPolicy.estimatedPixels(width: frameW, height: frameH), isCopy: true)
        tiles[.plain] = tile
        copyKeys = [.plain]
        queue = [.plain]
        pump()
        return
      case .exhausted:
        break
      }
      plainImage = ""
      health = nil
      unobserveHealth()
      let exhaustion = DirectImageExhaustionOutcome.resolve(
        hasDirectImages: hasDirectImages,
        serviceAllowed: serviceAllowed,
        isBlank: isBlank,
        hasValidService: frameW > 0 && frameH > 0 && !stringIsEmpty(serviceID))
      switch exhaustion {
      case .useLiveService:
        flushed = false
        beginService()
        if pendingVW > 0 { flush() }
      case .loadFailure:
        setSpinner(false)
        settle()
        onLoadFailure?(true)
      case .noImage:
        // Nothing drawn: whoever waits for the view is told it has all it
        // will, and the reader that the page has no image.
        setSpinner(false)
        settle()
        onNoImage?()
      }
    }

    private func observeHealth(_ target: HostHealth?) {
      if let previous = healthListenerHost, previous === target { return }
      unobserveHealth()
      guard let target else { return }
      healthListenerHost = target
      healthListenerToken = target.registerListener { [self] in
        self.hostDidTransition()
      }
    }

    private func unobserveHealth() {
      if let previous = healthListenerHost, healthListenerToken >= 0 {
        previous.unregisterListener(healthListenerToken)
      }
      healthListenerHost = nil
      healthListenerToken = -1
    }

    private func observeDeferredHosts(_ urls: [String]) {
      unobserveDeferredHosts()
      var seen: [HostHealth] = []
      for url in urls {
        let host = ImageServices.health(forURL: url)
        if let primary = healthListenerHost, primary === host { continue }
        if seen.contains(where: { $0 === host }) { continue }
        seen.append(host)
        let token = host.registerListener { [self] in
          self.hostDidTransition()
        }
        deferredHealthListeners.append((host: host, token: token))
      }
    }

    private func unobserveDeferredHosts() {
      for entry in deferredHealthListeners {
        entry.host.unregisterListener(entry.token)
      }
      deferredHealthListeners = []
    }

    /// Wakes this compositor when a shared `HostHealth` gate transitions
    /// (probe completion, failure, cancellation, or reset), preventing a second
    /// viewer from stranding behind another viewer's probe.
    private func hostDidTransition() {
      guard showing, !isHandlingOutcome, !inHostTransition else { return }
      inHostTransition = true
      defer { inHostTransition = false }
      if !drawsService {
        if let waiting = waitingOnDeferredCopy, let tile = tiles[.plain], !tile.started {
          let now = ImageServices.now
          if tile.health.gate(.whole, now: now) != .closed {
            pump()
          } else if copyQueue.hasEligibleDeferred(
            now: now, gate: { url, t in ImageServices.health(forURL: url).gate(.whole, now: t) })
          {
            copyQueue.requeue(waiting)
            waitingOnDeferredCopy = nil
            showNextImage()
          } else {
            scheduleChange()
          }
        } else {
          pump()
        }
        return
      }
      if flushed {
        flush()
      } else {
        pump()
      }
    }

    /// The view moved: the image follows at once; what it shows is asked for
    /// at the first frame the view rests in, and, while it keeps moving, each
    /// time as long as the host typically takes to answer has passed—never
    /// faster than the host can answer.
    func update(panX: Double, panY: Double, zoom: Double, viewportW: Double, viewportH: Double) {
      // The image's corner on a device pixel: its edge is one sharp line,
      // never a blurred one a repaint leaves a ghost of.
      density.update(window.devicePixelRatio)
      let left = (panX * density.value).rounded() / density.value
      let top = (panY * density.value).rounded() / density.value
      container?.setAttribute(
        "transform", "translate(\(doubleToString(left)) \(doubleToString(top))) scale(\(doubleToString(zoom)))")
      pendingPanX = panX
      pendingPanY = panY
      pendingZoom = zoom
      pendingVW = viewportW
      pendingVH = viewportH
      guard showing, frameW > 0, frameH > 0, drawsService else { return }
      // A canvas just shown asks at once.
      guard flushed else {
        flush()
        return
      }
      movedThisFrame = true
      if movingSince < 0 { movingSince = ImageServices.now }
      if frameRequest < 0 { frameRequest = window.requestAnimationFrame { [self] in frameTick() } }
    }

    private func frameTick() {
      frameRequest = -1
      guard showing else { return }
      guard movedThisFrame else {
        movingSince = -1
        flush()
        return
      }
      movedThisFrame = false
      if let typical = health?.typical(.tile), ImageServices.now - movingSince >= typical {
        movingSince = ImageServices.now
        flush()
      }
      frameRequest = window.requestAnimationFrame { [self] in frameTick() }
    }

    /// Resets the host's breaker cooldowns, bad widths, and terminal info flag
    /// for an explicit retry (including archived plain-image hosts).
    func resetHealth() {
      infoTerminal = false
      health?.reset()
      for url in directImageURLs {
        ImageServices.health(forURL: url).reset()
      }
    }

    /// `callback`, once the view has every image it needs (or has given up
    /// on those that failed); at once if it has.
    func whenSettled(_ callback: @escaping () -> Void) {
      if showing, isSettled {
        callback()
      } else {
        settledCallbacks.append(callback)
      }
    }

    /// Its viewer is gone: every image let go, as when the canvas is put
    /// away—their requests, timers and listeners, and the bridge's hold on
    /// their elements.
    func detach() {
      clear()
    }

    /// Every image let go, their requests with them: the canvas is put away.
    /// Shown again, it starts over from `setCanvas`.
    func clear() {
      showing = false
      if densityListener >= 0 {
        window.removeEventListener("resize", densityListener)
        densityListener = -1
      }
      pendingVW = 0
      pendingVH = 0
      if frameRequest >= 0 {
        window.cancelAnimationFrame(frameRequest)
        frameRequest = -1
      }
      if changeTimer >= 0 {
        window.clearTimeout(changeTimer)
        changeTimer = -1
      }
      changeAt = -1
      movedThisFrame = false
      movingSince = -1
      readingInfo = false
      infoGeneration &+= 1
      infoTerminal = false
      waitingOnDeferredCopy = nil
      unobserveHealth()
      unobserveDeferredHosts()
      dropTiles { _ in true }
      for entry in rankGroups { container?.removeChild(entry.group); entry.group.forgetIfDetached() }
      rankGroups = []
      copyKeys = []
      queue = []
      needed = []
      neededRank = -1
      degraded = false
      flushed = false
      health = nil
      plainImage = ""
      hasDirectImages = false
      directImageURLs = []
      flushTick = 0
      copyQueue.reset([])
      isBlank = false
      settledCallbacks = []
      setSpinner(false)
    }

    /// The URLs showing a canvas asks for first: its first copies, at the
    /// fit of a viewport `viewportW` by `viewportH`—fetched ahead for the
    /// canvases beside the one on screen. Returns empty for plain images,
    /// non-live canvases, or blank canvases.
    static func openingURLs(
      serviceID: String, width: Int, height: Int, viewportW: Double, viewportH: Double,
      images: [String] = [], live: Bool = true, blank: Bool = false
    ) -> [String] {
      guard !blank, live, images.isEmpty, !stringIsEmpty(serviceID),
        width > 0, height > 0, viewportW > 0, viewportH > 0
      else { return [] }
      let base = TilePyramid.base(serviceID)
      let health = ImageServices.health(forURL: base)
      let now = ImageServices.now
      guard health.gate(.whole, now: now) == .open else { return [] }
      let info = ImageServices.info(of: base)
      let pyramid = TilePyramid(canvasWidth: width, canvasHeight: height, info: info)
      let format = info?.format ?? ServiceInfo.defaultFormat
      return CompositorRequestPlan.openingURLs(
        serviceID: base, pyramid: pyramid, viewportW: viewportW, viewportH: viewportH,
        density: devicePixelRatio, format: format,
        unusable: { w, h in health.isBad(service: base, width: w, height: h, now: now) })
    }

    /// How long a neighbor's preload may wait for the host of `serviceID`:
    /// its whole images' timeout; nil for the browser's own.
    static func preloadTimeout(serviceID: String) -> Double? {
      ImageServices.health(forURL: TilePyramid.base(serviceID)).timeout(.whole)
    }

    // MARK: - Private

    private static var devicePixelRatio: Double {
      window.devicePixelRatio > 0 ? window.devicePixelRatio : 1
    }

    /// The first copies' widths, the one to show first first: the size
    /// below the fit's, then the fit's—the narrowest the host serves at
    /// least as wide as the fit shows on this screen.
    private static func copyWidths(
      pyramid: TilePyramid, viewportW: Double, viewportH: Double, health: HostHealth,
      serviceBase: String, now: Double
    ) -> [Int] {
      CompositorRequestPlan.copyWidths(
        pyramid: pyramid, viewportW: viewportW, viewportH: viewportH, density: devicePixelRatio,
        unusable: { w, h in health.isBad(service: serviceBase, width: w, height: h, now: now) })
    }

    private func setSpinner(_ shown: Bool) {
      guard shown != spinnerShown else { return }
      spinnerShown = shown
      spinnerEl?.setAttribute(data("visible"), shown ? "true" : "false")
    }

    private var currentViewport: TileRetentionPolicy.Viewport {
      TileRetentionPolicy.Viewport(
        panX: pendingPanX, panY: pendingPanY, zoom: pendingZoom, width: pendingVW, height: pendingVH)
    }

    /// Asks for what the view needs now, lets go of requests it no longer
    /// needs, and enforces the bounded loaded-tile retention budget.
    private func flush(readMetadata: Bool = true) {
      guard showing, drawsService, frameW > 0, frameH > 0, pendingZoom > 0, pendingVW > 0,
        pendingVH > 0, let health
      else { return }
      flushed = true
      if readMetadata { readInfo() }
      let now = ImageServices.now
      let zoom = pendingZoom
      let serviceBase = TilePyramid.base(serviceID)
      let unusablePair: (Int, Int) -> Bool = { w, h in
        health.isBad(service: serviceBase, width: w, height: h, now: now)
      }
      let currentPyramid = self.pyramid
      let unusableWidth: (Int) -> Bool = { w in
        unusablePair(w, CompositorRequestPlan.badWidthHeight(pyramid: currentPyramid, width: w))
      }
      // The first copies, once; again where one failed.
      var copiesHeld = false
      for key in copyKeys where !(tiles[key]?.failed ?? true) { copiesHeld = true }
      if !copiesHeld {
        copyKeys = []
        let widths = Self.copyWidths(
          pyramid: pyramid, viewportW: pendingVW, viewportH: pendingVH,
          health: health, serviceBase: serviceBase, now: now)
        if !widths.isEmpty {
          for width in widths {
            copyKeys.append(requestWhole(width: width, health: health, isCopy: true))
          }
        } else if pyramid.canRequestWholeMax {
          copyKeys.append(requestWholeMax(health: health, isCopy: true))
        }
      }
      let neededWidth = pyramid.neededWidth(zoom: zoom, density: Self.devicePixelRatio)
      let inView =
        (Double(frameW) * zoom).rounded() <= pendingVW.rounded()
        && (Double(frameH) * zoom).rounded() <= pendingVH.rounded()
      let tileGate = health.gate(.tile, now: now)
      let wholeGate = health.gate(.whole, now: now)
      var wanted: [TileKey] = []
      var alongside: [TileKey] = []
      var rank = 0
      degraded = false
      let whole = pyramid.wholeWidth(atLeast: neededWidth, unusable: unusableWidth)
      let wholeEnough = whole.map { $0 >= neededWidth } ?? false
      if (inView && wholeEnough) || !pyramid.hasTiles {
        // The whole image, at the size the view shows (or the widest the
        // host serves, where it advertises no tiles; constrained `max`/native
        // `full` when no ladder rung is usable).
        if let whole {
          wanted.append(requestWhole(width: whole, health: health, isCopy: false))
          rank = whole
        } else if pyramid.canRequestWholeMax {
          wanted.append(requestWholeMax(health: health, isCopy: false))
          rank = pyramid.width
        }
      } else if tileGate == .open {
        let idealScale = pyramid.tileScale(needed: neededWidth)
        if let fitted = pyramid.fittedVisibleTiles(
          needed: neededWidth, panX: pendingPanX, panY: pendingPanY, zoom: zoom,
          viewportWidth: pendingVW, viewportHeight: pendingVH)
        {
          rank = TilePyramid.scaled(pyramid.width, by: fitted.scale)
          degraded = fitted.scale > idealScale
          for tile in fitted.tiles {
            wanted.append(requestTile(scale: fitted.scale, column: tile.column, row: tile.row, health: health))
          }
        } else if wholeGate != .closed {
          degraded = true
          if let whole {
            wanted.append(requestWhole(width: whole, health: health, isCopy: false))
            rank = whole
          } else if pyramid.canRequestWholeMax {
            wanted.append(requestWholeMax(health: health, isCopy: false))
            rank = pyramid.width
          }
        }
      } else {
        // Tiles are not answered (or not yet proven): the whole image the
        // host serves that comes nearest the view, and, when the host may
        // be tested, the tile nearest the view's middle.
        degraded = true
        if wholeGate != .closed {
          if let whole {
            wanted.append(requestWhole(width: whole, health: health, isCopy: false))
            rank = whole
          } else if pyramid.canRequestWholeMax {
            wanted.append(requestWholeMax(health: health, isCopy: false))
            rank = pyramid.width
          }
        }
        if tileGate == .probe {
          if let fitted = pyramid.fittedVisibleTiles(
            needed: neededWidth, panX: pendingPanX, panY: pendingPanY, zoom: zoom,
            viewportWidth: pendingVW, viewportHeight: pendingVH),
            let first = fitted.tiles.first
          {
            alongside.append(
              requestTile(scale: fitted.scale, column: first.column, row: first.row, health: health))
          }
        }
      }
      needed = wanted
      neededRank = rank
      // A request testing the host runs to its end, wherever the view has
      // gone: its answer is what the host is learned by.
      for (key, tile) in tiles where tile.probe && tile.started && !contains(alongside, key) { alongside.append(key) }
      let keep = copyKeys + wanted + alongside
      flushTick &+= 1
      for key in keep {
        tiles[key]?.lastUsed = flushTick
      }
      // Evict unloaded obsolete requests and enforce the bounded loaded-tile
      // count and decoded-pixel budget on every flush.
      var orderedKeys: [TileKey] = []
      orderedKeys.reserveCapacity(tiles.count)
      var entries: [TileRetentionPolicy.Entry] = []
      entries.reserveCapacity(tiles.count)
      for (key, tile) in tiles {
        let index = orderedKeys.count
        orderedKeys.append(key)
        entries.append(
          TileRetentionPolicy.Entry(
            index: index,
            rank: tile.rank,
            x: tile.x,
            y: tile.y,
            width: tile.width,
            height: tile.height,
            decodedPixels: tile.decodedPixels,
            loaded: tile.loaded,
            pinned: contains(keep, key),
            lastUsed: tile.lastUsed))
      }
      let evictIndices = retentionPolicy.evictionsForFlush(
        entries: entries, viewport: currentViewport, neededRank: rank)
      if !evictIndices.isEmpty {
        for idx in evictIndices {
          let key = orderedKeys[idx]
          if let tile = tiles.removeValue(forKey: key) {
            release(tile)
          }
        }
        pruneEmptyRankGroups()
      }
      // Asked for in the order the view needs them.
      queue = keep.filter { key in
        guard let tile = tiles[key] else { return false }
        return !tile.started && !tile.loaded && !tile.failed
      }
      pump()
      settle()
    }

    private func contains(_ keys: [TileKey], _ key: TileKey) -> Bool {
      for candidate in keys where candidate == key { return true }
      return false
    }

    private func requestWhole(width: Int, health: HostHealth, isCopy: Bool) -> TileKey {
      let key = TileKey.whole(width)
      let badH = CompositorRequestPlan.badWidthHeight(pyramid: pyramid, width: width)
      let estH = pyramid.advertisedSize(forWidth: width)?.height ?? pyramid.height(atWidth: width)
      ensure(
        Tile(
          key: key, rank: width, kind: .whole, health: health,
          url: pyramid.wholeURL(service: serviceID, width: width, format: imageFormat), x: 0, y: 0,
          width: Double(frameW), height: Double(frameH), wholeWidth: width, wholeHeight: badH,
          decodedPixels: TileRetentionPolicy.estimatedPixels(width: width, height: estH), isCopy: isCopy))
      return key
    }

    private func requestWholeMax(health: HostHealth, isCopy: Bool) -> TileKey {
      let key = TileKey.whole(0)
      let estW = TilePyramid.maxLegalWholeWidth(width: pyramid.width, height: pyramid.height, info: pyramid.info)
        ?? pyramid.width
      let estH = pyramid.height(atWidth: estW)
      ensure(
        Tile(
          key: key, rank: pyramid.width, kind: .whole, health: health,
          url: pyramid.wholeMaxURL(service: serviceID, format: imageFormat), x: 0, y: 0,
          width: Double(frameW), height: Double(frameH), wholeWidth: 0, wholeHeight: 0,
          decodedPixels: TileRetentionPolicy.estimatedPixels(width: estW, height: estH), isCopy: isCopy))
      return key
    }

    private func requestTile(scale: Int, column: Int, row: Int, health: HostHealth) -> TileKey {
      let key = TileKey.tile(scale: scale, column: column, row: row)
      let box = pyramid.region(scale: scale, column: column, row: row)
      // One pixel of its scale over the next tile's edge, where there is a
      // next tile: no seam of the copy beneath between them.
      let overlapX = column + 1 < pyramid.columns(scale: scale) ? scale : 0
      let overlapY = row + 1 < pyramid.rows(scale: scale) ? scale : 0
      let dest = pyramid.canvasRect(for: box, overlapX: overlapX, overlapY: overlapY)
      let decodedW = max(1, TilePyramid.scaled(box.width, by: scale))
      let decodedH = max(1, TilePyramid.scaled(box.height, by: scale))
      ensure(
        Tile(
          key: key, rank: TilePyramid.scaled(pyramid.width, by: scale), kind: .tile, health: health,
          url: pyramid.tileURL(service: serviceID, scale: scale, box: box, format: imageFormat),
          x: dest.x, y: dest.y, width: dest.width, height: dest.height,
          wholeWidth: 0, wholeHeight: 0,
          decodedPixels: TileRetentionPolicy.estimatedPixels(width: decodedW, height: decodedH), isCopy: false))
      return key
    }

    /// An image held, or made to be asked for; one that failed is made
    /// again (whether to ask again is the host's breaker's to say).
    private func ensure(_ tile: Tile) {
      if let held = tiles[tile.key] {
        guard held.failed, !pyramid.awaitDiscovery(wholeWidth: held.wholeWidth, readingInfo: readingInfo) else { return }
        release(held)
        tiles.removeValue(forKey: tile.key)
      }
      tiles[tile.key] = tile
    }

    /// Starts what is queued where its host's breaker lets that class of
    /// request through; the rest wait. The browser keeps its own queue per
    /// host: this page keeps none.
    private func pump() {
      guard showing else { return }
      let now = ImageServices.now
      var waiting: [TileKey] = []
      for key in queue {
        guard let tile = tiles[key], !tile.started, !tile.loaded, !tile.failed else { continue }
        switch tile.health.gate(tile.kind, now: now) {
        case .open: start(tile, probe: false)
        case .probe: start(tile, probe: true)
        case .closed: waiting.append(key)
        }
      }
      queue = waiting
      scheduleChange()
    }

    /// The request goes out, abandoned if unanswered by its finite application
    /// deadline (measured Tukey fence once available, else `HostHealth.initialTimeout`,
    /// applied to probes and cold requests alike).
    private func start(_ tile: Tile, probe: Bool) {
      if tile.key == .plain, case .some = waitingOnDeferredCopy {
        waitingOnDeferredCopy = nil
        unobserveDeferredHosts()
      }
      let now = ImageServices.now
      tile.requestGeneration &+= 1
      let generation = tile.requestGeneration
      let reservation = tile.health.beginRequest(tile.kind, probe: probe, now: now)
      tile.reservation = reservation
      tile.started = true
      tile.probe = probe
      tile.startedAt = now
      tile.suspect = reservation.suspect
      if tile.element == nil { tile.element = makeElement(tile) }
      guard let element = tile.element else {
        tile.started = false
        tile.probe = false
        tile.reservation = nil
        tile.health.cancelRequest(reservation)
        return
      }
      // Asked again: the same address is a new request only once it has gone.
      if tile.attempts > 0 { element.removeAttribute("href") }
      tile.loadListener = element.addEventListener(.load) { [self] _ in
        guard tile.requestGeneration == generation else { return }
        answered(tile)
      }
      tile.errorListener = element.addEventListener(.error) { [self] _ in
        guard tile.requestGeneration == generation else { return }
        failed(tile, timedOut: false)
      }
      tile.timeoutTimer = window.setTimeout(HostHealth.clampedDelay(reservation.timeoutMs)) { [self] in
        guard tile.requestGeneration == generation else { return }
        tile.timeoutTimer = -1
        guard tile.started else { return }
        // Cancelled, so its connection and probe slot are free for what would be answered.
        element.removeAttribute("href")
        failed(tile, timedOut: true)
      }
      element.setAttribute("href", tile.url)
    }

    private func answered(_ tile: Tile) {
      guard tile.started else { return }
      let now = ImageServices.now
      let latency = now - tile.startedAt
      let reservation = tile.reservation
      tile.reservation = nil
      tile.requestGeneration &+= 1
      finishRequest(tile)
      tile.loaded = true
      tile.element?.setAttribute(data("loaded"), "true")
      isHandlingOutcome = true
      if tile.wholeWidth > 0 {
        tile.health.clearBad(
          service: TilePyramid.base(serviceID), width: tile.wholeWidth, height: tile.wholeHeight)
      }
      let changed = reservation.map {
        tile.health.finishRequest($0, outcome: .answered(latency: latency), now: now)
      } ?? false
      isHandlingOutcome = false
      tile.probe = false
      if changed { flush() } else { pump() }
      settle()
    }

    private func failed(_ tile: Tile, timedOut: Bool) {
      guard tile.started else { return }
      let now = ImageServices.now
      let elapsed = now - tile.startedAt
      let reservation = tile.reservation
      tile.reservation = nil
      tile.requestGeneration &+= 1
      finishRequest(tile)
      if pyramid.awaitDiscovery(wholeWidth: tile.wholeWidth, readingInfo: readingInfo) {
        tile.failed = true
        isHandlingOutcome = true
        if let reservation { tile.health.cancelRequest(reservation) }
        isHandlingOutcome = false
        tile.probe = false
        return
      }
      tile.attempts += 1
      if timedOut && tile.suspect && tile.attempts == 1 {
        // Out with as many others as a browser sends to a host at once, it
        // may never have been sent: not the host's failure. Let go, and
        // asked again at once.
        isHandlingOutcome = true
        if let reservation { tile.health.cancelRequest(reservation) }
        isHandlingOutcome = false
        tile.probe = false
        queue.append(tile.key)
        pump()
        return
      }
      isHandlingOutcome = true
      if let reservation {
        tile.health.finishRequest(reservation, outcome: .failed(after: elapsed), now: now)
      }
      isHandlingOutcome = false
      tile.probe = false
      if tile.key == .plain {
        showNextImage()
        return
      }
      if tile.wholeWidth > 0 {
        // A width the service does not serve now: the next one is asked for.
        tile.health.markBad(
          service: TilePyramid.base(serviceID), width: tile.wholeWidth, height: tile.wholeHeight,
          now: now, after: elapsed)
      } else if tile.health.gate(tile.kind, now: now) == .open {
        // Asked again at once, while its class of request works; the
        // breaker bounds how often.
        queue.append(tile.key)
        pump()
        return
      }
      tile.failed = true
      flush()
    }

    /// A request no longer out: its timer and listeners stopped.
    private func finishRequest(_ tile: Tile) {
      tile.started = false
      if tile.timeoutTimer >= 0 {
        window.clearTimeout(tile.timeoutTimer)
        tile.timeoutTimer = -1
      }
      unlisten(tile)
    }

    private func unlisten(_ tile: Tile) {
      guard let element = tile.element else { return }
      if tile.loadListener >= 0 { element.removeEventListener(.load, tile.loadListener) }
      if tile.errorListener >= 0 { element.removeEventListener(.error, tile.errorListener) }
      tile.loadListener = -1
      tile.errorListener = -1
    }

    /// The view asked again when the soonest wait across the active host and
    /// any observed deferred hosts is over (a breaker's cool-down, a width left
    /// alone), so a view at rest recovers without starving behind a probing or
    /// slower host.
    private func scheduleChange() {
      guard showing else { return }
      let now = ImageServices.now
      var observedHosts: [HostHealth] = []
      observedHosts.reserveCapacity(deferredHealthListeners.count)
      for entry in deferredHealthListeners {
        observedHosts.append(entry.host)
      }
      guard let then = HostHealth.soonestChange(
        primary: health, additional: observedHosts, now: now,
        primaryService: drawsService ? TilePyramid.base(serviceID) : nil)
      else {
        return
      }
      if changeTimer >= 0 {
        guard then < changeAt else { return }
        window.clearTimeout(changeTimer)
      }
      changeAt = then
      changeTimer = window.setTimeout(HostHealth.clampedDelay(then - now)) { [self] in
        changeTimer = -1
        changeAt = -1
        if drawsService {
          flush()
        } else if case .some = waitingOnDeferredCopy {
          hostDidTransition()
        } else {
          pump()
        }
      }
    }

    /// An image let go: its listeners, its timer, its request (an image
    /// whose `href` goes stops loading) and the bridge's hold on its
    /// element.
    private func release(_ tile: Tile) {
      tile.requestGeneration &+= 1
      let reservation = tile.reservation
      tile.reservation = nil
      if tile.started {
        tile.started = false
        tile.probe = false
        if let reservation {
          tile.health.cancelRequest(reservation)
        }
      }
      unlisten(tile)
      if tile.timeoutTimer >= 0 {
        window.clearTimeout(tile.timeoutTimer)
        tile.timeoutTimer = -1
      }
      guard let element = tile.element else { return }
      if !tile.loaded { element.removeAttribute("href") }
      element.parentElement?.removeChild(element)
      element.forgetIfDetached()
      tile.element = nil
    }

    private func dropTiles(where shouldDrop: (Tile) -> Bool) {
      var dropped: [TileKey] = []
      for (key, tile) in tiles where shouldDrop(tile) {
        release(tile)
        dropped.append(key)
      }
      if !dropped.isEmpty {
        for key in dropped { tiles.removeValue(forKey: key) }
        pruneEmptyRankGroups()
      }
    }

    /// Removes SVG `<g data-rank>` groups that no longer hold any mounted tile
    /// element so rank groups cannot accumulate across viewport changes.
    private func pruneEmptyRankGroups() {
      guard !rankGroups.isEmpty else { return }
      var activeRanks: [Int] = []
      for (_, tile) in tiles where tile.element != nil {
        if !activeRanks.contains(tile.rank) {
          activeRanks.append(tile.rank)
        }
      }
      var kept: [(rank: Int, group: DOM.Element)] = []
      kept.reserveCapacity(rankGroups.count)
      for entry in rankGroups {
        if activeRanks.contains(entry.rank) {
          kept.append(entry)
        } else {
          container?.removeChild(entry.group)
          entry.group.forgetIfDetached()
        }
      }
      rankGroups = kept
    }

    private var isSettled: Bool {
      // A copy that failed and was let go is settled; a needed image is
      // always held.
      for key in copyKeys {
        guard let tile = tiles[key] else { continue }
        if !tile.loaded && !tile.failed { return false }
      }
      for key in needed {
        guard let tile = tiles[key] else { return false }
        if !tile.loaded && !tile.failed { return false }
      }
      return true
    }

    /// Once the view has what it needs: the spinner goes, the images it no
    /// longer needs go, and whoever waited is told.
    private func settle() {
      guard showing else { return }
      var copyShown = false
      for key in copyKeys where tiles[key]?.loaded ?? false { copyShown = true }
      var anyLoaded = copyShown
      if !anyLoaded {
        for (_, tile) in tiles where tile.loaded {
          anyLoaded = true
          break
        }
      }
      if readingInfo && !anyLoaded && tiles.values.contains(where: { $0.failed }) { return }
      if copyShown || isSettled { setSpinner(false) }
      if anyLoaded { onLoadFailure?(false) }
      guard isSettled else { return }
      var anyStarted = false
      for (_, tile) in tiles where tile.started {
        anyStarted = true
        break
      }
      if flushed && drawsService && !readingInfo && !anyLoaded && queue.isEmpty && !anyStarted {
        onLoadFailure?(true)
      }
      // What the view does not need goes: the first copies stay; coarser
      // images than it needs, and those of its rank it does not; finer ones
      // too, but where a whole image stands in for tiles the host is not
      // answering—what was shown sharper stays over it.
      let rank = neededRank
      let wanted = needed
      let keepFiner = degraded
      let viewport = currentViewport
      dropTiles { [self] tile in
        if tile.isCopy { return tile.failed }
        if contains(wanted, tile.key) || (tile.probe && tile.started) { return false }
        if keepFiner && tile.loaded
          && TileRetentionPolicy.keepFinerOnDegradedSettle(
            rank: tile.rank, neededRank: rank,
            x: tile.x, y: tile.y, width: tile.width, height: tile.height,
            viewport: viewport)
        {
          return false
        }
        return true
      }
      let callbacks = settledCallbacks
      settledCallbacks = []
      for callback in callbacks { callback() }
    }

    /// The image element of a tile, in the group of its rank.
    private func makeElement(_ tile: Tile) -> DOM.Element {
      let img = document.createElementNS("http://www.w3.org/2000/svg", "image")
      img.setAttribute(.class, "frame-tile-image")
      img.setAttribute(.draggable, "false")
      img.setAttribute("x", doubleToString(tile.x))
      img.setAttribute("y", doubleToString(tile.y))
      img.setAttribute("width", doubleToString(tile.width))
      img.setAttribute("height", doubleToString(tile.height))
      // Stretched to its box exactly, the overlap included: no letterbox.
      img.setAttribute("preserveAspectRatio", "none")
      // Hidden until it has loaded: what is beneath shows through until then.
      img.setAttribute(data("loaded"), "false")
      group(forRank: tile.rank)?.appendChild(img)
      return img
    }

    /// The group a rank's images go in, made the first time: above the
    /// coarser ranks' groups, below the finer ones'.
    private func group(forRank rank: Int) -> DOM.Element? {
      for entry in rankGroups where entry.rank == rank { return entry.group }
      guard let container else { return nil }
      let group = document.createElementNS("http://www.w3.org/2000/svg", "g")
      group.setAttribute(data("rank"), intToString(rank))
      var finer: DOM.Element?
      var index = rankGroups.count
      for (position, entry) in rankGroups.enumerated() where entry.rank > rank {
        finer = entry.group
        index = position
        break
      }
      if let finer {
        container.insertBefore(group, finer)
      } else {
        container.appendChild(group)
      }
      rankGroups.insert((rank, group), at: index)
      return group
    }
  }
#endif
