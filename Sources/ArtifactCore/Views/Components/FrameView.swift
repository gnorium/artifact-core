import EmbeddedSwiftUtilities

/// Pure, platform-independent state machine for crop-box pointer gestures on
/// ``FrameView``: tracks the visible rectangle, the committed crop state, and
/// the pre-gesture snapshot so click-to-clear and `blur`/abort never let the
/// visible box diverge from what the host holds.
internal struct CropInteractionState: Sendable {
  struct Rect: Equatable, Sendable {
    var x: Double
    var y: Double
    var width: Double
    var height: Double

    static let zero = Rect(x: 0, y: 0, width: 0, height: 0)

    var isValid: Bool {
      x.isFinite && y.isFinite && width.isFinite && height.isFinite && width > 0 && height > 0
    }
  }

  enum DragKind: Equatable, Sendable {
    case draw
    case move
    case resize
  }

  enum FinishResult: Equatable, Sendable {
    /// A valid crop completed and committed; caller should draw and emit it.
    case commit(Rect)
    /// The gesture ended below the minimum screen size and cleared the crop;
    /// `emitClear` is `true` whenever a crop had been committed or visible.
    case clear(emitClear: Bool)
  }

  enum AbortResult: Equatable, Sendable {
    /// No crop drag was active.
    case none
    /// Restored the previously committed crop rectangle; caller should redraw.
    case restored(Rect)
    /// No valid prior crop existed; cleared visual and committed state.
    /// `emitClear` is `true` whenever a clear event should be emitted.
    case cleared(emitClear: Bool)
  }

  /// Current visible rectangle in image pixels (`width == 0` when hidden).
  var box: Rect = .zero
  /// Whether a non-empty crop has been emitted to the host and not yet cleared.
  var hasCommittedCrop: Bool = false
  /// The committed crop saved on drag start, restored if the drag is aborted.
  var previousCrop: Rect? = nil
  /// Active crop gesture, or `nil` when idle.
  var activeDrag: DragKind? = nil
  /// Anchor point in image pixels for the active drag.
  var anchorX: Double = 0
  var anchorY: Double = 0
  /// Drag start point in image pixels.
  var startX: Double = 0
  var startY: Double = 0

  var isDragging: Bool { activeDrag != nil }

  mutating func beginDrag(
    kind: DragKind, startX: Double, startY: Double, anchorX: Double, anchorY: Double
  ) {
    previousCrop = (hasCommittedCrop && box.isValid) ? box : nil
    activeDrag = kind
    self.startX = startX
    self.startY = startY
    self.anchorX = anchorX
    self.anchorY = anchorY
    switch kind {
    case .draw:
      box = Rect(x: startX, y: startY, width: 0, height: 0)
    case .move, .resize:
      break
    }
  }

  mutating func updateDrag(pointX: Double, pointY: Double, frameWidth: Double, frameHeight: Double) {
    guard let kind = activeDrag,
      pointX.isFinite, pointY.isFinite, frameWidth.isFinite, frameHeight.isFinite,
      frameWidth > 0, frameHeight > 0
    else { return }
    let px = max(0, min(frameWidth, pointX))
    let py = max(0, min(frameHeight, pointY))
    switch kind {
    case .move:
      box.x = max(0, min(frameWidth - box.width, anchorX + px - startX))
      box.y = max(0, min(frameHeight - box.height, anchorY + py - startY))
    case .resize, .draw:
      box.x = min(anchorX, px)
      box.y = min(anchorY, py)
      box.width = abs(px - anchorX)
      box.height = abs(py - anchorY)
    }
  }

  mutating func finishDrag(
    zoom: Double, minimumScreenPixels: Double = 4,
    screenScaleX: Double = 1, screenScaleY: Double = 1
  ) -> FinishResult {
    activeDrag = nil
    previousCrop = nil
    let sx = screenScaleX.isFinite && screenScaleX > 0 ? screenScaleX : 1
    let sy = screenScaleY.isFinite && screenScaleY > 0 ? screenScaleY : 1
    guard zoom.isFinite, zoom > 0, box.isValid,
      box.width * zoom * sx >= minimumScreenPixels,
      box.height * zoom * sy >= minimumScreenPixels
    else {
      let emitClear = clear()
      return .clear(emitClear: emitClear)
    }
    hasCommittedCrop = true
    return .commit(box)
  }

  mutating func abortDrag() -> AbortResult {
    guard activeDrag != nil else { return .none }
    activeDrag = nil
    if let prev = previousCrop, prev.isValid {
      previousCrop = nil
      box = prev
      return .restored(prev)
    }
    previousCrop = nil
    let emitClear = clear()
    return .cleared(emitClear: emitClear)
  }

  mutating func markCommitted() {
    if box.isValid {
      hasCommittedCrop = true
    }
  }

  /// Resizes the crop box along whichever axis has a non-zero keyboard delta,
  /// leaving the untouched axis verbatim and never overflowing `frameWidth` or
  /// `frameHeight` even near the bottom/right edge.
  mutating func resizeByKey(
    dx: Double, dy: Double, minStepX: Double, minStepY: Double, frameWidth: Double, frameHeight: Double
  ) {
    guard dx.isFinite, dy.isFinite, minStepX.isFinite, minStepY.isFinite,
      frameWidth.isFinite, frameHeight.isFinite, frameWidth > 0, frameHeight > 0,
      box.isValid
    else { return }
    if dx != 0 {
      let maxW = max(0, frameWidth - box.x)
      let minW = min(max(0, minStepX), maxW)
      box.width = max(minW, min(maxW, box.width + dx))
    }
    if dy != 0 {
      let maxH = max(0, frameHeight - box.y)
      let minH = min(max(0, minStepY), maxH)
      box.height = max(minH, min(maxH, box.height + dy))
    }
  }

  /// Populates a committed crop box from normalized `0–1000` coordinates
  /// without emitting a crop-change callback (used when restoring saved crops).
  /// Returns `false` if coordinates or frame dimensions are invalid.
  @discardableResult
  mutating func setCommitted(
    normalizedX x: Int, y: Int, width w: Int, height h: Int,
    frameWidth: Double, frameHeight: Double
  ) -> Bool {
    guard x >= 0, x <= 999, y >= 0, y <= 999,
      w >= 1, w <= 1000 - x, h >= 1, h <= 1000 - y,
      frameWidth.isFinite, frameHeight.isFinite, frameWidth > 0, frameHeight > 0
    else { return false }
    activeDrag = nil
    previousCrop = nil
    box = Rect(
      x: Double(x) / 1000.0 * frameWidth,
      y: Double(y) / 1000.0 * frameHeight,
      width: Double(w) / 1000.0 * frameWidth,
      height: Double(h) / 1000.0 * frameHeight)
    hasCommittedCrop = true
    return true
  }

  @discardableResult
  mutating func clear() -> Bool {
    let had = hasCommittedCrop || box.width > 0
    hasCommittedCrop = false
    previousCrop = nil
    activeDrag = nil
    box = .zero
    return had
  }
}

/// Snapshot of editable region box geometry taken on `beginCrop` when `editing`
/// is active so an aborted drag (`blur` / `endDrag`) restores both the pixel
/// crop handle box and normalized `0–1000` region box cleanly.
internal struct RegionEditDragSnapshot: Equatable, Sendable {
  let crop: CropInteractionState.Rect
  let region: CropInteractionState.Rect

  init(crop: CropInteractionState.Rect, region: CropInteractionState.Rect) {
    self.crop = crop
    self.region = region
  }
}

/// Pure, platform-independent coordinate conversions and extent guards for
/// ``FrameView``: rejects non-finite coordinates, degenerate viewport
/// or frame dimensions, and degenerate `<surface ulx uly lrx lry>` extents.
internal enum FrameCoordinates {
  static let zoneExtent = 1000.0

  /// Screen pixels per CSS layout pixel (`viewport / layout`) along each axis.
  static func screenScale(
    viewportWidth: Double, viewportHeight: Double,
    layoutWidth: Double? = nil, layoutHeight: Double? = nil
  ) -> (x: Double, y: Double)? {
    guard viewportWidth.isFinite, viewportHeight.isFinite,
      viewportWidth > 0, viewportHeight > 0
    else { return nil }
    let width = layoutWidth ?? viewportWidth
    let height = layoutHeight ?? viewportHeight
    guard width.isFinite, width > 0, height.isFinite, height > 0 else { return nil }
    let sx = viewportWidth / width
    let sy = viewportHeight / height
    guard sx.isFinite, sy.isFinite, sx > 0, sy > 0 else { return nil }
    return (sx, sy)
  }

  /// Converts a client-space pointer coordinate into the viewport's CSS layout
  /// coordinate space, compensating for ancestor CSS transforms.
  static func layoutPoint(
    clientX: Double, clientY: Double,
    viewportX: Double, viewportY: Double, viewportWidth: Double, viewportHeight: Double,
    layoutWidth: Double? = nil, layoutHeight: Double? = nil
  ) -> (x: Double, y: Double)? {
    guard clientX.isFinite, clientY.isFinite,
      viewportX.isFinite, viewportY.isFinite,
      let scale = screenScale(
        viewportWidth: viewportWidth, viewportHeight: viewportHeight,
        layoutWidth: layoutWidth, layoutHeight: layoutHeight)
    else { return nil }
    let x = (clientX - viewportX) / scale.x
    let y = (clientY - viewportY) / scale.y
    guard x.isFinite, y.isFinite else { return nil }
    return (x, y)
  }

  /// Converts a client-space drag delta `(deltaClientX, deltaClientY)` into
  /// the viewport's CSS layout coordinate space.
  static func layoutDelta(
    deltaClientX: Double, deltaClientY: Double,
    viewportWidth: Double, viewportHeight: Double,
    layoutWidth: Double? = nil, layoutHeight: Double? = nil
  ) -> (dx: Double, dy: Double)? {
    guard deltaClientX.isFinite, deltaClientY.isFinite,
      let scale = screenScale(
        viewportWidth: viewportWidth, viewportHeight: viewportHeight,
        layoutWidth: layoutWidth, layoutHeight: layoutHeight)
    else { return nil }
    let dx = deltaClientX / scale.x
    let dy = deltaClientY / scale.y
    guard dx.isFinite, dy.isFinite else { return nil }
    return (dx, dy)
  }

  /// Converts a viewport client point into normalized `0–1000` scan coordinates;
  /// returns `nil` when any input is non-finite, frame/viewport/zoom dimensions
  /// are non-positive, or the point lies outside the viewport or image bounds.
  static func spacePoint(
    clientX: Double, clientY: Double,
    viewportX: Double, viewportY: Double, viewportWidth: Double, viewportHeight: Double,
    panX: Double, panY: Double, zoom: Double,
    frameWidth: Double, frameHeight: Double,
    layoutWidth: Double? = nil, layoutHeight: Double? = nil
  ) -> (x: Double, y: Double)? {
    guard clientX.isFinite, clientY.isFinite,
      viewportX.isFinite, viewportY.isFinite, viewportWidth.isFinite, viewportHeight.isFinite,
      viewportWidth > 0, viewportHeight > 0,
      panX.isFinite, panY.isFinite, zoom.isFinite, zoom > 0,
      frameWidth.isFinite, frameHeight.isFinite, frameWidth > 0, frameHeight > 0
    else { return nil }
    let dx = clientX - viewportX, dy = clientY - viewportY
    guard dx >= 0, dx <= viewportWidth, dy >= 0, dy <= viewportHeight else { return nil }
    guard let lp = layoutPoint(
      clientX: clientX, clientY: clientY,
      viewportX: viewportX, viewportY: viewportY,
      viewportWidth: viewportWidth, viewportHeight: viewportHeight,
      layoutWidth: layoutWidth, layoutHeight: layoutHeight)
    else { return nil }
    let x = (lp.x - panX) / zoom
    let y = (lp.y - panY) / zoom
    guard x.isFinite, y.isFinite, x >= 0, y >= 0, x <= frameWidth, y <= frameHeight else { return nil }
    let sx = x / frameWidth * zoneExtent
    let sy = y / frameHeight * zoneExtent
    guard sx.isFinite, sy.isFinite else { return nil }
    return (sx, sy)
  }

  /// Converts a client-space pointer coordinate (including drags extending past
  /// the viewport edge) into image-pixel coordinates clamped to
  /// `[0, frameWidth] × [0, frameHeight]`.
  static func framePoint(
    clientX: Double, clientY: Double,
    viewportX: Double, viewportY: Double, viewportWidth: Double, viewportHeight: Double,
    panX: Double, panY: Double, zoom: Double,
    frameWidth: Double, frameHeight: Double,
    layoutWidth: Double? = nil, layoutHeight: Double? = nil
  ) -> (x: Double, y: Double)? {
    guard panX.isFinite, panY.isFinite, zoom.isFinite, zoom > 0,
      frameWidth.isFinite, frameHeight.isFinite, frameWidth > 0, frameHeight > 0,
      let lp = layoutPoint(
        clientX: clientX, clientY: clientY,
        viewportX: viewportX, viewportY: viewportY,
        viewportWidth: viewportWidth, viewportHeight: viewportHeight,
        layoutWidth: layoutWidth, layoutHeight: layoutHeight)
    else { return nil }
    let x = (lp.x - panX) / zoom
    let y = (lp.y - panY) / zoom
    guard x.isFinite, y.isFinite else { return nil }
    return (max(0, min(frameWidth, x)), max(0, min(frameHeight, y)))
  }

  /// Resolves which part of a crop box (`"nw"`, `"ne"`, `"sw"`, `"se"`,
  /// `"move"`, or `""`) lies under a client-space pointer, applying
  /// `screenReach` explicitly in screen pixels while evaluating box geometry in
  /// CSS layout pixels.
  static func cropPart(
    clientX: Double, clientY: Double,
    viewportX: Double, viewportY: Double, viewportWidth: Double, viewportHeight: Double,
    panX: Double, panY: Double, zoom: Double,
    cropX: Double, cropY: Double, cropWidth: Double, cropHeight: Double,
    layoutWidth: Double? = nil, layoutHeight: Double? = nil,
    screenReach: Double = 8.0
  ) -> String {
    guard cropWidth.isFinite, cropHeight.isFinite, cropWidth > 0, cropHeight > 0,
      cropX.isFinite, cropY.isFinite, panX.isFinite, panY.isFinite,
      zoom.isFinite, zoom > 0, screenReach.isFinite, screenReach >= 0,
      let scale = screenScale(
        viewportWidth: viewportWidth, viewportHeight: viewportHeight,
        layoutWidth: layoutWidth, layoutHeight: layoutHeight),
      let lp = layoutPoint(
        clientX: clientX, clientY: clientY,
        viewportX: viewportX, viewportY: viewportY,
        viewportWidth: viewportWidth, viewportHeight: viewportHeight,
        layoutWidth: layoutWidth, layoutHeight: layoutHeight)
    else { return "" }
    let left = panX + cropX * zoom
    let top = panY + cropY * zoom
    let right = left + cropWidth * zoom
    let bottom = top + cropHeight * zoom
    let nearLeft = abs((lp.x - left) * scale.x) <= screenReach
    let nearRight = abs((lp.x - right) * scale.x) <= screenReach
    let nearTop = abs((lp.y - top) * scale.y) <= screenReach
    let nearBottom = abs((lp.y - bottom) * scale.y) <= screenReach
    if nearTop && nearLeft { return "nw" }
    if nearTop && nearRight { return "ne" }
    if nearBottom && nearLeft { return "sw" }
    if nearBottom && nearRight { return "se" }
    if lp.x > left && lp.x < right && lp.y > top && lp.y < bottom { return "move" }
    return ""
  }

