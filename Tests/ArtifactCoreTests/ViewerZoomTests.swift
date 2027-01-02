import XCTest

@testable import ArtifactCore

/// The one model every image zoomed where it stands shares (user,
/// 2026-10-17): the artifact's canvases and the images a session shows as the
/// model received them. From the image's fit to its actual size, the wheel in
/// proportion to its travel, a zoom at the fit following its surface.
final class ViewerZoomTests: XCTestCase {
  func testLateLeafHeightChangeRefitsOnlyTheCurrentVisiblePage() {
    let fitted = (width: 640.25, height: 900.75)
    XCTAssertTrue(ViewerZoom.leafNeedsRefit(
      observed: 12, current: 12, measured: (640, 1120), fitted: fitted))
    XCTAssertFalse(ViewerZoom.leafNeedsRefit(
      observed: 11, current: 12, measured: (640, 1120), fitted: fitted))
    XCTAssertFalse(ViewerZoom.leafNeedsRefit(
      observed: 12, current: 12, measured: (640, 901), fitted: fitted))
    XCTAssertFalse(ViewerZoom.leafNeedsRefit(
      observed: 12, current: 12, measured: (0, 0), fitted: fitted))
  }

  func testReflowZoomKeepsAnchorAfterMeasurementClampsScroll() throws {
    let point = try XCTUnwrap(ViewerZoom.pagePoint(
      offset: (0, -75), screen: (1, 0.5), anchor: (90, 25), zoom: 0.5))
    XCTAssertEqual(point.1, 400)
    let scroll = ViewerZoom.pageScroll(
      fits: false, previous: (0, 150), current: (0, 0), offset: (0, 0),
      screen: (1, 0.5), anchor: (90, 25), point: point, zoom: 0.75)
    XCTAssertEqual(scroll.y, 250)
    let restored = ViewerZoom.pageScroll(
      fits: false, previous: (0, 150), current: (0, 0), offset: nil,
      screen: (1, 0.5), anchor: nil, point: nil, zoom: 0.5)
    XCTAssertEqual(restored.y, 150)
  }

  func testPinchCannotUseAnotherPagesOrOverlaysStartingZoom() {
    var pinch = ViewerZoom.Pinch()
    XCTAssertNil(pinch.zoom(scale: 1.2))
    pinch.begin(zoom: 0.5)
    XCTAssertEqual(pinch.zoom(scale: 1.2), 0.6)
    XCTAssertNil(pinch.zoom(scale: 1.2, overlay: true))
    pinch.cancel()
    XCTAssertNil(pinch.zoom(scale: 1.2))
    pinch.begin(zoom: 0.25, overlay: true)
    XCTAssertNil(pinch.zoom(scale: 1))
    XCTAssertEqual(pinch.zoom(scale: 2, overlay: true), 0.5)
    XCTAssertNil(pinch.zoom(scale: .nan, overlay: true))
  }

  func testCompareResizeDoesNotFeedShortFollowersClampedCenterBackToLeader() {
    var pending = ViewerZoom.PendingMatch()
    pending.enqueue(.peer(nil))
    _ = pending.take()
    pending.refreshComparison()
    guard case .peer? = pending.take() else { return XCTFail("Lost Compare scroll direction") }
    pending.enqueue(.parse)
    pending.refreshComparison()
    guard case .parse? = pending.take() else { return XCTFail("Lost newer Parse scroll") }
    pending.refreshComparison()
    guard case .parse? = pending.take() else { return XCTFail("Wrong resize direction") }
  }

  func testFitOnNarrowPageWinsOverAnchorAndOldScroll() {
    let fit = ViewerZoom.Surface.fit(
      frameWidth: 735, frameHeight: 1000, viewportWidth: 359, viewportHeight: 512)
    let previous = fit * 1.2
    let zoom = ViewerZoom.pageZoom(
      requested: previous * ViewerZoom.wheelFactor(40), atFit: false, inherited: (nil, false),
      fit: fit, maximum: 2, previous: previous, span: 1000, anchored: true)
    XCTAssertEqual(zoom, fit)
    let scroll = ViewerZoom.pageScroll(
      fits: zoom <= fit, previous: (50, 80), current: (50, 80), offset: (-50, -68),
      screen: (1, 1), anchor: (20, 30), point: (70 / previous, 110 / previous), zoom: zoom)
    XCTAssertEqual(scroll.x, 0)
    XCTAssertEqual(scroll.y, 0)
    let turned = ViewerZoom.pageScroll(
      fits: true, previous: (50, 80), current: (0, 0), offset: nil,
      screen: (1, 1), anchor: nil, point: nil, zoom: 0.35)
    XCTAssertEqual(turned.x, 0)
    XCTAssertEqual(turned.y, 0)
  }

  func testSmallWheelStepsCanLeaveFitAndReturnExactly() {
    let fit = 0.36
    var zoom = fit
    for _ in 0..<10 {
      zoom = ViewerZoom.pageZoom(
        requested: zoom * ViewerZoom.wheelFactor(-0.2), atFit: false, inherited: (nil, true),
        fit: fit, maximum: 2, previous: zoom, span: 1000, anchored: true)
    }
    XCTAssertGreaterThan(zoom, fit + 0.003)
    XCTAssertEqual(ViewerZoom.pageZoom(
      requested: fit + 0.0004, atFit: false, inherited: (nil, false),
      fit: fit, maximum: 2, previous: zoom, span: 1000, anchored: true), fit)
  }

  func testCompareChoiceSurvivesUnsetParseAndResetsIndependently() {
    func laid(_ zoom: Double?, _ atFit: Bool?, inherited: (Double?, Bool)) -> Double {
      ViewerZoom.pageZoom(requested: zoom, atFit: atFit, inherited: inherited,
        fit: 0.45, maximum: 2, previous: 0.6, span: 800, anchored: false)
    }
    XCTAssertEqual(laid(0.6, false, inherited: (nil, true)), 0.6)
    XCTAssertEqual(laid(nil, false, inherited: (1.5, false)), 1)
    XCTAssertEqual(laid(nil, nil, inherited: (0.8, false)), 0.8)
    XCTAssertEqual(laid(0.6, true, inherited: (1.5, false)), 0.45)
  }

  func testPageTurnConsumesLatestFitBeforeNextCanvasIsLaid() {
    var pending = ViewerZoom.PendingMatch()
    var frame = surface()
    frame.zoom(to: 1, aboutX: 0, y: 0)
    pending.enqueue(.peer(frame.region))
    pending.enqueue(.parse)
    pending.enqueue(.peer(frame.region), layout: true)
    guard case .parse? = pending.take() else { return XCTFail("Lost Parse zoom-out") }
    frame.show(region: .init(centerX: 0.5, centerY: 0.5, scale: 1, maxScale: 2))
    let saved = frame.scale
    frame.lay(viewportWidth: 360, viewportHeight: 512, fit: 0.36, scale: saved)
    XCTAssertTrue(frame.atFit)
    XCTAssertNil(pending.take())
    pending.enqueue(.parse)
    pending.enqueue(.peer(nil))
    pending.enqueue(.parse, layout: true)
    guard case .peer? = pending.take() else { return XCTFail("Resize overwrote Compare gesture") }
    XCTAssertNil(pending.take())
  }

