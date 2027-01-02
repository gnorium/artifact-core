/// The projective transform of the plane that takes four points to four
/// others (a homography): what lays a scan's measured text block, a
/// quadrilateral carrying the page's skew, onto the rectangle its text is
/// rendered in (the reader's overlay, user, 2026-10-13).
///
/// Its nine entries row by row, the last 1: a point (x, y) goes to
/// ((a·x + b·y + c) / w, (d·x + e·y + f) / w), w = g·x + h·y + 1.
///
/// gnorium-python's `layout_measure.homography` is the same math step for
/// step: the explication lays the scan as the overlay does before it
/// compares the scan with the render (user, 2026-10-14). Both are held to
/// one fixed example (`HomographyTests`, `test_layout_measure`).
struct Homography {
  let values: [Double]

  /// No transform.
  static let identity = Homography(values: [1, 0, 0, 0, 1, 0, 0, 0, 1])

  init(values: [Double]) {
    self.values = values
  }

  /// The one that takes `source`'s four points to `destination`'s, each
  /// x and y in turn: the eight unknowns' linear system (two rows a
  /// point), solved by Gaussian elimination with partial pivoting. Nil
  /// where three of the points are on one line or a projection pole hits
  /// the registration quadrilateral or optional `domain` rectangle.
  init?(
    from source: [Double],
    to destination: [Double],
    domain: (minX: Double, minY: Double, maxX: Double, maxY: Double)? = nil
  ) {
    guard source.count == 8, destination.count == 8 else { return nil }
    var rows: [[Double]] = []
    for corner in 0..<4 {
      let x = source[2 * corner]
      let y = source[2 * corner + 1]
      let u = destination[2 * corner]
      let v = destination[2 * corner + 1]
      guard x.isFinite, y.isFinite, u.isFinite, v.isFinite else { return nil }
      rows.append([x, y, 1, 0, 0, 0, -u * x, -u * y, u])
      rows.append([0, 0, 0, x, y, 1, -v * x, -v * y, v])
    }
    let unknowns = 8
    for column in 0..<unknowns {
      var pivot = column
      for row in (column + 1)..<unknowns where abs(rows[row][column]) > abs(rows[pivot][column]) {
        pivot = row
      }
      guard abs(rows[pivot][column]) > Self.singular else { return nil }
      rows.swapAt(column, pivot)
      for row in 0..<unknowns where row != column {
        let factor = rows[row][column] / rows[column][column]
        if factor == 0 { continue }
        for entry in column...unknowns {
          rows[row][entry] -= factor * rows[column][entry]
        }
      }
    }
    var solved: [Double] = []
    for row in 0..<unknowns {
      let coefficient = rows[row][unknowns] / rows[row][row]
      guard coefficient.isFinite else { return nil }
      solved.append(coefficient)
    }
    let candidate = Homography(values: solved + [1])
    var checkPoints: [(Double, Double)] = []
    checkPoints.reserveCapacity(domain == nil ? 4 : 8)
    for corner in 0..<4 {
      checkPoints.append((source[2 * corner], source[2 * corner + 1]))
    }
    if let domain {
      guard domain.minX.isFinite, domain.minY.isFinite,
        domain.maxX.isFinite, domain.maxY.isFinite,
        domain.maxX >= domain.minX, domain.maxY >= domain.minY
      else { return nil }
      checkPoints.append((domain.minX, domain.minY))
      checkPoints.append((domain.maxX, domain.minY))
      checkPoints.append((domain.maxX, domain.maxY))
      checkPoints.append((domain.minX, domain.maxY))
    }
    guard candidate.isValid(over: checkPoints) else { return nil }
    values = candidate.values
  }

  /// Below this a pivot is no pivot: the points do not span the plane.
  private static let singular = 1e-12

  /// Minimum safe projective denominator magnitude to keep points bounded
  /// away from the horizon pole.
  static let minDenominator = 1e-6

  /// Evaluates the projective denominator `g·x + h·y + 1` at `(x, y)`.
  func denominator(x: Double, y: Double) -> Double {
    values[6] * x + values[7] * y + values[8]
  }

