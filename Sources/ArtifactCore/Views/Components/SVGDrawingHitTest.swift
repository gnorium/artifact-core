import EmbeddedSwiftUtilities

#if CLIENT
  import DOMBuilder
  import WebAPIs
  import WebTypes
#else
  import Foundation
#endif

/// Pure, WASI-safe SVG-local painted-shape hit testing.
///
/// Transforms normalized figure-zone points `(u, v) ∈ [0, 1]²` through an SVG's
/// `viewBox`, `preserveAspectRatio`, nested `<use>`/`<symbol>` viewports, and
/// cumulative 2D element transforms, then evaluates geometry fill (`nonzero` /
/// `evenodd`) and stroke containment in each shape's local coordinate system so
/// transparent holes are preserved even when the transcript drawing is scrolled
/// offscreen, clipped, or covered.
internal enum SVGDrawingHitTest {
  private static let maxUseDepth = 8
  private static let maxCurveDepth = 8
  private static let edgeEpsilon = 1e-6

  // MARK: - Cross-platform trig wrappers (unambiguous on Embedded WASM & server)

  @inline(__always)
  private static func svgSin(_ x: Double) -> Double {
    #if CLIENT
      return WebAPIs.sin(x)
    #else
      return Foundation.sin(x)
    #endif
  }

  @inline(__always)
  private static func svgCos(_ x: Double) -> Double {
    #if CLIENT
      return WebAPIs.cos(x)
    #else
      return Foundation.cos(x)
    #endif
  }

  @inline(__always)
  private static func svgTan(_ x: Double) -> Double {
    #if CLIENT
      return WebAPIs.tan(x)
    #else
      return Foundation.tan(x)
    #endif
  }

  @inline(__always)
  private static func svgAtan2(_ y: Double, _ x: Double) -> Double {
    #if CLIENT
      return WebAPIs.atan2(y, x)
    #else
      return Foundation.atan2(y, x)
    #endif
  }

  @inline(__always)
  private static func degreesToRadians(_ degrees: Double) -> Double {
    guard degrees.isFinite else { return Double.nan }
    let radPerDeg = Double.pi / 180.0
    if Swift.abs(degrees) <= 1e15 {
      let reduced = degrees - (degrees / 360.0).rounded(.towardZero) * 360.0
      return reduced * radPerDeg
    }
    return degrees * radPerDeg
  }

  // MARK: - 2D Affine Transform Matrix `[a c e; b d f; 0 0 1]`

  struct Matrix2D: Sendable, Equatable {
    let a: Double
    let b: Double
    let c: Double
    let d: Double
    let e: Double
    let f: Double

    static let identity = Matrix2D(a: 1, b: 0, c: 0, d: 1, e: 0, f: 0)

    func apply(x: Double, y: Double) -> (x: Double, y: Double) {
      (a * x + c * y + e, b * x + d * y + f)
    }

    func multiplied(by other: Matrix2D) -> Matrix2D {
      Matrix2D(
        a: a * other.a + c * other.b,
        b: b * other.a + d * other.b,
        c: a * other.c + c * other.d,
        d: b * other.c + d * other.d,
        e: a * other.e + c * other.f + e,
        f: b * other.e + d * other.f + f
      )
    }

    func inverted() -> Matrix2D? {
      let det = a * d - b * c
      guard det.isFinite, Swift.abs(det) > 1e-12 else { return nil }
      let inv = 1.0 / det
      let ia = d * inv
      let ib = -b * inv
      let ic = -c * inv
      let id = a * inv
      let ie = (c * f - d * e) * inv
      let iF = (b * e - a * f) * inv
      guard ia.isFinite, ib.isFinite, ic.isFinite, id.isFinite, ie.isFinite, iF.isFinite else {
        return nil
      }
      return Matrix2D(a: ia, b: ib, c: ic, d: id, e: ie, f: iF)
    }

    static func translate(_ tx: Double, _ ty: Double) -> Matrix2D {
      Matrix2D(a: 1, b: 0, c: 0, d: 1, e: tx, f: ty)
    }

    static func scale(_ sx: Double, _ sy: Double) -> Matrix2D {
      Matrix2D(a: sx, b: 0, c: 0, d: sy, e: 0, f: 0)
    }

    static func rotate(degrees: Double, cx: Double = 0, cy: Double = 0) -> Matrix2D {
      let rad = degreesToRadians(degrees)
      let cs = svgCos(rad)
      let sn = svgSin(rad)
      let r = Matrix2D(a: cs, b: sn, c: -sn, d: cs, e: 0, f: 0)
      if cx != 0 || cy != 0 {
        return translate(cx, cy).multiplied(by: r).multiplied(by: translate(-cx, -cy))
      }
      return r
    }

    static func skewX(degrees: Double) -> Matrix2D {
      Matrix2D(a: 1, b: 0, c: svgTan(degreesToRadians(degrees)), d: 1, e: 0, f: 0)
    }

    static func skewY(degrees: Double) -> Matrix2D {
      Matrix2D(a: 1, b: svgTan(degreesToRadians(degrees)), c: 0, d: 1, e: 0, f: 0)
    }

    /// Parses an SVG `transform` attribute (or CSS `matrix(...)` value).
    static func parse(_ raw: String) -> Matrix2D {
      let bytes = Array(raw.utf8)
      let count = bytes.count
      var i = 0
      var result = Matrix2D.identity

      while i < count {
        while i < count && (isSpace(bytes[i]) || bytes[i] == 44) { i += 1 }
        if i >= count { break }

        let nameStart = i
        while i < count && isAlpha(bytes[i]) { i += 1 }
        guard i > nameStart else {
          i += 1
          continue
        }
        let name = String(decoding: bytes[nameStart..<i], as: UTF8.self)
        while i < count && isSpace(bytes[i]) { i += 1 }
        guard i < count, bytes[i] == 40 else { break }  // '('
        i += 1
        let argsStart = i
        while i < count && bytes[i] != 41 { i += 1 }  // ')'
        guard i < count else { break }
        let args = parseNumberList(bytes, from: argsStart, to: i)
        i += 1

        let next: Matrix2D?
        if stringEquals(name, "matrix"), args.count == 6 {
          next = Matrix2D(a: args[0], b: args[1], c: args[2], d: args[3], e: args[4], f: args[5])
        } else if stringEquals(name, "translate"), args.count == 1 || args.count == 2 {
          next = Matrix2D.translate(args[0], args.count == 2 ? args[1] : 0)
        } else if stringEquals(name, "scale"), args.count == 1 || args.count == 2 {
          next = Matrix2D.scale(args[0], args.count == 2 ? args[1] : args[0])
        } else if stringEquals(name, "rotate"), args.count == 1 || args.count == 3 {
          next = Matrix2D.rotate(
            degrees: args[0],
            cx: args.count == 3 ? args[1] : 0,
            cy: args.count == 3 ? args[2] : 0
          )
        } else if stringEquals(name, "skewX"), args.count == 1 {
          next = Matrix2D.skewX(degrees: args[0])
        } else if stringEquals(name, "skewY"), args.count == 1 {
          next = Matrix2D.skewY(degrees: args[0])
        } else {
          next = nil
        }
        if let next {
          result = result.multiplied(by: next)
        }
      }
      return result
    }
  }

  // MARK: - ViewBox & PreserveAspectRatio

  struct ViewBox: Sendable, Equatable {
    let minX: Double
    let minY: Double
    let width: Double
    let height: Double

    static func parse(_ raw: String) -> ViewBox? {
      let bytes = Array(raw.utf8)
      let nums = parseNumberList(bytes, from: 0, to: bytes.count)
      guard nums.count == 4, nums[2] > 0, nums[3] > 0,
        nums[0].isFinite, nums[1].isFinite, nums[2].isFinite, nums[3].isFinite
      else { return nil }
      return ViewBox(minX: nums[0], minY: nums[1], width: nums[2], height: nums[3])
    }
  }

  struct PreserveAspectRatio: Sendable, Equatable {
    enum Align: Sendable, Equatable {
      case none
      case xMinYMin, xMidYMin, xMaxYMin
      case xMinYMid, xMidYMid, xMaxYMid
      case xMinYMax, xMidYMax, xMaxYMax
    }

    let align: Align
    let slice: Bool

    static let `default` = PreserveAspectRatio(align: .xMidYMid, slice: false)
    static let none = PreserveAspectRatio(align: .none, slice: false)

    static func parse(_ raw: String) -> PreserveAspectRatio {
      let trimmed = stringTrim(raw)
      guard !stringIsEmpty(trimmed) else { return .default }
      let parts = splitASCIIWhitespace(trimmed)
      var align: Align = .xMidYMid
      var slice = false
      for part in parts {
        if stringEquals(part, "defer") { continue }
        if stringEquals(part, "none") { align = .none }
        else if stringEquals(part, "xMinYMin") { align = .xMinYMin }
        else if stringEquals(part, "xMidYMin") { align = .xMidYMin }
        else if stringEquals(part, "xMaxYMin") { align = .xMaxYMin }
        else if stringEquals(part, "xMinYMid") { align = .xMinYMid }
        else if stringEquals(part, "xMidYMid") { align = .xMidYMid }
        else if stringEquals(part, "xMaxYMid") { align = .xMaxYMid }
        else if stringEquals(part, "xMinYMax") { align = .xMinYMax }
        else if stringEquals(part, "xMidYMax") { align = .xMidYMax }
        else if stringEquals(part, "xMaxYMax") { align = .xMaxYMax }
        else if stringEquals(part, "slice") { slice = true }
        else if stringEquals(part, "meet") { slice = false }
      }
      return PreserveAspectRatio(align: align, slice: slice)
    }

    /// Maps a normalized point `(u, v) ∈ [0, 1]²` within a viewport of size
    /// `(viewportWidth, viewportHeight)` into `viewBox` user coordinates.
    func mapNormalized(
      u: Double, v: Double, viewBox: ViewBox, viewportWidth: Double, viewportHeight: Double
    ) -> (x: Double, y: Double) {
      guard align != .none, viewportWidth > 0, viewportHeight > 0,
        viewportWidth.isFinite, viewportHeight.isFinite
      else {
        return (viewBox.minX + u * viewBox.width, viewBox.minY + v * viewBox.height)
      }
      let sx = viewportWidth / viewBox.width
      let sy = viewportHeight / viewBox.height
      let scale = slice ? Swift.max(sx, sy) : Swift.min(sx, sy)
      guard scale > 0, scale.isFinite else {
        return (viewBox.minX + u * viewBox.width, viewBox.minY + v * viewBox.height)
      }
      let drawnW = viewBox.width * scale
      let drawnH = viewBox.height * scale
      let tx: Double
      let ty: Double
      switch align {
      case .none:
        tx = 0; ty = 0
      case .xMinYMin:
        tx = 0; ty = 0
      case .xMidYMin:
        tx = (viewportWidth - drawnW) / 2; ty = 0
      case .xMaxYMin:
        tx = viewportWidth - drawnW; ty = 0
      case .xMinYMid:
        tx = 0; ty = (viewportHeight - drawnH) / 2
      case .xMidYMid:
        tx = (viewportWidth - drawnW) / 2; ty = (viewportHeight - drawnH) / 2
      case .xMaxYMid:
        tx = viewportWidth - drawnW; ty = (viewportHeight - drawnH) / 2
      case .xMinYMax:
        tx = 0; ty = viewportHeight - drawnH
      case .xMidYMax:
        tx = (viewportWidth - drawnW) / 2; ty = viewportHeight - drawnH
      case .xMaxYMax:
        tx = viewportWidth - drawnW; ty = viewportHeight - drawnH
      }
      let px = u * viewportWidth
      let py = v * viewportHeight
      return (viewBox.minX + (px - tx) / scale, viewBox.minY + (py - ty) / scale)
    }
  }

  // MARK: - Paint Style & Bounds

  struct PaintStyle: Sendable, Equatable {
    var visible: Bool = true
    var pointerEventsNone: Bool = false
    var hasFill: Bool = true
    var fillRuleEvenOdd: Bool = false
    var hasStroke: Bool = false
    var strokeWidth: Double = 1.0
    var strokeWidthPercent: Bool = false