  /// Resolves the nearest polygon vertex within `screenReach` screen pixels of
  /// a client-space pointer, or `-1` when none is within reach.
  static func vertexAt(
    clientX: Double, clientY: Double,
    viewportX: Double, viewportY: Double, viewportWidth: Double, viewportHeight: Double,
    panX: Double, panY: Double, zoom: Double,
    frameWidth: Double, frameHeight: Double,
    vertices: [Int],
    layoutWidth: Double? = nil, layoutHeight: Double? = nil,
    screenReach: Double = 8.0
  ) -> Int {
    guard frameWidth.isFinite, frameHeight.isFinite, frameWidth > 0, frameHeight > 0,
      panX.isFinite, panY.isFinite, zoom.isFinite, zoom > 0,
      screenReach.isFinite, screenReach >= 0,
      let scale = screenScale(
        viewportWidth: viewportWidth, viewportHeight: viewportHeight,
        layoutWidth: layoutWidth, layoutHeight: layoutHeight),
      let lp = layoutPoint(
        clientX: clientX, clientY: clientY,
        viewportX: viewportX, viewportY: viewportY,
        viewportWidth: viewportWidth, viewportHeight: viewportHeight,
        layoutWidth: layoutWidth, layoutHeight: layoutHeight)
    else { return -1 }
    var found = -1
    var nearest = screenReach * screenReach
    var index = 0
    while index * 2 + 1 < vertices.count {
      let vx = panX + Double(vertices[index * 2]) / zoneExtent * frameWidth * zoom
      let vy = panY + Double(vertices[index * 2 + 1]) / zoneExtent * frameHeight * zoom
      let dx = (lp.x - vx) * scale.x
      let dy = (lp.y - vy) * scale.y
      let distance = dx * dx + dy * dy
      if distance <= nearest {
        nearest = distance
        found = index
      }
      index += 1
    }
    return found
  }

  /// Converts a two-finger touch pair from client coordinates into CSS layout
  /// centroid and separation distance.
  static func pinchGeometry(
    clientX0: Double, clientY0: Double, clientX1: Double, clientY1: Double,
    viewportX: Double, viewportY: Double, viewportWidth: Double, viewportHeight: Double,
    layoutWidth: Double? = nil, layoutHeight: Double? = nil
  ) -> (distance: Double, centerX: Double, centerY: Double)? {
    guard let p0 = layoutPoint(
      clientX: clientX0, clientY: clientY0,
      viewportX: viewportX, viewportY: viewportY,
      viewportWidth: viewportWidth, viewportHeight: viewportHeight,
      layoutWidth: layoutWidth, layoutHeight: layoutHeight),
      let p1 = layoutPoint(
        clientX: clientX1, clientY: clientY1,
        viewportX: viewportX, viewportY: viewportY,
        viewportWidth: viewportWidth, viewportHeight: viewportHeight,
        layoutWidth: layoutWidth, layoutHeight: layoutHeight)
    else { return nil }
    let dx = p1.x - p0.x
    let dy = p1.y - p0.y
    let distance = (dx * dx + dy * dy).squareRoot()
    guard distance.isFinite, distance > 0 else { return nil }
    let centerX = (p0.x + p1.x) / 2
    let centerY = (p0.y + p1.y) / 2
    guard centerX.isFinite, centerY.isFinite else { return nil }
    return (distance, centerX, centerY)
  }

  /// Normalizes a raw `<surface>` point `(x, y)` using its declared origin and
  /// extent `(ulx, uly, lrx, lry)` into canonical `0–1000` scan coordinates;
  /// returns `nil` on non-finite values or degenerate extents (`lrx <= ulx` or
  /// `lry <= uly`).
  static func normalizeSurfacePoint(
    x: Double, y: Double, ulx: Double, uly: Double, lrx: Double, lry: Double
  ) -> (x: Double, y: Double)? {
    guard x.isFinite, y.isFinite, ulx.isFinite, uly.isFinite, lrx.isFinite, lry.isFinite else {
      return nil
    }
    let spanX = lrx - ulx
    let spanY = lry - uly
    guard spanX.isFinite, spanY.isFinite, spanX > 0, spanY > 0 else { return nil }
    let nx = (x - ulx) / spanX * zoneExtent
    let ny = (y - uly) / spanY * zoneExtent
    guard nx.isFinite, ny.isFinite else { return nil }
    return (nx, ny)
  }
}

/// Pure, platform-independent interactivity predicate for ``FrameView``:
/// passive comparison slots, inert/aria-hidden containers, overlay-locked
/// viewers, and inactive canvases never claim a keyboard tab stop.
internal enum FrameInteractivity {
  // An inert ancestor can be temporary (e.g. a modal over the reader).
  static func permanentlyPassive(requested: Bool, comparison: Bool) -> Bool {
    requested || comparison
  }

  static func canTab(disabled: Bool, hidden: Bool, tabIndex: String?, visibility: String = "visible") -> Bool {
    guard !disabled, !hidden, stringEquals(visibility, "visible") else { return false }
    if let tabIndex, let index = parseInt(stringTrim(tabIndex)) { return index >= 0 }
    return true
  }

  static func isInteractive(
    passive: Bool,
    locked: Bool,
    active: Bool,
    inPassiveContainer: Bool
  ) -> Bool {
    !passive && !locked && active && !inPassiveContainer
  }

  /// Target `tabindex` attribute for `.frame-viewport`: `"0"` when interactive,
  /// or `nil` (omitted) when passive, locked, inactive, or in a passive container.
  static func viewportTabIndex(
    passive: Bool,
    locked: Bool,
    active: Bool,
    inPassiveContainer: Bool
  ) -> String? {
    isInteractive(
      passive: passive, locked: locked, active: active, inPassiveContainer: inPassiveContainer)
      ? "0" : nil
  }
}

#if SERVER
  import CSSBuilder
  import DesignTokens
  import DOMBuilder
  import Foundation
  import HTMLBuilder
  import WebComponents
  import WebTypes

  /// One image, on a surface it can be panned and zoomed on: the image
  /// service it names is read in tiles, a low-resolution copy first and the
  /// detail the zoom asks for over it.
  ///
  /// Drawn empty. Nothing is fetched until the image is shown
  /// (`FrameView.show(width:height:)`), and an image put away lets go of
  /// its tiles, so a viewer holding four hundred images reads one image at
  /// a time. ``ArtifactView`` takes images in its image slot and shows the
  /// one whose `data-service-id` is the image on screen.
  public struct FrameView: HTMLContent {
    /// The image service the image reads, as a manifest names it.
    let serviceID: String
    /// Whether it is the image shown before the viewer is hydrated.
    let active: Bool

    public init(serviceID: String, active: Bool = false) {
      self.serviceID = serviceID
      self.active = active
    }

    public func build() -> DOM.Node {
      div {
        div {
          // Shown while the image loads, hidden once it has.
          div {
            RotatingSpokedRingSectorView(ariaHidden: true)
          }
          .class("frame-spinner")
          .data("visible", "false")
        }
        .class("frame-viewport")
        .role("region")
        .ariaLabel("Frame image")
        .data("dragging", "false")
      }
      .class("frame-view")
      .data("service-id", serviceID)
      .data("active", active ? "true" : "false")
      .style {
        selector("&") {
          display(.flex)
          flexDirection(.column)
          flex(1)
          minWidth(0)
          minHeight(0)
          position(.relative)
          overflow(.hidden)
        }
        selector("&[data-aspect-ratio]") {
          display(.block)
          flex("none")
          backgroundColor(backgroundColorBase)
        }
        selector("&[data-position='left']") { marginInlineEnd(.auto) }
        selector("&[data-position='center']") { marginInline(.auto) }
        selector("&[data-position='right']") { marginInlineStart(.auto) }
        selector("&[data-aspect-ratio='16:9']") { paddingBottom(perc((9.0 / 16.0) * 100)) }
        selector("&[data-aspect-ratio='3:2']") { paddingBottom(perc((2.0 / 3.0) * 100)) }
        selector("&[data-aspect-ratio='4:3']") { paddingBottom(perc((3.0 / 4.0) * 100)) }
        selector("&[data-aspect-ratio='1:1']") { paddingBottom(perc(100)) }
        selector("&[data-aspect-ratio='3:4']") { paddingBottom(perc((4.0 / 3.0) * 100)) }
        selector("&[data-aspect-ratio='2:3']") { paddingBottom(perc((3.0 / 2.0) * 100)) }
        descendant(".frame-image") {
          display(.block)
          width(perc(100))
          height(perc(100))
        }
        descendant(".frame-image[data-has-aspect-ratio='true']") {
          position(.absolute)
          insetBlockStart(0)
          insetInlineStart(0)
        }
        descendant(".frame-image[data-object-fit='cover']") { objectFit(.cover) }
        descendant(".frame-image[data-object-fit='contain']") { objectFit(.contain) }
        descendant(".frame-image[data-object-fit='fill']") { objectFit(.fill) }
        descendant(".frame-image[data-object-fit='none']") { objectFit(.none) }
        descendant(".frame-image[data-object-fit='scale-down']") { objectFit(.scaleDown) }
        descendant(".frame-image[data-object-position='center']") { objectPosition(.center) }
        descendant(".frame-image[data-object-position='top']") { objectPosition(.top) }
        descendant(".frame-image[data-object-position='bottom']") { objectPosition(.bottom) }
        descendant(".frame-image[data-object-position='left']") { objectPosition(.left) }
        descendant(".frame-image[data-object-position='right']") { objectPosition(.right) }
        descendant(".frame-placeholder") {
          position(.absolute)
          insetBlockStart(0)
          insetInlineStart(0)
          width(perc(100))
          height(perc(100))
          display(.flex)
          alignItems(.center)
          justifyContent(.center)
          backgroundColor(backgroundColorBase)
          color(colorPlaceholder)
          fontSize(size20)
        }
        // Explicit flex(1) and a zero minimum height make flex size it to
        // the room it has, not to the image.
        descendant(".frame-viewport") {
          width(perc(100))
          flex(1)
          minHeight(0)
          overflow(.hidden)
          position(.relative)
          cursor(.grab)
          userSelect(.none)
          CSS.Property("touch-action", "none")
        }
        descendant(".frame-viewport[data-clickable='true']") { cursor(.pointer) }
        descendant(".frame-viewport[data-dragging='true']") { cursor(.grabbing) }
        // Unclipped dual-tone inset focus indicator inside `overflow: hidden`:
        // blue outer ring at -2px offset plus contrasting inverted
        // inner border at 2px inset so focus stays clear on both pale
        // manuscript margins and dark imagery with zero box-shadow.
        descendant(".frame-viewport:focus-visible") {
          outline(borderWidthThick, .solid, borderColorBlueFocus).important()
          outlineOffset(px(-2)).important()
        }
        descendant(".frame-viewport:focus-visible::after") {
          content("\"\"")
          position(.absolute)
          inset(px(2))
          border(borderWidthThick, .solid, colorInverted)
          boxSizing(.borderBox)
          pointerEvents(.none)
          zIndex(20)
        }
        descendant(".frame-spinner") {
          display(.none)
          position(.absolute)
          inset(0)
          zIndex(5)
          alignItems(.center)
          justifyContent(.center)
          backgroundColor(backgroundColorBase)
        }
        descendant(".frame-spinner[data-visible='true']") { display(.flex) }
        // The tile layer is the viewport's own size, user units its CSS
        // pixels, and clips what it draws: the tiles' group carries the
        // pan and zoom and is itself clipped to the image's rectangle
        // (`TileCompositor`), so nothing is drawn beside the image. It is
        // not composited (no `will-change`): WebKit left strips of the
        // image's edge at earlier positions on a composited SVG group as
        // the zoom changed, and a layer of that size is its own cost.
        descendant(".frame-tile-surface") {
          position(.absolute)
          inset(0)
          width(perc(100))
          height(perc(100))
          overflow(.hidden)
        }
        descendant(".frame-tile-compositor") {
          transformOrigin(px(0), px(0))
        }
        // Drawing a crop box: a crosshair, not a hand.
        descendant(".frame-viewport[data-cropping='true']") { cursor(.crosshair) }
        // A crop box over the image, and the region the markup names where
        // the caret or the pointer is: the house ring (two border widths, one
        // color), the image seen through it. The ring stands wholly outside
        // the box (user, 2026-10-31: Hamlet Q1's title page, the box of "for"
        // drawn on the f's foot): a zone tight to its ink keeps its ink clear,
        // the ring's inner edge on the zone's edge.
        selector("& .frame-crop", "& .frame-region") {
          position(.absolute)
          boxSizing(.borderBox)
          CSS.Property("outline", "calc(2 * \(borderWidthBase.value)) solid \(colorBlue.value)")
          pointerEvents(.none)
        }
        descendant(".frame-crop") { zIndex(5) }
        // An encoded zone on the image (copy evidence, note, signature, figure)
        // outlined in neutral borderColorBase when hovered on the image;
        // nothing is drawn at rest.
        descendant(".frame-element") {
          position(.absolute)
          zIndex(4)
          boxSizing(.borderBox)
          CSS.Property("outline", "calc(2 * \(borderWidthBase.value)) solid \(borderColorBase.value)")
          pointerEvents(.none)
        }
        // The edition's word the reader points at, on the scan (user,
        // 2026-10-14): a translucent band, the scan seen through it in
        // either scheme. Blue (user, 2026-10-29): yellow is Find's alone,
        // and a pointed word in yellow read as a match; the edition's word
        // wears the same blue at the same opacity.
        descendant(".frame-word") {
          position(.absolute)
          zIndex(zIndexStacking1)
          backgroundColor(colorBlue)
          opacity(opacityLow)
          pointerEvents(.none)
        }
        // The quote a reader is opened on (user, 2026-10-31), as its text
        // pane marks it: a band a line, its words and the gaps between
        // them, on the subtle violet ground, and its lemma's on the subtle
        // magenta one over it, multiplied into the scan so the print reads
        // whole through them; no line (blue is the pointed word's, yellow
        // Find's).
        selector("& .frame-quote", "& .frame-lemma", "& .frame-find-all", "& .frame-find-current") {
          position(.absolute)
          zIndex(zIndexStacking1)
          mixBlendMode(CSS.BlendMode.multiply)
          pointerEvents(.none)
        }
        descendant(".frame-quote") {
          backgroundColor(backgroundColorVioletSubtleFixed)
        }
        descendant(".frame-lemma") {
          zIndex(zIndexStacking2)
          backgroundColor(backgroundColorMagentaSubtleFixed)
        }
        // Find-in-page matches projected onto the scan: subtle yellow for all
        // matches on the page, solid yellow for the active match.
        descendant(".frame-find-all") {
          zIndex(zIndexStacking2)
          backgroundColor(backgroundColorYellowSubtleFixed)
        }
        descendant(".frame-find-current") {
          zIndex(zIndexStacking3)
          backgroundColor(backgroundColorYellowFixed)
        }
        // A selected form's bands ringed (user, 2026-11-03): a 2px line
        // round each, drawn on it, no tint of its own.
        descendant(".frame-lemma-selected") {
          position(.absolute)
          zIndex(zIndexStacking3)
          pointerEvents(.none)
          border(borderWidthThick, .solid, borderColorMagenta)
          borderRadius(borderRadiusMinimal)
          boxSizing(.borderBox)
        }
        descendant(".frame-lemma-selected[hidden]") { display(.none) }
        descendant(".frame-region") { zIndex(4) }
        // The 0–1000 space drawn over the image while a region is: lines
        // every 100, 50, 10, 5 and 1, each finer level fainter and drawn
        // only once its lines stand 4px apart on screen (its gradients set
        // as the image is scaled), each 100 named along the top and the left
        // edges. Above the dim, under the region's ring.
        selector("& .frame-grid", "& .frame-grid-lines") {
          position(.absolute)
          zIndex(zIndexStacking3)
          pointerEvents(.none)
        }
        // The pointer's place in the 0–1000 space, beside it.
        descendant(".frame-readout") {
          position(.absolute)
          zIndex(6)
          pointerEvents(.none)
        }
        selector("& .frame-grid-label", "& .frame-readout") {
          position(.absolute)
          paddingInline(spacing2)
          fontSize(fontSizeMedium16)
          lineHeight(lineHeightSmall22)
          color(colorSubtle)
          backgroundColor(backgroundColorBackdropLight)
          whiteSpace(.nowrap)
        }
        // Under twice its fit (`gridLabelsFrom`), the edges' names put away:
        // there they crowd the image, the pointer's place names a point
        // (user, 2026-10-28).
        selector("& .frame-grid[data-labels='off'] .frame-grid-label") { display(.none) }
        // Everything but the region dimmed, as an image editor marks a
        // selection: a backdrop over the viewport, the region (and its ring)
        // cut out of it.
        descendant(".frame-region-dim") {
          position(.absolute)
          inset(0)
          zIndex(zIndexStacking2)
          backgroundColor(backgroundColorBackdropDarkFixed)
          opacity(opacityMedium)
          pointerEvents(.none)
        }
        // A box's corners, each a handle a drag resizes it by (the box's
        // body moves it).
        descendant(".frame-crop-handle") {
          position(.absolute)
          width(spacing8)
          height(spacing8)
          boxSizing(.borderBox)
          backgroundColor(backgroundColorBase)
          border(borderWidthBase, .solid, colorBlue)
          transform(translate(perc(-50), perc(-50)))
        }
        descendant(".frame-crop-handle[data-corner='nw']") { left(px(0)); top(px(0)) }
        descendant(".frame-crop-handle[data-corner='ne']") { left(perc(100)); top(px(0)) }
        descendant(".frame-crop-handle[data-corner='sw']") { left(px(0)); top(perc(100)) }
        descendant(".frame-crop-handle[data-corner='se']") { left(perc(100)); top(perc(100)) }
        // A polygon zone's vertices, each a handle a drag moves by.
        descendant(".frame-vertex") {
          position(.absolute)
          zIndex(7)
          width(spacing8)
          height(spacing8)
          boxSizing(.borderBox)
          backgroundColor(backgroundColorBase)
          border(borderWidthBase, .solid, colorBlue)
          transform(translate(perc(-50), perc(-50)))
          pointerEvents(.none)
        }
        descendant(".frame-viewport[data-crop-hover='vertex']") { cursor(.move) }
        descendant(".frame-viewport[data-crop-hover='move']") { cursor(.move) }
        selector("& .frame-viewport[data-crop-hover='nw']", "& .frame-viewport[data-crop-hover='se']") {
          cursor(.nwseResize)
        }
        selector("& .frame-viewport[data-crop-hover='ne']", "& .frame-viewport[data-crop-hover='sw']") {
          cursor(.neswResize)
        }
        selector(
          "& .frame-crop[hidden]", "& .frame-element[hidden]", "& .frame-word[hidden]", "& .frame-quote[hidden]", "& .frame-lemma[hidden]",
          "& .frame-region[hidden]", "& .frame-region-dim[hidden]", "& .frame-grid[hidden]",
          "& .frame-readout[hidden]", "& .frame-vertex[hidden]"
        ) {
          display(.none)
        }
        selector("& .frame-find-all[hidden]", "& .frame-find-current[hidden]") {
          display(.none)
        }
        descendant(".frame-tile-image[data-loaded='false']") { opacity(0) }
        descendant(".frame-tile-image[data-loaded='true']") { opacity(1) }
      }
    }
  }