  func testCompareScrollUsesEachPanesLayoutAndClampsShortAxes() {
    let tall = ViewerZoom.PageAxis(offset: -149, extent: 600, screenScale: 0.5, inset: 2, viewport: 300)
    XCTAssertEqual(tall.center, 0.375)
    let other = ViewerZoom.PageAxis(offset: -120, extent: 1800, screenScale: 1.5, inset: 0, viewport: 360)
    XCTAssertEqual(other.scroll(to: tall.center, current: 80), 270)
    XCTAssertEqual(other.scroll(to: 1, current: 80), 840)
    let short = ViewerZoom.PageAxis(offset: 10, extent: 200, screenScale: 1, inset: 0, viewport: 360)
    XCTAssertEqual(short.center, 0.5)
    XCTAssertEqual(short.scroll(to: 0.9, current: 0), 0)
    let anchored = ViewerZoom.pageScroll(
      fits: false, previous: (20, 40), current: (20, 40), offset: (-10, -20),
      screen: (0.5, 0.5), anchor: (50, 50), point: (120, 140), zoom: 1.5)
    XCTAssertEqual(anchored.x, 80)
    XCTAssertEqual(anchored.y, 110)
  }

  func testRegisteredZoomCeilingDoesNotDependOnPreviousFit() {
    for fit in [0.36, 0.72] {
      let factor = ViewerZoom.textScaleFactor(
        paneWidth: 360, frameWidth: 360, frameFit: 0.18, textFit: fit, scanPerText: 2)
      XCTAssertEqual(fit * factor * (1 / 0.18), 2, accuracy: 1e-9)
    }
  }

  /// 1000 by 800 pixels in a 500 by 400 surface: a fit of 0.5.
  private func surface(
    frame: (Double, Double) = (1000, 800), viewport: (Double, Double) = (500, 400)
  ) -> ViewerZoom.Surface {
    var surface = ViewerZoom.Surface()
    surface.frameWidth = frame.0
    surface.frameHeight = frame.1
    surface.lay(
      viewportWidth: viewport.0, viewportHeight: viewport.1,
      fit: ViewerZoom.Surface.fit(
        frameWidth: frame.0, frameHeight: frame.1, viewportWidth: viewport.0, viewportHeight: viewport.1))
    return surface
  }

  func testTheWheelZoomsInProportionToItsTravelAndIsCapped() {
    XCTAssertEqual(ViewerZoom.wheelFactor(0), 1, accuracy: 1e-12)
    XCTAssertEqual(ViewerZoom.wheelFactor(-10), 1.05, accuracy: 1e-12)
    XCTAssertEqual(ViewerZoom.wheelFactor(10), 0.95, accuracy: 1e-12)
    // A notch of any size counts as 40 at most: 20% a step.
    XCTAssertEqual(ViewerZoom.wheelFactor(-40), 1.2, accuracy: 1e-12)
    XCTAssertEqual(ViewerZoom.wheelFactor(-4000), 1.2, accuracy: 1e-12)
    XCTAssertEqual(ViewerZoom.wheelFactor(4000), 0.8, accuracy: 1e-12)
  }

  func testTheKeysAreTheWheelsStepAndTravel() {
    XCTAssertEqual(ViewerZoom.command(forKey: "+")?.factor ?? 0, 1.2, accuracy: 1e-12)
    XCTAssertEqual(ViewerZoom.command(forKey: "=")?.factor ?? 0, 1.2, accuracy: 1e-12)
    XCTAssertEqual(ViewerZoom.command(forKey: "-")?.factor ?? 0, 0.8, accuracy: 1e-12)
    guard case .actualSize? = ViewerZoom.command(forKey: "0") else { return XCTFail("0 sets the actual size") }
    guard case .pan(let x, let y)? = ViewerZoom.command(forKey: "ArrowLeft") else {
      return XCTFail("the arrows pan")
    }
    XCTAssertEqual(x, 40)
    XCTAssertEqual(y, 0)
    guard case .pan(_, let down)? = ViewerZoom.command(forKey: "ArrowDown") else {
      return XCTFail("the arrows pan")
    }
    XCTAssertEqual(down, -40)
    XCTAssertNil(ViewerZoom.command(forKey: "Escape"))
    XCTAssertNil(ViewerZoom.command(forKey: "a"))
  }

  func testItZoomsFromTheFitToTheActualSizeAndNoFurther() {
    var surface = surface()
    XCTAssertEqual(surface.minZoom, 0.5, accuracy: 1e-12)
    XCTAssertEqual(surface.zoom, 0.5, accuracy: 1e-12)
    XCTAssertTrue(surface.atFit)
    XCTAssertTrue(surface.canZoom)
    surface.zoom(to: 40, aboutX: 250, y: 200)
    XCTAssertEqual(surface.zoom, 1, accuracy: 1e-12, "one image pixel to one CSS pixel")
    XCTAssertFalse(surface.atFit)
    surface.zoom(to: 0.01, aboutX: 250, y: 200)
    XCTAssertEqual(surface.zoom, 0.5, accuracy: 1e-12)
    XCTAssertTrue(surface.atFit)
  }

  func testAFrameAlreadyAtItsActualSizeHasNoZoomIn() {
    var surface = surface(frame: (400, 300), viewport: (500, 400))
    // 400 wide in 500: its fit is 1.
    XCTAssertEqual(surface.minZoom, 1.25, accuracy: 1e-12, "the fit is the surface's, not the page's")
    var exact = ViewerZoom.Surface()
    exact.frameWidth = 400
    exact.frameHeight = 300
    exact.lay(viewportWidth: 400, viewportHeight: 300, fit: 1)
    XCTAssertFalse(exact.canZoom)
    exact.zoom(to: 3, aboutX: 200, y: 150)
    XCTAssertEqual(exact.zoom, 1, accuracy: 1e-12)
    // A fit larger than the actual size is the most it zooms to, too.
    XCTAssertFalse(surface.canZoom)
    surface.zoom(to: 9, aboutX: 250, y: 200)
    XCTAssertEqual(surface.zoom, 1.25, accuracy: 1e-12)
  }

  func testAZoomKeepsTheFramePointUnderThePointer() {
    var surface = surface()
    // The image point under (125, 100) before and after.
    func framePoint(_ s: ViewerZoom.Surface, _ x: Double, _ y: Double) -> (Double, Double) {
      ((x - s.panX) / s.zoom, (y - s.panY) / s.zoom)
    }
    let before = framePoint(surface, 125, 100)
    surface.zoom(to: 0.8, aboutX: 125, y: 100)
    let after = framePoint(surface, 125, 100)
    XCTAssertEqual(before.0, after.0, accuracy: 1e-9)
    XCTAssertEqual(before.1, after.1, accuracy: 1e-9)
  }