    static let rootDefault = PaintStyle()

    var canPaint: Bool {
      visible && !pointerEventsNone && (hasFill || (hasStroke && strokeWidth > 0))
    }

    func resolvedStrokeWidth(containerWidth: Double, containerHeight: Double) -> Double {
      guard hasStroke, strokeWidth > 0, strokeWidth.isFinite else { return 0 }
      if strokeWidthPercent {
        guard containerWidth.isFinite, containerHeight.isFinite, containerWidth >= 0, containerHeight >= 0 else {
          return 0
        }
        let diag = ((containerWidth * containerWidth + containerHeight * containerHeight) / 2.0).squareRoot()
        let resolved = (strokeWidth / 100.0) * diag
        return resolved.isFinite ? resolved : 0
      }
      return strokeWidth
    }

    func applying(
      display: String?,
      visibility: String?,
      pointerEvents: String?,
      fill: String?,
      fillRule: String?,
      stroke: String?,
      strokeWidth: String?,
      isShape: Bool
    ) -> (style: PaintStyle, skipSubtree: Bool) {
      if let d = display {
        let lower = stringLowercased(stringTrim(d))
        if stringEquals(lower, "none") {
          return (self, true)
        }
      }
      var next = self
      if let v = visibility {
        let lower = stringLowercased(stringTrim(v))
        if stringEquals(lower, "hidden") || stringEquals(lower, "collapse") {
          next.visible = false
        } else if stringEquals(lower, "visible") {
          next.visible = true
        }
      }
      if isShape, let pe = pointerEvents {
        let lower = stringLowercased(stringTrim(pe))
        if stringEquals(lower, "none") {
          next.pointerEventsNone = true
        } else if !stringIsEmpty(lower) && !stringEquals(lower, "inherit") {
          next.pointerEventsNone = false
        }
      }
      if let f = fill {
        let lower = stringLowercased(stringTrim(f))
        if !stringIsEmpty(lower) && !stringEquals(lower, "inherit") {
          next.hasFill = !(stringEquals(lower, "none") || stringEquals(lower, "transparent"))
        }
      }
      if let fr = fillRule {
        let lower = stringLowercased(stringTrim(fr))
        if stringEquals(lower, "evenodd") {
          next.fillRuleEvenOdd = true
        } else if stringEquals(lower, "nonzero") {
          next.fillRuleEvenOdd = false
        }
      }
      if let s = stroke {
        let lower = stringLowercased(stringTrim(s))
        if !stringIsEmpty(lower) && !stringEquals(lower, "inherit") {
          next.hasStroke = !(stringEquals(lower, "none") || stringEquals(lower, "transparent"))
        }
      }
      if let sw = strokeWidth {
        let trimmed = stringTrim(sw)
        if !stringIsEmpty(trimmed) && !stringEquals(stringLowercased(trimmed), "inherit") {
          if let parsed = LengthSpec.parse(trimmed), parsed.value.isFinite, parsed.value >= 0 {
            next.strokeWidth = parsed.value
            next.strokeWidthPercent = parsed.isPercent
          }
        }
      }
      return (next, false)
    }
  }

  struct Bounds: Sendable, Equatable {
    let minX: Double
    let minY: Double
    let maxX: Double
    let maxY: Double

    func contains(x: Double, y: Double, margin: Double) -> Bool {
      x >= minX - margin && x <= maxX + margin && y >= minY - margin && y <= maxY + margin
    }

    func transformed(by m: Matrix2D) -> Bounds {
      let p0 = m.apply(x: minX, y: minY)
      let p1 = m.apply(x: maxX, y: minY)
      let p2 = m.apply(x: maxX, y: maxY)
      let p3 = m.apply(x: minX, y: maxY)
      return Bounds(
        minX: Swift.min(Swift.min(p0.x, p1.x), Swift.min(p2.x, p3.x)),
        minY: Swift.min(Swift.min(p0.y, p1.y), Swift.min(p2.y, p3.y)),
        maxX: Swift.max(Swift.max(p0.x, p1.x), Swift.max(p2.x, p3.x)),
        maxY: Swift.max(Swift.max(p0.y, p1.y), Swift.max(p2.y, p3.y))
      )
    }
  }

  // MARK: - Compiled Geometry Primitives

  struct Subpath: Sendable {
    /// Flattened coordinates `[x0, y0, x1, y1, ...]`.
    let points: [Double]
    let closed: Bool
    let bounds: Bounds
  }

  enum ShapeKind: Sendable {
    case path(subpaths: [Subpath], bounds: Bounds)
    case rect(x: LengthSpec, y: LengthSpec, width: LengthSpec, height: LengthSpec, rx: LengthSpec?, ry: LengthSpec?)
    case circle(cx: LengthSpec, cy: LengthSpec, r: LengthSpec)
    case ellipse(cx: LengthSpec, cy: LengthSpec, rx: LengthSpec, ry: LengthSpec)
    case line(x1: LengthSpec, y1: LengthSpec, x2: LengthSpec, y2: LengthSpec)
    case poly(points: [Double], closed: Bool, bounds: Bounds)

    var hasPercentLength: Bool {
      switch self {
      case .path, .poly:
        return false
      case .rect(let x, let y, let w, let h, let rx, let ry):
        return x.isPercent || y.isPercent || w.isPercent || h.isPercent
          || (rx?.isPercent ?? false) || (ry?.isPercent ?? false)
      case .circle(let cx, let cy, let r):
        return cx.isPercent || cy.isPercent || r.isPercent
      case .ellipse(let cx, let cy, let rx, let ry):
        return cx.isPercent || cy.isPercent || rx.isPercent || ry.isPercent
      case .line(let x1, let y1, let x2, let y2):
        return x1.isPercent || y1.isPercent || x2.isPercent || y2.isPercent
      }
    }

    var localBounds: Bounds? {
      guard !hasPercentLength else { return nil }
      switch self {
      case .path(_, let b): return b
      case .rect(let x, let y, let w, let h, _, _):
        guard w.value >= 0, h.value >= 0 else { return nil }
        return Bounds(minX: x.value, minY: y.value, maxX: x.value + w.value, maxY: y.value + h.value)
      case .circle(let cx, let cy, let r):
        guard r.value >= 0 else { return nil }
        return Bounds(
          minX: cx.value - r.value, minY: cy.value - r.value,
          maxX: cx.value + r.value, maxY: cy.value + r.value)
      case .ellipse(let cx, let cy, let rx, let ry):
        guard rx.value >= 0, ry.value >= 0 else { return nil }
        return Bounds(
          minX: cx.value - rx.value, minY: cy.value - ry.value,
          maxX: cx.value + rx.value, maxY: cy.value + ry.value)
      case .line(let x1, let y1, let x2, let y2):
        return Bounds(
          minX: Swift.min(x1.value, x2.value), minY: Swift.min(y1.value, y2.value),
          maxX: Swift.max(x1.value, x2.value), maxY: Swift.max(y1.value, y2.value))
      case .poly(_, _, let b): return b
      }
    }
  }

  struct CompiledShape: Sendable {
    let kind: ShapeKind
    let inverseTransform: Matrix2D
    let style: PaintStyle
    /// World-space bounding box including half-stroke margin for O(1) rejection
    /// when all lengths are absolute; `nil` when resolved against viewport percentages.
    let worldBounds: Bounds?

    func hitTest(
      worldX: Double, worldY: Double, containerWidth: Double, containerHeight: Double
    ) -> Bool {
      guard style.canPaint else { return false }
      if let worldBounds, !worldBounds.contains(x: worldX, y: worldY, margin: edgeEpsilon) {
        return false
      }
      let local = inverseTransform.apply(x: worldX, y: worldY)
      guard local.x.isFinite, local.y.isFinite else { return false }
      return hitTestLocal(
        x: local.x, y: local.y, containerWidth: containerWidth, containerHeight: containerHeight)
    }

    private func hitTestLocal(
      x: Double, y: Double, containerWidth: Double, containerHeight: Double
    ) -> Bool {
      let resolvedSW = style.resolvedStrokeWidth(
        containerWidth: containerWidth, containerHeight: containerHeight)
      let halfStroke = (style.hasStroke && resolvedSW > 0) ? resolvedSW / 2.0 : -1.0

      switch kind {
      case .rect(let xSpec, let ySpec, let wSpec, let hSpec, let rxSpec, let rySpec):
        let rx0 = xSpec.resolve(reference: containerWidth)
        let ry0 = ySpec.resolve(reference: containerHeight)
        let w = wSpec.resolve(reference: containerWidth)
        let h = hSpec.resolve(reference: containerHeight)
        guard rx0.isFinite, ry0.isFinite, w.isFinite, h.isFinite, w > 0, h > 0 else { return false }
        let rxResolved = rxSpec.map { $0.resolve(reference: containerWidth) }
        let ryResolved = rySpec.map { $0.resolve(reference: containerHeight) }
        let rx = Swift.max(0, rxResolved ?? ryResolved ?? 0)
        let ry = Swift.max(0, ryResolved ?? rxResolved ?? 0)
        guard rx.isFinite, ry.isFinite else { return false }
        if style.hasFill && pointInRoundedRect(x: x, y: y, rx0: rx0, ry0: ry0, w: w, h: h, rx: rx, ry: ry) {
          return true
        }
        if halfStroke >= 0 {
          return distanceToRoundedRectBoundary(x: x, y: y, rx0: rx0, ry0: ry0, w: w, h: h, rx: rx, ry: ry)
            <= halfStroke + edgeEpsilon
        }
        return false

      case .circle(let cxSpec, let cySpec, let rSpec):
        let cx = cxSpec.resolve(reference: containerWidth)
        let cy = cySpec.resolve(reference: containerHeight)
        let diag = ((containerWidth * containerWidth + containerHeight * containerHeight) / 2.0).squareRoot()
        let r = rSpec.resolve(reference: diag)
        guard cx.isFinite, cy.isFinite, r.isFinite, r > 0 else { return false }
        let dx = x - cx
        let dy = y - cy
        let dist = (dx * dx + dy * dy).squareRoot()
        if style.hasFill && dist <= r + edgeEpsilon { return true }
        if halfStroke >= 0 && Swift.abs(dist - r) <= halfStroke + edgeEpsilon { return true }
        return false

      case .ellipse(let cxSpec, let cySpec, let rxSpec, let rySpec):
        let cx = cxSpec.resolve(reference: containerWidth)
        let cy = cySpec.resolve(reference: containerHeight)
        let rx = rxSpec.resolve(reference: containerWidth)
        let ry = rySpec.resolve(reference: containerHeight)
        guard cx.isFinite, cy.isFinite, rx.isFinite, ry.isFinite, rx > 0, ry > 0 else { return false }
        let nx = (x - cx) / rx
        let ny = (y - cy) / ry
        let normSq = nx * nx + ny * ny
        if style.hasFill && normSq <= 1.0 + 1e-6 { return true }
        if halfStroke >= 0 {
          return distanceToEllipseBoundary(x: x - cx, y: y - cy, rx: rx, ry: ry) <= halfStroke + edgeEpsilon
        }
        return false

      case .line(let x1Spec, let y1Spec, let x2Spec, let y2Spec):
        guard halfStroke >= 0 else { return false }
        let x1 = x1Spec.resolve(reference: containerWidth)
        let y1 = y1Spec.resolve(reference: containerHeight)
        let x2 = x2Spec.resolve(reference: containerWidth)
        let y2 = y2Spec.resolve(reference: containerHeight)
        guard x1.isFinite, y1.isFinite, x2.isFinite, y2.isFinite else { return false }
        return distanceToSegment(px: x, py: y, x1: x1, y1: y1, x2: x2, y2: y2) <= halfStroke + edgeEpsilon

      case .poly(let pts, let closed, let bounds):
        guard pts.count >= 4 else { return false }
        if style.hasFill && pts.count >= 6 && bounds.contains(x: x, y: y, margin: edgeEpsilon) {
          let sub = Subpath(points: pts, closed: true, bounds: bounds)
          if pointInSubpathsFill(x: x, y: y, subpaths: [sub], evenOdd: style.fillRuleEvenOdd) {
            return true
          }
        }
        if halfStroke >= 0 && bounds.contains(x: x, y: y, margin: halfStroke + edgeEpsilon) {
          if pointOnSubpathStroke(x: x, y: y, points: pts, closed: closed, halfStroke: halfStroke) {
            return true
          }
        }
        return false

      case .path(let subpaths, let bounds):
        if style.hasFill && bounds.contains(x: x, y: y, margin: edgeEpsilon) {
          if pointInSubpathsFill(x: x, y: y, subpaths: subpaths, evenOdd: style.fillRuleEvenOdd) {
            return true
          }
        }
        if halfStroke >= 0 && bounds.contains(x: x, y: y, margin: halfStroke + edgeEpsilon) {
          for sub in subpaths where sub.bounds.contains(x: x, y: y, margin: halfStroke + edgeEpsilon) {
            if pointOnSubpathStroke(x: x, y: y, points: sub.points, closed: sub.closed, halfStroke: halfStroke) {
              return true
            }
          }
        }
        return false
      }
    }
  }

