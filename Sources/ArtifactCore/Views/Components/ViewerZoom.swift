import EmbeddedSwiftUtilities

/// How a reader's views zoom, the image's and the text's alike (user,
/// 2026-10-12): from the fit of the whole page to its actual size, the
/// wheel zooming in proportion to its travel. A double-click is the
/// browser's own (it selects, and Live Text reads it): no zoom.
///
/// One model for every image that is panned and zoomed where it stands (user,
/// 2026-10-17): the artifact's canvases and the images a session shows as
/// the model received them. ``Surface`` is its state and arithmetic, ``Input``
/// the wheel and Safari's pinch that drive it, ``command(forKey:)`` its keys.
public enum ViewerZoom {
  /// The actual size: one pixel of the image (its full resolution), or
  /// of the text, to one CSS pixel. The most a view zooms in, unless its
  /// fit is larger still.
  public static let actualSize = 1.0
  /// The session's image zoom: "fit", or its zoom over its fit (`Surface.scale`),
  /// so it stands as the reader turns images of any size or shape (user,
  /// 2026-10-30): a page zoomed to twice its fit turns to the next page at
  /// twice that page's fit, never at the same pixels per image pixel.
  static let frameKey = "gnorium:artifact-zoom:frame"

  /// What a view shows of its page (pane sync, a dev experiment, user
  /// 2026-10-12): the point at the view's middle as fractions of the
  /// page's width and height, and its zoom over its fit—so two views of
  /// one page, the image and its text, show the same part of it, each by
  /// its own fit.
  struct Region {
    let centerX: Double
    let centerY: Double
    let scale: Double
    /// The most its zoom over its fit can be (the image's actual size
    /// over its fit), which the text mirrors while matched.
    let maxScale: Double
  }
  /// Only one pane can lead a pending match. A layout pass can request a
  /// refresh, but must leave an already queued reader gesture in charge.
  struct PendingMatch {
    enum Source {
      case parse
      case peer(Region?)
    }

    private(set) var source: Source?
    private var peerLed = false
    var fromParse: Bool {
      if case .parse? = source { return true }
      return false
    }

    mutating func enqueue(_ next: Source, layout: Bool = false) {
      if layout, case .some = source { return }
      source = next
    }

    mutating func take() -> Source? {
      guard let next = source else { return nil }
      peerLed = !fromParse
      source = nil
      return next
    }

    // A short follower can clamp its scroll position. Reading that
    // position back on resize would move the taller pane the reader used.
    mutating func refreshComparison() {
      enqueue(peerLed ? .peer(nil) : .parse, layout: true)
    }
  }

  /// WebKit reports cumulative gesture scale. A change belongs only to
  /// the surface that accepted the start, and only until that surface leaves.
  struct Pinch {
    private var start: Double?
    private var overlay = false

    mutating func begin(zoom: Double, overlay: Bool = false) {
      self.overlay = overlay
      start = zoom.isFinite && zoom > 0 ? zoom : nil
    }

    mutating func cancel() { start = nil }

    func zoom(scale: Double, overlay: Bool = false) -> Double? {
      guard let start, self.overlay == overlay, scale.isFinite, scale > 0 else { return nil }
      let value = start * scale
      return value.isFinite && value > 0 ? value : nil
    }
  }

  /// State captured at the beginning of a two-finger touch pinch gesture so
  /// each move tracks both scale and centroid translation.
  public struct TouchPinch: Sendable {
    public let startDistance: Double
    public let startZoom: Double
    /// Content-space coordinate beneath the initial centroid (image pixels for
    /// `Surface`, unzoomed layer coordinates for fixed-layout scroll panes).
    public let contentX: Double
    public let contentY: Double
    /// Most recent centroid in viewport/pane-local coordinates (used for
    /// incremental anchor mapping when layout rewraps, e.g. Reflow).
    public var lastCenterX: Double
    public var lastCenterY: Double
    public let overlay: Bool

    public init?(
      distance: Double, zoom: Double,
      contentX: Double, contentY: Double,
      centerX: Double, centerY: Double,
      overlay: Bool = false
    ) {
      guard distance.isFinite, distance > 0, zoom.isFinite, zoom > 0,
        centerX.isFinite, centerY.isFinite
      else { return nil }
      self.startDistance = distance
      self.startZoom = zoom
      self.contentX = contentX
      self.contentY = contentY
      self.lastCenterX = centerX
      self.lastCenterY = centerY
      self.overlay = overlay
    }

