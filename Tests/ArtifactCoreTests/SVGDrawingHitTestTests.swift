import XCTest

@testable import ArtifactCore

/// Regression coverage for SVG drawing geometry compilation and hit testing:
/// - Extreme-radius and extreme-rotation elliptical arcs without numeric overflow or trapping.
/// - Closed cubic Bézier loops with coincident start/end coordinates.
/// - Viewport-relative percentage lengths on primitive shapes, nested `<svg>`
///   viewports, and referenced `<symbol>` definitions.
final class SVGDrawingHitTestTests: XCTestCase {
  // MARK: - Extreme-radius and extreme-rotation arcs

  func testExtremeRadiusAndRotationArcsCompileWithoutTrappingAndPreserveAdjacentShapes() throws {
    let svg = """
      <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100" preserveAspectRatio="none">
        <path fill="none" stroke="black" stroke-width="2"
              d="M0 0 A1e100 1e100 0 0 1 10 0"/>
        <path fill="none" stroke="black" stroke-width="2"
              d="M0 10 A1e100 1e100 1e308 1 1 10 10"/>
        <path fill="none" stroke="black" stroke-width="2"
              d="M0 20 A1e308 1e308 1e308 0 0 10 20"/>
        <path fill="none" stroke="black" stroke-width="2"
              d="M0 30 A1e200 1 90 1 0 10 30"/>
        <rect x="60" y="60" width="30" height="30" fill="black"/>
      </svg>
      """
    let drawing = try XCTUnwrap(SVGDrawingHitTest.parseDrawingXML(svg))

    // Adjacent valid rectangle remains accurately hittable after extreme arc paths compile.
    XCTAssertTrue(drawing.containsPaintedPoint(normalizedX: 0.75, normalizedY: 0.75))
    XCTAssertFalse(drawing.containsPaintedPoint(normalizedX: 0.5, normalizedY: 0.5))

    // The short chord M0 0 A1e100 1e100 0 0 1 10 0 degrades cleanly to a finite segment at y=0.
    let parsed = try XCTUnwrap(SVGDrawingHitTest.parsePathSubpaths("M0 0 A1e100 1e100 0 0 1 10 0"))
    XCTAssertEqual(parsed.subpaths.count, 1)
    XCTAssertTrue(parsed.bounds.minX.isFinite && parsed.bounds.maxX.isFinite)
    XCTAssertTrue(parsed.bounds.minY.isFinite && parsed.bounds.maxY.isFinite)
    XCTAssertEqual(parsed.bounds.minX, 0, accuracy: 1e-6)
    XCTAssertEqual(parsed.bounds.maxX, 10, accuracy: 1e-6)
    XCTAssertEqual(parsed.bounds.minY, 0, accuracy: 1e-6)
    XCTAssertEqual(parsed.bounds.maxY, 0, accuracy: 1e-6)
  }

  // MARK: - Closed cubic Bézier loops

  func testClosedCubicBezierLoopHitsInteriorAndMissesExterior() throws {
    let svg = """
      <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100" preserveAspectRatio="none">
        <path fill="black" d="M10 10 C90 10 10 90 10 10 Z"/>
      </svg>
      """
    let drawing = try XCTUnwrap(SVGDrawingHitTest.parseDrawingXML(svg))

    // Interior of the closed teardrop loop hits; exterior misses.
    XCTAssertTrue(drawing.containsPaintedPoint(normalizedX: 0.25, normalizedY: 0.25))
    XCTAssertFalse(drawing.containsPaintedPoint(normalizedX: 0.80, normalizedY: 0.80))
    XCTAssertFalse(drawing.containsPaintedPoint(normalizedX: 0.05, normalizedY: 0.05))

    // Near-coincident endpoints with distant control points also subdivide properly.
    let nearClosedSVG = """
      <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100" preserveAspectRatio="none">
        <path fill="black" d="M10 10 C90 10 10 90 10.0001 10.0001 Z"/>
      </svg>
      """
    let nearClosed = try XCTUnwrap(SVGDrawingHitTest.parseDrawingXML(nearClosedSVG))
    XCTAssertTrue(nearClosed.containsPaintedPoint(normalizedX: 0.25, normalizedY: 0.25))
    XCTAssertFalse(nearClosed.containsPaintedPoint(normalizedX: 0.80, normalizedY: 0.80))
  }

  // MARK: - Percentage dimensions on primitives, nested viewports, and symbols