  struct LengthSpec: Sendable, Equatable {
    let value: Double
    let isPercent: Bool

    func resolve(reference: Double) -> Double {
      isPercent ? (value / 100.0) * reference : value
    }

    static func parse(_ raw: String?) -> LengthSpec? {
      guard let raw else { return nil }
      let trimmed = stringTrim(raw)
      guard !stringIsEmpty(trimmed) else { return nil }
      if stringEndsWith(trimmed, "%") {
        let numStr = stringTrim(stringSubstring(trimmed, from: 0, to: trimmed.utf8.count - 1))
        guard let v = parseDouble(numStr), v.isFinite else { return nil }
        return LengthSpec(value: v, isPercent: true)
      }
      guard let v = parseLeadingDouble(trimmed), v.isFinite else { return nil }
      return LengthSpec(value: v, isPercent: false)
    }
  }

  struct CompiledUse: Sendable {
    /// Empty for local `#id` references; URL without `#fragment` for external SVG references.
    let externalURL: String
    /// Fragment ID without leading `#` (empty when referencing the root `<svg>` of an external file).
    let fragmentID: String
    let x: LengthSpec
    let y: LengthSpec
    let width: LengthSpec?
    let height: LengthSpec?
    let inverseTransform: Matrix2D
    let style: PaintStyle
  }

  struct CompiledViewport: Sendable {
    let x: LengthSpec
    let y: LengthSpec
    let width: LengthSpec?
    let height: LengthSpec?
    let viewBox: ViewBox?
    let preserveAspectRatio: PreserveAspectRatio
    let inverseTransform: Matrix2D
    let nodes: [CompiledNode]
  }

  enum CompiledNode: Sendable {
    case shape(CompiledShape)
    case use(CompiledUse)
    case viewport(CompiledViewport)
  }

  struct SymbolDef: Sendable {
    let id: String
    let isViewportElement: Bool
    let viewBox: ViewBox?
    let preserveAspectRatio: PreserveAspectRatio
    let nodes: [CompiledNode]
  }

  /// A parsed SVG document (either an inline `<svg>` or a fetched external SVG file).
  struct Document: Sendable {
    let viewBox: ViewBox?
    let preserveAspectRatio: PreserveAspectRatio
    let intrinsicWidth: Double
    let intrinsicHeight: Double
    let nodes: [CompiledNode]
    let symbols: [SymbolDef]
    let symbolIndex: OverlayRegistration.StringIndexTable
    let externalURLs: [String]

    func symbol(forID id: String) -> SymbolDef? {
      guard !stringIsEmpty(id), let idx = symbolIndex.value(for: id), idx < symbols.count else {
        return nil
      }
      return symbols[idx]
    }
  }

  /// Compiled hit-test model for one `.tei-figure-drawing > svg`.
  struct Drawing: Sendable {
    let document: Document
    let fallbackWidth: Double
    let fallbackHeight: Double

    var externalURLs: [String] { document.externalURLs }

    /// Tests whether normalized figure point `(normalizedX, normalizedY) ∈ [0, 1]²`
    /// hits any visible painted fill or stroke in SVG-local coordinates.
    func containsPaintedPoint(
      normalizedX: Double,
      normalizedY: Double,
      viewportWidth: Double = 0,
      viewportHeight: Double = 0,
      resolveExternal: (String) -> Document? = { _ in nil }
    ) -> Bool {
      guard normalizedX.isFinite, normalizedY.isFinite else { return false }
      let vb: ViewBox
      if let explicit = document.viewBox {
        vb = explicit
      } else if document.intrinsicWidth > 0 && document.intrinsicHeight > 0 {
        vb = ViewBox(minX: 0, minY: 0, width: document.intrinsicWidth, height: document.intrinsicHeight)
      } else if viewportWidth > 0 && viewportHeight > 0 {
        vb = ViewBox(minX: 0, minY: 0, width: viewportWidth, height: viewportHeight)
      } else if fallbackWidth > 0 && fallbackHeight > 0 {
        vb = ViewBox(minX: 0, minY: 0, width: fallbackWidth, height: fallbackHeight)
      } else {
        return false
      }
      let vpW = viewportWidth > 0 ? viewportWidth : vb.width
      let vpH = viewportHeight > 0 ? viewportHeight : vb.height
      let pt = document.preserveAspectRatio.mapNormalized(
        u: normalizedX, v: normalizedY, viewBox: vb, viewportWidth: vpW, viewportHeight: vpH)
      return hitTestNodes(
        document.nodes,
        x: pt.x, y: pt.y,
        containerWidth: vb.width, containerHeight: vb.height,
        in: document,
        depth: 0,
        resolveExternal: resolveExternal
      )
    }
  }

  private static func hitTestNodes(
    _ nodes: [CompiledNode],
    x: Double, y: Double,
    containerWidth: Double, containerHeight: Double,
    in doc: Document,
    depth: Int,
    resolveExternal: (String) -> Document?
  ) -> Bool {
    guard depth <= maxUseDepth else { return false }
    for node in nodes {
      switch node {
      case .shape(let shape):
        if shape.hitTest(
          worldX: x, worldY: y, containerWidth: containerWidth, containerHeight: containerHeight)
        {
          return true
        }
      case .viewport(let vp):
        let local = vp.inverseTransform.apply(x: x, y: y)
        guard local.x.isFinite, local.y.isFinite else { continue }
        let vx = local.x - vp.x.resolve(reference: containerWidth)
        let vy = local.y - vp.y.resolve(reference: containerHeight)
        let vpW = vp.width?.resolve(reference: containerWidth) ?? containerWidth
        let vpH = vp.height?.resolve(reference: containerHeight) ?? containerHeight
        guard vpW.isFinite, vpH.isFinite, vpW > 0, vpH > 0 else { continue }
        guard vx >= -edgeEpsilon, vx <= vpW + edgeEpsilon,
          vy >= -edgeEpsilon, vy <= vpH + edgeEpsilon
        else { continue }
        if let innerVB = vp.viewBox {
          let mapped = vp.preserveAspectRatio.mapNormalized(
            u: vx / vpW, v: vy / vpH, viewBox: innerVB, viewportWidth: vpW, viewportHeight: vpH)
          if hitTestNodes(
            vp.nodes, x: mapped.x, y: mapped.y,
            containerWidth: innerVB.width, containerHeight: innerVB.height,
            in: doc, depth: depth + 1, resolveExternal: resolveExternal)
          {
            return true
          }
        } else if hitTestNodes(
          vp.nodes, x: vx, y: vy,
          containerWidth: vpW, containerHeight: vpH,
          in: doc, depth: depth + 1, resolveExternal: resolveExternal)
        {
          return true
        }
      case .use(let useRef):
        guard useRef.style.visible && !useRef.style.pointerEventsNone else { continue }
        let local = useRef.inverseTransform.apply(x: x, y: y)
        let ux = local.x - useRef.x.resolve(reference: containerWidth)
        let uy = local.y - useRef.y.resolve(reference: containerHeight)

        let targetDoc: Document
        if stringIsEmpty(useRef.externalURL) {
          targetDoc = doc
        } else if let ext = resolveExternal(useRef.externalURL) {
          targetDoc = ext
        } else {
          continue
        }

        if !stringIsEmpty(useRef.fragmentID) {
          guard let sym = targetDoc.symbol(forID: useRef.fragmentID) else { continue }
          if sym.isViewportElement {
            let refW = useRef.width?.resolve(reference: containerWidth) ?? containerWidth
            let refH = useRef.height?.resolve(reference: containerHeight) ?? containerHeight
            guard refW > 0, refH > 0 else { continue }
            if let symVB = sym.viewBox {
              guard ux >= -edgeEpsilon, ux <= refW + edgeEpsilon,
                uy >= -edgeEpsilon, uy <= refH + edgeEpsilon
              else { continue }
              let mapped = sym.preserveAspectRatio.mapNormalized(
                u: ux / refW, v: uy / refH, viewBox: symVB, viewportWidth: refW, viewportHeight: refH)
              if hitTestNodes(
                sym.nodes, x: mapped.x, y: mapped.y,
                containerWidth: symVB.width, containerHeight: symVB.height,
                in: targetDoc, depth: depth + 1, resolveExternal: resolveExternal)
              {
                return true
              }
            } else if hitTestNodes(
              sym.nodes, x: ux, y: uy,
              containerWidth: refW, containerHeight: refH,
              in: targetDoc, depth: depth + 1, resolveExternal: resolveExternal)
            {
              return true
            }
          } else {
            if hitTestNodes(
              sym.nodes, x: ux, y: uy,
              containerWidth: containerWidth, containerHeight: containerHeight,
              in: targetDoc, depth: depth + 1, resolveExternal: resolveExternal)
            {
              return true
            }
          }
        } else {
          // External reference without fragment targets the external root `<svg>`.
          let refW = useRef.width?.resolve(reference: containerWidth) ?? containerWidth
          let refH = useRef.height?.resolve(reference: containerHeight) ?? containerHeight
          if let extVB = targetDoc.viewBox, refW > 0, refH > 0 {
            guard ux >= -edgeEpsilon, ux <= refW + edgeEpsilon,
              uy >= -edgeEpsilon, uy <= refH + edgeEpsilon
            else { continue }
            let mapped = targetDoc.preserveAspectRatio.mapNormalized(
              u: ux / refW, v: uy / refH, viewBox: extVB, viewportWidth: refW, viewportHeight: refH)
            if hitTestNodes(
              targetDoc.nodes, x: mapped.x, y: mapped.y,
              containerWidth: extVB.width, containerHeight: extVB.height,
              in: targetDoc, depth: depth + 1, resolveExternal: resolveExternal)
            {
              return true
            }
          } else if hitTestNodes(
            targetDoc.nodes, x: ux, y: uy,
            containerWidth: refW > 0 ? refW : containerWidth,
            containerHeight: refH > 0 ? refH : containerHeight,
            in: targetDoc, depth: depth + 1, resolveExternal: resolveExternal)
          {
            return true
          }
        }
      }
    }
    return false
  }

  // MARK: - Geometry Fill & Stroke Tests

  private static func pointInRoundedRect(
    x: Double, y: Double, rx0: Double, ry0: Double, w: Double, h: Double, rx: Double, ry: Double
  ) -> Bool {
    guard x >= rx0 - edgeEpsilon, x <= rx0 + w + edgeEpsilon,
      y >= ry0 - edgeEpsilon, y <= ry0 + h + edgeEpsilon
    else { return false }
    if rx <= 0 || ry <= 0 { return true }
    let crx = Swift.min(rx, w / 2.0)
    let cry = Swift.min(ry, h / 2.0)
    let innerLeft = rx0 + crx
    let innerRight = rx0 + w - crx
    let innerTop = ry0 + cry
    let innerBottom = ry0 + h - cry
    let cx: Double
    let cy: Double
    if x < innerLeft { cx = innerLeft }
    else if x > innerRight { cx = innerRight }
    else { return true }
    if y < innerTop { cy = innerTop }
    else if y > innerBottom { cy = innerBottom }
    else { return true }
    let nx = (x - cx) / crx
    let ny = (y - cy) / cry
    return nx * nx + ny * ny <= 1.0 + 1e-6
  }