    public func zoom(forDistance distance: Double) -> Double? {
      guard distance.isFinite, distance > 0 else { return nil }
      let value = startZoom * distance / startDistance
      return value.isFinite && value > 0 ? value : nil
    }
  }

  /// Anchor for a scroll-based zoom or two-finger pinch gesture:
  /// - `from`: pane-local anchor where the pinned content point stood before
  ///   the step (equal to `to` for stationary wheel/keyboard zoom).
  /// - `to`: pane-local anchor where that content point should land after the
  ///   step.
  /// - `contentPoint`: optional pre-captured unzoomed content coordinate from
  ///   the start of a fixed-layout pinch so every move solves directly against
  ///   the initial point without cumulative drift.
  struct ScrollAnchor: Sendable {
    let from: (x: Double, y: Double)
    let to: (x: Double, y: Double)
    let contentPoint: (Double, Double)?

    init(at point: (x: Double, y: Double)) {
      self.from = point
      self.to = point
      self.contentPoint = nil
    }

    init(
      from: (x: Double, y: Double), to: (x: Double, y: Double),
      contentPoint: (Double, Double)? = nil
    ) {
      self.from = from
      self.to = to
      self.contentPoint = contentPoint
    }

    var moved: Bool {
      contentPoint != nil || abs(to.x - from.x) > 1e-6 || abs(to.y - from.y) > 1e-6
    }
  }

  /// Resize callbacks can arrive after navigation. offsetWidth and
  /// offsetHeight are integral, while the fitted dimensions are fractional.
  static func leafNeedsRefit(
    observed: Int32, current: Int32, measured: (width: Double, height: Double),
    fitted: (width: Double, height: Double)
  ) -> Bool {
    observed == current && measured.width > 0 && measured.height > 0
      && (abs(measured.width - fitted.width) > 1 || abs(measured.height - fitted.height) > 1)
  }

  /// A DOM rectangle is in screen pixels. Scroll offsets and client
  /// dimensions are in layout pixels, including during a fullscreen move.
  struct PageAxis {
    let origin: Double
    let length: Double
    let viewport: Double

    init(offset: Double, extent: Double, screenScale: Double, inset: Double, viewport: Double) {
      origin = offset / screenScale - inset
      length = extent / screenScale
      self.viewport = viewport
    }

    // A registered short leaf can be offset by its ink alignment.
    var projectedCenter: Double { (viewport / 2 - origin) / length }
    var center: Double { length > viewport ? projectedCenter : 0.5 }

    func scroll(to fraction: Double, current: Double) -> Double {
      guard length > viewport else { return 0 }
      let start = origin + current
      return max(0, min(start + length - viewport, start + fraction * length - viewport / 2))
    }
  }

  static func pagePoint(
    offset: (x: Double, y: Double), screen: (x: Double, y: Double),
    anchor: (x: Double, y: Double)?, zoom: Double
  ) -> (Double, Double)? {
    guard let anchor, zoom > 0, screen.x > 0, screen.y > 0 else { return nil }
    return ((anchor.x - offset.x) / screen.x / zoom, (anchor.y - offset.y) / screen.y / zoom)
  }

  static func pageScroll(
    fits: Bool, previous: (x: Double, y: Double), current: (x: Double, y: Double),
    offset: (x: Double, y: Double)?, screen: (x: Double, y: Double),
    anchor: (x: Double, y: Double)?, point: (Double, Double)?, zoom: Double
  ) -> (x: Double, y: Double) {
    if fits { return (0, 0) }
    guard let offset, let anchor, let point else { return previous }
    return (
      current.x + (offset.x - anchor.x) / screen.x + point.0 * zoom,
      current.y + (offset.y - anchor.y) / screen.y + point.1 * zoom)
  }

  static func textScaleFactor(
    paneWidth: Double, frameWidth: Double, frameFit: Double, textFit: Double, scanPerText: Double
  ) -> Double {
    (paneWidth / frameWidth) * (frameFit / textFit) * scanPerText
  }

