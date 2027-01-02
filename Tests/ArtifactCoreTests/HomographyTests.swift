import XCTest

@testable import ArtifactCore

/// The overlay's homography and the explication's (gnorium-python's
/// `layout_measure.homography`, which lays the scan as the overlay does
/// to compare it with the render, user, 2026-10-14) are one math: both
/// are held to this fixed example, a skewed text block's corners on the
/// scan taken onto the rendered text block's, and give the same nine
/// entries (`test_the_registration_is_the_overlays_homography`).
final class HomographyTests: XCTestCase {
  static let source: [Double] = [100, 50, 900, 70, 880, 950, 90, 930]
  static let destination: [Double] = [40, 30, 600, 30, 600, 800, 40, 800]
  static let entries: [Double] = [
    0.6995846944803589, 0.0073823289640093485, -30.353089493822786,
    -0.02156040076828865, 0.8628471620559897, -11.005445724160449,
    7.137590247723512e-07, -1.4179316842768415e-05, 1.0,
  ]

  func testTheFixedExampleGivesTheSharedEntries() throws {
    let homography = try XCTUnwrap(Homography(from: Self.source, to: Self.destination))
    for (value, expected) in zip(homography.values, Self.entries) {
      XCTAssertEqual(value, expected, accuracy: 1e-9 * max(1, abs(expected)))
    }
  }

  func testTheCornersLandOnTheRenderedTextBlocks() throws {
    let homography = try XCTUnwrap(Homography(from: Self.source, to: Self.destination))
    for corner in 0..<4 {
      let point = homography.apply(x: Self.source[2 * corner], y: Self.source[2 * corner + 1])
      XCTAssertEqual(point.x, Self.destination[2 * corner], accuracy: 1e-9)
      XCTAssertEqual(point.y, Self.destination[2 * corner + 1], accuracy: 1e-9)
    }
    let center = homography.apply(x: 500, y: 500)
    XCTAssertEqual(center.x, 325.32073481035223, accuracy: 1e-9)
    XCTAssertEqual(center.y, 412.4146314520929, accuracy: 1e-9)
  }

  func testThreeCornersOnOneLineHaveNoHomography() {
    XCTAssertNil(Homography(from: [0, 0, 1, 1, 2, 2, 0, 5], to: Self.destination))
  }

  func testDomainValidationRejectsProjectionPoleOnScanEdgeAndInsideScan() throws {
    let square: [Double] = [0, 0, 1024, 0, 1024, 1024, 0, 1024]

    // Trapezoid whose denominator is w(x, y) = 1 - y / 1024: positive on all four
    // registration corners (y in [0, 512]) but zero along the scan bottom edge y = 1024.
    let edgePoleQuad: [Double] = [0, 0, 1024, 0, 768, 512, 256, 512]
    XCTAssertNil(
      Homography(from: edgePoleQuad, to: square, domain: (minX: 0, minY: 0, maxX: 1024, maxY: 1024)))
    let unconstrainedEdge = try XCTUnwrap(Homography(from: edgePoleQuad, to: square))
    XCTAssertFalse(unconstrainedEdge.isValid(overScanWidth: 1024, height: 1024))
    XCTAssertNil(unconstrainedEdge.tryApply(x: 0, y: 1024))
    XCTAssertNil(unconstrainedEdge.projectedBounds(width: 1024, height: 1024))

    // SyncTransform also rejects a registration quad whose inverse hits a pole on the scan edge.
    XCTAssertNil(
      OverlayRegistration.SyncTransform(
        textBlock: [0, 0, 512, 512],
        scanZone: [0, 0, 1000, 0, 750, 500, 250, 500],
        scanSize: (1024, 1024)))

    // Pole strictly inside the surrounding scan (y = 800 on a 1024x1024 scan, sign flips at y = 1024).
    let interiorPoleQuad: [Double] = [0, 0, 1024, 0, 768, 400, 256, 400]
    XCTAssertNil(
      Homography(from: interiorPoleQuad, to: square, domain: (minX: 0, minY: 0, maxX: 1024, maxY: 1024)))
    let unconstrainedInterior = try XCTUnwrap(Homography(from: interiorPoleQuad, to: square))
    XCTAssertFalse(unconstrainedInterior.isValid(overScanWidth: 1024, height: 1024))
    XCTAssertNil(unconstrainedInterior.projectedBounds(width: 1024, height: 1024))

    // Valid mild keystone remains accepted across the entire 1024x1024 scan.
    let mildKeystone: [Double] = [60, 40, 964, 50, 984, 980, 40, 970]
    let valid = try XCTUnwrap(
      Homography(from: mildKeystone, to: [0, 0, 800, 0, 800, 1000, 0, 1000], domain: (0, 0, 1024, 1024)))
    XCTAssertTrue(valid.isValid(overScanWidth: 1024, height: 1024))
    let bounds = try XCTUnwrap(valid.projectedBounds(width: 1024, height: 1024))
    XCTAssertTrue(bounds.left.isFinite && bounds.top.isFinite && bounds.right.isFinite && bounds.bottom.isFinite)
    XCTAssertGreaterThan(bounds.right, bounds.left)
    XCTAssertGreaterThan(bounds.bottom, bounds.top)
  }
}