  private static func distanceToRoundedRectBoundary(
    x: Double, y: Double, rx0: Double, ry0: Double, w: Double, h: Double, rx: Double, ry: Double
  ) -> Double {
    let crx = Swift.max(0, Swift.min(rx, w / 2.0))
    let cry = Swift.max(0, Swift.min(ry, h / 2.0))
    let x1 = rx0 + w
    let y1 = ry0 + h
    var best = Swift.min(
      Swift.min(
        distanceToSegment(px: x, py: y, x1: rx0 + crx, y1: ry0, x2: x1 - crx, y2: ry0),
        distanceToSegment(px: x, py: y, x1: rx0 + crx, y1: y1, x2: x1 - crx, y2: y1)
      ),
      Swift.min(
        distanceToSegment(px: x, py: y, x1: rx0, y1: ry0 + cry, x2: rx0, y2: y1 - cry),
        distanceToSegment(px: x, py: y, x1: x1, y1: ry0 + cry, x2: x1, y2: y1 - cry)
      )
    )
    if crx > 0 && cry > 0 {
      let corners: [(Double, Double)] = [
        (rx0 + crx, ry0 + cry),
        (x1 - crx, ry0 + cry),
        (x1 - crx, y1 - cry),
        (rx0 + crx, y1 - cry),
      ]
      for corner in corners {
        let d = distanceToEllipseBoundary(x: x - corner.0, y: y - corner.1, rx: crx, ry: cry)
        if d < best { best = d }
      }
    }
    return best
  }

  private static func distanceToEllipseBoundary(x: Double, y: Double, rx: Double, ry: Double) -> Double {
    // 32-segment quarter-ellipse polyline approximation in the first quadrant
    // (exact symmetry across both axes, zero allocations).
    let ax = Swift.abs(x)
    let ay = Swift.abs(y)
    let steps = 24
    let stepAngle = (Double.pi / 2.0) / Double(steps)
    var prevX = rx
    var prevY = 0.0
    var best = Double.infinity
    for s in 1...steps {
      let theta = Double(s) * stepAngle
      let curX = rx * svgCos(theta)
      let curY = ry * svgSin(theta)
      let d = distanceToSegment(px: ax, py: ay, x1: prevX, y1: prevY, x2: curX, y2: curY)
      if d < best { best = d }
      prevX = curX
      prevY = curY
    }
    return best
  }

  private static func distanceToSegment(
    px: Double, py: Double, x1: Double, y1: Double, x2: Double, y2: Double
  ) -> Double {
    let dx = x2 - x1
    let dy = y2 - y1
    let lenSq = dx * dx + dy * dy
    if lenSq <= 1e-24 {
      let rx = px - x1
      let ry = py - y1
      return (rx * rx + ry * ry).squareRoot()
    }
    let t = Swift.max(0.0, Swift.min(1.0, ((px - x1) * dx + (py - y1) * dy) / lenSq))
    let qx = x1 + t * dx
    let qy = y1 + t * dy
    let rx = px - qx
    let ry = py - qy
    return (rx * rx + ry * ry).squareRoot()
  }

  /// Multi-subpath fill containment using SVG `evenodd` or `nonzero` winding rule.
  /// Preserves interior transparent holes encoded as opposite-winding or nested subpaths.
  private static func pointInSubpathsFill(
    x: Double, y: Double, subpaths: [Subpath], evenOdd: Bool
  ) -> Bool {
    var crossings = 0
    var winding = 0
    let epsSq = edgeEpsilon * edgeEpsilon

    for sub in subpaths {
      let pts = sub.points
      let vertexCount = pts.count / 2
      guard vertexCount >= 3 else { continue }
      // Any subpath whose Y span does not reach `y` contributes zero crossings/winding.
      if y < sub.bounds.minY - edgeEpsilon || y > sub.bounds.maxY + edgeEpsilon {
        continue
      }
      // Subpaths completely to the left of `x` cannot be crossed by the +X ray.
      if sub.bounds.maxX < x - edgeEpsilon {
        continue
      }
      var j = vertexCount - 1
      for i in 0..<vertexCount {
        let x1 = pts[2 * j]
        let y1 = pts[2 * j + 1]
        let x2 = pts[2 * i]
        let y2 = pts[2 * i + 1]

        // On-edge inclusion check.
        let dx = x2 - x1
        let dy = y2 - y1
        let lenSq = dx * dx + dy * dy
        if lenSq <= 1e-24 {
          let vx = x - x1
          let vy = y - y1
          if vx * vx + vy * vy <= epsSq { return true }
        } else {
          let t = Swift.max(0.0, Swift.min(1.0, ((x - x1) * dx + (y - y1) * dy) / lenSq))
          let rx = x - (x1 + t * dx)
          let ry = y - (y1 + t * dy)
          if rx * rx + ry * ry <= epsSq { return true }
        }

        if evenOdd {
          if (y1 > y) != (y2 > y) {
            let intersectX = x1 + (y - y1) * (x2 - x1) / (y2 - y1)
            if x < intersectX { crossings += 1 }
          }
        } else {
          // Half-open upward/downward crossing check for exact non-zero winding.
          if y1 <= y {
            if y2 > y {
              let cross = (x2 - x1) * (y - y1) - (x - x1) * (y2 - y1)
              if cross > 0 { winding += 1 }
            }
          } else {
            if y2 <= y {
              let cross = (x2 - x1) * (y - y1) - (x - x1) * (y2 - y1)
              if cross < 0 { winding -= 1 }
            }
          }
        }
        j = i
      }
    }

    return evenOdd ? (crossings % 2 == 1) : (winding != 0)
  }

  private static func pointOnSubpathStroke(
    x: Double, y: Double, points: [Double], closed: Bool, halfStroke: Double
  ) -> Bool {
    let vertexCount = points.count / 2
    guard vertexCount >= 2 else { return false }
    let limit = halfStroke + edgeEpsilon
    for i in 1..<vertexCount {
      if distanceToSegment(
        px: x, py: y,
        x1: points[2 * (i - 1)], y1: points[2 * (i - 1) + 1],
        x2: points[2 * i], y2: points[2 * i + 1]) <= limit
      {
        return true
      }
    }
    if closed && vertexCount >= 3 {
      if distanceToSegment(
        px: x, py: y,
        x1: points[2 * (vertexCount - 1)], y1: points[2 * (vertexCount - 1) + 1],
        x2: points[0], y2: points[1]) <= limit
      {
        return true
      }
    }
    return false
  }

  // MARK: - SVG Path `d` Parser & Curve Flattening