#endif

#if CLIENT
  import DOMBuilder
  import HTMLBuilder
  import WebAPIs
  import WebComponents
  import WebTypes

  /// One image, read: its tiles, its zoom and pan, the gestures that change
  /// them. Made by the viewer the first time the image is shown.
  final class FrameView: @unchecked Sendable {
    let root: DOM.Element
    let serviceID: String
    private let passive: Bool
    private var hiddenByHost = false
    private var viewport: DOM.Element?
    private var compositor: TileCompositor?
    private var accessibleLabel: String = "Frame image"

    /// The image's zoom and pan: the model every image zoomed where it
    /// stands shares (`ViewerZoom.Surface`), read and set here by the names
    /// this reader has always used. It never zooms out past its fit (user,
    /// 2026-11-01).
    private var surface = ViewerZoom.Surface()
    private var frameW: Int {
      get { Int(surface.frameWidth) }
      set { surface.frameWidth = Double(newValue) }
    }
    private var frameH: Int {
      get { Int(surface.frameHeight) }
      set { surface.frameHeight = Double(newValue) }
    }
    private var zoom: Double {
      get { surface.zoom }
      set { surface.zoom = newValue }
    }
    private var minZoom: Double {
      get { surface.minZoom }
      set { surface.minZoom = newValue }
    }
    /// Whether the image is at its fit, which it follows as the viewport
    /// changes size; any other zoom is clamped.
    private var atFit: Bool {
      get { surface.atFit }
      set { surface.atFit = newValue }
    }
    /// The most it zooms in: its actual size, or its fit where that is
    /// larger.
    private var maxZoom: Double { surface.maxZoom }
    private var panX: Double {
      get { surface.panX }
      set { surface.panX = newValue }
    }
    private var panY: Double {
      get { surface.panY }
      set { surface.panY = newValue }
    }
    private var viewportW: Double {
      get { surface.viewportWidth }
      set { surface.viewportWidth = newValue }
    }
    private var viewportH: Double {
      get { surface.viewportHeight }
      set { surface.viewportHeight = newValue }
    }
    /// The wheel and Safari's pinch on the viewport.
    private var zoomInput: ViewerZoom.Input?
    /// Told what the image shows whenever the reader moves it—a drag, a
    /// wheel, a double-click—never when it is moved to match the text
    /// (pane sync).
    var onRegion: ((ViewerZoom.Region) -> Void)?

    /// Told when the image is left with no image: every copy of what was
    /// sent failed to load, and its service's image now may not stand in
    /// (`TileCompositor.onNoImage`).
    var onNoImage: (() -> Void)? {
      didSet { compositor?.onNoImage = onNoImage }
    }

    /// Told when a live image service settles with nothing loaded (`true`),
    /// or recovers / starts loading again (`false`).
    var onLoadFailure: ((Bool) -> Void)? {
      didSet { compositor?.onLoadFailure = onLoadFailure }
    }

    /// Told after the viewport's ResizeObserver updates the surface transform.
    var onResize: (() -> Void)?

    private var lastImages: [String] = []
    private var lastLive = true

    /// What the image shows now, nil until it has a size.
    var region: ViewerZoom.Region? { surface.region }

    /// The reader's desired region (including preserved `desiredScale` and
    /// `desiredCenterX`/`desiredCenterY` across passive viewport clamps).
    var desiredRegion: ViewerZoom.Region? { surface.desiredRegion }

    /// Current explicit gesture revision on this frame's surface.
    var gestureRevision: Int { surface.gestureRevision }

    /// Captures the reader's desired region tagged with this frame's identity
    /// and current gesture revision.
    func captureRegion() -> ViewerZoom.CapturedRegion? {
      surface.captureRegion(frameID: root.id)
    }

    /// Pre-resize region captured before `ResizeObserver` / `syncViewport`
    /// clamps pan or zoom, so an Escape-exit `fullscreenchange` firing after
    /// `ResizeObserver` restores the reader's pre-exit focus cleanly unless a
    /// newer reader gesture superseded it.
    private var lastStableRegion: ViewerZoom.CapturedRegion?

    func takeStableRegion() -> ViewerZoom.CapturedRegion? {
      let kept = lastStableRegion
      lastStableRegion = nil
      guard let kept, kept.isValid(forFrameID: root.id, gestureRevision: surface.gestureRevision) else {
        return nil
      }
      return kept
    }

    func clearStableRegion() {
      lastStableRegion = nil
    }

    private func captureStableRegionBeforeResize() {
      guard lastStableRegion == nil, frameW > 0, frameH > 0, viewportW > 0, viewportH > 0,
        let captured = surface.captureRegion(frameID: root.id)
      else { return }
      lastStableRegion = captured
    }

    /// The image's size in its pixels, its fit (the viewport's pixels per
    /// image pixel at it) and its viewport's size: what a region of the
    /// image is in the text's terms (`ArtifactView`'s sync); nil before it
    /// has them.
    var sizing: (width: Double, height: Double, fit: Double, viewportWidth: Double, viewportHeight: Double)? {
      guard frameW > 0, frameH > 0, minZoom > 0, viewportW > 0 else { return nil }
      return (Double(frameW), Double(frameH), minZoom, viewportW, viewportH)
    }

    /// The image at `region`: its zoom over its fit, clamped, the point at
    /// its middle. Told to no one: it is the text's move, matched.
    func show(region: ViewerZoom.Region, keepSessionZoom: Bool = true) {
      guard frameW > 0, frameH > 0 else { return }
      lastStableRegion = nil
      surface.show(region: region)
      // Kept for the session as its own zoom is: a text zoomed out to its
      // fit leaves the image at its fit for the next page too, never at the
      // zoom it had before, which the next page's text then matched—fitted
      // to its width instead of whole (user, 2026-10-26).
      if keepSessionZoom { keepZoom() }
      updateTransform()
    }

    /// The image's zoom kept for the session (`ViewerZoom.frameKey`): "fit",
    /// or its desired zoom over its fit, which the next image shown lays at
    /// (`fitToViewport`) whatever its size or shape (user, 2026-10-30).
    /// Every zoom the reader makes keeps it—the image's own, the overlay's,
    /// and the text's matched onto it—so a turn never zooms back to a zoom
    /// the reader left.
    private func keepZoom() {
      sessionStorage.setItem(
        ViewerZoom.frameKey, surface.desiredScale.map { doubleToString($0) } ?? "fit")
    }

    private func tellRegion() {
      if let onRegion, let region { onRegion(region) }
    }

    private var dragStartX: Double = 0
    private var dragStartY: Double = 0
    private var dragPanX: Double = 0
    private var dragPanY: Double = 0
    private var pendingDragPan: (x: Double, y: Double)? = nil
    private var dragPanQueued = false
    /// The window's listeners while a drag is under way, and only then.
    private var mouseMoveListener: Int32 = -1
    private var mouseUpListener: Int32 = -1
    private var blurListener: Int32 = -1
    private var dragEditing = false
    private var dragMoved = false
    private var editCropSnapshot: RegionEditDragSnapshot? = nil
    private var pendingCrop1000: (x: Int, y: Int, width: Int, height: Int)? = nil
    private var isClickable = false
    private var resizeHandle: Int32 = -1
    private var viewportListeners: [(type: StaticString, id: Int32)] = []

    /// Whether a drag draws a crop box rather than pans (a host's call, on
    /// an attached image), the box in image pixels (width 0: none), the
    /// corner a drag started from, and its element over the image.
    private var cropping = false
    private var cropState = CropInteractionState()
    private var cropX: Double {
      get { cropState.box.x }
      set { cropState.box.x = newValue }
    }
    private var cropY: Double {
      get { cropState.box.y }
      set { cropState.box.y = newValue }
    }
    private var cropW: Double {
      get { cropState.box.width }
      set { cropState.box.width = newValue }
    }
    private var cropH: Double {
      get { cropState.box.height }
      set { cropState.box.height = newValue }
    }
    private var cropStartX: Double = 0
    private var cropStartY: Double = 0
    private var cropBox: DOM.Element?
    /// Told the committed 0–1000 crop box as it is drawn, moved or resized,
    /// and `nil` once it is cleared.
    var onCrop: ((ArtifactCropMode.Box?) -> Void)?

    /// The region the page's markup names where the caret or the pointer
    /// is, in the 0–1000 space (width 0: none), and its element over the
    /// image.
    private var regionX: Double = 0
    private var regionY: Double = 0
    private var regionW: Double = 0
    private var regionH: Double = 0
    private var regionBox: DOM.Element?
    private var regionDim: DOM.Element?
    private var grid: DOM.Element?
    /// The grid's lines (`drawGridLevels`), over the part of the image the
    /// viewport shows.
    private var gridLines: DOM.Element?
    private var readout: DOM.Element?
    /// Encoded element zone fragments hovered by the pointer, each
    /// `[minX, minY, maxX, maxY]` in the 0–1000 space; empty for none.
    private var elementBoxes: [[Double]] = []
    /// Neutral outline elements for hovered element fragments, created on demand.
    private var elementBands: [DOM.Element] = []
    /// The grid levels drawn, as last set ("" none), so a pan sets nothing.
    private var gridLevels = ""
    /// Whether the crop box is the region, edited where its markup is
    /// written (a bbox in an editor): its drags are told as
    /// `onRegionEdit`, live and once more when they end, never as `onCrop`.
    private var editing = false
    /// Told x y w h (0–1000, whole, inside the image) as an edited region
    /// is moved or resized, `true` once the drag ends.
    var onRegionEdit: ((Int, Int, Int, Int, Bool) -> Void)?
    /// The vertices of an edited polygon zone (x y x y …, 0–1000), each a
    /// handle over the image, and their elements.
    private var vertices: [Int] = []
    private var vertexHandles: [DOM.Element] = []
    /// Told the vertex, its x and y (0–1000, whole) as one is dragged,
    /// `true` once the drag ends.
    var onVertexEdit: ((Int, Int, Int, Bool) -> Void)?
    /// Told when an edit drag is aborted (canvas hidden, detached, or window
    /// blurred before mouseup) so live DOM mutations can be reverted.
    var onEditCancel: (() -> Void)?
    /// What a drag on the box does: draws a new one, moves it, or resizes
    /// it from the corner it holds still (`anchorX`, `anchorY`).
    private var cropDrag = CropInteractionState.DragKind.draw
    private var anchorX: Double = 0
    private var anchorY: Double = 0

    init(root: DOM.Element, passive: Bool = false) {
      self.root = root
      self.passive = FrameInteractivity.permanentlyPassive(
        requested: passive, comparison: root.closest(".artifact-compare-frame") != nil)
      serviceID = root.dataset["service-id"] ?? ""
      let vp = root.querySelector(".frame-viewport")
      viewport = vp
      if let vp, let spinner = root.querySelector(".frame-spinner") {
        compositor = TileCompositor(viewport: vp, spinner: spinner)
      }
      // Whenever the viewport resizes (a sidebar toggled, the window
      // resized, the panes sliding into the overlay and apart), the image
      // keeps what it shows: the same point at the viewport's middle and the
      // same zoom over its fit, found again (a pane made shorter fits the
      // whole image again, not its width alone), so it scales with its pane
      // at its fit or zoomed in alike (user, 2026-10-14: a zoomed image
      // held its size as the overlay's panes parted). An image put away
      // measures nothing, and some browsers call back on scroll with the
      // size unchanged.
      resizeHandle = vp?.observeResize { [self] w, h in
        guard w > 0, h > 0 else { return }
        guard w != viewportW || h != viewportH else { return }
        // Moving with the overlay, it is the overlay's to place.
        guard !blending else { return }
        captureStableRegionBeforeResize()
        surface.resize(
          viewportWidth: w, viewportHeight: h,
          fit: ViewerZoom.Surface.fit(
            frameWidth: surface.frameWidth, frameHeight: surface.frameHeight, viewportWidth: w, viewportHeight: h))
        guard frameW > 0, frameH > 0 else { return }
        updateTransform()
        onResize?()
      } ?? -1
      if !self.passive {
        setupGestures()
      }
      syncInteractivity()
    }

    /// An image drawn here rather than by the page: one the manifest has
    /// and the page drew none for.
    static func make(serviceID: String) -> DOM.Element {
      let canvas = document.createElement(.div)
      canvas.className = "frame-view"
      canvas.setAttribute(data("service-id"), serviceID)
      canvas.setAttribute(data("active"), "false")
      let viewport = document.createElement(.div)
      viewport.className = "frame-viewport"
      viewport.setAttribute("role", "region")
      viewport.setAttribute("aria-label", "Frame image")
      viewport.setAttribute(data("dragging"), "false")
      let spinner = document.createElement(.div)
      spinner.className = "frame-spinner"
      spinner.setAttribute(data("visible"), "false")
      spinner.appendChild(RotatingSpokedRingSectorFactory.createElement())
      viewport.appendChild(spinner)
      canvas.appendChild(viewport)
      return canvas
    }

    /// The image, fitted to the viewport: its low-resolution copy, then the
    /// detail the fit asks for; or the first of `images` that loads, a plain
    /// image shown whole in place of the service (the archived copy of what
    /// was sent)—the service where none loads only as
    /// `live` lets it, else no image (`onNoImage`).
    func show(width: Int, height: Int, images: [String] = [], live: Bool = true) {
      hiddenByHost = false
      lastStableRegion = nil
      frameW = width
      frameH = height
      if width > 0, height > 0, let pending = pendingCrop1000 {
        pendingCrop1000 = nil
        _ = cropState.setCommitted(
          normalizedX: pending.x, y: pending.y, width: pending.width, height: pending.height,
          frameWidth: Double(width), frameHeight: Double(height))
      }
      lastImages = images
      lastLive = live
      guard width > 0, height > 0 else {
        compositor?.clear()
        syncInteractivity()
        onNoImage?()
        return
      }
      if !live && images.isEmpty {
        compositor?.clear()
        syncInteractivity()
        onNoImage?()
        return
      }
      fitToViewport()
      compositor?.setCanvas(serviceID: serviceID, width: width, height: height, images: images, live: live)
      updateTransform()
      syncInteractivity()
    }

    /// Retries loading this canvas after clearing host cooldowns, preserving
    /// its current viewport region when already laid out.
    func retry() {
      guard frameW > 0, frameH > 0 else { return }
      guard lastLive || !lastImages.isEmpty else {
        compositor?.clear()
        onNoImage?()
        return
      }
      let preserved = viewportW > 0 && viewportH > 0 ? surface.desiredRegion : nil
      compositor?.resetHealth()
      fitToViewport()
      if let preserved {
        surface.show(region: preserved)
      }
      compositor?.setCanvas(serviceID: serviceID, width: frameW, height: frameH, images: lastImages, live: lastLive)
      updateTransform()
    }

    /// Put away: its tiles go, so only the image on screen holds images.
    /// The browser keeps what it fetched, and showing it again is quick.
    func hide() {
      hiddenByHost = true
      lastStableRegion = nil
      syncInteractivity()
      compositor?.clear()
      endDrag()
      clearRegion()
      clearElement()
      showWord([], scrollIntoView: false)
      showQuote([], lemma: [], selected: [])
      showFind([], current: [])
    }

    /// Laid again after a container transition (fullscreen, markup pane
    /// toggled), preserving a frame- and gesture-revision-valid capture and
    /// discarding stale captures when a newer reader gesture occurred.
    func refit(preserving captured: ViewerZoom.CapturedRegion? = nil) {
      guard frameW > 0, frameH > 0, let vp = viewport, let rect = vp.getBoundingClientRect() else { return }
      let width = rect.width > 0 ? rect.width : 900
      let height = rect.height > 0 ? rect.height : 500
      let validCaptured = captured.flatMap {
        $0.isValid(forFrameID: root.id, gestureRevision: surface.gestureRevision) ? $0 : nil
      }
      let kept = validCaptured ?? takeStableRegion()
      lastStableRegion = nil
      surface.refitPreservingCapture(
        kept, frameID: root.id,
        viewportWidth: width, viewportHeight: height,
        fit: ViewerZoom.Surface.fit(
          frameWidth: surface.frameWidth, frameHeight: surface.frameHeight, viewportWidth: width,
          viewportHeight: height),
        fallbackScale: parseDouble(sessionStorage.getItem(ViewerZoom.frameKey) ?? ""))
      updateTransform()
    }

    /// Synchronously updates the surface to the viewport's current layout
    /// dimensions while preserving the current zoom scale over fit and center.
    func syncViewport() {
      guard frameW > 0, frameH > 0, let vp = viewport else { return }
      let width = vp.clientWidth
      let height = vp.clientHeight
      guard width > 0, height > 0 else { return }
      guard abs(width - viewportW) > 0.5 || abs(height - viewportH) > 0.5 else { return }
      captureStableRegionBeforeResize()
      surface.resize(
        viewportWidth: width, viewportHeight: height,
        fit: ViewerZoom.Surface.fit(
          frameWidth: surface.frameWidth, frameHeight: surface.frameHeight, viewportWidth: width,
          viewportHeight: height))
      updateTransform()
    }

    /// Let go of everything outside the image.
    func detach() {
      lastStableRegion = nil
      endDrag()
      if resizeHandle >= 0 {
        viewport?.unobserveResize(resizeHandle)
        resizeHandle = -1
      }
      if let vp = viewport {
        for listener in viewportListeners where listener.id >= 0 {
          vp.removeEventListener(listener.type, listener.id)
        }
      }
      viewportListeners = []
      zoomInput?.unbind()
      zoomInput = nil
      onRegion = nil
      onNoImage = nil
      onLoadFailure = nil
      onResize = nil
      onCrop = nil
      onRegionEdit = nil
      onVertexEdit = nil
      onEditCancel = nil
      compositor?.onNoImage = nil
      compositor?.onLoadFailure = nil
      compositor?.detach()
      compositor = nil
    }

    /// What showing an image of `width` by `height` in this image's
    /// viewport asks for first (its first copies, at the viewport's fit),
    /// fetched ahead for the images beside the one on screen: the URLs it
    /// then asks for, so they come from the browser's cache. Its service's:
    /// only for an image that reads its service (`ArtifactView`'s
    /// `readsService`), never one changed at its source.
    func openingURLs(serviceID: String, width: Int, height: Int) -> [String] {
      TileCompositor.openingURLs(
        serviceID: serviceID, width: width, height: height, viewportW: viewportW, viewportH: viewportH)
    }

    /// How long a preload of `serviceID`'s images may wait: its host's
    /// timeout for whole images; nil for the browser's own.
    func preloadTimeout(serviceID: String) -> Double? {
      TileCompositor.preloadTimeout(serviceID: serviceID)
    }

    /// `callback`, once the image shows all its view needs.
    func whenSettled(_ callback: @escaping () -> Void) {
      compositor?.whenSettled(callback)
    }

    private func fitToViewport() {
      guard let vp = viewport, let rect = vp.getBoundingClientRect() else { return }
      let width = rect.width > 0 ? rect.width : 900
      let height = rect.height > 0 ? rect.height : 500
      // At its fit, unless the session zoomed the images (a turn and a
      // reload keep it): at the kept zoom over this image's own fit
      // (`keepZoom`), so an image of another size or shape shows as much
      // of its page as the last did (user, 2026-10-30).
      surface.lay(
        viewportWidth: width, viewportHeight: height,
        fit: ViewerZoom.Surface.fit(
          frameWidth: surface.frameWidth, frameHeight: surface.frameHeight, viewportWidth: width,
          viewportHeight: height),
        scale: parseDouble(sessionStorage.getItem(ViewerZoom.frameKey) ?? ""))
    }

    /// Whether the reader's overlay holds the scan still (user,
    /// 2026-10-14): while it is on, no wheel, drag, pinch, touch or key
    /// pans or zooms it.
    private var locked: Bool {
      stringEquals(root.closest(".artifact-view")?.getAttribute(data("overlay-active")) ?? "", "true")
    }

    private var inPassiveContainer: Bool {
      root.closest("[inert], [aria-hidden='true'], .artifact-compare-frame") != nil
    }

    private var isInteractive: Bool {
      FrameInteractivity.isInteractive(
        passive: passive,
        locked: locked,
        active: !hiddenByHost && stringEquals(root.dataset["active"] ?? "", "true"),
        inPassiveContainer: inPassiveContainer)
    }

    /// The `.frame-viewport` element when this frame is currently interactive
    /// and focusable, or `nil` when passive, locked, inactive, or hidden.
    var focusableViewport: DOM.Element? {
      syncInteractivity()
      guard isInteractive, let vp = viewport, vp.isConnected else { return nil }
      if let rect = vp.getBoundingClientRect(), rect.width == 0 && rect.height == 0 { return nil }
      return vp
    }

    /// Synchronizes `.frame-viewport` keyboard interactivity with passive,
    /// overlay-locked, active, and inert container state, transferring
    /// focus to the active viewer pane before removing focusability.
    func syncInteractivity() {
      guard let vp = viewport else { return }
      if let tabIndex = FrameInteractivity.viewportTabIndex(
        passive: passive,
        locked: locked,
        active: !hiddenByHost && stringEquals(root.dataset["active"] ?? "", "true"),
        inPassiveContainer: inPassiveContainer)
      {
        vp.setAttribute("tabindex", tabIndex)
      } else {
        endDrag()
        touchPinchStart = nil
        touchPanStart = nil
        zoomInput?.cancelPinch()
        transferFocusFromViewport(vp)
        vp.removeAttribute("tabindex")
      }
    }

    private func isElementFocusable(_ el: DOM.Element) -> Bool {
      guard el.isConnected else { return false }
      guard FrameInteractivity.canTab(
        disabled: el.hasAttribute("disabled"), hidden: el.closest("[hidden], [inert], [aria-hidden='true']") != nil,
        tabIndex: el.getAttribute("tabindex"),
        visibility: window.getComputedStyle(el).getPropertyValue("visibility")) else { return false }
      if let rect = el.getBoundingClientRect(), rect.width == 0 && rect.height == 0 { return false }
      return true
    }

    private func transferFocusFromViewport(_ vp: DOM.Element) {
      guard let active = document.activeElement, active.id == vp.id || vp.contains(active) else { return }
      guard let viewer = root.closest(".artifact-view") else {
        vp.blur()
        return
      }
      if let markup = viewer.querySelector(".artifact-markup"),
        markup.hasAttribute("tabindex"),
        isElementFocusable(markup)
      {
        markup.focus(DOM.FocusOptions(preventScroll: true))
        return
      }
      if let compare = viewer.querySelector(".artifact-compare-parse"),
        compare.hasAttribute("tabindex"),
        isElementFocusable(compare)
      {
        compare.focus(DOM.FocusOptions(preventScroll: true))
        return
      }
      if let fullscreen = viewer.querySelector(".artifact-fullscreen-button"),
        isElementFocusable(fullscreen)
      {
        fullscreen.focus(DOM.FocusOptions(preventScroll: true))
        return
      }
      vp.blur()
    }

    /// Smaller than the viewport: centered, no panning. Larger: no empty
    /// gap at any edge.
    private func clampPan() {
      surface.clampPan()
    }

    private func updateTransform() {
      compositor?.update(panX: panX, panY: panY, zoom: zoom, viewportW: viewportW, viewportH: viewportH)
      if cropW > 0 && cropH > 0 { drawCrop() }
      if regionW > 0 && regionH > 0 { drawRegion() }
      if !elementBoxes.isEmpty { drawElement() }
      if editing { drawVertices() }
      if !wordBoxes.isEmpty { drawWord() }
      if !quoteBoxes.isEmpty || !lemmaBoxes.isEmpty || !selectedBoxes.isEmpty { drawQuote() }
      if !findAllBoxes.isEmpty || !findCurrentBoxes.isEmpty { drawFind() }
    }

    // MARK: - A spot, a word

    /// What the image shows as a spot: the point of it at the viewport's
    /// middle (fractions of it) and its zoom (viewport pixels per image
    /// pixel); nil before it has a size.
    /// Whether the image rests at its fit, following the viewport.
    var isAtFit: Bool { atFit }
    /// Current pan offsets in viewport CSS pixels (read-only, zero DOM reads).
    var panPosition: (x: Double, y: Double) { (panX, panY) }
    /// Current zoom level in viewport CSS pixels per image pixel (zero DOM reads).
    var currentZoom: Double { zoom }
    /// Whether the reader is currently dragging this scan viewport.
    var isDragging: Bool { mouseMoveListener >= 0 }

    var spot: (centerX: Double, centerY: Double, zoom: Double)? {
      guard frameW > 0, frameH > 0, zoom > 0, viewportW > 0 else { return nil }
      return (
        (viewportW / 2 - panX) / (Double(frameW) * zoom), (viewportH / 2 - panY) / (Double(frameH) * zoom), zoom
      )
    }

    /// Where the image is shown (user, 2026-10-28: the overlay lays the
    /// edition on the image, never the image on the edition): its
    /// viewport's place in the window, its pan and zoom (the viewport's
    /// pixels per image pixel) and its own size in pixels; nil before it
    /// has one.
    var placement: (x: Double, y: Double, panX: Double, panY: Double, zoom: Double, width: Double, height: Double)? {
      guard frameW > 0, frameH > 0, zoom > 0, let box = viewport?.getBoundingClientRect(), box.width > 0 else {
        return nil
      }
      return (box.x, box.y, panX, panY, zoom, Double(frameW), Double(frameH))
    }

    /// The overlay's zoom, the image's (user, 2026-10-28): by `factor`
    /// about a point of the window, held to its fit and its actual size,
    /// the edition laid on it following. The overlay holds the image's own
    /// gestures (`locked`); this is the overlay's.
    func zoomInOverlay(by factor: Double, clientX: Double, clientY: Double, keepSessionZoom: Bool = true) {
      guard frameW > 0, frameH > 0, factor > 0, let vp = viewport, let box = vp.getBoundingClientRect() else { return }
      lastStableRegion = nil
      // The edition rides on it, and the edition goes no smaller than its
      // fit: the overlay's image stops at its own.
      let pt = ViewerZoom.localPoint(clientX: clientX, clientY: clientY, element: vp, box: box)
      surface.zoom(to: max(minZoom, zoom * factor), aboutX: pt.x, y: pt.y)
      // Kept as the image's own zoom is: the next image turned to in the
      // overlay lays at it, never back at the zoom the overlay was entered
      // at (user, 2026-10-30).
      if keepSessionZoom { keepZoom() }
      updateTransform()
    }

    /// The overlay's two-finger pinch: scales to `targetZoom` (clamped) while
    /// keeping the initial image point `(contentX, contentY)` beneath the
    /// moving centroid `(clientX, clientY)`.
    func pinchInOverlay(
      to targetZoom: Double, contentX: Double, contentY: Double, clientX: Double, clientY: Double,
      keepSessionZoom: Bool = true
    ) {
      guard frameW > 0, frameH > 0, targetZoom > 0, let vp = viewport, let box = vp.getBoundingClientRect() else { return }
      lastStableRegion = nil
      let pt = ViewerZoom.localPoint(clientX: clientX, clientY: clientY, element: vp, box: box)
      surface.pinch(
        to: max(minZoom, targetZoom), contentX: contentX, contentY: contentY,
        toX: pt.x, y: pt.y)
      if keepSessionZoom { keepZoom() }
      updateTransform()
    }

    /// The overlay's fit, the image's (its 0 key): back to its fit, about
    /// the viewport's middle, and the fit kept for the session (user,
    /// 2026-10-30)—where `refit` lays it at the session's kept zoom again.
    func fitInOverlay(keepSessionZoom: Bool = true) {
      guard frameW > 0, frameH > 0 else { return }
      lastStableRegion = nil
      surface.zoom(to: minZoom, aboutX: viewportW / 2, y: viewportH / 2)
      if keepSessionZoom { keepZoom() }
      updateTransform()
    }

    /// The overlay's pan, the image's, by `dx`, `dy` (the window's pixels).
    func panInOverlay(by dx: Double, _ dy: Double) {
      guard frameW > 0, frameH > 0 else { return }
      lastStableRegion = nil
      surface.pan(by: dx, dy)
      updateTransform()
    }

    /// Whether the overlay is moving the image (`blend`): its viewport's
    /// resizing leaves it be.
    private var blending = false

    /// The image on its way between its own view (`own`, a spot) and where
    /// the overlay lays it (user, 2026-10-14): at the scale and place that
    /// put the top edge of its text block (`zone`, its corners in the
    /// 0–1000 space) on the rendered text block's laid box (`target`: left,
    /// top, right, bottom in the window), `progress` (eased) of the way
    /// there; its own view at 0. As the panes slide, each frame: coming on,
    /// it zooms into the text's place as it fades out; going off, back into
    /// its pane as it fades in.
    func blend(own: (centerX: Double, centerY: Double, zoom: Double), zone: [Double], target: [Double], progress: Double) {
      guard zone.count == 8, target.count == 4, frameW > 0, frameH > 0,
        let box = viewport?.getBoundingClientRect(), box.width > 0, box.height > 0
      else { return }
      blending = true
      viewportW = box.width
      viewportH = box.height
      minZoom = min(viewportW / Double(frameW), viewportH / Double(frameH))
      let x0 = zone[0] / Self.zoneExtent * Double(frameW)
      let y0 = zone[1] / Self.zoneExtent * Double(frameH)
      let x1 = zone[2] / Self.zoneExtent * Double(frameW)
      let y1 = zone[3] / Self.zoneExtent * Double(frameH)
      let span = ((x1 - x0) * (x1 - x0) + (y1 - y0) * (y1 - y0)).squareRoot()
      guard span > 0 else { return }
      let laidZoom = (target[2] - target[0]) / span
      let laidX = target[0] - box.x - x0 * laidZoom
      let laidY = target[1] - box.y - y0 * laidZoom
      // Its own end as it will rest (`showSpot`): its zoom within its reach,
      // its pan held to its viewport. Unheld, the blend aimed past where the
      // image then stops, and it jumped there once the overlay was off
      // (user, 2026-10-26).
      let ownZoom = max(minZoom, min(maxZoom, own.zoom))
      let width = Double(frameW) * ownZoom, height = Double(frameH) * ownZoom
      var ownX = viewportW / 2 - own.centerX * width
      var ownY = viewportH / 2 - own.centerY * height
      ownX = width <= viewportW ? (viewportW - width) / 2 : min(0, max(viewportW - width, ownX))
      ownY = height <= viewportH ? (viewportH - height) / 2 : min(0, max(viewportH - height, ownY))
      let p = max(0, min(1, progress))
      zoom = ownZoom + (laidZoom - ownZoom) * p
      panX = ownX + (laidX - ownX) * p
      panY = ownY + (laidY - ownY) * p
      updateTransform()
    }

    /// The overlay's move done: the image its own again.
    func endBlend() {
      blending = false
    }

    /// The image at `centerX`, `centerY` (fractions of it) at the
    /// viewport's middle, at `zoom` (the viewport's pixels per image pixel),
    /// within its own zoom's reach: where the reader was looking in the
    /// overlay as it goes off (user, 2026-10-14). Told to no one: it is the
    /// text's spot, matched.
    func showSpot(centerX: Double, centerY: Double, zoom value: Double) {
      guard frameW > 0, frameH > 0, minZoom > 0 else { return }
      lastStableRegion = nil
      surface.setSpot(centerX: centerX, centerY: centerY, zoom: value)
      updateTransform()
    }

    /// The edition's word the reader points at, on the scan (user,
    /// 2026-10-14): each of its zones (`left`, `top`, `right`, `bottom` in
    /// the 0–1000 space; one a scan line, its zones' union: a word broken
    /// over lines has several, one the print spaces apart one, user,
    /// 2026-10-18) a translucent band over it, as
    /// the image is panned and zoomed; the image moved the least that
    /// brings them all into view where they are outside it. None clears
    /// them.
    func showWord(_ boxes: [[Double]], scrollIntoView: Bool = true, clips: [String?] = []) {
      wordClips = clips
      let boxes = boxes.filter { $0.count == 4 }
      guard !boxes.isEmpty, frameW > 0, frameH > 0 else {
        guard !wordBoxes.isEmpty else { return }
        wordBoxes = []
        drawWord()
        return
      }
      wordBoxes = imageBoxes(boxes)
      if scrollIntoView { revealBoxes(wordBoxes) } else { drawWord() }
    }

    private func imageBoxes(_ boxes: [[Double]]) -> [[Double]] {
      boxes.map { box in
        [
          box[0] / Self.zoneExtent * Double(frameW), box[1] / Self.zoneExtent * Double(frameH),
          box[2] / Self.zoneExtent * Double(frameW), box[3] / Self.zoneExtent * Double(frameH),
        ]
      }
    }

    private func revealBoxes(_ boxes: [[Double]]) {
      // Into view: each axis moved by the least that shows the word's
      // zones, their near edge first where they are larger than the view.
      guard var reach = boxes.first else { return }
      for box in boxes {
        reach = [min(reach[0], box[0]), min(reach[1], box[1]), max(reach[2], box[2]), max(reach[3], box[3])]
      }
      let left = panX + reach[0] * zoom
      let right = panX + reach[2] * zoom
      let top = panY + reach[1] * zoom
      let bottom = panY + reach[3] * zoom
      let boxW = right - left
      let boxH = bottom - top
      var targetPanX = panX
      var targetPanY = panY
      var moved = false
      if boxW >= viewportW {
        if left >= viewportW {
          targetPanX -= left
          moved = true
        } else if right <= 0 {
          targetPanX += viewportW - right
          moved = true
        }
      } else if left < 0 {
        targetPanX -= left
        moved = true
      } else if right > viewportW {
        targetPanX += viewportW - right
        moved = true
      }
      if boxH >= viewportH {
        if top >= viewportH {
          targetPanY -= top
          moved = true
        } else if bottom <= 0 {
          targetPanY += viewportH - bottom
          moved = true
        }
      } else if top < 0 {
        targetPanY -= top
        moved = true
      } else if bottom > viewportH {
        targetPanY += viewportH - bottom
        moved = true
      }
      if moved {
        lastStableRegion = nil
        surface.pan(toX: targetPanX, y: targetPanY)
        updateTransform()
      } else {
        drawWord()
      }
    }

    /// The word's zones in image pixels (each left, top, right, bottom);
    /// empty for none.
    private var wordBoxes: [[Double]] = []
    private var wordClips: [String?] = []
    /// One band a zone, made as they are first needed.
    private var wordBands: [DOM.Element] = []

    private func drawWord() {
      while wordBands.count < wordBoxes.count, let band = overlay("frame-word") { wordBands.append(band) }
      for (index, band) in wordBands.enumerated() {
        guard index < wordBoxes.count else {
          band.setAttribute(.hidden, "")
          continue
        }
        let box = wordBoxes[index]
        if index < wordClips.count, let clip = wordClips[index] {
          band.style.setProperty("clip-path", clip)
        } else {
          _ = band.style.removeProperty("clip-path")
        }
        place(band, x: box[0], y: box[1], width: box[2] - box[0], height: box[3] - box[1])
      }
    }

    /// The quote the reader is opened on, on the scan (user, 2026-10-31):
    /// each zone (`left`, `top`, `right`, `bottom` in the 0–1000 space) of
    /// its words tinted violet and of its lemma's magenta, as its text pane
    /// marks them (a pointed word's is blue, `showWord`), kept as the image
    /// is panned and zoomed, the image never moved for them. None clears
    /// them.
    /// `selected`: the bands of a form selected in a card's text pane,
    /// ringed over their tint (user, 2026-11-03).
    func showQuote(_ quote: [[Double]], lemma: [[Double]], selected: [[Double]] = []) {
      quoteBoxes = quote.filter { $0.count == 4 }
      lemmaBoxes = lemma.filter { $0.count == 4 }
      selectedBoxes = selected.filter { $0.count == 4 }
      drawQuote()
    }

    /// The quote's and its lemma's zones in the 0–1000 space; empty for none.
    private var quoteBoxes: [[Double]] = []
    private var lemmaBoxes: [[Double]] = []
    private var selectedBoxes: [[Double]] = []
    /// One tint a zone, made as they are first needed.
    private var quoteBands: [DOM.Element] = []
    private var lemmaBands: [DOM.Element] = []
    private var selectedBands: [DOM.Element] = []

    private func drawQuote() {
      while quoteBands.count < quoteBoxes.count, let band = overlay("frame-quote") { quoteBands.append(band) }
      while lemmaBands.count < lemmaBoxes.count, let band = overlay("frame-lemma") { lemmaBands.append(band) }
      while selectedBands.count < selectedBoxes.count, let band = overlay("frame-lemma-selected") {
        selectedBands.append(band)
      }
      placeTints(quoteBands, at: quoteBoxes)
      placeTints(lemmaBands, at: lemmaBoxes)
      placeTints(selectedBands, at: selectedBoxes)
    }

    /// Find-in-page match bands on the scan (0–1000 space): subtle yellow for
    /// all matches on the shown page, solid yellow for the active match.
    func showFind(_ all: [[Double]], current: [[Double]]) {
      findAllBoxes = all.filter { $0.count == 4 }
      findCurrentBoxes = current.filter { $0.count == 4 }
      drawFind()
    }

    private var findAllBoxes: [[Double]] = []
    private var findCurrentBoxes: [[Double]] = []
    private var findAllBands: [DOM.Element] = []
    private var findCurrentBands: [DOM.Element] = []

    private func drawFind() {
      while findAllBands.count < findAllBoxes.count, let band = overlay("frame-find-all") {
        findAllBands.append(band)
      }
      while findCurrentBands.count < findCurrentBoxes.count, let band = overlay("frame-find-current") {
        findCurrentBands.append(band)
      }
      placeTints(findAllBands, at: findAllBoxes)
      placeTints(findCurrentBands, at: findCurrentBoxes)
    }

    /// Tints laid over their zones, the ones past them hidden.
    private func placeTints(_ bands: [DOM.Element], at boxes: [[Double]]) {
      for (index, band) in bands.enumerated() {
        guard index < boxes.count, frameW > 0, frameH > 0 else {
          band.setAttribute(.hidden, "")
          continue
        }
        let box = boxes[index]
        let scaleX = Double(frameW) / Self.zoneExtent
        let scaleY = Double(frameH) / Self.zoneExtent
        place(
          band, x: box[0] * scaleX, y: box[1] * scaleY, width: (box[2] - box[0]) * scaleX,
          height: (box[3] - box[1]) * scaleY)
      }
    }

    private func viewportLayoutMetrics(rect: DOM.Rect) -> (width: Double, height: Double) {
      let width: Double
      if viewportW > 0 {
        width = viewportW
      } else if let offsetWidth = viewport?.offsetWidth, offsetWidth > 0 {
        width = offsetWidth
      } else {
        width = rect.width
      }
      let height: Double
      if viewportH > 0 {
        height = viewportH
      } else if let offsetHeight = viewport?.offsetHeight, offsetHeight > 0 {
        height = offsetHeight
      } else {
        height = rect.height
      }
      return (width, height)
    }

    /// A point of the viewport in the 0–1000 space over the image; nil off
    /// it, on non-finite inputs, or before the image has a positive size.
    func spacePoint(clientX: Double, clientY: Double) -> (x: Double, y: Double)? {
      guard frameW > 0, frameH > 0, let rect = viewport?.getBoundingClientRect() else { return nil }
      let layout = viewportLayoutMetrics(rect: rect)
      return FrameCoordinates.spacePoint(
        clientX: clientX, clientY: clientY,
        viewportX: rect.x, viewportY: rect.y, viewportWidth: rect.width, viewportHeight: rect.height,
        panX: panX, panY: panY, zoom: zoom,
        frameWidth: Double(frameW), frameHeight: Double(frameH),
        layoutWidth: layout.width, layoutHeight: layout.height)
    }

    /// The space a zone's corners are in, over the whole image.
    private static let zoneExtent = FrameCoordinates.zoneExtent

    // MARK: - Hovered element zone

    /// Drawing zones include the empty interior of ornamental frames.
    /// Outline their extent without tinting every word inside the frame.
    func showLinkedElement(
      _ zone: OverlayRegistration.ParsedElementZone, drawing: Bool, scrollIntoView: Bool
    ) {
      if drawing {
        showWord([], scrollIntoView: false)
        showElementBoxes(zone.boxes)
        if scrollIntoView { revealBoxes(imageBoxes(zone.boxes)) }
      } else {
        clearElement()
        let clips = zone.polygons.indices.map { OverlayRegistration.bandClip(zone.polygons[$0], box: zone.boxes[$0]) }
        showWord(zone.boxes, scrollIntoView: scrollIntoView, clips: clips)
      }
    }

    /// Encoded zone fragments on the image (each `[minX, minY, maxX, maxY]` in
    /// 0–1000 space) outlined independently in neutral `borderColorBase` while
    /// the pointer hovers the element on the image—never unioned across
    /// disjoint fragments.
    func showElementBoxes(_ boxes: [[Double]]) {
      let valid = boxes.filter { box in
        box.count == 4 && box[0].isFinite && box[1].isFinite && box[2].isFinite && box[3].isFinite
          && box[2] > box[0] && box[3] > box[1]
      }
      guard !valid.isEmpty else {
        clearElement()
        return
      }
      elementBoxes = valid
      drawElement()
    }

    /// Single-rectangle convenience overload forwarding to ``showElementBoxes(_:)``.
    func showElement(x: Double, y: Double, width: Double, height: Double) {
      guard x.isFinite, y.isFinite, width.isFinite, height.isFinite, width > 0, height > 0 else {
        clearElement()
        return
      }
      showElementBoxes([[x, y, x + width, y + height]])
    }

    func clearElement() {
      guard !elementBoxes.isEmpty else { return }
      elementBoxes = []
      drawElement()
    }

    func setClickable(_ clickable: Bool) {
      guard clickable != isClickable else { return }
      isClickable = clickable
      if clickable {
        viewport?.setAttribute(data("clickable"), "true")
      } else {
        viewport?.removeAttribute(data("clickable"))
      }
    }

    private func drawElement() {
      guard !elementBoxes.isEmpty, frameW > 0, frameH > 0 else {
        for band in elementBands { band.setAttribute(.hidden, "") }
        return
      }
      while elementBands.count < elementBoxes.count, let band = overlay("frame-element") {
        elementBands.append(band)
      }
      let scaleX = Double(frameW) / Self.zoneExtent
      let scaleY = Double(frameH) / Self.zoneExtent
      for (index, band) in elementBands.enumerated() {
        guard index < elementBoxes.count else {
          band.setAttribute(.hidden, "")
          continue
        }
        let box = elementBoxes[index]
        place(
          band,
          x: box[0] * scaleX, y: box[1] * scaleY,
          width: (box[2] - box[0]) * scaleX, height: (box[3] - box[1]) * scaleY)
      }
    }

    // MARK: - Region

    /// A region of the image (0–1000) drawn over it, as the image is
    /// panned and zoomed, until it is cleared.
    func showRegion(x: Int, y: Int, width: Int, height: Int) {
      stopEditing()
      regionX = Double(x)
      regionY = Double(y)
      regionW = Double(width)
      regionH = Double(height)
      drawRegion()
    }

    func clearRegion() {
      stopEditing()
      regionW = 0
      regionH = 0
      drawRegion()
    }

    /// A region edited on the image as well as in its markup: the crop
    /// box drawn over it, its corners and body dragged. An image taking a
    /// crop box for a call keeps it, and only shows the region.
    func editRegion(x: Int, y: Int, width: Int, height: Int, vertices: [Int] = []) {
      guard !cropping else {
        showRegion(x: x, y: y, width: width, height: height)
        return
      }
      // Mid-drag, the vertices are the drag's.
      if mouseMoveListener < 0 { self.vertices = vertices }
      regionX = Double(x)
      regionY = Double(y)
      regionW = Double(width)
      regionH = Double(height)
      editing = true
      // Mid-drag, the box is the drag's.
      if mouseMoveListener < 0, frameW > 0, frameH > 0 {
        cropX = regionX * Double(frameW) / 1000
        cropY = regionY * Double(frameH) / 1000
        cropW = regionW * Double(frameW) / 1000
        cropH = regionH * Double(frameH) / 1000
      }
      drawCrop()
      drawRegion()
      drawVertices()
    }

    private func stopEditing() {
      guard editing else { return }
      editing = false
      vertices = []
      drawVertices()
      if mouseMoveListener >= 0 { endDrag() }
      cropW = 0
      cropH = 0
      viewport?.removeAttribute(data("crop-hover"))
      drawCrop()
    }

    private func drawRegion() {
      guard regionW > 0, regionH > 0, frameW > 0, frameH > 0 else {
        regionBox?.setAttribute(.hidden, "")
        regionDim?.setAttribute(.hidden, "")
        grid?.setAttribute(.hidden, "")
        gridLines?.setAttribute(.hidden, "")
        readout?.setAttribute(.hidden, "")
        return
      }
      if case .none = grid { grid = gridElement() }
      if case .none = gridLines { gridLines = overlay("frame-grid-lines") }
      if let grid {
        place(grid, x: 0, y: 0, width: Double(frameW), height: Double(frameH))
        grid.setAttribute(data("labels"), zoom < minZoom * Self.gridLabelsFrom ? "off" : "on")
      }
      if let gridLines { drawGridLevels(gridLines) }
      if case .none = regionDim { regionDim = overlay("frame-region-dim") }
      if case .none = regionBox { regionBox = overlay("frame-region") }
      guard let box = regionBox else { return }
      let scaleX = Double(frameW) / 1000
      let scaleY = Double(frameH) / 1000
      let x = regionX * scaleX
      let y = regionY * scaleY
      let w = regionW * scaleX
      let h = regionH * scaleY
      place(box, x: x, y: y, width: w, height: h)
      // The backdrop with the region cut out, its ring (2px, wholly outside
      // the box) clear too.
      guard let dim = regionDim else { return }
      dim.removeAttribute(.hidden)
      let left = pixels(panX + x * zoom - 2)
      let top = pixels(panY + y * zoom - 2)
      let right = pixels(panX + (x + w) * zoom + 2)
      let bottom = pixels(panY + (y + h) * zoom + 2)
      dim.style.setProperty(
        "clip-path",
        stringJoin(
          [
            "polygon(evenodd, 0 0, 100% 0, 100% 100%, 0 100%, 0 0, ", left, " ", top, ", ", right, " ", top, ", ",
            right, " ", bottom, ", ", left, " ", bottom, ", ", left, " ", top, ")",
          ], separator: ""))
    }

    /// The 0–1000 grid, laid out once in its own percentages: placed over
    /// the image, it scales with it.
    private func gridElement() -> DOM.Element? {
      guard let grid = overlay("frame-grid") else { return nil }
      var value = 0
      while value <= 1000 {
        for axis in ["x", "y"] {
          // The 0 corner is named once, on the top edge.
          if value == 0, stringEquals(axis, "y") { continue }
          let label = document.createElement(.div)
          label.className = "frame-grid-label"
          label.setAttribute(data("axis"), axis)
          label.textContent = intToString(value)
          // Centered on its line, kept inside the image at the ends.
          let shift = value == 0 ? "0%" : value == 1000 ? "-100%" : "-50%"
          if stringEquals(axis, "x") {
            label.style.setProperty("left", percent(value))
            label.style.setProperty("top", "0")
            label.style.setProperty("transform", stringJoin(["translateX(", shift, ")"], separator: ""))
          } else {
            label.style.setProperty("top", percent(value))
            label.style.setProperty("left", "0")
            label.style.setProperty("transform", stringJoin(["translateY(", shift, ")"], separator: ""))
          }
          grid.appendChild(label)
        }
        value += 100
      }
      return grid
    }

    /// How many times its fit the image is zoomed before the grid's edges
    /// are named (`data-labels`).
    static let gridLabelsFrom = 2.0

    /// The grid's levels, those whose lines stand at least 4px apart as
    /// the image is shown: each a gradient a line wide, repeating at its
    /// spacing, one an axis, the finer the fainter, on a layer over the
    /// part of the image the viewport shows, each level's phase the pan's
    /// (user, 2026-10-28: drawn over the whole image at its zoom, tens of
    /// thousands of pixels, the browser left the lines out at some zooms).
    /// Named on the layer (`data-levels`, "100 50 10") for whoever reads it.
    private func drawGridLevels(_ lines: DOM.Element) {
      let shownW = Double(frameW) * zoom
      let shownH = Double(frameH) * zoom
      let left = max(0, panX)
      let top = max(0, panY)
      let right = min(viewportW, panX + shownW)
      let bottom = min(viewportH, panY + shownH)
      guard right > left, bottom > top else {
        lines.setAttribute(.hidden, "")
        return
      }
      lines.removeAttribute(.hidden)
      lines.style.setProperty("left", pixels(left))
      lines.style.setProperty("top", pixels(top))
      lines.style.setProperty("width", pixels(right - left))
      lines.style.setProperty("height", pixels(bottom - top))
      var layers: [String] = []
      var names: [String] = []
      for (units, strength) in [(100, "40%"), (50, "28%"), (10, "20%"), (5, "14%"), (1, "10%")] {
        let stepX = shownW * Double(units) / 1000
        let stepY = shownH * Double(units) / 1000
        guard stepX >= 4, stepY >= 4 else { break }
        let color = stringJoin(["color-mix(in srgb, var(--color-base) ", strength, ", transparent)"], separator: "")
        // Repeating at the level's exact pitch from where the image's own
        // lines fall on the layer, never a tile the browser rounds to a
        // pixel: tiles rounded level by level drifted the fine lines off
        // the coarse ones as the image was zoomed (user, 2026-10-27).
        for (direction, step, offset) in [("right", stepX, left - panX), ("bottom", stepY, top - panY)] {
          let phase = offset - (offset / step).rounded(.down) * step
          layers.append(
            stringJoin(
              [
                "repeating-linear-gradient(to ", direction, ", ", color, " ", pixels(-phase), " ", pixels(1 - phase),
                ", transparent ", pixels(1 - phase), " ", pixels(step - phase), ")",
              ], separator: ""))
        }
        names.append(intToString(units))
      }
      let levels = stringJoin(names, separator: " ")
      let key = stringJoin(layers, separator: ", ")
      guard !stringEquals(key, gridLevels) else { return }
      gridLevels = key
      lines.setAttribute(data("levels"), levels)
      lines.style.setProperty("background-image", key)
    }

    /// The pointer's place in the 0–1000 space beside it, while a region
    /// is drawn and the pointer is on the image.
    private func showReadout(clientX: Double, clientY: Double) {
      guard regionW > 0, regionH > 0, frameW > 0, frameH > 0, zoom > 0, zoom.isFinite,
        let rect = viewport?.getBoundingClientRect()
      else {
        readout?.setAttribute(.hidden, "")
        return
      }
      let layout = viewportLayoutMetrics(rect: rect)
      guard let space = FrameCoordinates.spacePoint(
        clientX: clientX, clientY: clientY,
        viewportX: rect.x, viewportY: rect.y, viewportWidth: rect.width, viewportHeight: rect.height,
        panX: panX, panY: panY, zoom: zoom,
        frameWidth: Double(frameW), frameHeight: Double(frameH),
        layoutWidth: layout.width, layoutHeight: layout.height),
        let lp = FrameCoordinates.layoutPoint(
          clientX: clientX, clientY: clientY,
          viewportX: rect.x, viewportY: rect.y, viewportWidth: rect.width, viewportHeight: rect.height,
          layoutWidth: layout.width, layoutHeight: layout.height)
      else {
        readout?.setAttribute(.hidden, "")
        return
      }
      if case .none = readout { readout = overlay("frame-readout") }
      guard let readout else { return }
      readout.textContent = stringJoin(
        [
          intToString(Int(space.x.rounded())), ", ",
          intToString(Int(space.y.rounded())),
        ], separator: "")
      readout.removeAttribute(.hidden)
      readout.style.setProperty("left", pixels(lp.x + 12))
      readout.style.setProperty("top", pixels(lp.y + 12))
    }

    private func percent(_ value: Int) -> String {
      stringJoin([doubleToString(Double(value) / 10), "%"], separator: "")
    }

    private func pixels(_ value: Double) -> String {
      stringJoin([doubleToString(value), "px"], separator: "")
    }

    /// A box over the image, hidden until it is placed.
    private func overlay(_ className: String) -> DOM.Element? {
      guard let vp = viewport else { return nil }
      let box = document.createElement(.div)
      box.className = className
      box.setAttribute("aria-hidden", "true")
      box.setAttribute(.hidden, "")
      vp.appendChild(box)
      return box
    }

    /// A box shown over a stretch of the image (in image pixels), as the
    /// image is panned and zoomed.
    private func place(_ box: DOM.Element, x: Double, y: Double, width: Double, height: Double) {
      box.removeAttribute(.hidden)
      box.style.setProperty("left", pixels(panX + x * zoom))
      box.style.setProperty("top", pixels(panY + y * zoom))
      box.style.setProperty("width", pixels(width * zoom))
      box.style.setProperty("height", pixels(height * zoom))
    }

    // MARK: - Crop box

    /// A drag draws a crop box (and the box can be moved and resized with
    /// the keys), or pans, as it always did.
    func setCropping(_ on: Bool) {
      if on { stopEditing() }
      cropping = on
      viewport?.setAttribute(data("cropping"), on ? "true" : "false")
      if on {
        viewport?.setAttribute("aria-label", "Crop box: drag on the frame, or Enter, then the arrow keys")
      } else {
        viewport?.setAttribute("aria-label", accessibleLabel)
      }
      drawCrop()
    }

    /// Populates a committed crop box in the 0–1000 space without firing `onCrop`
    /// so restored crops render through the single interactive `cropBox`.
    func setCrop(x: Int, y: Int, width: Int, height: Int) {
      guard x >= 0, x <= 999, y >= 0, y <= 999,
        width >= 1, width <= 1000 - x, height >= 1, height <= 1000 - y
      else { return }
      stopEditing()
      if cropState.isDragging { endDrag() }
      guard frameW > 0, frameH > 0 else {
        pendingCrop1000 = (x, y, width, height)
        return
      }
      pendingCrop1000 = nil
      if cropState.setCommitted(
        normalizedX: x, y: y, width: width, height: height,
        frameWidth: Double(frameW), frameHeight: Double(frameH))
      {
        drawCrop()
      }
    }

    /// The box taken away, and said so unless `notify` is `false`.
    func clearCrop(notify: Bool = true) {
      let wasCropDragging = cropState.isDragging
      let hadPending = pendingCrop1000 != nil
      pendingCrop1000 = nil
      let had = cropState.clear() || hadPending
      if wasCropDragging { endDrag() }
      drawCrop()
      if notify && had { onCrop?(nil) }
    }

    /// The box in the 0–1000 space, rounded, kept inside it.
    private var cropBox1000: (x: Int, y: Int, w: Int, h: Int) {
      guard frameW > 0, frameH > 0, cropX.isFinite, cropY.isFinite, cropW.isFinite, cropH.isFinite else {
        return (0, 0, 0, 0)
      }
      let x = max(0, min(999, Int((cropX / Double(frameW) * 1000).rounded())))
      let y = max(0, min(999, Int((cropY / Double(frameH) * 1000).rounded())))
      let w = max(1, min(1000 - x, Int((cropW / Double(frameW) * 1000).rounded())))
      let h = max(1, min(1000 - y, Int((cropH / Double(frameH) * 1000).rounded())))
      return (x, y, w, h)
    }

    private func reportCrop() {
      guard cropW > 0, cropH > 0 else { return }
      let box = cropBox1000
      guard let committed = ArtifactCropMode.Box(x: box.x, y: box.y, w: box.w, h: box.h) else { return }
      cropState.markCommitted()
      onCrop?(committed)
    }

    private func drawCrop() {
      guard cropW > 0, cropH > 0, frameW > 0 else {
        cropBox?.setAttribute(.hidden, "")
        return
      }
      // The box's element, made the first time a box is drawn, its corners
      // handles.
      if case .none = cropBox {
        cropBox = overlay("frame-crop")
        for corner in ["nw", "ne", "sw", "se"] {
          let handle = document.createElement(.div)
          handle.className = "frame-crop-handle"
          handle.setAttribute(data("corner"), corner)
          cropBox?.appendChild(handle)
        }
      }
      guard let box = cropBox else { return }
      place(box, x: cropX, y: cropY, width: cropW, height: cropH)
    }

    /// The vertices' handles over the image, one a vertex, placed as the
    /// image is panned and zoomed; the spare ones hidden.
    private func drawVertices() {
      guard editing, frameW > 0, frameH > 0 else {
        for handle in vertexHandles { handle.setAttribute(.hidden, "") }
        return
      }
      let count = vertices.count / 2
      while vertexHandles.count < count {
        guard let handle = overlay("frame-vertex") else { break }
        vertexHandles.append(handle)
      }
      for (index, handle) in vertexHandles.enumerated() {
        guard index < count else {
          handle.setAttribute(.hidden, "")
          continue
        }
        handle.removeAttribute(.hidden)
        handle.style.setProperty("left", pixels(panX + Double(vertices[index * 2]) / 1000 * Double(frameW) * zoom))
        handle.style.setProperty("top", pixels(panY + Double(vertices[index * 2 + 1]) / 1000 * Double(frameH) * zoom))
      }
    }

    /// The vertex a point of the viewport is on (within a handle's reach),
    /// or -1.
    private func vertexAt(clientX: Double, clientY: Double) -> Int {
      guard editing, frameW > 0, frameH > 0, let rect = viewport?.getBoundingClientRect() else { return -1 }
      let layout = viewportLayoutMetrics(rect: rect)
      return FrameCoordinates.vertexAt(
        clientX: clientX, clientY: clientY,
        viewportX: rect.x, viewportY: rect.y, viewportWidth: rect.width, viewportHeight: rect.height,
        panX: panX, panY: panY, zoom: zoom,
        frameWidth: Double(frameW), frameHeight: Double(frameH),
        vertices: vertices,
        layoutWidth: layout.width, layoutHeight: layout.height,
        screenReach: 8.0)
    }

    /// A drag on a vertex's handle: the vertex follows the pointer, kept
    /// inside the image, rejecting collapsed or degenerate polygons before
    /// updating live state or emitting edits.
    private func beginVertex(_ index: Int) {
      guard index >= 0, index * 2 + 1 < vertices.count else { return }
      endDrag()
      let startVertices = vertices
      let startRegion = (regionX, regionY, regionW, regionH)
      let startCrop = (cropX, cropY, cropW, cropH)
      dragEditing = true
      dragMoved = false
      viewport?.setAttribute(data("dragging"), "true")
      mouseMoveListener = window.addEventListener(.mousemove) { [self] e in
        guard index >= 0, index * 2 + 1 < vertices.count else { return }
        let point = framePoint(clientX: e.clientX, clientY: e.clientY)
        let prevX = vertices[index * 2]
        let prevY = vertices[index * 2 + 1]
        guard moveVertex(index, toX: point.x, y: point.y) else { return }
        guard index * 2 + 1 < vertices.count else { return }
        if vertices[index * 2] != prevX || vertices[index * 2 + 1] != prevY {
          dragMoved = true
        }
        if dragMoved {
          onVertexEdit?(index, vertices[index * 2], vertices[index * 2 + 1], false)
        }
      }
      mouseUpListener = window.addEventListener(.mouseup) { [self] _ in
        let moved = dragMoved
        let valid = MarkupRegion.isValidPolygon(vertices)
        dragEditing = false
        endDrag()
        guard moved, index >= 0, index * 2 + 1 < vertices.count else { return }
        guard valid else {
          vertices = startVertices
          regionX = startRegion.0; regionY = startRegion.1; regionW = startRegion.2; regionH = startRegion.3
          cropX = startCrop.0; cropY = startCrop.1; cropW = startCrop.2; cropH = startCrop.3
          drawCrop(); drawRegion(); drawVertices()
          onEditCancel?()
          return
        }
        onVertexEdit?(index, vertices[index * 2], vertices[index * 2 + 1], true)
      }
      blurListener = window.addEventListener("blur") { [self] _ in
        vertices = startVertices
        regionX = startRegion.0; regionY = startRegion.1; regionW = startRegion.2; regionH = startRegion.3
        cropX = startCrop.0; cropY = startCrop.1; cropW = startCrop.2; cropH = startCrop.3
        endDrag()
        drawCrop(); drawRegion(); drawVertices()
      }
    }

    /// Vertex `index` at a point of the image (pixels), whole in the
    /// 0–1000 space; validates candidate polygon geometry before mutating
    /// live state. Returns `false` when the move would collapse or
    /// invalidate the polygon.
    @discardableResult
    private func moveVertex(_ index: Int, toX px: Double, y py: Double) -> Bool {
      guard index >= 0, index * 2 + 1 < vertices.count, frameW > 0, frameH > 0, px.isFinite, py.isFinite else {
        return false
      }
      var candidate = vertices
      candidate[index * 2] = max(0, min(1000, Int((px / Double(frameW) * 1000).rounded())))
      candidate[index * 2 + 1] = max(0, min(1000, Int((py / Double(frameH) * 1000).rounded())))
      guard MarkupRegion.isValidPolygon(candidate), let box = MarkupRegion.box(around: candidate) else {
        return false
      }
      vertices = candidate
      regionX = Double(box.x)
      regionY = Double(box.y)
      regionW = Double(box.width)
      regionH = Double(box.height)
      cropX = regionX * Double(frameW) / 1000
      cropY = regionY * Double(frameH) / 1000
      cropW = regionW * Double(frameW) / 1000
      cropH = regionH * Double(frameH) / 1000
      drawCrop()
      drawRegion()
      drawVertices()
      return true
    }

    /// A point of the viewport in image pixels, kept on the image.
    private func framePoint(clientX: Double, clientY: Double) -> (x: Double, y: Double) {
      guard zoom > 0, zoom.isFinite, frameW > 0, frameH > 0,
        let rect = viewport?.getBoundingClientRect()
      else { return (0, 0) }
      let layout = viewportLayoutMetrics(rect: rect)
      return FrameCoordinates.framePoint(
        clientX: clientX, clientY: clientY,
        viewportX: rect.x, viewportY: rect.y, viewportWidth: rect.width, viewportHeight: rect.height,
        panX: panX, panY: panY, zoom: zoom,
        frameWidth: Double(frameW), frameHeight: Double(frameH),
        layoutWidth: layout.width, layoutHeight: layout.height) ?? (0, 0)
    }

    /// Where a point of the viewport stands on the box: on a corner's
    /// handle (within a handle's reach of it), inside, or off it.
    private func cropPart(clientX: Double, clientY: Double) -> String {
      guard cropW > 0, cropH > 0, let rect = viewport?.getBoundingClientRect() else { return "" }
      let layout = viewportLayoutMetrics(rect: rect)
      return FrameCoordinates.cropPart(
        clientX: clientX, clientY: clientY,
        viewportX: rect.x, viewportY: rect.y, viewportWidth: rect.width, viewportHeight: rect.height,
        panX: panX, panY: panY, zoom: zoom,
        cropX: cropX, cropY: cropY, cropWidth: cropW, cropHeight: cropH,
        layoutWidth: layout.width, layoutHeight: layout.height,
        screenReach: 8.0)
    }

    /// A drag on the box: a handle resizes it, its body moves it, and
    /// anywhere else draws a new one.
    private func beginCrop(clientX: Double, clientY: Double, part: String) {
      endDrag()
      let start = framePoint(clientX: clientX, clientY: clientY)
      let dragKind: CropInteractionState.DragKind
      let ax: Double
      let ay: Double
      if stringEquals(part, "move") {
        dragKind = .move
        ax = cropX
        ay = cropY
      } else if !stringIsEmpty(part) {
        dragKind = .resize
        // The corner across from the one held stays put.
        ax = stringEndsWith(part, "w") ? cropX + cropW : cropX
        ay = stringStartsWith(part, "n") ? cropY + cropH : cropY
      } else {
        dragKind = .draw
        ax = start.x
        ay = start.y
      }
      cropStartX = start.x
      cropStartY = start.y
      cropDrag = dragKind
      anchorX = ax
      anchorY = ay
      if editing {
        editCropSnapshot = RegionEditDragSnapshot(
          crop: cropState.box,
          region: CropInteractionState.Rect(x: regionX, y: regionY, width: regionW, height: regionH))
        if case .draw = dragKind {
          cropX = start.x
          cropY = start.y
          cropW = 0
          cropH = 0
        }
      } else {
        editCropSnapshot = nil
        cropState.beginDrag(kind: dragKind, startX: start.x, startY: start.y, anchorX: ax, anchorY: ay)
      }
      dragEditing = editing
      dragMoved = false
      let startBox = cropBox1000
      viewport?.setAttribute(data("dragging"), "true")
      mouseMoveListener = window.addEventListener(.mousemove) { [self] e in
        let point = framePoint(clientX: e.clientX, clientY: e.clientY)
        if editing {
          switch cropDrag {
          case .move:
            cropX = max(0, min(Double(frameW) - cropW, anchorX + point.x - cropStartX))
            cropY = max(0, min(Double(frameH) - cropH, anchorY + point.y - cropStartY))
          case .resize, .draw:
            cropX = min(anchorX, point.x)
            cropY = min(anchorY, point.y)
            cropW = abs(point.x - anchorX)
            cropH = abs(point.y - anchorY)
          }
          let nextBox = cropBox1000
          if nextBox.x != startBox.x || nextBox.y != startBox.y || nextBox.w != startBox.w || nextBox.h != startBox.h {
            dragMoved = true
          }
        } else {
          cropState.updateDrag(
            pointX: point.x, pointY: point.y, frameWidth: Double(frameW), frameHeight: Double(frameH))
        }
        drawCrop()
        if editing && dragMoved { reportRegion(done: false) }
      }
      mouseUpListener = window.addEventListener(.mouseup) { [self] _ in
        if editing {
          let moved = dragMoved
          editCropSnapshot = nil
          dragEditing = false
          endDrag()
          if moved {
            reportRegion(done: true)
          } else if frameW > 0, frameH > 0 {
            cropX = regionX * Double(frameW) / 1000
            cropY = regionY * Double(frameH) / 1000
            cropW = regionW * Double(frameW) / 1000
            cropH = regionH * Double(frameH) / 1000
            drawCrop()
          }
        } else {
          let scale: (x: Double, y: Double)
          if let rect = viewport?.getBoundingClientRect() {
            let layout = viewportLayoutMetrics(rect: rect)
            scale = FrameCoordinates.screenScale(
              viewportWidth: rect.width, viewportHeight: rect.height,
              layoutWidth: layout.width, layoutHeight: layout.height) ?? (1, 1)
          } else {
            scale = (1, 1)
          }
          let result = cropState.finishDrag(zoom: zoom, screenScaleX: scale.x, screenScaleY: scale.y)
          endDrag()
          switch result {
          case .clear(let emitClear):
            drawCrop()
            if emitClear { onCrop?(nil) }
          case .commit:
            drawCrop()
            reportCrop()
          }
        }
      }
      blurListener = window.addEventListener("blur") { [self] _ in
        endDrag()
      }
    }

    /// The edited region as the box now stands (whole, inside the image, at
    /// least 1 by 1), drawn and told.
    private func reportRegion(done: Bool) {
      let box = cropBox1000
      regionX = Double(box.x)
      regionY = Double(box.y)
      regionW = Double(box.w)
      regionH = Double(box.h)
      drawRegion()
      onRegionEdit?(box.x, box.y, box.w, box.h, done)
    }

    /// The keys, on the focused image while it takes a box: Enter draws
    /// one in the middle when there is none; the arrows move it 10 in the
    /// 0–1000 space (with Shift, they resize it); Delete or Backspace
    /// clears it; Escape too.
    private func cropKey(_ key: String, shift: Bool) -> Bool {
      guard cropping, frameW > 0, frameH > 0 else { return false }
      let stepX = Double(frameW) / 100
      let stepY = Double(frameH) / 100
      if stringEquals(key, "Enter") {
        guard cropW <= 0 else { return false }
        cropX = Double(frameW) / 4
        cropY = Double(frameH) / 4
        cropW = Double(frameW) / 2
        cropH = Double(frameH) / 2
      } else if stringEquals(key, "Delete") || stringEquals(key, "Backspace") || stringEquals(key, "Escape") {
        guard cropW > 0 || cropState.hasCommittedCrop else { return false }
        clearCrop()
        return true
      } else if cropW > 0, stringStartsWith(key, "Arrow") {
        let dx = stringEquals(key, "ArrowLeft") ? -stepX : stringEquals(key, "ArrowRight") ? stepX : 0
        let dy = stringEquals(key, "ArrowUp") ? -stepY : stringEquals(key, "ArrowDown") ? stepY : 0
        if shift {
          cropState.resizeByKey(
            dx: dx, dy: dy, minStepX: stepX, minStepY: stepY,
            frameWidth: Double(frameW), frameHeight: Double(frameH))
        } else {
          if dx != 0 { cropX = max(0, min(Double(frameW) - cropW, cropX + dx)) }
          if dy != 0 { cropY = max(0, min(Double(frameH) - cropH, cropY + dy)) }
        }
      } else {
        return false
      }
      drawCrop()
      reportCrop()
      return true
    }

    private func viewportLayoutDelta(deltaClientX: Double, deltaClientY: Double) -> (dx: Double, dy: Double) {
      guard let rect = viewport?.getBoundingClientRect() else { return (deltaClientX, deltaClientY) }
      let layout = viewportLayoutMetrics(rect: rect)
      return FrameCoordinates.layoutDelta(
        deltaClientX: deltaClientX, deltaClientY: deltaClientY,
        viewportWidth: rect.width, viewportHeight: rect.height,
        layoutWidth: layout.width, layoutHeight: layout.height) ?? (deltaClientX, deltaClientY)
    }

    private func flushDragPan() {
      guard let pt = pendingDragPan else { return }
      pendingDragPan = nil
      lastStableRegion = nil
      let delta = viewportLayoutDelta(deltaClientX: pt.x - dragStartX, deltaClientY: pt.y - dragStartY)
      surface.pan(toX: dragPanX + delta.dx, y: dragPanY + delta.dy)
      updateTransform()
      tellRegion()
    }

    private func endDrag() {
      pendingDragPan = nil
      if mouseMoveListener >= 0 { window.removeEventListener(.mousemove, mouseMoveListener) }
      if mouseUpListener >= 0 { window.removeEventListener(.mouseup, mouseUpListener) }
      if blurListener >= 0 { window.removeEventListener("blur", blurListener) }
      mouseMoveListener = -1
      mouseUpListener = -1
      blurListener = -1
      let abortedEdit = dragEditing
      let savedEditSnapshot = editCropSnapshot
      editCropSnapshot = nil
      dragEditing = false
      dragMoved = false
      viewport?.setAttribute(data("dragging"), "false")
      if abortedEdit {
        if let snapshot = savedEditSnapshot {
          cropX = snapshot.crop.x
          cropY = snapshot.crop.y
          cropW = snapshot.crop.width
          cropH = snapshot.crop.height
          regionX = snapshot.region.x
          regionY = snapshot.region.y
          regionW = snapshot.region.width
          regionH = snapshot.region.height
          drawCrop()
          drawRegion()
          if editing { drawVertices() }
        }
        onEditCancel?()
      }
      if cropState.isDragging {
        switch cropState.abortDrag() {
        case .none:
          break
        case .restored:
          drawCrop()
        case .cleared(let emitClear):
          drawCrop()
          if emitClear { onCrop?(nil) }
        }
      }
    }

    /// A single-finger touch pan in progress on the viewport.
    private var touchPanStart: (x: Double, y: Double, panX: Double, panY: Double)?
    /// A two-finger pinch zoom in progress on the viewport.
    private var touchPinchStart: ViewerZoom.TouchPinch?

    /// Single-finger pan and two-finger pinch-zoom on the scan viewport.
    private func handleTouchStart(_ event: Event) {
      if !isInteractive {
        touchPinchStart = nil
        touchPanStart = nil
        return
      }
      if event.touchCount == 2 {
        let x0 = event.touchClientX(0), y0 = event.touchClientY(0)
        let x1 = event.touchClientX(1), y1 = event.touchClientY(1)
        if let box = viewport?.getBoundingClientRect(), zoom > 0 {
          let layout = viewportLayoutMetrics(rect: box)
          if let geom = FrameCoordinates.pinchGeometry(
            clientX0: x0, clientY0: y0, clientX1: x1, clientY1: y1,
            viewportX: box.x, viewportY: box.y, viewportWidth: box.width, viewportHeight: box.height,
            layoutWidth: layout.width, layoutHeight: layout.height)
          {
            event.preventDefault()
            touchPanStart = nil
            touchPinchStart = ViewerZoom.TouchPinch(
              distance: geom.distance, zoom: zoom,
              contentX: (geom.centerX - panX) / zoom, contentY: (geom.centerY - panY) / zoom,
              centerX: geom.centerX, centerY: geom.centerY)
          } else {
            touchPinchStart = nil
          }
        } else {
          touchPinchStart = nil
        }
      } else if event.touchCount == 1 {
        touchPinchStart = nil
        touchPanStart = (event.touchClientX(0), event.touchClientY(0), panX, panY)
      } else {
        touchPinchStart = nil
        touchPanStart = nil
      }
    }

    private func handleTouchMove(_ event: Event) {
      if !isInteractive {
        touchPinchStart = nil
        touchPanStart = nil
        return
      }
      guard let vp = viewport else { return }
      if event.touchCount == 2 {
        guard frameW > 0, frameH > 0, let box = vp.getBoundingClientRect() else { return }
        let x0 = event.touchClientX(0), y0 = event.touchClientY(0)
        let x1 = event.touchClientX(1), y1 = event.touchClientY(1)
        let layout = viewportLayoutMetrics(rect: box)
        guard let geom = FrameCoordinates.pinchGeometry(
          clientX0: x0, clientY0: y0, clientX1: x1, clientY1: y1,
          viewportX: box.x, viewportY: box.y, viewportWidth: box.width, viewportHeight: box.height,
          layoutWidth: layout.width, layoutHeight: layout.height)
        else { return }
        event.preventDefault()
        guard let start = touchPinchStart else {
          if zoom > 0 {
            touchPinchStart = ViewerZoom.TouchPinch(
              distance: geom.distance, zoom: zoom,
              contentX: (geom.centerX - panX) / zoom, contentY: (geom.centerY - panY) / zoom,
              centerX: geom.centerX, centerY: geom.centerY)
          }
          touchPanStart = nil
          return
        }
        guard let targetZoom = start.zoom(forDistance: geom.distance) else { return }
        pinch(
          to: targetZoom, contentX: start.contentX, contentY: start.contentY,
          toX: geom.centerX, y: geom.centerY)
        return
      }
      if event.touchCount == 1, let start = touchPanStart {
        event.preventDefault()
        lastStableRegion = nil
        let delta = viewportLayoutDelta(
          deltaClientX: event.touchClientX(0) - start.x,
          deltaClientY: event.touchClientY(0) - start.y)
        surface.pan(toX: start.panX + delta.dx, y: start.panY + delta.dy)
        updateTransform()
        tellRegion()
      }
    }

    private func handleTouchEnd(_ event: Event) {
      guard isInteractive else {
        touchPinchStart = nil
        touchPanStart = nil
        return
      }
      if event.touchCount != 2 { touchPinchStart = nil }
      if event.touchCount == 1 {
        touchPanStart = (event.touchClientX(0), event.touchClientY(0), panX, panY)
      } else if event.touchCount == 0 {
        touchPanStart = nil
        if atFit {
          panX = (viewportW - Double(frameW) * zoom) / 2
          updateTransform()
        }
      }
    }

    private func setupGestures() {
      guard let vp = viewport else { return }
      viewportListeners.append(
        ("touchstart", vp.addEventListener("touchstart", { [self] event in handleTouchStart(event) }, capture: false, passive: false)))
      viewportListeners.append(
        ("touchmove", vp.addEventListener("touchmove", { [self] event in handleTouchMove(event) }, capture: false, passive: false)))
      viewportListeners.append(
        ("touchend", vp.addEventListener("touchend", { [self] event in handleTouchEnd(event) }, capture: false, passive: true)))
      viewportListeners.append(
        ("touchcancel", vp.addEventListener("touchcancel", { [self] event in handleTouchEnd(event) }, capture: false, passive: true)))

      viewportListeners.append(("mousedown", vp.addEventListener(.mousedown) { [self] e in
        guard e.button == 0, isInteractive else { return }
        e.preventDefault()
        endDrag()
        if !editing { vp.focus(DOM.FocusOptions(preventScroll: true)) }
        if cropping, frameW > 0, frameH > 0 {
          // Focused above without a scroll; a second focus scrolled the
          // boxes around the viewport.
          beginCrop(clientX: e.clientX, clientY: e.clientY, part: cropPart(clientX: e.clientX, clientY: e.clientY))
          return
        }
        // An edited region's box takes a drag on itself; anywhere else
        // pans, and the focus stays in the editor.
        if editing, frameW > 0, frameH > 0 {
          let vertex = vertexAt(clientX: e.clientX, clientY: e.clientY)
          if vertex >= 0 {
            beginVertex(vertex)
            return
          }
          let part = cropPart(clientX: e.clientX, clientY: e.clientY)
          if !stringIsEmpty(part) {
            beginCrop(clientX: e.clientX, clientY: e.clientY, part: part)
            return
          }
        }
        readout?.setAttribute(.hidden, "")
        dragStartX = e.clientX
        dragStartY = e.clientY
        dragPanX = panX
        dragPanY = panY
        pendingDragPan = nil
        vp.setAttribute(data("dragging"), "true")
        mouseMoveListener = window.addEventListener(.mousemove) { [self] e in
          self.pendingDragPan = (e.clientX, e.clientY)
          if self.dragPanQueued { return }
          self.dragPanQueued = true
          _ = window.requestAnimationFrame { [self] in
            self.dragPanQueued = false
            self.flushDragPan()
          }
        }
        mouseUpListener = window.addEventListener(.mouseup) { [self] _ in
          self.flushDragPan()
          endDrag()
          if atFit {
            panX = (viewportW - Double(frameW) * zoom) / 2
            updateTransform()
          }
        }
        blurListener = window.addEventListener("blur") { [self] _ in
          endDrag()
        }
      }))

      // The pointer over a box's corner or body says what a drag would do.
      viewportListeners.append(("mousemove", vp.addEventListener(.mousemove) { [self] e in
        guard mouseMoveListener < 0 else { return }
        showReadout(clientX: e.clientX, clientY: e.clientY)
        guard cropping || editing else { return }
        let part = vertexAt(clientX: e.clientX, clientY: e.clientY) >= 0
          ? "vertex" : cropPart(clientX: e.clientX, clientY: e.clientY)
        if stringIsEmpty(part) {
          vp.removeAttribute(data("crop-hover"))
        } else {
          vp.setAttribute(data("crop-hover"), part)
        }
      }))

      viewportListeners.append(("mouseleave", vp.addEventListener(.mouseleave) { [self] _ in readout?.setAttribute(.hidden, "") }))

      // The wheel, and Safari's trackpad pinch (WebKit's gesture events, not
      // the ctrl+wheel other browsers send, which the wheel zooms by): the
      // model every image zoomed where it stands shares.
      zoomInput = ViewerZoom.Input(
        on: vp, takes: { [self] in isInteractive }, current: { [self] in zoom },
        zoomTo: { [self] value, x, y in
          guard frameW > 0, frameH > 0, isInteractive else { return }
          zoom(to: value, aboutX: x, y: y)
        })

      // Focused, the keys move it as the text's do (user, 2026-10-12): the
      // arrows pan by a wheel's travel, + and − zoom by a wheel's step about
      // the middle, 0 fits it again; a crop box's keys come first.
      // `tabindex` is managed centrally by `syncInteractivity()`.
      if !vp.hasAttribute("role") { vp.setAttribute("role", "region") }
      if let existing = vp.getAttribute("aria-label"), !stringIsEmpty(existing) {
        accessibleLabel = existing
      } else {
        vp.setAttribute("aria-label", accessibleLabel)
      }
      viewportListeners.append(("keydown", vp.addEventListener(.keydown) { [self] e in
        if !isInteractive || e.metaKey || e.ctrlKey || e.altKey { return }
        if cropKey(e.key, shift: e.shiftKey) {
          e.preventDefault()
          e.stopPropagation()
          return
        }
        guard frameW > 0, frameH > 0, isInteractive else { return }
        guard let command = ViewerZoom.command(forKey: e.key) else { return }
        switch command {
        case .zoomIn, .zoomOut:
          zoom(to: zoom * command.factor, aboutX: viewportW / 2, y: viewportH / 2)
        case .actualSize:
          zoom(to: ViewerZoom.actualSize, aboutX: viewportW / 2, y: viewportH / 2)
        case .pan(let x, let y):
          lastStableRegion = nil
          surface.pan(by: x, y)
          updateTransform()
          tellRegion()
        }
        e.preventDefault()
        e.stopPropagation()
      }))
    }

    /// Updates the viewport's accessible name to reflect the shown canvas label.
    func setAccessibleLabel(_ label: String) {
      let trimmed = stringTrim(label)
      let name = stringIsEmpty(trimmed) ? "Frame image" : stringJoin(["Frame ", trimmed], separator: "")
      accessibleLabel = name
      if !cropping {
        viewport?.setAttribute("aria-label", name)
      }
    }

    /// `value`, clamped to the fit and the actual size, about a point of
    /// the viewport, kept for the session.
    private func zoom(to value: Double, aboutX cx: Double, y cy: Double) {
      // Held still by the overlay.
      guard !locked, value.isFinite, value > 0 else { return }
      lastStableRegion = nil
      surface.zoom(to: value, aboutX: cx, y: cy)
      keepZoom()
      updateTransform()
      tellRegion()
    }

    /// Two-finger pinch zoom keeping `(contentX, contentY)` beneath the moving
    /// viewport centroid `(cx, cy)`.
    private func pinch(
      to value: Double, contentX: Double, contentY: Double, toX cx: Double, y cy: Double
    ) {
      guard !locked, value.isFinite, value > 0 else { return }
      lastStableRegion = nil
      surface.pinch(to: value, contentX: contentX, contentY: contentY, toX: cx, y: cy)
      keepZoom()
      updateTransform()
      tellRegion()
    }
  }
#endif
