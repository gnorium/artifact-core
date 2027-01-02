/// The overlay's one motion (user, 2026-10-14): the panes' move (their CSS
/// transition) and the text's zoom, the scan's warp and its margins' fade
/// (the client's frames) on one clock and one curve, so that they arrive
/// together.
enum OverlayMotion {
  /// Its length.
  static let milliseconds = 400.0

  /// Its curve, CSS's `ease-in-out`: a cubic Bézier from (0, 0) to (1, 1)
  /// by these two control points.
  static let x1 = 0.42
  static let y1 = 0.0
  static let x2 = 0.58
  static let y2 = 1.0

  #if SERVER
    /// As a CSS transition takes it, after the property it moves.
    static var timing: String {
      "\(Int(milliseconds))ms cubic-bezier(\(x1), \(y1), \(x2), \(y2))"
    }
  #endif

  /// The curve at `fraction` of its time, as the browser draws it: the
  /// Bézier's parameter whose x is the fraction (Newton's method, halving
  /// where it stalls), then its y.
  static func eased(_ fraction: Double) -> Double {
    let x = min(1, max(0, fraction))
    var t = x
    for _ in 0..<newtonSteps {
      let error = bezier(t, x1, x2) - x
      if abs(error) < tolerance { return bezier(t, y1, y2) }
      let slope = slope(t, x1, x2)
      if abs(slope) < tolerance { break }
      t -= error / slope
    }
    var low = 0.0
    var high = 1.0
    t = x
    while high - low > tolerance {
      if bezier(t, x1, x2) < x { low = t } else { high = t }
      t = (low + high) / 2
    }
    return bezier(t, y1, y2)
  }

  /// One coordinate of the curve at its parameter `t`.
  private static func bezier(_ t: Double, _ first: Double, _ second: Double) -> Double {
    let rest = 1 - t
    return 3 * rest * rest * t * first + 3 * rest * t * t * second + t * t * t
  }

  /// Its slope by the parameter.
  private static func slope(_ t: Double, _ first: Double, _ second: Double) -> Double {
    let rest = 1 - t
    return 3 * rest * rest * first + 6 * rest * t * (second - first) + 3 * t * t * (1 - second)
  }

  private static let newtonSteps = 8
  /// Closer than this the curve's x is the fraction.
  private static let tolerance = 1e-7
}

/// Where the overlay holds the edition's page (user, 2026-10-14): its
/// page, its type area onto which the scan's main text block is laid, and
/// as far as the registered scan reaches beyond it (`content`, in the
/// layer's own pixels: left, top, right, bottom), so the full image shows.
/// It opens at its fit, centered; the reader zooms and pans it from there,
/// the text and the scan as one, never below the fit and never so far that
/// the content leaves the view where it could fill it (`held`).
struct OverlayViewport {
  /// What the view shows, in the layer's own pixels, unzoomed.
  let content: (left: Double, top: Double, right: Double, bottom: Double)
  /// The view: its width and height.
  let width: Double
  let height: Double
  /// The most it zooms in: the larger of the text's actual size and the
  /// scan's (its pixels one to one).
  let actual: Double

  /// Whether `content` defines finite, positive bounds.
  static func hasValidBounds(
    _ content: (left: Double, top: Double, right: Double, bottom: Double)
  ) -> Bool {
    guard content.left.isFinite, content.top.isFinite,
      content.right.isFinite, content.bottom.isFinite
    else { return false }
    let across = content.right - content.left
    let down = content.bottom - content.top
    return across.isFinite && down.isFinite && across > 0 && down > 0
  }

  init(
    content: (left: Double, top: Double, right: Double, bottom: Double),
    width: Double,
    height: Double,
    actual: Double
  ) {
    self.content = content
    self.width = width
    self.height = height
    self.actual = actual
  }

  /// Failable initializer rejecting non-finite or non-positive projected bounds
  /// or viewport dimensions.
  init?(
    validating content: (left: Double, top: Double, right: Double, bottom: Double),
    width: Double,
    height: Double,
    actual: Double
  ) {
    guard Self.hasValidBounds(content),
      width.isFinite, height.isFinite, width > 0, height > 0,
      actual.isFinite, actual > 0
    else { return nil }
    self.content = content
    self.width = width
    self.height = height
    self.actual = actual
  }

  /// Constructs an `OverlayViewport` using the scan's projected bounds when
  /// `homography` is pole-free across `[0, scanWidth] × [0, scanHeight]`,
  /// falling back to `fallbackContent` whenever projection hits a pole or
  /// produces non-finite bounds.
  static func fromProjectedScan(
    homography: Homography?,
    scanWidth: Double,
    scanHeight: Double,
    fallbackContent: (left: Double, top: Double, right: Double, bottom: Double),
    width: Double,
    height: Double,
    actual: Double
  ) -> OverlayViewport {
    let resolvedContent: (left: Double, top: Double, right: Double, bottom: Double)
    if let homography,
      let projected = homography.projectedBounds(width: scanWidth, height: scanHeight),
      hasValidBounds(projected)
    {
      resolvedContent = projected
    } else {
      resolvedContent = fallbackContent
    }
    return OverlayViewport(content: resolvedContent, width: width, height: height, actual: actual)
  }

  /// The zoom at which the whole content fits the view.
  var fit: Double {
    guard Self.hasValidBounds(content),
      width.isFinite, height.isFinite, width > 0, height > 0
    else { return 1 }
    let across = content.right - content.left
    let down = content.bottom - content.top
    let ratio = min(width / across, height / down)
    return ratio.isFinite && ratio > 0 ? ratio : 1
  }

  /// The content fitted and centered: its zoom, and the layer's origin in
  /// the view.
  var fitted: (zoom: Double, x: Double, y: Double) {
    held((fit, 0, 0))
  }

  /// A view held to the viewport: its zoom between the fit and the actual
  /// size; the content centered on an axis where it is smaller than the
  /// view, else filling it, no edge pulled in past the view's.
  func held(_ view: (zoom: Double, x: Double, y: Double)) -> (zoom: Double, x: Double, y: Double) {
    let minZoom = fit
    let maxZoom = actual.isFinite ? max(minZoom, actual) : minZoom
    let requestedZoom = view.zoom.isFinite ? view.zoom : minZoom
    let zoom = max(minZoom, min(maxZoom, requestedZoom))
    guard Self.hasValidBounds(content),
      width.isFinite, height.isFinite, width > 0, height > 0
    else { return (zoom, 0, 0) }
    func axis(_ value: Double, _ low: Double, _ high: Double, _ size: Double) -> Double {
      let extent = (high - low) * zoom
      guard extent.isFinite else { return 0 }
      if extent <= size { return (size - extent) / 2 - low * zoom }
      let finiteValue = value.isFinite ? value : 0
      return min(-low * zoom, max(size - high * zoom, finiteValue))
    }
    return (zoom, axis(view.x, content.left, content.right, width), axis(view.y, content.top, content.bottom, height))
  }
}