  /// Whether the affine denominator keeps a single sign and stays strictly
  /// above `minDenominator` at every vertex of `points` (and therefore across
  /// their entire convex hull).
  func isValid(over points: [(Double, Double)]) -> Bool {
    guard values.count == 9, !points.isEmpty else { return false }
    var positive: Bool?
    for (x, y) in points {
      guard x.isFinite, y.isFinite else { return false }
      let w = denominator(x: x, y: y)
      guard w.isFinite, abs(w) > Self.minDenominator else { return false }
      let isPos = w > 0
      if let positive, positive != isPos { return false }
      positive = isPos
    }
    return true
  }

  /// Whether the projective transform has no pole anywhere on the closed
  /// rectangle `[minX, maxX] × [minY, maxY]`.
  func isValid(overRect minX: Double, _ minY: Double, _ maxX: Double, _ maxY: Double) -> Bool {
    guard minX.isFinite, minY.isFinite, maxX.isFinite, maxY.isFinite,
      maxX >= minX, maxY >= minY
    else { return false }
    return isValid(over: [(minX, minY), (maxX, minY), (maxX, maxY), (minX, maxY)])
  }

  /// Whether the projective transform has no pole anywhere on the full scan
  /// domain `[0, width] × [0, height]`.
  func isValid(overScanWidth width: Double, height: Double) -> Bool {
    guard width.isFinite, height.isFinite, width > 0, height > 0 else { return false }
    return isValid(overRect: 0, 0, width, height)
  }

  /// Failable projective mapping returning `nil` for non-finite inputs,
  /// near-zero denominators, or non-finite projected coordinates.
  func tryApply(x: Double, y: Double) -> (x: Double, y: Double)? {
    guard values.count == 9, x.isFinite, y.isFinite else { return nil }
    let w = values[6] * x + values[7] * y + values[8]
    guard w.isFinite, abs(w) > Self.minDenominator else { return nil }
    let ox = (values[0] * x + values[1] * y + values[2]) / w
    let oy = (values[3] * x + values[4] * y + values[5]) / w
    guard ox.isFinite, oy.isFinite else { return nil }
    return (ox, oy)
  }

  /// Projects all four corners of `[0, width] × [0, height]` after validating
  /// denominator sign and magnitude across the full scan domain; returns `nil`
  /// if any pole lies on the scan or the projected bounds are non-finite.
  func projectedBounds(
    width: Double, height: Double
  ) -> (left: Double, top: Double, right: Double, bottom: Double)? {
    guard isValid(overScanWidth: width, height: height) else { return nil }
    var left = Double.infinity
    var top = Double.infinity
    var right = -Double.infinity
    var bottom = -Double.infinity
    for (x, y) in [(0.0, 0.0), (width, 0.0), (width, height), (0.0, height)] {
      guard let point = tryApply(x: x, y: y) else { return nil }
      if point.x < left { left = point.x }
      if point.y < top { top = point.y }
      if point.x > right { right = point.x }
      if point.y > bottom { bottom = point.y }
    }
    guard left.isFinite, top.isFinite, right.isFinite, bottom.isFinite,
      right > left, bottom > top
    else { return nil }
    return (left: left, top: top, right: right, bottom: bottom)
  }

  /// Where it takes a point.
  func apply(x: Double, y: Double) -> (x: Double, y: Double) {
    let w = values[6] * x + values[7] * y + values[8]
    return ((values[0] * x + values[1] * y + values[2]) / w, (values[3] * x + values[4] * y + values[5]) / w)
  }

  /// `fraction` of the way from no transform to this one, entry by entry:
  /// the overlay's motion in and out.
  func eased(_ fraction: Double) -> Homography {
    var eased: [Double] = []
    for index in 0..<9 {
      eased.append(Self.identity.values[index] * (1 - fraction) + values[index] * fraction)
    }
    return Homography(values: eased)
  }

  /// As CSS's `matrix3d()` takes it, column by column: the plane's x, y
  /// and w in the 4×4's first, second and fourth rows and columns, z left
  /// alone.
  var cssMatrix3D: [Double] {
    [
      values[0], values[3], 0, values[6],
      values[1], values[4], 0, values[7],
      0, 0, 1, 0,
      values[2], values[5], 0, values[8],
    ]
  }
}