  func testItCanNeverBePannedFullyOutOfTheSurface() {
    var surface = surface()
    surface.zoom(to: 1, aboutX: 250, y: 200)
    // Larger than the surface: it covers it, at every extreme.
    surface.pan(by: 100_000, 100_000)
    XCTAssertEqual(surface.panX, 0, accuracy: 1e-9)
    XCTAssertEqual(surface.panY, 0, accuracy: 1e-9)
    surface.pan(by: -100_000, -100_000)
    XCTAssertEqual(surface.panX, 500 - 1000, accuracy: 1e-9)
    XCTAssertEqual(surface.panY, 400 - 800, accuracy: 1e-9)
    // Smaller than the surface across: centered, no panning there.
    var narrow = self.surface(frame: (200, 800), viewport: (500, 400))
    narrow.zoom(to: 1, aboutX: 250, y: 200)
    narrow.pan(by: 300, 0)
    XCTAssertEqual(narrow.panX, (500 - 200) / 2, accuracy: 1e-9)
  }

  func testAtItsFitItFollowsTheSurfaceAndZoomedItKeepsWhatItShows() {
    var surface = surface()
    // At the fit, the new fit.
    surface.resize(viewportWidth: 250, viewportHeight: 200, fit: 0.25)
    XCTAssertEqual(surface.zoom, 0.25, accuracy: 1e-12)
    XCTAssertTrue(surface.atFit)
    XCTAssertEqual(surface.panX, 0, accuracy: 1e-9)

    // Zoomed: the same zoom over the fit and the same point at the middle.
    var zoomed = self.surface()
    zoomed.zoom(to: 0.75, aboutX: 100, y: 100)
    let kept = zoomed.region
    XCTAssertNotNil(kept)
    zoomed.resize(viewportWidth: 400, viewportHeight: 320, fit: 0.4)
    XCTAssertFalse(zoomed.atFit, "a zoom is kept, not reset to the fit")
    XCTAssertEqual(zoomed.zoom, 0.4 * 1.5, accuracy: 1e-9, "1.5 times the fit before and after")
    let now = zoomed.region
    XCTAssertEqual(now?.centerX ?? 0, kept?.centerX ?? 1, accuracy: 1e-9)
    XCTAssertEqual(now?.centerY ?? 0, kept?.centerY ?? 1, accuracy: 1e-9)
  }

  func testAKeptZoomIsClampedWhenTheFitGrowsPastIt() {
    var zoomed = surface()
    zoomed.zoom(to: 1, aboutX: 250, y: 200)
    // The surface grows until the whole image fits at its actual size.
    zoomed.resize(viewportWidth: 1000, viewportHeight: 800, fit: 1)
    XCTAssertEqual(zoomed.zoom, 1, accuracy: 1e-12)
    XCTAssertTrue(zoomed.atFit)
    XCTAssertFalse(zoomed.canZoom)
  }

  func testARegionRoundTripsThroughTheSurface() {
    var surface = surface()
    surface.zoom(to: 0.9, aboutX: 400, y: 100)
    guard let region = surface.region else { return XCTFail("a region once it has a size") }
    var other = self.surface()
    other.show(region: region)
    XCTAssertEqual(other.zoom, surface.zoom, accuracy: 1e-9)
    XCTAssertEqual(other.panX, surface.panX, accuracy: 1e-6)
    XCTAssertEqual(other.panY, surface.panY, accuracy: 1e-6)
    XCTAssertEqual(region.maxScale, 2, accuracy: 1e-12, "the actual size over a fit of 0.5")
  }

  func testWithNoFrameThereIsNoRegionAndNoRoom() {
    let surface = ViewerZoom.Surface()
    XCTAssertNil(surface.region)
    XCTAssertFalse(surface.canZoom)
  }

  // MARK: - The zoom kept across images (user, 2026-10-30)

  func testTheScaleIsTheZoomOverTheFit() {
    var surface = surface()
    XCTAssertEqual(surface.scale, 1, accuracy: 1e-12, "at the fit")
    surface.zoom(to: 1, aboutX: 250, y: 200)
    XCTAssertEqual(surface.scale, 2, accuracy: 1e-12, "the actual size over a fit of 0.5")
    XCTAssertEqual(surface.scale, surface.region?.scale ?? 0, accuracy: 1e-12, "the same scale a region carries")
    XCTAssertEqual(ViewerZoom.Surface().scale, 1, accuracy: 1e-12, "no fit yet: at it")
  }

  func testLaidAtAScaleTheNextFrameKeepsTheZoomOverItsOwnFit() {
    // A landscape page zoomed to 1.5 times its fit, then a portrait page
    // of another resolution laid at the kept scale: 1.5 times its own fit,
    // not the same pixels per image pixel.
    var landscape = surface()
    landscape.zoom(to: 0.75, aboutX: 100, y: 100)
    let kept = landscape.scale
    XCTAssertEqual(kept, 1.5, accuracy: 1e-12)
    var portrait = ViewerZoom.Surface()
    portrait.frameWidth = 800
    portrait.frameHeight = 1200
    let fit = ViewerZoom.Surface.fit(frameWidth: 800, frameHeight: 1200, viewportWidth: 500, viewportHeight: 400)
    XCTAssertEqual(fit, 400.0 / 1200.0, accuracy: 1e-12)
    portrait.lay(viewportWidth: 500, viewportHeight: 400, fit: fit, scale: kept)
    XCTAssertEqual(portrait.scale, 1.5, accuracy: 1e-9)
    XCTAssertEqual(portrait.zoom, fit * 1.5, accuracy: 1e-9)
    XCTAssertNotEqual(portrait.zoom, landscape.zoom, "a zoom over the fit, not an absolute one")
    XCTAssertFalse(portrait.atFit)
    // Centered: narrower than the surface, it stands in the middle across;
    // taller, its middle at the surface's.
    XCTAssertEqual(portrait.panX, (500 - 800 * portrait.zoom) / 2, accuracy: 1e-9)
    XCTAssertEqual(portrait.panY, (400 - 1200 * portrait.zoom) / 2, accuracy: 1e-9)
    // And where the kept pan would leave a gap, none: centered is inside.
    var clamped = portrait
    clamped.clampPan()
    XCTAssertEqual(clamped.panX, portrait.panX, accuracy: 1e-9)
    XCTAssertEqual(clamped.panY, portrait.panY, accuracy: 1e-9)
  }

  func testAScaleAtOrUnderTheFitLaysItAtTheFitAndOneTooLargeAtTheActualSize() {
    var atFit = ViewerZoom.Surface()
    atFit.frameWidth = 1000
    atFit.frameHeight = 800
    atFit.lay(viewportWidth: 500, viewportHeight: 400, fit: 0.5, scale: 0.4)
    XCTAssertEqual(atFit.zoom, 0.5, accuracy: 1e-12, "never below the fit")
    XCTAssertTrue(atFit.atFit)
    atFit.lay(viewportWidth: 500, viewportHeight: 400, fit: 0.5, scale: 1)
    XCTAssertTrue(atFit.atFit, "a scale of 1 is the fit")
    atFit.lay(viewportWidth: 500, viewportHeight: 400, fit: 0.5, scale: nil)
    XCTAssertTrue(atFit.atFit, "none kept: the fit")
    var past = ViewerZoom.Surface()
    past.frameWidth = 1000
    past.frameHeight = 800
    past.lay(viewportWidth: 500, viewportHeight: 400, fit: 0.5, scale: 10)
    XCTAssertEqual(past.zoom, 1, accuracy: 1e-12, "no further than the actual size")
    XCTAssertFalse(past.atFit)
    XCTAssertEqual(past.scale, 2, accuracy: 1e-12)
  }