  static func parsePathSubpaths(_ d: String) -> (subpaths: [Subpath], bounds: Bounds)? {
    let bytes = Array(d.utf8)
    let count = bytes.count
    var i = 0
    var subpaths: [Subpath] = []

    var currentPts: [Double] = []
    var curX = 0.0
    var curY = 0.0
    var startX = 0.0
    var startY = 0.0
    var lastCtrlX = 0.0
    var lastCtrlY = 0.0
    var lastCmd: UInt8 = 0
    var activeCmd: UInt8 = 0

    func finishSubpath(closed: Bool) {
      guard currentPts.count >= 4 else {
        currentPts.removeAll(keepingCapacity: true)
        return
      }
      if let b = computeBounds(currentPts) {
        subpaths.append(Subpath(points: currentPts, closed: closed, bounds: b))
      }
      currentPts = []
    }

    func appendPoint(_ x: Double, _ y: Double) {
      guard x.isFinite, y.isFinite else { return }
      if currentPts.count >= 2 {
        let lx = currentPts[currentPts.count - 2]
        let ly = currentPts[currentPts.count - 1]
        if Swift.abs(x - lx) <= 1e-9 && Swift.abs(y - ly) <= 1e-9 { return }
      }
      currentPts.append(x)
      currentPts.append(y)
    }

    func skipSep() {
      while i < count && (isSpace(bytes[i]) || bytes[i] == 44) { i += 1 }
    }

    func readNumber() -> Double? {
      skipSep()
      guard i < count else { return nil }
      let start = i
      var hasDigits = false
      var hasDot = false
      if bytes[i] == 43 || bytes[i] == 45 { i += 1 }  // '+' / '-'
      while i < count {
        let b = bytes[i]
        if b >= 48 && b <= 57 {
          hasDigits = true
          i += 1
        } else if b == 46 && !hasDot {  // '.'
          hasDot = true
          i += 1
        } else {
          break
        }
      }
      guard hasDigits else {
        i = start
        return nil
      }
      if i < count && (bytes[i] == 101 || bytes[i] == 69) {  // 'e' / 'E'
        let expStart = i
        i += 1
        if i < count && (bytes[i] == 43 || bytes[i] == 45) { i += 1 }
        var expDigits = false
        while i < count && bytes[i] >= 48 && bytes[i] <= 57 {
          expDigits = true
          i += 1
        }
        if !expDigits { i = expStart }
      }
      let token = String(decoding: bytes[start..<i], as: UTF8.self)
      guard let val = parseDouble(token), val.isFinite else { return nil }
      return val
    }

    func readArcFlag() -> Bool? {
      skipSep()
      guard i < count else { return nil }
      if bytes[i] == 48 { i += 1; return false }  // '0'
      if bytes[i] == 49 { i += 1; return true }   // '1'
      return nil
    }

    func flattenCubic(
      x0: Double, y0: Double, x1: Double, y1: Double,
      x2: Double, y2: Double, x3: Double, y3: Double, depth: Int
    ) {
      guard x0.isFinite, y0.isFinite, x1.isFinite, y1.isFinite,
        x2.isFinite, y2.isFinite, x3.isFinite, y3.isFinite
      else { return }
      let dx = x3 - x0
      let dy = y3 - y0
      let lenSq = dx * dx + dy * dy
      let flatness = 0.25
      let flatSq = flatness * flatness
      let isFlat: Bool
      if depth >= maxCurveDepth {
        isFlat = true
      } else if !lenSq.isFinite {
        isFlat = false
      } else if lenSq <= 1e-6 {
        // Near-zero chord (including closed loops where start == end): measure
        // control-point displacement from start so loops subdivide cleanly.
        let c1x = x1 - x0
        let c1y = y1 - y0
        let c2x = x2 - x0
        let c2y = y2 - y0
        let ctrlSq = Swift.max(c1x * c1x + c1y * c1y, c2x * c2x + c2y * c2y)
        isFlat = ctrlSq.isFinite && ctrlSq <= flatSq
      } else {
        let d2 = Swift.abs((x1 - x3) * dy - (y1 - y3) * dx)
        let d3 = Swift.abs((x2 - x3) * dy - (y2 - y3) * dx)
        let sum = d2 + d3
        isFlat = sum.isFinite && sum * sum <= flatSq * lenSq
      }
      if isFlat {
        appendPoint(x3, y3)
        return
      }
      let x01 = (x0 + x1) * 0.5, y01 = (y0 + y1) * 0.5
      let x12 = (x1 + x2) * 0.5, y12 = (y1 + y2) * 0.5
      let x23 = (x2 + x3) * 0.5, y23 = (y2 + y3) * 0.5
      let x012 = (x01 + x12) * 0.5, y012 = (y01 + y12) * 0.5
      let x123 = (x12 + x23) * 0.5, y123 = (y12 + y23) * 0.5
      let x0123 = (x012 + x123) * 0.5, y0123 = (y012 + y123) * 0.5
      flattenCubic(x0: x0, y0: y0, x1: x01, y1: y01, x2: x012, y2: y012, x3: x0123, y3: y0123, depth: depth + 1)
      flattenCubic(x0: x0123, y0: y0123, x1: x123, y1: y123, x2: x23, y2: y23, x3: x3, y3: y3, depth: depth + 1)
    }

    func flattenQuad(
      x0: Double, y0: Double, x1: Double, y1: Double, x2: Double, y2: Double
    ) {
      let c1x = x0 + (2.0 / 3.0) * (x1 - x0)
      let c1y = y0 + (2.0 / 3.0) * (y1 - y0)
      let c2x = x2 + (2.0 / 3.0) * (x1 - x2)
      let c2y = y2 + (2.0 / 3.0) * (y1 - y2)
      flattenCubic(x0: x0, y0: y0, x1: c1x, y1: c1y, x2: c2x, y2: c2y, x3: x2, y3: y2, depth: 0)
    }

    func flattenArc(
      x1: Double, y1: Double, rxIn: Double, ryIn: Double,
      phiDeg: Double, largeArc: Bool, sweep: Bool, x2: Double, y2: Double
    ) {
      guard x1.isFinite, y1.isFinite, x2.isFinite, y2.isFinite,
        rxIn.isFinite, ryIn.isFinite, phiDeg.isFinite
      else { return }
      var rx = Swift.abs(rxIn)
      var ry = Swift.abs(ryIn)
      guard rx > 1e-9 && ry > 1e-9 else {
        appendPoint(x2, y2)
        return
      }
      if Swift.abs(x1 - x2) <= 1e-9 && Swift.abs(y1 - y2) <= 1e-9 { return }

      let phi = degreesToRadians(phiDeg)
      let cosPhi = svgCos(phi)
      let sinPhi = svgSin(phi)
      guard cosPhi.isFinite, sinPhi.isFinite else {
        appendPoint(x2, y2)
        return
      }
      let dx2 = (x1 - x2) * 0.5
      let dy2 = (y1 - y2) * 0.5
      let x1p = cosPhi * dx2 + sinPhi * dy2
      let y1p = -sinPhi * dx2 + cosPhi * dy2
      guard x1p.isFinite, y1p.isFinite else {
        appendPoint(x2, y2)
        return
      }

      // Normalize radii and transformed half-chord before squaring so large
      // finite radii cannot overflow intermediate products to Inf / NaN.
      let normScale = Swift.max(Swift.max(rx, ry), Swift.max(Swift.abs(x1p), Swift.abs(y1p)))
      guard normScale.isFinite, normScale > 0 else {
        appendPoint(x2, y2)
        return
      }
      let nrx = rx / normScale
      let nry = ry / normScale
      let nx1p = x1p / normScale
      let ny1p = y1p / normScale
      guard nrx > 0, nry > 0 else {
        appendPoint(x2, y2)
        return
      }

      var u1 = nx1p / nrx
      var v1 = ny1p / nry
      guard u1.isFinite, v1.isFinite else {
        appendPoint(x2, y2)
        return
      }

      let uvMax = Swift.max(Swift.abs(u1), Swift.abs(v1))
      let lambda: Double
      if uvMax > 1.0 {
        let su = u1 / uvMax
        let sv = v1 / uvMax
        let rootLambda = uvMax * (su * su + sv * sv).squareRoot()
        guard rootLambda.isFinite, rootLambda > 0 else {
          appendPoint(x2, y2)
          return
        }
        rx *= rootLambda
        ry *= rootLambda
        guard rx.isFinite, ry.isFinite else {
          appendPoint(x2, y2)
          return
        }
        u1 /= rootLambda
        v1 /= rootLambda
        lambda = 1.0
      } else {
        let rawLambda = u1 * u1 + v1 * v1
        if rawLambda > 1.0 {
          let rootLambda = rawLambda.squareRoot()
          rx *= rootLambda
          ry *= rootLambda
          guard rx.isFinite, ry.isFinite else {
            appendPoint(x2, y2)
            return
          }
          u1 /= rootLambda
          v1 /= rootLambda
          lambda = 1.0
        } else {
          lambda = rawLambda
        }
      }

      // Short arcs whose radii vastly exceed the chord are indistinguishable
      // from a straight segment and avoid catastrophic trig cancellation.
      if !largeArc && lambda < 1e-14 {
        appendPoint(x2, y2)
        return
      }
      guard lambda > 1e-300 else {
        appendPoint(x2, y2)
        return
      }

      let factor = (Swift.max(0.0, 1.0 - lambda) / lambda).squareRoot()
      guard factor.isFinite else {
        appendPoint(x2, y2)
        return
      }
      let sign = (largeArc == sweep) ? -1.0 : 1.0
      let cxp = sign * factor * (rx * v1)
      let cyp = sign * factor * (-ry * u1)
      let cx = cosPhi * cxp - sinPhi * cyp + (x1 + x2) * 0.5
      let cy = sinPhi * cxp + cosPhi * cyp + (y1 + y2) * 0.5
      guard cxp.isFinite, cyp.isFinite, cx.isFinite, cy.isFinite else {
        appendPoint(x2, y2)
        return
      }

      func vectorAngle(_ ux: Double, _ uy: Double, _ vx: Double, _ vy: Double) -> Double {
        svgAtan2(ux * vy - uy * vx, ux * vx + uy * vy)
      }

      let ux = u1 - sign * factor * v1
      let uy = v1 + sign * factor * u1
      let vx = -u1 - sign * factor * v1
      let vy = -v1 + sign * factor * u1
      guard ux.isFinite, uy.isFinite, vx.isFinite, vy.isFinite else {
        appendPoint(x2, y2)
        return
      }
      let theta1 = vectorAngle(1.0, 0.0, ux, uy)
      var deltaTheta = vectorAngle(ux, uy, vx, vy)
      guard theta1.isFinite, deltaTheta.isFinite else {
        appendPoint(x2, y2)
        return
      }
      if !sweep && deltaTheta > 0 { deltaTheta -= 2.0 * Double.pi }
      else if sweep && deltaTheta < 0 { deltaTheta += 2.0 * Double.pi }

      let rawSegments = (Swift.abs(deltaTheta) / (Double.pi / 12.0)).rounded(.up)
      guard rawSegments.isFinite else {
        appendPoint(x2, y2)
        return
      }
      let clampedSegments = Swift.max(1.0, Swift.min(64.0, rawSegments))
      let segments = Int(clampedSegments)
      for s in 1...segments {
        if s == segments {
          appendPoint(x2, y2)
          break
        }
        let t = Double(s) / Double(segments)
        let angle = theta1 + deltaTheta * t
        let ca = svgCos(angle)
        let sa = svgSin(angle)
        let px = cosPhi * rx * ca - sinPhi * ry * sa + cx
        let py = sinPhi * rx * ca + cosPhi * ry * sa + cy
        if px.isFinite && py.isFinite {
          appendPoint(px, py)
        }
      }
    }

    while i < count {
      skipSep()
      if i >= count { break }

      let b = bytes[i]
      if isAlpha(b) {
        activeCmd = b
        i += 1
      } else if activeCmd == 0 {
        break
      }

      let rel = activeCmd >= 97 && activeCmd <= 122
      let upper = rel ? (activeCmd - 32) : activeCmd

      switch upper {
      case 77:  // 'M'
        guard let x = readNumber(), let y = readNumber() else { i = count; break }
        finishSubpath(closed: false)
        curX = rel ? (curX + x) : x
        curY = rel ? (curY + y) : y
        startX = curX
        startY = curY
        appendPoint(curX, curY)
        lastCmd = activeCmd
        // Subsequent coordinate pairs after M/m are implicit L/l.
        activeCmd = rel ? 108 : 76

      case 76:  // 'L'
        guard let x = readNumber(), let y = readNumber() else { i = count; break }
        curX = rel ? (curX + x) : x
        curY = rel ? (curY + y) : y
        appendPoint(curX, curY)
        lastCmd = activeCmd

      case 72:  // 'H'
        guard let x = readNumber() else { i = count; break }
        curX = rel ? (curX + x) : x
        appendPoint(curX, curY)
        lastCmd = activeCmd

      case 86:  // 'V'
        guard let y = readNumber() else { i = count; break }
        curY = rel ? (curY + y) : y
        appendPoint(curX, curY)
        lastCmd = activeCmd

      case 67:  // 'C'
        guard let x1 = readNumber(), let y1 = readNumber(),
          let x2 = readNumber(), let y2 = readNumber(),
          let x = readNumber(), let y = readNumber()
        else { i = count; break }
        let ax1 = rel ? (curX + x1) : x1
        let ay1 = rel ? (curY + y1) : y1
        let ax2 = rel ? (curX + x2) : x2
        let ay2 = rel ? (curY + y2) : y2
        let ax = rel ? (curX + x) : x
        let ay = rel ? (curY + y) : y
        flattenCubic(x0: curX, y0: curY, x1: ax1, y1: ay1, x2: ax2, y2: ay2, x3: ax, y3: ay, depth: 0)
        lastCtrlX = ax2
        lastCtrlY = ay2
        curX = ax
        curY = ay
        lastCmd = activeCmd

      case 83:  // 'S'
        guard let x2 = readNumber(), let y2 = readNumber(),
          let x = readNumber(), let y = readNumber()
        else { i = count; break }
        let lastUpper = (lastCmd >= 97 && lastCmd <= 122) ? (lastCmd - 32) : lastCmd
        let ax1 = (lastUpper == 67 || lastUpper == 83) ? (2.0 * curX - lastCtrlX) : curX
        let ay1 = (lastUpper == 67 || lastUpper == 83) ? (2.0 * curY - lastCtrlY) : curY
        let ax2 = rel ? (curX + x2) : x2
        let ay2 = rel ? (curY + y2) : y2
        let ax = rel ? (curX + x) : x
        let ay = rel ? (curY + y) : y
        flattenCubic(x0: curX, y0: curY, x1: ax1, y1: ay1, x2: ax2, y2: ay2, x3: ax, y3: ay, depth: 0)
        lastCtrlX = ax2
        lastCtrlY = ay2
        curX = ax
        curY = ay
        lastCmd = activeCmd

      case 81:  // 'Q'
        guard let x1 = readNumber(), let y1 = readNumber(),
          let x = readNumber(), let y = readNumber()
        else { i = count; break }
        let ax1 = rel ? (curX + x1) : x1
        let ay1 = rel ? (curY + y1) : y1
        let ax = rel ? (curX + x) : x
        let ay = rel ? (curY + y) : y
        flattenQuad(x0: curX, y0: curY, x1: ax1, y1: ay1, x2: ax, y2: ay)
        lastCtrlX = ax1
        lastCtrlY = ay1
        curX = ax
        curY = ay
        lastCmd = activeCmd

      case 84:  // 'T'
        guard let x = readNumber(), let y = readNumber() else { i = count; break }
        let lastUpper = (lastCmd >= 97 && lastCmd <= 122) ? (lastCmd - 32) : lastCmd
        let ax1 = (lastUpper == 81 || lastUpper == 84) ? (2.0 * curX - lastCtrlX) : curX
        let ay1 = (lastUpper == 81 || lastUpper == 84) ? (2.0 * curY - lastCtrlY) : curY
        let ax = rel ? (curX + x) : x
        let ay = rel ? (curY + y) : y
        flattenQuad(x0: curX, y0: curY, x1: ax1, y1: ay1, x2: ax, y2: ay)
        lastCtrlX = ax1
        lastCtrlY = ay1
        curX = ax
        curY = ay
        lastCmd = activeCmd

      case 65:  // 'A'
        guard let rx = readNumber(), let ry = readNumber(),
          let rot = readNumber(),
          let largeArc = readArcFlag(), let sweep = readArcFlag(),
          let x = readNumber(), let y = readNumber()
        else { i = count; break }
        let ax = rel ? (curX + x) : x
        let ay = rel ? (curY + y) : y
        flattenArc(x1: curX, y1: curY, rxIn: rx, ryIn: ry, phiDeg: rot, largeArc: largeArc, sweep: sweep, x2: ax, y2: ay)
        curX = ax
        curY = ay
        lastCmd = activeCmd

      case 90:  // 'Z'
        curX = startX
        curY = startY
        finishSubpath(closed: true)
        lastCmd = activeCmd
        activeCmd = 0

      default:
        activeCmd = 0
      }
    }

    finishSubpath(closed: false)
    guard !subpaths.isEmpty else { return nil }
    var minX = Double.infinity
    var minY = Double.infinity
    var maxX = -Double.infinity
    var maxY = -Double.infinity
    for sub in subpaths {
      if sub.bounds.minX < minX { minX = sub.bounds.minX }
      if sub.bounds.minY < minY { minY = sub.bounds.minY }
      if sub.bounds.maxX > maxX { maxX = sub.bounds.maxX }
      if sub.bounds.maxY > maxY { maxY = sub.bounds.maxY }
    }
    return (subpaths, Bounds(minX: minX, minY: minY, maxX: maxX, maxY: maxY))
  }