  /// Explicit choices in Compare take precedence over Parse's session
  /// default, including a reset to actual size (nil zoom, false fit).
  static func pageZoom(
    requested: Double?, atFit: Bool?, inherited: (zoom: Double?, atFit: Bool),
    fit: Double, maximum: @autoclosure () -> Double, previous: Double, span: Double, anchored: Bool
  ) -> Double {
    if !anchored && (atFit ?? inherited.atFit) { return fit }
    let value = (atFit == nil ? inherited.zoom : requested) ?? actualSize
    let zoom = max(fit, min(maximum(), value))
    // Allow small inward wheel steps to accumulate. Snap only when
    // approaching fit from above, or restoring an imprecise saved value.
    if (!anchored || zoom <= previous) && (zoom - fit) * span < 1 { return fit }
    return zoom
  }

  /// `value` (CSS pixels) rounded down to layout's own unit, a 64th of a
  /// pixel: a size set at it is laid out as set, never rounded up a unit
  /// past the room it was fitted to (a leaf at its fit, user 2026-10-31,
  /// a fraction of a pixel past its pane, which then scrolled).
  public static func layoutFloor(_ value: Double) -> Double {
    (value * 64).rounded(.down) / 64
  }

  /// A wheel's travel counted in one event, at most, so a mouse wheel's
  /// notch is not too fast.
  public static let wheelTravel = 40.0
  /// The zoom one unit of the wheel's travel makes.
  public static let wheelStep = 0.005

  /// What one wheel event multiplies the zoom by: in proportion to its
  /// travel (`deltaY`), capped.
  public static func wheelFactor(_ deltaY: Double) -> Double {
    1.0 - max(-wheelTravel, min(wheelTravel, deltaY)) * wheelStep
  }

  /// What a key does to a focused view: + and − zoom by a wheel's step about
  /// the middle, 0 sets its actual size (100%), the arrows pan by a wheel's
  /// travel.
  public enum Command: Sendable {
    case zoomIn
    case zoomOut
    case actualSize
    /// The image moved by this much in the view (the arrow's opposite, as
    /// the image follows the view's scrolling).
    case pan(x: Double, y: Double)

    /// What the command multiplies the zoom by, for the two that zoom.
    public var factor: Double {
      switch self {
      case .zoomIn: return ViewerZoom.wheelFactor(-ViewerZoom.wheelTravel)
      case .zoomOut: return ViewerZoom.wheelFactor(ViewerZoom.wheelTravel)
      case .actualSize, .pan: return 1
      }
    }
  }

  /// The command `key` (a `KeyboardEvent.key`) gives; nil for any other.
  public static func command(forKey key: String) -> Command? {
    if stringEquals(key, "+") || stringEquals(key, "=") { return .zoomIn }
    if stringEquals(key, "-") { return .zoomOut }
    if stringEquals(key, "0") { return .actualSize }
    if stringEquals(key, "ArrowLeft") { return .pan(x: wheelTravel, y: 0) }
    if stringEquals(key, "ArrowRight") { return .pan(x: -wheelTravel, y: 0) }
    if stringEquals(key, "ArrowUp") { return .pan(x: 0, y: wheelTravel) }
    if stringEquals(key, "ArrowDown") { return .pan(x: 0, y: -wheelTravel) }
    return nil
  }

  /// One image on a surface (a viewport) it is zoomed and panned on, and the
  /// arithmetic of it, with no DOM: zoom is the surface's pixels (CSS
  /// pixels) to a pixel of the image, from the image's fit in the surface up
  /// to its actual size (one image pixel to one CSS pixel) and no further,
  /// unless the fit is larger. A zoom at the fit follows the surface as it
  /// changes size (`atFit`); any other is kept, clamped. The image is never
  /// panned fully out of the surface: larger than it, it covers it; smaller,
  /// it stands centered.
  public struct Surface: Sendable {
    /// The image's own pixels (0: not read yet).
    public var frameWidth = 0.0
    public var frameHeight = 0.0
    public var viewportWidth = 0.0
    public var viewportHeight = 0.0
    public var zoom = 1.0
    /// The fit: the zoom that shows the whole image in the surface.
    public var minZoom = 0.01
    /// Whether the image is at its fit, which it follows as the surface
    /// changes size; any other zoom is clamped.
    public var atFit = true
    /// Where the image's top left stands in the surface.
    public var panX = 0.0
    public var panY = 0.0

    public init() {}

    /// The zoom ceiling (default `actualSize = 1.0` for raster scans; vector
    /// surfaces such as `GraphDAGView` may raise it).
    public var zoomCeiling = ViewerZoom.actualSize

    /// The most it zooms in: its ceiling, or its fit where that is larger.
    public var maxZoom: Double { max(minZoom, zoomCeiling) }