  func testAFitLargerThanTheActualSizeTakesAnyScaleToTheFit() {
    // A small image in a large surface: its fit is past its actual size, so
    // the fit is all the zoom it has, whatever scale was kept.
    var small = ViewerZoom.Surface()
    small.frameWidth = 400
    small.frameHeight = 300
    small.lay(viewportWidth: 1000, viewportHeight: 750, fit: 2.5, scale: 1.5)
    XCTAssertEqual(small.zoom, 2.5, accuracy: 1e-12)
    XCTAssertTrue(small.atFit)
    XCTAssertEqual(small.scale, 1, accuracy: 1e-12)
  }

  func testNoSurfaceZoomsOutPastItsFit() {
    // The scan included (user, 2026-11-01): its least zoom is its fit,
    // the whole image fitting the surface exactly.
    var surface = surface()
    surface.zoom(to: 0.8, aboutX: 250, y: 200)
    surface.zoom(to: 0.1, aboutX: 250, y: 200)
    XCTAssertEqual(surface.zoom, 0.5, accuracy: 1e-12)
    XCTAssertTrue(surface.atFit)
    XCTAssertEqual(surface.scale, 1, accuracy: 1e-12)
    // A kept scale under 1 (a session from before) lays at the fit.
    surface.lay(viewportWidth: 500, viewportHeight: 400, fit: 0.5, scale: 0.6)
    XCTAssertEqual(surface.zoom, 0.5, accuracy: 1e-12)
    XCTAssertTrue(surface.atFit)
  }

  func testALayoutFloorIsNeverPastItsValueAndWithinA64th() {
    // Hamlet Q1's title page at its fit, its pane 470.719 high inside.
    let room = 470.719
    let laid = ViewerZoom.layoutFloor(room)
    XCTAssertLessThanOrEqual(laid, room)
    XCTAssertLessThan(room - laid, 1.0 / 64)
    XCTAssertEqual(laid * 64, (laid * 64).rounded(), accuracy: 1e-9, "a whole number of 64ths")
    XCTAssertEqual(ViewerZoom.layoutFloor(456), 456, accuracy: 1e-12)
  }

  func testZeroZoomAndZeroFrameNeverProduceNaNOrInfinity() {
    var surface = ViewerZoom.Surface()
    surface.frameWidth = 1000
    surface.frameHeight = 800
    surface.viewportWidth = 500
    surface.viewportHeight = 400
    surface.minZoom = 0.5
    surface.zoom = 0
    XCTAssertNil(surface.region)
    surface.zoom(to: 0.75, aboutX: 250, y: 200)
    XCTAssertTrue(surface.panX.isFinite)
    XCTAssertTrue(surface.panY.isFinite)
    XCTAssertEqual(surface.zoom, 0.75, accuracy: 1e-12)
    XCTAssertEqual(ViewerZoom.Surface.fit(frameWidth: 0, frameHeight: 800, viewportWidth: 500, viewportHeight: 400), 1)
  }

  func testResizeWithUpdatedFrameGeometrySyncsViewportAndAtFit() {
    var graph = ViewerZoom.Surface()
    graph.zoomCeiling = 4.0
    graph.frameWidth = 1000
    graph.frameHeight = 600
    let initialFit = min(1.0, min(500.0 / 1000.0, 300.0 / 600.0))
    graph.lay(viewportWidth: 500, viewportHeight: 300, fit: initialFit)
    XCTAssertTrue(graph.atFit)

    // Zoom in to 2x fit while centered off-axis, then reflow to taller frame & wider viewport.
    graph.zoom(to: initialFit * 2.0, aboutX: 150, y: 100)
    XCTAssertFalse(graph.atFit)
    let beforeRegion = graph.region
    XCTAssertNotNil(beforeRegion)

    let nextW = 1000.0
    let nextH = 750.0
    let nextVW = 600.0
    let nextVH = 375.0
    let nextFit = min(1.0, min(nextVW / nextW, nextVH / nextH))
    graph.resize(frameWidth: nextW, frameHeight: nextH, viewportWidth: nextVW, viewportHeight: nextVH, fit: nextFit)

    XCTAssertEqual(graph.frameWidth, nextW, accuracy: 1e-12)
    XCTAssertEqual(graph.frameHeight, nextH, accuracy: 1e-12)
    XCTAssertEqual(graph.viewportWidth, nextVW, accuracy: 1e-12)
    XCTAssertEqual(graph.viewportHeight, nextVH, accuracy: 1e-12)
    XCTAssertEqual(graph.minZoom, nextFit, accuracy: 1e-12)
    XCTAssertFalse(graph.atFit)
    XCTAssertEqual(graph.scale, 2.0, accuracy: 1e-9)
    let afterRegion = graph.region
    XCTAssertEqual(afterRegion?.centerX ?? 0, beforeRegion?.centerX ?? 1, accuracy: 1e-9)
    XCTAssertEqual(afterRegion?.centerY ?? 0, beforeRegion?.centerY ?? 1, accuracy: 1e-9)

    // When a reflow/resize grows fit up to the zoom ceiling, atFit returns to true cleanly.
    var bounded = ViewerZoom.Surface()
    bounded.frameWidth = 1000
    bounded.frameHeight = 800
    bounded.lay(viewportWidth: 500, viewportHeight: 400, fit: 0.5)
    bounded.zoom(to: 0.8, aboutX: 250, y: 200)
    XCTAssertFalse(bounded.atFit)
    bounded.resize(frameWidth: 800, frameHeight: 600, viewportWidth: 800, viewportHeight: 600, fit: 1.0)
    XCTAssertTrue(bounded.atFit)
    XCTAssertEqual(bounded.zoom, 1.0, accuracy: 1e-12)
    XCTAssertEqual(bounded.viewportWidth, 800, accuracy: 1e-12)
    XCTAssertEqual(bounded.viewportHeight, 600, accuracy: 1e-12)
    XCTAssertEqual(bounded.panX, 0, accuracy: 1e-9)
    XCTAssertEqual(bounded.panY, 0, accuracy: 1e-9)
  }