  func testPercentageDimensionsResolveAgainstNonSquareViewBox() throws {
    let rectSVG = """
      <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 200 100" preserveAspectRatio="none">
        <rect width="100%" height="100%" fill="black"/>
      </svg>
      """
    let rectDrawing = try XCTUnwrap(SVGDrawingHitTest.parseDrawingXML(rectSVG))
    // Covers full 200×100 viewBox, not a 100×100 literal square.
    XCTAssertTrue(rectDrawing.containsPaintedPoint(normalizedX: 0.75, normalizedY: 0.5))
    XCTAssertTrue(rectDrawing.containsPaintedPoint(normalizedX: 0.99, normalizedY: 0.99))

    let halfOffsetSVG = """
      <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 200 100" preserveAspectRatio="none">
        <rect x="50%" y="25%" width="50%" height="50%" fill="black"/>
      </svg>
      """
    let halfOffset = try XCTUnwrap(SVGDrawingHitTest.parseDrawingXML(halfOffsetSVG))
    XCTAssertFalse(halfOffset.containsPaintedPoint(normalizedX: 0.25, normalizedY: 0.5))
    XCTAssertTrue(halfOffset.containsPaintedPoint(normalizedX: 0.75, normalizedY: 0.5))
    XCTAssertFalse(halfOffset.containsPaintedPoint(normalizedX: 0.75, normalizedY: 0.1))

    // Percentage ellipse and stroked line resolve x against width and y against height.
    let primitivesSVG = """
      <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 200 100" preserveAspectRatio="none">
        <ellipse cx="75%" cy="50%" rx="20%" ry="25%" fill="black"/>
        <line x1="0%" y1="90%" x2="100%" y2="90%" stroke="black" stroke-width="6"/>
      </svg>
      """
    let primitives = try XCTUnwrap(SVGDrawingHitTest.parseDrawingXML(primitivesSVG))
    XCTAssertTrue(primitives.containsPaintedPoint(normalizedX: 0.75, normalizedY: 0.5))
    XCTAssertTrue(primitives.containsPaintedPoint(normalizedX: 0.90, normalizedY: 0.5))
    XCTAssertFalse(primitives.containsPaintedPoint(normalizedX: 0.25, normalizedY: 0.5))
    XCTAssertTrue(primitives.containsPaintedPoint(normalizedX: 0.85, normalizedY: 0.9))
  }

  func testPercentageRectanglesResolveInNestedSVGViewportsAndSymbols() throws {
    // Nested <svg> establishes its own viewport (x=50%, width=50% of 200 = [100, 200]).
    // Inner <rect width="50%" height="100%"> covers local [0, 50] => outer [100, 150] (u in [0.5, 0.75]).
    let nestedSVG = """
      <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 200 100" preserveAspectRatio="none">
        <svg x="50%" y="0%" width="50%" height="100%">
          <rect width="50%" height="100%" fill="black"/>
        </svg>
      </svg>
      """
    let nested = try XCTUnwrap(SVGDrawingHitTest.parseDrawingXML(nestedSVG))
    XCTAssertFalse(nested.containsPaintedPoint(normalizedX: 0.25, normalizedY: 0.5))
    XCTAssertTrue(nested.containsPaintedPoint(normalizedX: 0.625, normalizedY: 0.5))
    XCTAssertFalse(nested.containsPaintedPoint(normalizedX: 0.875, normalizedY: 0.5))

    // Nested <svg> with its own non-square viewBox resolves child percentages against inner viewBox.
    let nestedViewBoxSVG = """
      <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100" preserveAspectRatio="none">
        <svg x="20" y="10" width="60" height="80" viewBox="0 0 400 200" preserveAspectRatio="none">
          <rect x="50%" y="0%" width="50%" height="100%" fill="black"/>
        </svg>
      </svg>
      """
    let nestedVB = try XCTUnwrap(SVGDrawingHitTest.parseDrawingXML(nestedViewBoxSVG))
    // Left half of inner viewport x in [20, 50] misses; right half x in [50, 80] hits.
    XCTAssertFalse(nestedVB.containsPaintedPoint(normalizedX: 0.35, normalizedY: 0.5))
    XCTAssertTrue(nestedVB.containsPaintedPoint(normalizedX: 0.65, normalizedY: 0.5))
    XCTAssertFalse(nestedVB.containsPaintedPoint(normalizedX: 0.90, normalizedY: 0.5))

    // Referenced <symbol> with a percentage rectangle instantiated into a non-square viewBox.
    let symbolSVG = """
      <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 200 100" preserveAspectRatio="none">
        <defs>
          <symbol id="panel" viewBox="0 0 300 100" preserveAspectRatio="none">
            <rect width="100%" height="100%" fill="black"/>
          </symbol>
        </defs>
        <use href="#panel" x="25%" y="20%" width="50%" height="60%"/>
      </svg>
      """
    let symbolDrawing = try XCTUnwrap(SVGDrawingHitTest.parseDrawingXML(symbolSVG))
    // <use> occupies x in [50, 150] (u in [0.25, 0.75]), y in [20, 80] (v in [0.2, 0.8]).
    XCTAssertTrue(symbolDrawing.containsPaintedPoint(normalizedX: 0.65, normalizedY: 0.5))
    XCTAssertFalse(symbolDrawing.containsPaintedPoint(normalizedX: 0.10, normalizedY: 0.5))
    XCTAssertFalse(symbolDrawing.containsPaintedPoint(normalizedX: 0.90, normalizedY: 0.5))
    XCTAssertFalse(symbolDrawing.containsPaintedPoint(normalizedX: 0.50, normalizedY: 0.1))
  }
}