    /// `value` held between the fit and the actual size: no image, the
    /// scan included, zooms out past its fit (user, 2026-11-01).
    func clamped(_ value: Double) -> Double { max(minZoom, min(maxZoom, value)) }

    /// Whether `value` is the fit, its rounding allowed (a scale of 1 over
    /// the fit, multiplied back, can miss it by a hair).
    func isFit(_ value: Double) -> Bool { abs(value - minZoom) <= minZoom * 1e-9 }

    /// Its zoom over its fit: 1 at the fit, 2 at twice it. What a zoom is
    /// across images of different sizes and shapes (`lay`'s start, the
    /// session's kept zoom), as a `Region`'s is; 1 before it has an image
    /// and its fit.
    public var scale: Double { frameWidth > 0 && frameHeight > 0 && minZoom > 0 ? zoom / minZoom : 1 }

    /// Whether the image has a size and any zoom to give: one shown at its
    /// actual size (or larger) has none to zoom in to.
    public var canZoom: Bool {
      frameWidth > 0 && frameHeight > 0 && maxZoom - minZoom > Self.room
    }

    /// The least zoom a fit may fall short of the actual size by and still
    /// have zoom to give (layout rounds a shown size by a hair).
    static let room = 0.005

    /// The zoom that shows the whole image in a viewport of this size.
    public static func fit(
      frameWidth: Double, frameHeight: Double, viewportWidth: Double, viewportHeight: Double
    ) -> Double {
      guard frameWidth > 0, frameHeight > 0 else { return 1 }
      return min(viewportWidth / frameWidth, viewportHeight / frameHeight)
    }

    /// What the surface shows now, nil until the image has a size.
    var region: Region? {
      guard frameWidth > 0, frameHeight > 0, minZoom > 0, zoom > 0 else { return nil }
      let width = frameWidth * zoom
      let height = frameHeight * zoom
      return Region(
        centerX: (viewportWidth / 2 - panX) / width, centerY: (viewportHeight / 2 - panY) / height,
        scale: zoom / minZoom, maxScale: maxZoom / minZoom)
    }

    /// The image at `region`: its zoom over its fit, clamped, the point at
    /// its middle.
    mutating func show(region: Region) {
      guard frameWidth > 0, frameHeight > 0 else { return }
      zoom = clamped(minZoom * region.scale)
      atFit = isFit(zoom)
      panX = viewportWidth / 2 - region.centerX * frameWidth * zoom
      panY = viewportHeight / 2 - region.centerY * frameHeight * zoom
      clampPan()
    }

    /// Laid out afresh in a viewport of this size, whose fit is `fit`: at
    /// `start` times the fit (a zoom over the fit, as `scale` gives it;
    /// clamped to the fit and the actual size) where given, else at the
    /// fit; centered. Over the fit, not a zoom: the next image, of another
    /// size or shape, lays at the same zoom over its own fit (user,
    /// 2026-10-30).
    public mutating func lay(
      viewportWidth width: Double, viewportHeight height: Double, fit: Double, scale start: Double? = nil
    ) {
      viewportWidth = width
      viewportHeight = height
      minZoom = fit
      zoom = start.map { clamped(minZoom * $0) } ?? minZoom
      atFit = isFit(zoom)
      panX = (viewportWidth - frameWidth * zoom) / 2
      panY = (viewportHeight - frameHeight * zoom) / 2
    }

    /// The viewport changed size to `width` by `height`, whose fit is now
    /// `fit`: the image keeps what it shows—the same point at the
    /// viewport's middle and the same zoom over its fit, found again—so it
    /// scales with its surface, at its fit or zoomed in alike; at its fit,
    /// it follows the fit.
    public mutating func resize(viewportWidth width: Double, viewportHeight height: Double, fit: Double) {
      resize(frameWidth: frameWidth, frameHeight: frameHeight, viewportWidth: width, viewportHeight: height, fit: fit)
    }