  // MARK: - Shape & Node Compilation Helpers

  private static func buildCompiledShape(
    kind: ShapeKind, transform: Matrix2D, style: PaintStyle
  ) -> CompiledShape? {
    guard style.canPaint, let inv = transform.inverted() else {
      return nil
    }
    if kind.hasPercentLength || style.strokeWidthPercent {
      return CompiledShape(
        kind: kind,
        inverseTransform: inv,
        style: style,
        worldBounds: nil
      )
    }
    guard let localBounds = kind.localBounds else { return nil }
    let halfStroke = (style.hasStroke && style.strokeWidth > 0) ? style.strokeWidth / 2.0 : 0.0
    let expanded = Bounds(
      minX: localBounds.minX - halfStroke,
      minY: localBounds.minY - halfStroke,
      maxX: localBounds.maxX + halfStroke,
      maxY: localBounds.maxY + halfStroke
    )
    let world = expanded.transformed(by: transform)
    guard world.minX.isFinite, world.minY.isFinite, world.maxX.isFinite, world.maxY.isFinite else {
      return nil
    }
    return CompiledShape(
      kind: kind,
      inverseTransform: inv,
      style: style,
      worldBounds: world
    )
  }

  private static func splitHref(_ raw: String) -> (url: String, fragment: String) {
    let trimmed = stringTrim(raw)
    guard !stringIsEmpty(trimmed) else { return ("", "") }
    if let hashIdx = stringIndexOf(trimmed, "#") {
      let urlPart = hashIdx > 0 ? stringSubstring(trimmed, from: 0, to: hashIdx) : ""
      let fragPart = stringSubstring(trimmed, from: hashIdx + 1)
      return (urlPart, fragPart)
    }
    return (trimmed, "")
  }

  private static func inlineStyleValue(_ styleAttr: String?, property: String) -> String? {
    guard let styleAttr, !stringIsEmpty(styleAttr) else { return nil }
    var matched: String?
    for decl in stringSplit(styleAttr, separator: ";") {
      guard let colon = stringIndexOf(decl, ":") else { continue }
      let key = stringLowercased(stringTrim(stringSubstring(decl, from: 0, to: colon)))
      if stringEquals(key, property) {
        matched = stringTrim(stringSubstring(decl, from: colon + 1))
      }
    }
    return matched
  }

  private static func compileShapeKind(
    tag: String, attr: (String) -> String?
  ) -> ShapeKind? {
    let zero = LengthSpec(value: 0, isPercent: false)
    if stringEquals(tag, "path") {
      guard let d = attr("d"), let parsed = parsePathSubpaths(d) else { return nil }
      return .path(subpaths: parsed.subpaths, bounds: parsed.bounds)
    }
    if stringEquals(tag, "rect") {
      guard let w = LengthSpec.parse(attr("width")), w.value > 0,
        let h = LengthSpec.parse(attr("height")), h.value > 0
      else { return nil }
      let x = LengthSpec.parse(attr("x")) ?? zero
      let y = LengthSpec.parse(attr("y")) ?? zero
      let rx = LengthSpec.parse(attr("rx"))
      let ry = LengthSpec.parse(attr("ry"))
      return .rect(x: x, y: y, width: w, height: h, rx: rx, ry: ry)
    }
    if stringEquals(tag, "circle") {
      guard let r = LengthSpec.parse(attr("r")), r.value > 0 else { return nil }
      let cx = LengthSpec.parse(attr("cx")) ?? zero
      let cy = LengthSpec.parse(attr("cy")) ?? zero
      return .circle(cx: cx, cy: cy, r: r)
    }
    if stringEquals(tag, "ellipse") {
      guard let rx = LengthSpec.parse(attr("rx")), rx.value > 0,
        let ry = LengthSpec.parse(attr("ry")), ry.value > 0
      else { return nil }
      let cx = LengthSpec.parse(attr("cx")) ?? zero
      let cy = LengthSpec.parse(attr("cy")) ?? zero
      return .ellipse(cx: cx, cy: cy, rx: rx, ry: ry)
    }
    if stringEquals(tag, "line") {
      let x1 = LengthSpec.parse(attr("x1")) ?? zero
      let y1 = LengthSpec.parse(attr("y1")) ?? zero
      let x2 = LengthSpec.parse(attr("x2")) ?? zero
      let y2 = LengthSpec.parse(attr("y2")) ?? zero
      return .line(x1: x1, y1: y1, x2: x2, y2: y2)
    }
    if stringEquals(tag, "polygon") || stringEquals(tag, "polyline") {
      guard let raw = attr("points") else { return nil }
      let bytes = Array(raw.utf8)
      let nums = parseNumberList(bytes, from: 0, to: bytes.count)
      let usable = nums.count - (nums.count % 2)
      guard usable >= 4 else { return nil }
      let pts = usable == nums.count ? nums : Array(nums[0..<usable])
      guard let b = computeBounds(pts) else { return nil }
      return .poly(points: pts, closed: stringEquals(tag, "polygon"), bounds: b)
    }
    return nil
  }

  private static func isShapeTag(_ tag: String) -> Bool {
    stringEquals(tag, "path") || stringEquals(tag, "rect") || stringEquals(tag, "circle")
      || stringEquals(tag, "ellipse") || stringEquals(tag, "line")
      || stringEquals(tag, "polyline") || stringEquals(tag, "polygon")
  }

  // MARK: - Pure-Swift SVG XML Parser (for External `<use>` Files & Unit Tests)

  private final class XMLNode {
    let tag: String
    let attributes: [(name: String, value: String)]
    var children: [XMLNode] = []

    init(tag: String, attributes: [(name: String, value: String)]) {
      self.tag = tag
      self.attributes = attributes
    }

    func attribute(_ name: String) -> String? {
      for entry in attributes where stringEquals(entry.name, name) {
        return entry.value
      }
      return nil
    }
  }

  /// Parses an SVG XML string into a compiled `Document` (WASM-safe, zero Foundation).
  static func parseXML(_ xml: String) -> Document? {
    let roots = parseXMLTree(xml)
    guard let svgNode = findFirstTag("svg", in: roots) else { return nil }
    return compileXMLDocument(svgNode)
  }

  /// Convenience helper compiling an SVG XML string directly into a `Drawing`.
  static func parseDrawingXML(_ xml: String) -> Drawing? {
    guard let doc = parseXML(xml) else { return nil }
    return Drawing(document: doc, fallbackWidth: doc.intrinsicWidth, fallbackHeight: doc.intrinsicHeight)
  }

  private static func findFirstTag(_ tag: String, in nodes: [XMLNode]) -> XMLNode? {
    for node in nodes {
      if stringEquals(node.tag, tag) { return node }
      if let found = findFirstTag(tag, in: node.children) { return found }
    }
    return nil
  }

  private static func parseXMLTree(_ xml: String) -> [XMLNode] {
    let bytes = Array(xml.utf8)
    let count = bytes.count
    var i = 0
    var stack: [XMLNode] = []
    var roots: [XMLNode] = []

    while i < count {
      // Advance to next '<'
      while i < count && bytes[i] != 60 { i += 1 }
      guard i < count else { break }
      i += 1
      guard i < count else { break }

      // Comment `<!-- ... -->` or CDATA/DOCTYPE `<!...>`
      if bytes[i] == 33 {  // '!'
        if i + 2 < count && bytes[i + 1] == 45 && bytes[i + 2] == 45 {
          i += 3
          while i + 2 < count {
            if bytes[i] == 45 && bytes[i + 1] == 45 && bytes[i + 2] == 62 {
              i += 3
              break
            }
            i += 1
          }
        } else {
          while i < count && bytes[i] != 62 { i += 1 }
          if i < count { i += 1 }
        }
        continue
      }

      // Processing instruction `<? ... ?>`
      if bytes[i] == 63 {  // '?'
        i += 1
        while i + 1 < count {
          if bytes[i] == 63 && bytes[i + 1] == 62 {
            i += 2
            break
          }
          i += 1
        }
        continue
      }

      // Closing tag `</name>`
      if bytes[i] == 47 {  // '/'
        i += 1
        while i < count && isSpace(bytes[i]) { i += 1 }
        let nameStart = i
        while i < count && !isSpace(bytes[i]) && bytes[i] != 62 { i += 1 }
        let closeName = stripNamespace(stringLowercased(String(decoding: bytes[nameStart..<i], as: UTF8.self)))
        while i < count && bytes[i] != 62 { i += 1 }
        if i < count { i += 1 }
        if let matchIdx = stack.lastIndex(where: { stringEquals($0.tag, closeName) }) {
          stack.removeSubrange(matchIdx..<stack.count)
        }
        continue
      }

      // Opening tag `<name attr="val" ...>`
      let nameStart = i
      while i < count && !isSpace(bytes[i]) && bytes[i] != 47 && bytes[i] != 62 { i += 1 }
      guard i > nameStart else { continue }
      let tagName = stripNamespace(stringLowercased(String(decoding: bytes[nameStart..<i], as: UTF8.self)))

      var attrs: [(name: String, value: String)] = []
      var selfClosing = false

      while i < count {
        while i < count && isSpace(bytes[i]) { i += 1 }
        guard i < count else { break }
        if bytes[i] == 62 {  // '>'
          i += 1
          break
        }
        if bytes[i] == 47 {  // '/'
          selfClosing = true
          i += 1
          if i < count && bytes[i] == 62 { i += 1 }
          break
        }
        let attrStart = i
        while i < count && !isSpace(bytes[i]) && bytes[i] != 61 && bytes[i] != 62 && bytes[i] != 47 {
          i += 1
        }
        guard i > attrStart else { i += 1; continue }
        let attrName = stringLowercased(String(decoding: bytes[attrStart..<i], as: UTF8.self))
        while i < count && isSpace(bytes[i]) { i += 1 }
        var attrVal = ""
        if i < count && bytes[i] == 61 {  // '='
          i += 1
          while i < count && isSpace(bytes[i]) { i += 1 }
          if i < count && (bytes[i] == 34 || bytes[i] == 39) {  // '"' or '\''
            let quote = bytes[i]
            i += 1
            let valStart = i
            while i < count && bytes[i] != quote { i += 1 }
            attrVal = decodeBasicEntities(String(decoding: bytes[valStart..<i], as: UTF8.self))
            if i < count { i += 1 }
          } else {
            let valStart = i
            while i < count && !isSpace(bytes[i]) && bytes[i] != 62 && bytes[i] != 47 { i += 1 }
            attrVal = String(decoding: bytes[valStart..<i], as: UTF8.self)
          }
        }
        attrs.append((attrName, attrVal))
      }

      let node = XMLNode(tag: tagName, attributes: attrs)
      if let parent = stack.last {
        parent.children.append(node)
      } else {
        roots.append(node)
      }
      if !selfClosing {
        stack.append(node)
      }
    }
    return roots
  }