  func testFullscreenRefitPostClampRegionKeepsFrameAndParseScaleSynchronized() throws {
    // Before fullscreen: 2000×1600 frame in 500×400 viewport -> fit = 0.25; zoomed to 2× fit (0.5).
    var frame = surface(frame: (2000, 1600), viewport: (500, 400))
    frame.zoom(to: 0.5, aboutX: 180, y: 120)
    let kept = try XCTUnwrap(frame.region)
    XCTAssertEqual(kept.scale, 2.0, accuracy: 1e-9)

    // Doubling viewport to 1000×800 raises fit to 0.5; Frame stays at 2× fit (zoom = 1.0).
    let doubledFit = ViewerZoom.Surface.fit(frameWidth: 2000, frameHeight: 1600, viewportWidth: 1000, viewportHeight: 800)
    frame.refitPreservingRegion(kept, viewportWidth: 1000, viewportHeight: 800, fit: doubledFit)
    let postDoubled = try XCTUnwrap(frame.region)
    XCTAssertEqual(postDoubled.scale, 2.0, accuracy: 1e-9)
    XCTAssertEqual(postDoubled.centerX, kept.centerX, accuracy: 1e-9)
    XCTAssertEqual(postDoubled.centerY, kept.centerY, accuracy: 1e-9)
    // Remeasured Parse fit doubles from 0.5 to 1.0; applying postDoubled.scale keeps Parse at 2× fit (2.0),
    // whereas ordinary pageZoom with stored absolute zoom 1.0 would drop Parse to 1× fit (1.0).
    let parseFitBefore = 0.5
    let parseFitAfter = 1.0
    let syncedParseZoom = parseFitAfter * postDoubled.scale
    XCTAssertEqual(syncedParseZoom / parseFitAfter, postDoubled.scale, accuracy: 1e-9)
    XCTAssertEqual(
      ViewerZoom.pageZoom(
        requested: parseFitBefore * 2.0, atFit: false, inherited: (parseFitBefore * 2.0, false),
        fit: parseFitAfter, maximum: parseFitAfter * postDoubled.maxScale,
        previous: parseFitBefore * 2.0, span: 1000, anchored: false),
      parseFitAfter, accuracy: 1e-9)

    // Growing viewport further to 1600×1280 raises fit to 0.8 (maxScale = 1.25); post-clamp region clamps scale to 1.25.
    let largeFit = ViewerZoom.Surface.fit(frameWidth: 2000, frameHeight: 1600, viewportWidth: 1600, viewportHeight: 1280)
    frame.refitPreservingRegion(kept, viewportWidth: 1600, viewportHeight: 1280, fit: largeFit)
    let postClamped = try XCTUnwrap(frame.region)
    XCTAssertEqual(postClamped.scale, 1.25, accuracy: 1e-9)
    XCTAssertEqual(frame.zoom, 1.0, accuracy: 1e-9)
  }

  func testTwoFingerPinchTranslatesZoomedSurfaceWhenCentroidMovesWithoutScaling() throws {
    var s = surface(frame: (2000, 1600), viewport: (500, 400))
    s.zoom(to: 1.0, aboutX: 250, y: 200)
    let startPanX = s.panX
    let startPanY = s.panY
    let startCenter = (x: 200.0, y: 180.0)
    let pinch = try XCTUnwrap(
      ViewerZoom.TouchPinch(
        distance: 100, zoom: s.zoom,
        contentX: (startCenter.x - s.panX) / s.zoom,
        contentY: (startCenter.y - s.panY) / s.zoom,
        centerX: startCenter.x, centerY: startCenter.y))

    // Translate both fingers +50px right and -30px up with unchanged separation.
    let targetZoom = try XCTUnwrap(pinch.zoom(forDistance: 100))
    s.pinch(
      to: targetZoom, contentX: pinch.contentX, contentY: pinch.contentY,
      toX: startCenter.x + 50, y: startCenter.y - 30)

    XCTAssertEqual(s.zoom, 1.0, accuracy: 1e-12)
    XCTAssertEqual(s.panX, startPanX + 50, accuracy: 1e-9)
    XCTAssertEqual(s.panY, startPanY - 30, accuracy: 1e-9)
    // The original content point stays directly beneath the translated centroid.
    XCTAssertEqual(s.panX + pinch.contentX * s.zoom, startCenter.x + 50, accuracy: 1e-9)
    XCTAssertEqual(s.panY + pinch.contentY * s.zoom, startCenter.y - 30, accuracy: 1e-9)
  }

  func testTwoFingerPinchKeepsInitialContentPointUnderMovingCentroidAcrossScaleAndClamp() throws {
    var s = surface(frame: (2000, 1600), viewport: (500, 400))
    s.zoom(to: 0.5, aboutX: 250, y: 200)
    let startCenter = (x: 220.0, y: 190.0)
    let pinch = try XCTUnwrap(
      ViewerZoom.TouchPinch(
        distance: 100, zoom: s.zoom,
        contentX: (startCenter.x - s.panX) / s.zoom,
        contentY: (startCenter.y - s.panY) / s.zoom,
        centerX: startCenter.x, centerY: startCenter.y))

    // Simultaneous 1.6x zoom and (+40, -25) centroid translation.
    let scaledZoom = try XCTUnwrap(pinch.zoom(forDistance: 160))
    s.pinch(
      to: scaledZoom, contentX: pinch.contentX, contentY: pinch.contentY,
      toX: startCenter.x + 40, y: startCenter.y - 25)
    XCTAssertEqual(s.zoom, 0.8, accuracy: 1e-9)
    XCTAssertEqual(s.panX + pinch.contentX * s.zoom, startCenter.x + 40, accuracy: 1e-9)
    XCTAssertEqual(s.panY + pinch.contentY * s.zoom, startCenter.y - 25, accuracy: 1e-9)

    // Pushing past maxZoom (1.0) clamps zoom and still tracks the moving centroid using actual clamped zoom.
    let overscaled = try XCTUnwrap(pinch.zoom(forDistance: 300))
    s.pinch(
      to: overscaled, contentX: pinch.contentX, contentY: pinch.contentY,
      toX: startCenter.x + 70, y: startCenter.y + 10)
    XCTAssertEqual(s.zoom, 1.0, accuracy: 1e-9)
    XCTAssertEqual(s.panX + pinch.contentX * s.zoom, startCenter.x + 70, accuracy: 1e-9)
    XCTAssertEqual(s.panY + pinch.contentY * s.zoom, startCenter.y + 10, accuracy: 1e-9)
  }

  func testScrollAnchorTracksCentroidDisplacementWithAndWithoutScaleChange() throws {
    let stationary = ViewerZoom.ScrollAnchor(at: (120, 80))
    XCTAssertFalse(stationary.moved)

    // Capture content point at zoom 1.0, scroll (200, 150), offset (-200, -150), centroid (100, 100).
    let content = try XCTUnwrap(
      ViewerZoom.pagePoint(offset: (-200, -150), screen: (1, 1), anchor: (100, 100), zoom: 1.0))
    XCTAssertEqual(content.0, 300, accuracy: 1e-9)
    XCTAssertEqual(content.1, 250, accuracy: 1e-9)

    // Pure centroid translation (+50, -20) with no zoom change decreases scrollLeft by 50 and increases scrollTop by 20.
    let translated = ViewerZoom.ScrollAnchor(from: (100, 100), to: (150, 80), contentPoint: content)
    XCTAssertTrue(translated.moved)
    let panScroll = ViewerZoom.pageScroll(
      fits: false, previous: (200, 150), current: (200, 150),
      offset: (-200, -150), screen: (1, 1),
      anchor: translated.to, point: translated.contentPoint, zoom: 1.0)
    XCTAssertEqual(panScroll.x, 150, accuracy: 1e-9)
    XCTAssertEqual(panScroll.y, 170, accuracy: 1e-9)

    // Simultaneous 2x zoom and (+50, -20) centroid translation places content (300, 250) at (150, 80).
    let zoomPanScroll = ViewerZoom.pageScroll(
      fits: false, previous: (200, 150), current: (200, 150),
      offset: (-200, -150), screen: (1, 1),
      anchor: translated.to, point: translated.contentPoint, zoom: 2.0)
    XCTAssertEqual(zoomPanScroll.x, 450, accuracy: 1e-9)
    XCTAssertEqual(zoomPanScroll.y, 420, accuracy: 1e-9)
  }