    /// Updates frame and viewport geometry together after a content reflow or
    /// container resize while preserving the normalized focus region and scale
    /// whenever zoomed past fit, and keeping `atFit` and pan bounds synchronized.
    public mutating func resize(
      frameWidth newFrameWidth: Double, frameHeight newFrameHeight: Double,
      viewportWidth width: Double, viewportHeight height: Double, fit: Double
    ) {
      let kept = region
      frameWidth = newFrameWidth
      frameHeight = newFrameHeight
      viewportWidth = width
      viewportHeight = height
      guard frameWidth > 0, frameHeight > 0 else { return }
      minZoom = fit
      if let kept, !atFit {
        zoom = clamped(minZoom * kept.scale)
        atFit = isFit(zoom)
        panX = viewportWidth / 2 - kept.centerX * frameWidth * zoom
        panY = viewportHeight / 2 - kept.centerY * frameHeight * zoom
      } else {
        zoom = minZoom
        atFit = true
        panX = (viewportWidth - frameWidth * zoom) / 2
        panY = (viewportHeight - frameHeight * zoom) / 2
      }
      clampPan()
    }

    /// Refits the surface for a container transition (such as fullscreen) while
    /// preserving a captured normalized region (`centerX`, `centerY`, `scale`),
    /// clamping zoom and pan only where the new viewport bounds require it.
    /// Falls back to `lay(...)` only when no prior region exists.
    mutating func refitPreservingRegion(
      _ kept: Region?, viewportWidth width: Double, viewportHeight height: Double, fit: Double,
      fallbackScale: Double? = nil
    ) {
      guard let kept else {
        lay(viewportWidth: width, viewportHeight: height, fit: fit, scale: fallbackScale)
        return
      }
      viewportWidth = width
      viewportHeight = height
      minZoom = fit
      guard frameWidth > 0, frameHeight > 0 else { return }
      let targetScale = kept.scale.isFinite && kept.scale > 0 ? kept.scale : 1.0
      zoom = clamped(minZoom * targetScale)
      atFit = isFit(zoom)
      let cx = kept.centerX.isFinite ? kept.centerX : 0.5
      let cy = kept.centerY.isFinite ? kept.centerY : 0.5
      panX = viewportWidth / 2 - cx * frameWidth * zoom
      panY = viewportHeight / 2 - cy * frameHeight * zoom
      clampPan()
    }

    /// `value`, clamped to the fit and the actual size, about a point of
    /// the viewport (which stays where it is under the pointer).
    public mutating func zoom(to value: Double, aboutX cx: Double, y cy: Double) {
      var newZoom = clamped(value)
      let span = max(frameWidth, frameHeight)
      if value <= zoom, span > 0, span * (newZoom - minZoom) < 1.0 {
        newZoom = minZoom
      }
      if zoom > 0 {
        panX = cx - (cx - panX) * (newZoom / zoom)
        panY = cy - (cy - panY) * (newZoom / zoom)
      } else {
        panX = (viewportWidth - frameWidth * newZoom) / 2
        panY = (viewportHeight - frameHeight * newZoom) / 2
      }
      zoom = newZoom
      atFit = isFit(zoom)
      clampPan()
    }

    /// Updates zoom and pan together during a two-finger pinch so the content
    /// coordinate `(contentX, contentY)` captured under the initial centroid
    /// tracks the moving centroid `(newCX, newCY)` at the actual clamped zoom.
    public mutating func pinch(
      to value: Double, contentX: Double, contentY: Double, toX newCX: Double, y newCY: Double
    ) {
      var newZoom = clamped(value)
      let span = max(frameWidth, frameHeight)
      if value < zoom, span > 0, span * (newZoom - minZoom) < 1.0 {
        newZoom = minZoom
      }
      if contentX.isFinite && contentY.isFinite && newCX.isFinite && newCY.isFinite {
        panX = newCX - contentX * newZoom
        panY = newCY - contentY * newZoom
      } else {
        panX = (viewportWidth - frameWidth * newZoom) / 2
        panY = (viewportHeight - frameHeight * newZoom) / 2
      }
      zoom = newZoom
      atFit = isFit(zoom)
      clampPan()
    }

    /// The image moved by `dx`, `dy`, kept inside the surface.
    public mutating func pan(by dx: Double, _ dy: Double) {
      panX += dx
      panY += dy
      clampPan()
    }

    /// Never past an edge: smaller than the viewport, an image is centered
    /// and does not pan; larger, it leaves no empty gap at any edge.
    public mutating func clampPan() {
      let iw = frameWidth * zoom
      let ih = frameHeight * zoom
      if iw <= viewportWidth {
        panX = (viewportWidth - iw) / 2
      } else {
        panX = min(0, max(viewportWidth - iw, panX))
      }
      if ih <= viewportHeight {
        panY = (viewportHeight - ih) / 2
      } else {
        panY = min(0, max(viewportHeight - ih, panY))
      }
    }
  }
}

