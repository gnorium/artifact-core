import XCTest

@testable import ArtifactCore

/// The overlay's motion runs on CSS's `ease-in-out`, so the client's frames
/// and the panes' transition arrive together; its viewport holds the
/// edition's whole page at its fit, centered, and still (user,
/// 2026-10-14).
final class OverlayMotionTests: XCTestCase {
  func testTheCurveIsEaseInOut() {
    XCTAssertEqual(OverlayMotion.eased(0), 0, accuracy: 1e-6)
    XCTAssertEqual(OverlayMotion.eased(1), 1, accuracy: 1e-6)
    XCTAssertEqual(OverlayMotion.eased(0.5), 0.5, accuracy: 1e-6)
    // Symmetric about its middle, slow at its ends.
    XCTAssertEqual(OverlayMotion.eased(0.25) + OverlayMotion.eased(0.75), 1, accuracy: 1e-6)
    XCTAssertLessThan(OverlayMotion.eased(0.1), 0.1)
    // The browser's ease-in-out at a quarter of its time.
    XCTAssertEqual(OverlayMotion.eased(0.25), 0.1292, accuracy: 1e-3)
  }

  func testThePageFitsTheViewCentered() {
    let viewport = OverlayViewport(content: (0, 0, 400, 800), width: 1000, height: 400, actual: 1)
    // Its height binds: 400 of view for 800 of page.
    XCTAssertEqual(viewport.fit, 0.5, accuracy: 1e-9)
    let view = viewport.fitted
    XCTAssertEqual(view.y, 0, accuracy: 1e-9)
    // Centered across: its 200 wide in the 1000.
    XCTAssertEqual(view.x, 400, accuracy: 1e-9)
  }

  /// The scan reaching past the page is in view with it: the full image
  /// shows (user, 2026-10-14).
  func testTheScansReachIsInViewWithThePage() {
    let viewport = OverlayViewport(content: (-100, -50, 500, 750), width: 600, height: 400, actual: 2)
    XCTAssertEqual(viewport.fit, 0.5, accuracy: 1e-9)
    let view = viewport.fitted
    // The content's left edge (−100 × 0.5) at 150: centered in 600.
    XCTAssertEqual(view.x - 100 * 0.5, 150, accuracy: 1e-9)
    XCTAssertEqual(view.y, 25, accuracy: 1e-9)
  }

  /// The reader's zoom and pan are held: never below the fit or past the
  /// actual size, and no edge of the content pulled in past the view's.
  func testTheReadersZoomAndPanAreHeldToTheContent() {
    let viewport = OverlayViewport(content: (0, 0, 400, 800), width: 1000, height: 400, actual: 1.5)
    XCTAssertEqual(viewport.held((0.1, 0, 0)).zoom, 0.5, accuracy: 1e-9)
    XCTAssertEqual(viewport.held((9, 0, 0)).zoom, 1.5, accuracy: 1e-9)
    // At 1.5 the page is 600 × 1200: centered across, pinned down.
    let low = viewport.held((1.5, 0, 500))
    XCTAssertEqual(low.x, 200, accuracy: 1e-9)
    XCTAssertEqual(low.y, 0, accuracy: 1e-9)
    XCTAssertEqual(viewport.held((1.5, 0, -5000)).y, 400 - 1200, accuracy: 1e-9)
  }

  func testOverlayViewportRejectsNonFiniteProjectedBoundsAndFallsBackSafely() throws {
    // Non-finite content bounds are rejected by validating init and never reduce fit to 0 or NaN.
    XCTAssertNil(
      OverlayViewport(
        validating: (-.infinity, 0, .infinity, 100), width: 800, height: 600, actual: 1))
    XCTAssertNil(
      OverlayViewport(
        validating: (0, .nan, 400, 800), width: 800, height: 600, actual: 1))

    let infinite = OverlayViewport(
      content: (-.infinity, -.infinity, .infinity, .infinity), width: 800, height: 600, actual: 2)
    XCTAssertEqual(infinite.fit, 1, accuracy: 1e-9)
    let fitted = infinite.fitted
    XCTAssertTrue(fitted.zoom.isFinite && fitted.zoom > 0)
    XCTAssertTrue(fitted.x.isFinite && fitted.y.isFinite)

    // Pole on the scan edge falls back cleanly to the unprojected layer bounds.
    let poleHomography = try XCTUnwrap(
      Homography(from: [0, 0, 1024, 0, 768, 512, 256, 512], to: [0, 0, 1024, 0, 1024, 1024, 0, 1024]))
    let fallback = (left: 0.0, top: 0.0, right: 400.0, bottom: 800.0)
    let recovered = OverlayViewport.fromProjectedScan(
      homography: poleHomography,
      scanWidth: 1024, scanHeight: 1024,
      fallbackContent: fallback,
      width: 1000, height: 400, actual: 1)
    XCTAssertEqual(recovered.fit, 0.5, accuracy: 1e-9)
    XCTAssertEqual(recovered.content.right, 400, accuracy: 1e-9)
    XCTAssertEqual(recovered.content.bottom, 800, accuracy: 1e-9)

    // Valid mild keystone uses the projected finite bounds.
    let mild = try XCTUnwrap(
      Homography(
        from: [60, 40, 964, 50, 984, 980, 40, 970],
        to: [0, 0, 800, 0, 800, 1000, 0, 1000],
        domain: (0, 0, 1024, 1024)))
    let projectedViewport = OverlayViewport.fromProjectedScan(
      homography: mild,
      scanWidth: 1024, scanHeight: 1024,
      fallbackContent: fallback,
      width: 1000, height: 1000, actual: 2)
    XCTAssertTrue(projectedViewport.fit.isFinite && projectedViewport.fit > 0)
    XCTAssertLessThan(projectedViewport.content.left, 0)
    XCTAssertGreaterThan(projectedViewport.content.right, 800)
  }
}