  func testDesiredScaleSurvivesTransientResizeClampAndClearsOnExplicitZoomOut() throws {
    // 1000×800 image in 500×400 viewport -> fit = 0.5; user zooms to 2× fit (1.0).
    var s = surface(frame: (1000, 800), viewport: (500, 400))
    XCTAssertNil(s.desiredScale)
    s.zoom(to: 1.0, aboutX: 180, y: 120)
    XCTAssertEqual(s.desiredScale ?? 0, 2.0, accuracy: 1e-9)
    XCTAssertFalse(s.atFit)

    // Viewport grows until the entire image fits at actual size (fit = 1.0 == maxZoom).
    // Display clamps to fit (`atFit == true`), but `desiredScale` remains 2.0.
    s.resize(viewportWidth: 1000, viewportHeight: 800, fit: 1.0)
    XCTAssertEqual(s.zoom, 1.0, accuracy: 1e-12)
    XCTAssertTrue(s.atFit)
    XCTAssertEqual(s.desiredScale ?? 0, 2.0, accuracy: 1e-9)

    // Shrinking back (e.g. exiting fullscreen) restores 2× fit automatically.
    s.resize(viewportWidth: 500, viewportHeight: 400, fit: 0.5)
    XCTAssertEqual(s.zoom, 1.0, accuracy: 1e-9)
    XCTAssertEqual(s.scale, 2.0, accuracy: 1e-9)
    XCTAssertFalse(s.atFit)
    XCTAssertEqual(s.desiredScale ?? 0, 2.0, accuracy: 1e-9)

    // `refitPreservingRegion` after a transient resize clamp still restores `desiredScale`
    // and the captured pre-clamp focus center (Escape-exit fullscreen race).
    let preExitRegion = ViewerZoom.Region(centerX: 0.25, centerY: 0.3, scale: 2.0, maxScale: 2.0)
    s.resize(viewportWidth: 1200, viewportHeight: 960, fit: 1.2)
    XCTAssertTrue(s.atFit)
    XCTAssertEqual(s.desiredScale ?? 0, 2.0, accuracy: 1e-9)
    s.refitPreservingRegion(preExitRegion, viewportWidth: 500, viewportHeight: 400, fit: 0.5)
    XCTAssertEqual(s.zoom, 1.0, accuracy: 1e-9)
    XCTAssertFalse(s.atFit)
    let restored = try XCTUnwrap(s.region)
    XCTAssertEqual(restored.centerX, 0.25, accuracy: 1e-6)
    XCTAssertEqual(restored.centerY, 0.3, accuracy: 1e-6)

    // Explicit user zoom-out to fit clears `desiredScale`, so future resizes stay at fit.
    s.zoom(to: 0.5, aboutX: 250, y: 200)
    XCTAssertTrue(s.atFit)
    XCTAssertNil(s.desiredScale)
    s.resize(viewportWidth: 1000, viewportHeight: 800, fit: 1.0)
    s.resize(viewportWidth: 500, viewportHeight: 400, fit: 0.5)
    XCTAssertTrue(s.atFit)
    XCTAssertEqual(s.zoom, 0.5, accuracy: 1e-12)
    XCTAssertNil(s.desiredScale)

    // Two-finger pinch zooming in sets `desiredScale`; pinching out to fit clears it.
    s.pinch(to: 0.8, contentX: 500, contentY: 400, toX: 250, y: 200)
    XCTAssertEqual(s.desiredScale ?? 0, 1.6, accuracy: 1e-9)
    s.pinch(to: 0.4, contentX: 500, contentY: 400, toX: 250, y: 200)
    XCTAssertTrue(s.atFit)
    XCTAssertNil(s.desiredScale)
  }

  func testZeroAndNonFiniteVerticalWheelDeltasPreserveDesiredScaleDuringTemporaryFitClamp() {
    // Horizontal-only and non-finite vertical deltas return nil before preventing default or mutating zoom.
    XCTAssertNil(ViewerZoom.wheelZoomFactor(deltaY: 0, deltaMode: 0, viewportHeight: 800))
    XCTAssertNil(ViewerZoom.wheelZoomFactor(deltaY: -0.0, deltaMode: 1, viewportHeight: 800))
    XCTAssertNil(ViewerZoom.wheelZoomFactor(deltaY: 0, deltaMode: 2, viewportHeight: 800))
    XCTAssertNil(ViewerZoom.wheelZoomFactor(deltaY: .nan, deltaMode: 0, viewportHeight: 800))
    XCTAssertNil(ViewerZoom.wheelZoomFactor(deltaY: .infinity, deltaMode: 0, viewportHeight: 800))
    XCTAssertNil(ViewerZoom.wheelZoomFactor(deltaY: -.infinity, deltaMode: 1, viewportHeight: 800))

    // Simulate a 2x zoom preference temporarily clamped to fit on a page that fits at actual size.
    var s = surface(frame: (1000, 800), viewport: (500, 400))
    s.zoom(to: 1.0, aboutX: 250, y: 200)
    XCTAssertEqual(s.desiredScale ?? 0, 2.0, accuracy: 1e-9)
    s.resize(viewportWidth: 1000, viewportHeight: 800, fit: 1.0)
    XCTAssertTrue(s.atFit)
    XCTAssertEqual(s.desiredScale ?? 0, 2.0, accuracy: 1e-9)

    // Horizontal-only wheel event (deltaY == 0) is ignored and must not clear desiredScale.
    if let factor = ViewerZoom.wheelZoomFactor(deltaY: 0, deltaMode: 0, viewportHeight: 800) {
      s.zoom(to: s.zoom * factor, aboutX: 500, y: 400)
    }
    XCTAssertEqual(s.desiredScale ?? 0, 2.0, accuracy: 1e-9)

    // Returning to a larger scan / smaller viewport restores 2x fit intact.
    s.resize(viewportWidth: 500, viewportHeight: 400, fit: 0.5)
    XCTAssertEqual(s.scale, 2.0, accuracy: 1e-9)
    XCTAssertEqual(s.desiredScale ?? 0, 2.0, accuracy: 1e-9)
  }