  private static func compileXMLDocument(_ svgNode: XMLNode) -> Document {
    let viewBox = svgNode.attribute("viewbox").flatMap(ViewBox.parse)
    let par = svgNode.attribute("preserveaspectratio").map(PreserveAspectRatio.parse) ?? .default
    let intrinsicW = parseNonPercentLength(svgNode.attribute("width")) ?? viewBox?.width ?? 0
    let intrinsicH = parseNonPercentLength(svgNode.attribute("height")) ?? viewBox?.height ?? 0

    var rootNodes: [CompiledNode] = []
    var symbols: [SymbolDef] = []
    var externalURLs: [String] = []

    func recordExternalURL(_ url: String) {
      guard !stringIsEmpty(url) else { return }
      for existing in externalURLs where stringEquals(existing, url) { return }
      externalURLs.append(url)
    }

    func styleOf(_ node: XMLNode, inherited: PaintStyle, isShape: Bool) -> (PaintStyle, Bool) {
      let styleAttr = node.attribute("style")
      return inherited.applying(
        display: inlineStyleValue(styleAttr, property: "display") ?? node.attribute("display"),
        visibility: inlineStyleValue(styleAttr, property: "visibility") ?? node.attribute("visibility"),
        pointerEvents: inlineStyleValue(styleAttr, property: "pointer-events") ?? node.attribute("pointer-events"),
        fill: inlineStyleValue(styleAttr, property: "fill") ?? node.attribute("fill"),
        fillRule: inlineStyleValue(styleAttr, property: "fill-rule") ?? node.attribute("fill-rule"),
        stroke: inlineStyleValue(styleAttr, property: "stroke") ?? node.attribute("stroke"),
        strokeWidth: inlineStyleValue(styleAttr, property: "stroke-width") ?? node.attribute("stroke-width"),
        isShape: isShape
      )
    }

    func compileNode(
      _ node: XMLNode, parentTransform: Matrix2D, inheritedStyle: PaintStyle,
      into out: inout [CompiledNode]
    ) {
      if stringEquals(node.tag, "defs") || stringEquals(node.tag, "symbol")
        || stringEquals(node.tag, "title") || stringEquals(node.tag, "desc")
        || stringEquals(node.tag, "metadata") || stringEquals(node.tag, "style")
      {
        return
      }
      let shape = isShapeTag(node.tag)
      let isUse = stringEquals(node.tag, "use")
      let (nextStyle, skip) = styleOf(node, inherited: inheritedStyle, isShape: shape || isUse)
      guard !skip else { return }

      let localTransform = node.attribute("transform").map(Matrix2D.parse) ?? .identity
      let ctm = parentTransform.multiplied(by: localTransform)

      if shape {
        if let kind = compileShapeKind(tag: node.tag, attr: { node.attribute($0) }),
          let compiled = buildCompiledShape(kind: kind, transform: ctm, style: nextStyle)
        {
          out.append(.shape(compiled))
        }
        return
      }

      if stringEquals(node.tag, "use") {
        let rawHref = node.attribute("href") ?? node.attribute("xlink:href") ?? node.attribute("data-figure-href") ?? ""
        let (url, frag) = splitHref(rawHref)
        guard (!stringIsEmpty(url) || !stringIsEmpty(frag)), let inv = ctm.inverted() else { return }
        recordExternalURL(url)
        let useRef = CompiledUse(
          externalURL: url,
          fragmentID: frag,
          x: LengthSpec.parse(node.attribute("x")) ?? LengthSpec(value: 0, isPercent: false),
          y: LengthSpec.parse(node.attribute("y")) ?? LengthSpec(value: 0, isPercent: false),
          width: LengthSpec.parse(node.attribute("width")),
          height: LengthSpec.parse(node.attribute("height")),
          inverseTransform: inv,
          style: nextStyle
        )
        out.append(.use(useRef))
        return
      }

      if stringEquals(node.tag, "svg") {
        guard let inv = ctm.inverted() else { return }
        var innerNodes: [CompiledNode] = []
        for child in node.children {
          compileNode(child, parentTransform: .identity, inheritedStyle: nextStyle, into: &innerNodes)
        }
        out.append(.viewport(CompiledViewport(
          x: LengthSpec.parse(node.attribute("x")) ?? LengthSpec(value: 0, isPercent: false),
          y: LengthSpec.parse(node.attribute("y")) ?? LengthSpec(value: 0, isPercent: false),
          width: LengthSpec.parse(node.attribute("width")),
          height: LengthSpec.parse(node.attribute("height")),
          viewBox: node.attribute("viewbox").flatMap(ViewBox.parse),
          preserveAspectRatio: node.attribute("preserveaspectratio").map(PreserveAspectRatio.parse) ?? .default,
          inverseTransform: inv,
          nodes: innerNodes
        )))
        return
      }

      // `<g>`, `<a>`, etc.
      for child in node.children {
        compileNode(child, parentTransform: ctm, inheritedStyle: nextStyle, into: &out)
      }
    }

    func collectSymbols(from node: XMLNode, inheritedStyle: PaintStyle) {
      let id = stringTrim(node.attribute("id") ?? "")
      let isSym = stringEquals(node.tag, "symbol")
      let isNestedSVG = stringEquals(node.tag, "svg")
      let (nextStyle, skip) = styleOf(node, inherited: inheritedStyle, isShape: isShapeTag(node.tag))
      if !stringIsEmpty(id) && !skip {
        var symNodes: [CompiledNode] = []
        if isSym || isNestedSVG {
          for child in node.children {
            compileNode(child, parentTransform: .identity, inheritedStyle: nextStyle, into: &symNodes)
          }
          symbols.append(SymbolDef(
            id: id,
            isViewportElement: true,
            viewBox: node.attribute("viewbox").flatMap(ViewBox.parse),
            preserveAspectRatio: node.attribute("preserveaspectratio").map(PreserveAspectRatio.parse) ?? .default,
            nodes: symNodes
          ))
        } else {
          compileNode(node, parentTransform: .identity, inheritedStyle: inheritedStyle, into: &symNodes)
          symbols.append(SymbolDef(
            id: id,
            isViewportElement: false,
            viewBox: nil,
            preserveAspectRatio: .default,
            nodes: symNodes
          ))
        }
      }
      if !skip {
        for child in node.children {
          collectSymbols(from: child, inheritedStyle: nextStyle)
        }
      }
    }

    let (rootStyle, rootSkip) = styleOf(svgNode, inherited: .rootDefault, isShape: false)
    if !rootSkip {
      for child in svgNode.children {
        collectSymbols(from: child, inheritedStyle: rootStyle)
        compileNode(child, parentTransform: .identity, inheritedStyle: rootStyle, into: &rootNodes)
      }
    }

    var symIndex = OverlayRegistration.StringIndexTable(capacity: symbols.count)
    for (idx, sym) in symbols.enumerated() {
      symIndex.insert(sym.id, value: idx)
    }
    return Document(
      viewBox: viewBox,
      preserveAspectRatio: par,
      intrinsicWidth: intrinsicW,
      intrinsicHeight: intrinsicH,
      nodes: rootNodes,
      symbols: symbols,
      symbolIndex: symIndex,
      externalURLs: externalURLs
    )
  }

  // MARK: - Low-Level Byte Helpers (100% WASM-Safe)

  @inline(__always)
  private static func isSpace(_ b: UInt8) -> Bool {
    b == 32 || b == 9 || b == 10 || b == 13
  }

  @inline(__always)
  private static func isAlpha(_ b: UInt8) -> Bool {
    (b >= 65 && b <= 90) || (b >= 97 && b <= 122)
  }

  private static func stripNamespace(_ name: String) -> String {
    if let colon = stringIndexOf(name, ":") {
      return stringSubstring(name, from: colon + 1)
    }
    return name
  }

  private static func splitASCIIWhitespace(_ s: String) -> [String] {
    let bytes = Array(s.utf8)
    var parts: [String] = []
    var start = -1
    for i in 0..<bytes.count {
      if isSpace(bytes[i]) {
        if start >= 0 {
          parts.append(String(decoding: bytes[start..<i], as: UTF8.self))
          start = -1
        }
      } else if start < 0 {
        start = i
      }
    }
    if start >= 0 {
      parts.append(String(decoding: bytes[start..<bytes.count], as: UTF8.self))
    }
    return parts
  }

  private static func parseNumberList(_ bytes: [UInt8], from startIdx: Int, to endIdx: Int) -> [Double] {
    var out: [Double] = []
    var i = startIdx
    while i < endIdx {
      while i < endIdx && (isSpace(bytes[i]) || bytes[i] == 44) { i += 1 }
      if i >= endIdx { break }
      let numStart = i
      var hasDigits = false
      var hasDot = false
      if bytes[i] == 43 || bytes[i] == 45 { i += 1 }
      while i < endIdx {
        let b = bytes[i]
        if b >= 48 && b <= 57 {
          hasDigits = true
          i += 1
        } else if b == 46 && !hasDot {
          hasDot = true
          i += 1
        } else {
          break
        }
      }
      if !hasDigits {
        i = numStart + 1
        continue
      }
      if i < endIdx && (bytes[i] == 101 || bytes[i] == 69) {
        let expStart = i
        i += 1
        if i < endIdx && (bytes[i] == 43 || bytes[i] == 45) { i += 1 }
        var expDigits = false
        while i < endIdx && bytes[i] >= 48 && bytes[i] <= 57 {
          expDigits = true
          i += 1
        }
        if !expDigits { i = expStart }
      }
      let token = String(decoding: bytes[numStart..<i], as: UTF8.self)
      if let val = parseDouble(token), val.isFinite {
        out.append(val)
      }
    }
    return out
  }

  private static func parseLeadingDouble(_ raw: String) -> Double? {
    let bytes = Array(raw.utf8)
    let nums = parseNumberList(bytes, from: 0, to: bytes.count)
    return nums.first
  }

  private static func parseNonPercentLength(_ raw: String?) -> Double? {
    guard let raw else { return nil }
    let trimmed = stringTrim(raw)
    guard !stringIsEmpty(trimmed), !stringEndsWith(trimmed, "%") else { return nil }
    guard let v = parseLeadingDouble(trimmed), v > 0, v.isFinite else { return nil }
    return v
  }

  private static func computeBounds(_ pts: [Double]) -> Bounds? {
    guard pts.count >= 2 else { return nil }
    var minX = Double.infinity
    var minY = Double.infinity
    var maxX = -Double.infinity
    var maxY = -Double.infinity
    var i = 0
    while i + 1 < pts.count {
      let x = pts[i]
      let y = pts[i + 1]
      guard x.isFinite, y.isFinite else { return nil }
      if x < minX { minX = x }
      if x > maxX { maxX = x }
      if y < minY { minY = y }
      if y > maxY { maxY = y }
      i += 2
    }
    guard minX.isFinite, maxX.isFinite, minY.isFinite, maxY.isFinite else { return nil }
    return Bounds(minX: minX, minY: minY, maxX: maxX, maxY: maxY)
  }

  private static func decodeBasicEntities(_ s: String) -> String {
    guard stringContains(s, "&") else { return s }
    var out = stringReplace(s, "&amp;", "&")
    out = stringReplace(out, "&lt;", "<")
    out = stringReplace(out, "&gt;", ">")
    out = stringReplace(out, "&quot;", "\"")
    out = stringReplace(out, "&apos;", "'")
    return out
  }
}