#if CLIENT
  import DOMBuilder
  import WebAPIs
  import WebTypes

  extension ViewerZoom {
    /// The inputs that zoom a surface wherever it is, bound to its element:
    /// the wheel, zooming in proportion to its travel about the pointer (a
    /// trackpad's pinch in most browsers is the wheel with ctrl held, so it
    /// is the same), and Safari's pinch, which WebKit sends as gesture
    /// events, not as a wheel. The viewer owns the rest: its drag, its keys,
    /// its touches.
    ///
    /// Both are taken with `preventDefault`, so the page neither scrolls nor
    /// zooms while the pointer is over the surface (`takes`): the wheel is
    /// the surface's.
    public final class Input: @unchecked Sendable {
      private let element: DOM.Element
      private let takes: @Sendable () -> Bool
      private let current: @Sendable () -> Double
      private let zoomTo: @Sendable (Double, Double, Double) -> Void
      /// The zoom a Safari pinch began at (WebKit's `gesturestart`).
      private var pinch = Pinch()
      private var wheelListener: Int32 = -1
      private var gestureListeners: [Int32] = []

      /// - Parameters:
      ///   - takes: whether the surface takes the input now (false: the
      ///     browser's own happens).
      ///   - current: the surface's zoom now.
      ///   - zoomTo: the zoom wanted, and the point of the element it is
      ///     about (the element's own coordinates).
      public init(
        on element: DOM.Element,
        takes: @escaping @Sendable () -> Bool,
        current: @escaping @Sendable () -> Double,
        zoomTo: @escaping @Sendable (_ zoom: Double, _ x: Double, _ y: Double) -> Void
      ) {
        self.element = element
        self.takes = takes
        self.current = current
        self.zoomTo = zoomTo
        bind()
      }

      private func bind() {
        // Not passive: a wheel the surface takes must keep the page still.
        wheelListener = element.addEventListener(
          .wheel,
          { [self] e in
            guard takes() else { return }
            e.preventDefault()
            let box = element.getBoundingClientRect()
            zoomTo(
              current() * ViewerZoom.wheelFactor(e.deltaY), e.clientX - (box?.x ?? 0), e.clientY - (box?.y ?? 0))
          }, capture: false, passive: false)

        // Safari's trackpad pinch: WebKit's gesture events, not the ctrl+wheel
        // other browsers send (which the wheel above zooms by). Zoomed about
        // the gesture's point from the zoom it began at, by its scale; the
        // page itself never zoomed. Other browsers never send them.
        let start = element.addEventListener(
          "gesturestart",
          { [self] e in
            pinch.cancel()
            guard takes() else { return }
            e.preventDefault()
            pinch.begin(zoom: current())
          }, capture: false, passive: false)
        let change = element.addEventListener(
          "gesturechange",
          { [self] e in
            guard takes() else { return }
            e.preventDefault()
            let box = element.getBoundingClientRect()
            // A gesture with no pointer (a touch screen's) pinches about the
            // surface's middle.
            let x = e.clientX == e.clientX ? e.clientX - (box?.x ?? 0) : (box?.width ?? 0) / 2
            let y = e.clientY == e.clientY ? e.clientY - (box?.y ?? 0) : (box?.height ?? 0) / 2
            if let zoom = pinch.zoom(scale: e.webKitGestureScale) { zoomTo(zoom, x, y) }
          }, capture: false, passive: false)
        let end = element.addEventListener(
          "gestureend",
          { [self] e in
            pinch.cancel()
            guard takes() else { return }
            e.preventDefault()
          }, capture: false, passive: false)
        gestureListeners = [start, change, end]
      }

      func cancelPinch() { pinch.cancel() }

      /// Lets go of the listeners (and their callbacks): the surface left
      /// the page.
      public func unbind() {
        if wheelListener >= 0 { element.removeEventListener(.wheel, wheelListener) }
        wheelListener = -1
        if gestureListeners.count == 3 {
          element.removeEventListener("gesturestart", gestureListeners[0])
          element.removeEventListener("gesturechange", gestureListeners[1])
          element.removeEventListener("gestureend", gestureListeners[2])
        }
        gestureListeners = []
      }
    }
  }
#endif

#if SERVER
  extension ViewerZoom.Region: Equatable {}
#endif