  func testDetachedTextPaneResizeFullHalfFullPreservesNormalizedCenterWithoutEnqueuingSync() throws {
    // 1000x1000 page in a 500x500 pane at relative scale 2 (zoom = 1.0):
    // centered at (0.5, 0.5) with scroll (250, 250), plus an asymmetric center (0.35, 0.65) with scroll (100, 400).
    let scenarios: [(cx: Double, cy: Double, fullScrollX: Double, fullScrollY: Double, halfScrollX: Double, halfScrollY: Double)] = [
      (0.5, 0.5, 250, 250, 125, 125),
      (0.35, 0.65, 100, 400, 50, 200),
    ]
    var pendingSync = ViewerZoom.PendingMatch()

    for scenario in scenarios {
      // Capture normalized center at full 500x500 viewport.
      let captured = try XCTUnwrap(
        ViewerZoom.DetachedPageCenter.capture(
          layerID: 77,
          offset: (-scenario.fullScrollX, -scenario.fullScrollY),
          extent: (1000, 1000),
          screen: (1, 1),
          inset: (0, 0),
          viewport: (500, 500)))
      XCTAssertEqual(captured.centerX, scenario.cx, accuracy: 1e-9)
      XCTAssertEqual(captured.centerY, scenario.cy, accuracy: 1e-9)

      // Halve pane to 250x250 (zoom halves to 0.5 -> rendered size 500x500);
      // old scroll offset is currently still at fullScroll before restoration.
      let halfAxes = (
        x: ViewerZoom.PageAxis(
          offset: -scenario.fullScrollX, extent: 500, screenScale: 1, inset: 0, viewport: 250),
        y: ViewerZoom.PageAxis(
          offset: -scenario.fullScrollY, extent: 500, screenScale: 1, inset: 0, viewport: 250)
      )
      let halfScroll = ViewerZoom.pageScroll(
        fits: false,
        previous: (scenario.fullScrollX, scenario.fullScrollY),
        current: (scenario.fullScrollX, scenario.fullScrollY),
        offset: nil, screen: (1, 1), anchor: nil, point: nil, zoom: 0.5,
        restoreCenter: (captured.centerX, captured.centerY),
        axes: halfAxes)
      XCTAssertEqual(halfScroll.x, scenario.halfScrollX, accuracy: 1e-9)
      XCTAssertEqual(halfScroll.y, scenario.halfScrollY, accuracy: 1e-9)
      XCTAssertEqual((halfScroll.x + 125) / 500, scenario.cx, accuracy: 1e-9)
      XCTAssertEqual((halfScroll.y + 125) / 500, scenario.cy, accuracy: 1e-9)

      // Resize back to full 500x500 (zoom restores to 1.0 -> rendered size 1000x1000);
      // even if the browser clamped scroll to (0, 0) during expansion, both fractions restore cleanly.
      let fullAxes = (
        x: ViewerZoom.PageAxis(offset: 0, extent: 1000, screenScale: 1, inset: 0, viewport: 500),
        y: ViewerZoom.PageAxis(offset: 0, extent: 1000, screenScale: 1, inset: 0, viewport: 500)
      )
      let restoredFull = ViewerZoom.pageScroll(
        fits: false,
        previous: (0, 0),
        current: (0, 0),
        offset: nil, screen: (1, 1), anchor: nil, point: nil, zoom: 1.0,
        restoreCenter: (captured.centerX, captured.centerY),
        axes: fullAxes)
      XCTAssertEqual(restoredFull.x, scenario.fullScrollX, accuracy: 1e-9)
      XCTAssertEqual(restoredFull.y, scenario.fullScrollY, accuracy: 1e-9)
      XCTAssertEqual((restoredFull.x + 250) / 1000, scenario.cx, accuracy: 1e-9)
      XCTAssertEqual((restoredFull.y + 250) / 1000, scenario.cy, accuracy: 1e-9)
    }

    XCTAssertNil(pendingSync.take(), "Passive detached center restoration must not enqueue into gesture sync")
  }

  func testLocalAnchorCompensatesForScreenScaleAndNormalizesWheelDelta() {
    // Under a 0.5× ancestor FLIP transform (`boxWidth = 400`, `offsetWidth = 800`),
    // a pointer at `clientX = 300` (midpoint of `box` starting at `x = 100`) maps to
    // layout coordinate `400`, not `200`.
    let scaled = ViewerZoom.localAnchor(
      clientX: 300, clientY: 200,
      boxX: 100, boxY: 50, boxWidth: 400, boxHeight: 300,
      offsetWidth: 800, offsetHeight: 600)
    XCTAssertEqual(scaled.x, 400, accuracy: 1e-9)
    XCTAssertEqual(scaled.y, 300, accuracy: 1e-9)

    // Subpixel difference <= 1px is treated as untransformed (`scale = 1`).
    let untransformed = ViewerZoom.localAnchor(
      clientX: 250, clientY: 170,
      boxX: 100, boxY: 50, boxWidth: 800.4, boxHeight: 599.6,
      offsetWidth: 800, offsetHeight: 600)
    XCTAssertEqual(untransformed.x, 150, accuracy: 1e-9)
    XCTAssertEqual(untransformed.y, 120, accuracy: 1e-9)

    // Non-finite pointer coordinates center in layout dimensions.
    let touchCenter = ViewerZoom.localAnchor(
      clientX: .nan, clientY: .nan,
      boxX: 100, boxY: 50, boxWidth: 400, boxHeight: 300,
      offsetWidth: 800, offsetHeight: 600)
    XCTAssertEqual(touchCenter.x, 400, accuracy: 1e-9)
    XCTAssertEqual(touchCenter.y, 300, accuracy: 1e-9)

    // Wheel deltaMode normalization: 0 = pixels, 1 = lines × 16, 2 = pages × viewportHeight.
    XCTAssertEqual(ViewerZoom.normalizedWheelDelta(24, deltaMode: 0, viewportHeight: 800), 24, accuracy: 1e-9)
    XCTAssertEqual(ViewerZoom.normalizedWheelDelta(3, deltaMode: 1, viewportHeight: 800), 48, accuracy: 1e-9)
    XCTAssertEqual(ViewerZoom.normalizedWheelDelta(-1, deltaMode: 2, viewportHeight: 800), -800, accuracy: 1e-9)
    XCTAssertEqual(ViewerZoom.normalizedWheelDelta(1, deltaMode: 2, viewportHeight: 0), 600, accuracy: 1e-9)
    XCTAssertEqual(ViewerZoom.normalizedWheelDelta(.nan, deltaMode: 1, viewportHeight: 800), 0, accuracy: 1e-9)
  }