#if CLIENT
  extension SVGDrawingHitTest {
    /// Compiles a live DOM `<svg>` element into a `Drawing` for offscreen-safe,
    /// SVG-local geometry hit testing.
    static func compile(svgElement: DOM.Element) -> Drawing? {
      let viewBox = svgElement.getAttribute("viewBox").flatMap(ViewBox.parse)
      let par = svgElement.getAttribute("preserveAspectRatio").map(PreserveAspectRatio.parse) ?? .default
      let intrinsicW = parseNonPercentLength(svgElement.getAttribute("width")) ?? viewBox?.width ?? 0
      let intrinsicH = parseNonPercentLength(svgElement.getAttribute("height")) ?? viewBox?.height ?? 0

      var rootNodes: [CompiledNode] = []
      var symbols: [SymbolDef] = []
      var externalURLs: [String] = []
      var referencedLocalIDs: [String] = []

      func recordExternalURL(_ url: String) {
        guard !stringIsEmpty(url) else { return }
        for existing in externalURLs where stringEquals(existing, url) { return }
        externalURLs.append(url)
      }

      func recordLocalID(_ id: String) {
        guard !stringIsEmpty(id) else { return }
        for existing in referencedLocalIDs where stringEquals(existing, id) { return }
        referencedLocalIDs.append(id)
      }

      func nonEmpty(_ s: String) -> String? {
        stringIsEmpty(s) ? nil : s
      }

      func elementTransform(_ el: DOM.Element) -> Matrix2D {
        if let attr = el.getAttribute("transform"), !stringIsEmpty(stringTrim(attr)) {
          return Matrix2D.parse(attr)
        }
        let cssTransform = stringTrim(window.getComputedStyle(el).getPropertyValue("transform"))
        if !stringIsEmpty(cssTransform) && !stringEquals(cssTransform, "none") {
          return Matrix2D.parse(cssTransform)
        }
        return .identity
      }

      func styleOf(_ el: DOM.Element, inherited: PaintStyle, isShape: Bool) -> (PaintStyle, Bool) {
        let styleAttr = el.getAttribute("style")
        let computed = window.getComputedStyle(el)
        let displayVal = inlineStyleValue(styleAttr, property: "display")
          ?? el.getAttribute("display")
          ?? nonEmpty(computed.getPropertyValue("display"))
        let visibilityVal = inlineStyleValue(styleAttr, property: "visibility")
          ?? el.getAttribute("visibility")
          ?? nonEmpty(computed.getPropertyValue("visibility"))
        let pointerEventsVal = inlineStyleValue(styleAttr, property: "pointer-events")
          ?? el.getAttribute("pointer-events")
        let fillVal = inlineStyleValue(styleAttr, property: "fill")
          ?? el.getAttribute("fill")
          ?? (isShape ? nonEmpty(computed.getPropertyValue("fill")) : nil)
        let fillRuleVal = inlineStyleValue(styleAttr, property: "fill-rule")
          ?? el.getAttribute("fill-rule")
          ?? (isShape ? nonEmpty(computed.getPropertyValue("fill-rule")) : nil)
        let strokeVal = inlineStyleValue(styleAttr, property: "stroke")
          ?? el.getAttribute("stroke")
          ?? (isShape ? nonEmpty(computed.getPropertyValue("stroke")) : nil)
        let strokeWidthVal = inlineStyleValue(styleAttr, property: "stroke-width")
          ?? el.getAttribute("stroke-width")
          ?? (isShape ? nonEmpty(computed.getPropertyValue("stroke-width")) : nil)

        return inherited.applying(
          display: displayVal,
          visibility: visibilityVal,
          pointerEvents: pointerEventsVal,
          fill: fillVal,
          fillRule: fillRuleVal,
          stroke: strokeVal,
          strokeWidth: strokeWidthVal,
          isShape: isShape
        )
      }

      func elementChildren(of el: DOM.Element) -> [DOM.Element] {
        var result: [DOM.Element] = []
        for child in el.childNodes {
          if let childEl = child as? DOM.Element {
            result.append(childEl)
          }
        }
        return result
      }

      func compileElement(
        _ el: DOM.Element, parentTransform: Matrix2D, inheritedStyle: PaintStyle,
        into out: inout [CompiledNode]
      ) {
        let tag = stripNamespace(stringLowercased(el.nodeName))
        if stringEquals(tag, "defs") || stringEquals(tag, "symbol")
          || stringEquals(tag, "title") || stringEquals(tag, "desc")
          || stringEquals(tag, "metadata") || stringEquals(tag, "style")
        {
          return
        }
        let shape = isShapeTag(tag)
        let isUse = stringEquals(tag, "use")
        let (nextStyle, skip) = styleOf(el, inherited: inheritedStyle, isShape: shape || isUse)
        guard !skip else { return }

        let ctm = parentTransform.multiplied(by: elementTransform(el))

        if shape {
          if let kind = compileShapeKind(tag: tag, attr: { el.getAttribute($0) }),
            let compiled = buildCompiledShape(kind: kind, transform: ctm, style: nextStyle)
          {
            out.append(.shape(compiled))
          }
          return
        }

        if stringEquals(tag, "use") {
          let rawHref = el.getAttribute("href")
            ?? el.getAttribute("xlink:href")
            ?? el.getAttribute("data-figure-href")
            ?? ""
          let (url, frag) = splitHref(rawHref)
          guard (!stringIsEmpty(url) || !stringIsEmpty(frag)), let inv = ctm.inverted() else { return }
          if stringIsEmpty(url) {
            recordLocalID(frag)
          } else {
            recordExternalURL(url)
          }
          let useRef = CompiledUse(
            externalURL: url,
            fragmentID: frag,
            x: LengthSpec.parse(el.getAttribute("x")) ?? LengthSpec(value: 0, isPercent: false),
            y: LengthSpec.parse(el.getAttribute("y")) ?? LengthSpec(value: 0, isPercent: false),
            width: LengthSpec.parse(el.getAttribute("width")),
            height: LengthSpec.parse(el.getAttribute("height")),
            inverseTransform: inv,
            style: nextStyle
          )
          out.append(.use(useRef))
          return
        }

        if stringEquals(tag, "svg") {
          guard let inv = ctm.inverted() else { return }
          var innerNodes: [CompiledNode] = []
          for child in elementChildren(of: el) {
            compileElement(child, parentTransform: .identity, inheritedStyle: nextStyle, into: &innerNodes)
          }
          out.append(.viewport(CompiledViewport(
            x: LengthSpec.parse(el.getAttribute("x")) ?? LengthSpec(value: 0, isPercent: false),
            y: LengthSpec.parse(el.getAttribute("y")) ?? LengthSpec(value: 0, isPercent: false),
            width: LengthSpec.parse(el.getAttribute("width")),
            height: LengthSpec.parse(el.getAttribute("height")),
            viewBox: el.getAttribute("viewBox").flatMap(ViewBox.parse),
            preserveAspectRatio: el.getAttribute("preserveAspectRatio").map(PreserveAspectRatio.parse) ?? .default,
            inverseTransform: inv,
            nodes: innerNodes
          )))
          return
        }

        for child in elementChildren(of: el) {
          compileElement(child, parentTransform: ctm, inheritedStyle: nextStyle, into: &out)
        }
      }

      func registerSymbolElement(_ el: DOM.Element, id: String, inheritedStyle: PaintStyle) {
        for existing in symbols where stringEquals(existing.id, id) { return }
        let tag = stripNamespace(stringLowercased(el.nodeName))
        let isSym = stringEquals(tag, "symbol")
        let isNestedSVG = stringEquals(tag, "svg")
        let (nextStyle, skip) = styleOf(el, inherited: inheritedStyle, isShape: isShapeTag(tag))
        guard !skip else { return }
        var symNodes: [CompiledNode] = []
        if isSym || isNestedSVG {
          for child in elementChildren(of: el) {
            compileElement(child, parentTransform: .identity, inheritedStyle: nextStyle, into: &symNodes)
          }
          symbols.append(SymbolDef(
            id: id,
            isViewportElement: true,
            viewBox: el.getAttribute("viewBox").flatMap(ViewBox.parse),
            preserveAspectRatio: el.getAttribute("preserveAspectRatio").map(PreserveAspectRatio.parse) ?? .default,
            nodes: symNodes
          ))
        } else {
          compileElement(el, parentTransform: .identity, inheritedStyle: inheritedStyle, into: &symNodes)
          symbols.append(SymbolDef(
            id: id,
            isViewportElement: false,
            viewBox: nil,
            preserveAspectRatio: .default,
            nodes: symNodes
          ))
        }
      }

      func collectSymbols(from el: DOM.Element, inheritedStyle: PaintStyle) {
        let tag = stripNamespace(stringLowercased(el.nodeName))
        let (nextStyle, skip) = styleOf(el, inherited: inheritedStyle, isShape: isShapeTag(tag))
        guard !skip else { return }
        let id = stringTrim(el.getAttribute("id") ?? "")
        if !stringIsEmpty(id) {
          registerSymbolElement(el, id: id, inheritedStyle: inheritedStyle)
        }
        for child in elementChildren(of: el) {
          collectSymbols(from: child, inheritedStyle: nextStyle)
        }
      }

      let (rootStyle, rootSkip) = styleOf(svgElement, inherited: .rootDefault, isShape: false)
      if !rootSkip {
        for child in elementChildren(of: svgElement) {
          collectSymbols(from: child, inheritedStyle: rootStyle)
          compileElement(child, parentTransform: .identity, inheritedStyle: rootStyle, into: &rootNodes)
        }
      }

      // Resolve any local `#id` references pointing to document-level SVG sprites.
      for localID in referencedLocalIDs {
        let alreadyDefined = symbols.contains { stringEquals($0.id, localID) }
        if !alreadyDefined, let target = document.getElementById(localID) {
          registerSymbolElement(target, id: localID, inheritedStyle: rootStyle)
        }
      }

      var symIndex = OverlayRegistration.StringIndexTable(capacity: symbols.count)
      for (idx, sym) in symbols.enumerated() {
        symIndex.insert(sym.id, value: idx)
      }

      var fallbackW = intrinsicW
      var fallbackH = intrinsicH
      if fallbackW <= 0 || fallbackH <= 0 {
        if let rect = svgElement.getBoundingClientRect(), rect.width > 0, rect.height > 0 {
          fallbackW = rect.width
          fallbackH = rect.height
        } else if let bbox = svgElement.getBBox(), bbox.width > 0, bbox.height > 0 {
          fallbackW = bbox.width
          fallbackH = bbox.height
        }
      }

      let doc = Document(
        viewBox: viewBox,
        preserveAspectRatio: par,
        intrinsicWidth: intrinsicW,
        intrinsicHeight: intrinsicH,
        nodes: rootNodes,
        symbols: symbols,
        symbolIndex: symIndex,
        externalURLs: externalURLs
      )
      return Drawing(document: doc, fallbackWidth: fallbackW, fallbackHeight: fallbackH)
    }

    /// Bounded LRU cache of fetched and compiled external SVG documents
    /// referenced by `<use href="...#fragment">` (such as `TEIDrawing` figures).
    enum ExternalDrawings {
      private static let maxEntries = 32
      private static let maxBytes = 8 * 1024 * 1024

      private struct CacheEntry {
        let url: String
        let bytes: Int
        let document: Document
      }

      nonisolated(unsafe) private static var entries: [CacheEntry] = []
      nonisolated(unsafe) private static var totalBytes = 0
      nonisolated(unsafe) private static var inFlight: [String] = []

      static func document(for url: String) -> Document? {
        guard !stringIsEmpty(url) else { return nil }
        if let at = entries.firstIndex(where: { stringEquals($0.url, url) }) {
          let kept = entries.remove(at: at)
          entries.append(kept)
          return kept.document
        }
        prefetch(url)
        return nil
      }

      static func prefetch(_ url: String) {
        guard !stringIsEmpty(url) else { return }
        if entries.contains(where: { stringEquals($0.url, url) }) { return }
        if inFlight.contains(where: { stringEquals($0, url) }) { return }
        inFlight.append(url)
        window.fetch(url, RequestInit()) { response in
          if let idx = inFlight.firstIndex(where: { stringEquals($0, url) }) {
            inFlight.remove(at: idx)
          }
          guard response.ok, !stringIsEmpty(response.text) else { return }
          let byteCount = response.text.utf8.count
          guard byteCount <= maxBytes, let parsed = SVGDrawingHitTest.parseXML(response.text) else {
            return
          }
          if let existing = entries.firstIndex(where: { stringEquals($0.url, url) }) {
            totalBytes -= entries[existing].bytes
            entries.remove(at: existing)
          }
          while !entries.isEmpty && (entries.count >= maxEntries || totalBytes + byteCount > maxBytes) {
            totalBytes -= entries.removeFirst().bytes
          }
          entries.append(CacheEntry(url: url, bytes: byteCount, document: parsed))
          totalBytes += byteCount
        }
      }
    }
  }
#endif