  func testDesiredCenterSurvivesFullscreenRoundTripAndPassiveEdgeClamps() throws {
    // 1. Fullscreen round trip where fullscreen clamps zoom to fit and pan to (0.5, 0.5).
    var s = surface(frame: (1000, 800), viewport: (500, 400))
    s.zoom(to: 1.0, aboutX: 250, y: 200)
    // Pan explicitly to inspect the top-left corner (centerX = 0.25, centerY = 0.25).
    s.pan(by: 250, 200)
    let beforeEnter = try XCTUnwrap(s.region)
    XCTAssertEqual(beforeEnter.centerX, 0.25, accuracy: 1e-6)
    XCTAssertEqual(beforeEnter.centerY, 0.25, accuracy: 1e-6)
    XCTAssertEqual(s.desiredCenterX ?? -1, 0.25, accuracy: 1e-6)
    XCTAssertEqual(s.desiredCenterY ?? -1, 0.25, accuracy: 1e-6)

    // Enter fullscreen (1200×960 -> fit = 1.2 == maxZoom): display clamps pan to center (0.5, 0.5).
    s.refitPreservingRegion(beforeEnter, viewportWidth: 1200, viewportHeight: 960, fit: 1.2)
    let inFullscreen = try XCTUnwrap(s.region)
    XCTAssertTrue(s.atFit)
    XCTAssertEqual(inFullscreen.centerX, 0.5, accuracy: 1e-6)
    XCTAssertEqual(inFullscreen.centerY, 0.5, accuracy: 1e-6)
    // Preserved desired center and desiredRegion remain at (0.25, 0.25).
    XCTAssertEqual(s.desiredCenterX ?? -1, 0.25, accuracy: 1e-6)
    XCTAssertEqual(s.desiredCenterY ?? -1, 0.25, accuracy: 1e-6)
    let desiredInFullscreen = try XCTUnwrap(s.desiredRegion)
    XCTAssertEqual(desiredInFullscreen.centerX, 0.25, accuracy: 1e-6)
    XCTAssertEqual(desiredInFullscreen.centerY, 0.25, accuracy: 1e-6)
    XCTAssertEqual(desiredInFullscreen.scale, 2.0, accuracy: 1e-6)

    // Exit fullscreen back to 500×400—even if caller hands back clamped `inFullscreen` region,
    // both `desiredScale` and `(0.25, 0.25)` restore cleanly instead of jumping to 50%.
    s.refitPreservingRegion(inFullscreen, viewportWidth: 500, viewportHeight: 400, fit: 0.5)
    let afterExit = try XCTUnwrap(s.region)
    XCTAssertFalse(s.atFit)
    XCTAssertEqual(afterExit.scale, 2.0, accuracy: 1e-6)
    XCTAssertEqual(afterExit.centerX, 0.25, accuracy: 1e-6)
    XCTAssertEqual(afterExit.centerY, 0.25, accuracy: 1e-6)

    // 2. Partial edge clamp in wide fullscreen (2000×2000 at 3× in 400×400 -> centerX = 0.15;
    //    entering 1200×900 clamps live centerX to 0.30, exiting back restores 0.15).
    var edge = surface(frame: (2000, 2000), viewport: (400, 400))
    edge.show(region: ViewerZoom.Region(centerX: 0.15, centerY: 0.20, scale: 3.0, maxScale: 5.0))
    XCTAssertEqual(edge.desiredCenterX ?? -1, 0.15, accuracy: 1e-6)
    XCTAssertEqual(edge.desiredCenterY ?? -1, 0.20, accuracy: 1e-6)

    edge.resize(viewportWidth: 1200, viewportHeight: 900, fit: 0.45)
    let clampedWide = try XCTUnwrap(edge.region)
    XCTAssertEqual(clampedWide.centerX, 0.30, accuracy: 1e-6)
    XCTAssertEqual(edge.desiredCenterX ?? -1, 0.15, accuracy: 1e-6)

    edge.resize(viewportWidth: 400, viewportHeight: 400, fit: 0.2)
    let restoredEdge = try XCTUnwrap(edge.region)
    XCTAssertEqual(restoredEdge.centerX, 0.15, accuracy: 1e-6)
    XCTAssertEqual(restoredEdge.centerY, 0.20, accuracy: 1e-6)

    // 3. Explicit user pan while in fullscreen updates desiredCenter and persists across exit.
    edge.refitPreservingRegion(edge.desiredRegion, viewportWidth: 800, viewportHeight: 800, fit: 0.4)
    edge.pan(by: -1200, -1200)
    let pannedInFS = try XCTUnwrap(edge.region)
    XCTAssertGreaterThan(pannedInFS.centerX, 0.7)
    XCTAssertEqual(edge.desiredCenterX ?? -1, pannedInFS.centerX, accuracy: 1e-6)
    edge.refitPreservingRegion(edge.desiredRegion, viewportWidth: 400, viewportHeight: 400, fit: 0.2)
    let afterPannedExit = try XCTUnwrap(edge.region)
    XCTAssertEqual(afterPannedExit.centerX, pannedInFS.centerX, accuracy: 1e-6)
    XCTAssertEqual(afterPannedExit.centerY, pannedInFS.centerY, accuracy: 1e-6)

    // 4. Explicit reset to fit and fresh page `lay` clear desiredCenter.
    edge.zoom(to: 0.2, aboutX: 200, y: 200)
    XCTAssertNil(edge.desiredScale)
    XCTAssertNil(edge.desiredCenterX)
    XCTAssertNil(edge.desiredCenterY)

    edge.show(region: ViewerZoom.Region(centerX: 0.25, centerY: 0.75, scale: 2.0, maxScale: 5.0))
    XCTAssertNotNil(edge.desiredCenterX)
    edge.lay(viewportWidth: 400, viewportHeight: 400, fit: 0.2, scale: 2.0)
    XCTAssertNil(edge.desiredCenterX)
    XCTAssertNil(edge.desiredCenterY)
  }

  func testScaleBoxHorizontalMarginReservesLeftOverhangWithoutClipping() {
    // No overhang matches classic centering and clamps to 0 when overflowing.
    XCTAssertEqual(ViewerZoom.scaleBoxMinMarginX(leftOverhang: 0, zoom: 1.5), 0)
    XCTAssertEqual(
      ViewerZoom.scaleBoxHorizontalMargin(scaleBoxWidth: 400, centerWidth: 600, minMarginX: 0), 100)
    XCTAssertEqual(
      ViewerZoom.scaleBoxHorizontalMargin(scaleBoxWidth: 700, centerWidth: 600, minMarginX: 0), 0)

    // With 32px unscaled left overhang at zoom 1.5 -> minMarginX = 48px.
    let minX = ViewerZoom.scaleBoxMinMarginX(leftOverhang: 32, zoom: 1.5)
    XCTAssertEqual(minX, 48)
    // Zoomed past viewport width (`scaleBoxWidth > centerWidth`): keeps 48px margin so
    // overhanging children stay at x >= 0 inside the LTR scrollport.
    XCTAssertEqual(
      ViewerZoom.scaleBoxHorizontalMargin(scaleBoxWidth: 700, centerWidth: 600, minMarginX: minX), 48)
    // Tight fit where naive centering `(600 - 540)/2 = 30 < 48`: nudges right to 48px.
    XCTAssertEqual(
      ViewerZoom.scaleBoxHorizontalMargin(scaleBoxWidth: 540, centerWidth: 600, minMarginX: minX), 48)
    // Wide pane where centered `(800 - 540)/2 = 130 >= 48`: stays centered at 130px.
    XCTAssertEqual(
      ViewerZoom.scaleBoxHorizontalMargin(scaleBoxWidth: 540, centerWidth: 800, minMarginX: minX), 130)
    // Anchored/desired margin below minX clamps up to minX rather than 0.
    XCTAssertEqual(
      ViewerZoom.scaleBoxHorizontalMargin(scaleBoxWidth: 540, centerWidth: 800, minMarginX: minX, desired: 10), 48)
    // Exact fit rounding: `layoutFloor(natural * fit) + scaleBoxMinMarginX(overhang, fit) <= paneWidth`.
    let paneWidth = ViewerZoom.layoutFloor(520.3)
    let naturalWidth = 500.0
    let overhang = 33.7
    let fit = paneWidth / (naturalWidth + overhang)
    let boxW = ViewerZoom.layoutFloor(naturalWidth * fit)
    let reserve = ViewerZoom.scaleBoxMinMarginX(leftOverhang: overhang, zoom: fit)
    XCTAssertLessThanOrEqual(boxW + reserve, paneWidth)
  }
}
