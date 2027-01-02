import DOMBuilder
import HTMLBuilder
import WebComponents
import WebTypes
import XCTest
@testable import ArtifactCore

/// Unit tests covering page input parsing, initial pager sizing, and rule comparison:
/// - strict `ArtifactPageInput.parse(_:total:)`
/// - `ArtifactView` initial unknown-manifest pager box width
/// - logical `ArtifactRuleComparison` properties and fingerprint
final class PageInputAndRuleTests: XCTestCase {
  private func elements(in node: DOM.Node) -> [DOM.Element] {
    guard let element = node as? DOM.Element else { return [] }
    return [element] + element.children.flatMap { elements(in: $0) }
  }

  private func attribute(_ name: String, of element: DOM.Element) -> String? {
    element.attributes.first { $0.0 == name }?.1
  }

  // MARK: - Strict ArtifactPageInput parsing

  func testArtifactPageInputRejectsInvalidNumericFormats() {
    let rejected = [
      "",
      "   ",
      "\t\r\n",
      "0",
      "000",
      "-2",
      "-0",
      "+3",
      "1.5",
      "1.0",
      ".5",
      "1e2",
      "1E2",
      "12a",
      "a12",
      "1 2",
      "1,000",
      "999999999999999999999999999999a",
      "1\u{00A0}",
      "١٢",
    ]
    for raw in rejected {
      XCTAssertNil(ArtifactPageInput.parse(raw, total: 100), "expected nil for \(raw.debugDescription)")
    }
    XCTAssertNil(ArtifactPageInput.parse("1", total: 0))
    XCTAssertNil(ArtifactPageInput.parse("1", total: -10))
  }

  func testArtifactPageInputAcceptsValidIntegersTrimsASCIIWhitespaceAndClampsOverflow() {
    XCTAssertEqual(ArtifactPageInput.parse("1", total: 100), 1)
    XCTAssertEqual(ArtifactPageInput.parse(" 42\t\n ", total: 100), 42)
    XCTAssertEqual(ArtifactPageInput.parse("\r\n007 ", total: 100), 7)
    XCTAssertEqual(ArtifactPageInput.parse("100", total: 100), 100)
    XCTAssertEqual(ArtifactPageInput.parse("101", total: 100), 100)
    XCTAssertEqual(ArtifactPageInput.parse("99999999999999999999999999999999", total: 1200), 1200)
    XCTAssertEqual(ArtifactPageInput.parse("1", total: 1), 1)
  }

  // MARK: - Logical rule comparison fingerprint

  func testArtifactRuleComparisonUsesLogicalBorderBlockStartProperties() {
    XCTAssertEqual(ArtifactRuleComparison.styleProperty, "border-block-start-style")
    XCTAssertEqual(ArtifactRuleComparison.widthProperty, "border-block-start-width")
    XCTAssertEqual(ArtifactRuleComparison.fingerprint(style: "solid", width: "1px"), "solid|1px")
    XCTAssertEqual(ArtifactRuleComparison.fingerprint(style: "double", width: "3px"), "double|3px")
    XCTAssertEqual(ArtifactRuleComparison.fingerprint(style: "", width: ""), "|")
  }

  // MARK: - Unknown-manifest ArtifactView initial pager sizing

  func testArtifactViewUnknownManifestPagerSizesToPageDigitsNotEmDashBytes() throws {
    let unknownFirst = ArtifactView(
      manifestURL: "/testaments/manifest?url=x",
      canvas: { div {}.data("service-id", "https://h/i1") }
    ).build()
    let input1 = try XCTUnwrap(
      elements(in: unknownFirst).first { (attribute("class", of: $0) ?? "").contains("page-box") })
    XCTAssertEqual(attribute("size", of: input1), "1")
    XCTAssertEqual(
      attribute("style", of: input1),
      "--page-box-width: \(PaginationView.boxWidthCSS(digitCount: 1, size: .medium))")

    let unknownDeepLink = ArtifactView(
      manifestURL: "/testaments/manifest?url=x",
      startCanvas: 999,
      canvas: { div {}.data("service-id", "https://h/i1000") }
    ).build()
    let input1000 = try XCTUnwrap(
      elements(in: unknownDeepLink).first { (attribute("class", of: $0) ?? "").contains("page-box") })
    XCTAssertEqual(attribute("size", of: input1000), "4")
    XCTAssertEqual(
      attribute("style", of: input1000),
      "--page-box-width: \(PaginationView.boxWidthCSS(digitCount: 4, size: .medium))")

    let knownLarge = ArtifactView(
      manifestURL: "/testaments/manifest?url=x",
      pageCount: 1200,
      canvas: { div {}.data("service-id", "https://h/i1") }
    ).build()
    let inputKnown = try XCTUnwrap(
      elements(in: knownLarge).first { (attribute("class", of: $0) ?? "").contains("page-box") })
    XCTAssertEqual(attribute("size", of: inputKnown), "4")
    XCTAssertEqual(
      attribute("style", of: inputKnown),
      "--page-box-width: \(PaginationView.boxWidthCSS(digitCount: 4, size: .medium))")
  }

  func testArtifactViewSSRPaginationButtonsReflectInitialPageBoundsWhileManifestLoads() throws {
    func prevNext(in node: DOM.Node) throws -> (prevDisabled: Bool, nextDisabled: Bool) {
      let all = elements(in: node)
      let prev = try XCTUnwrap(all.first { (attribute("class", of: $0) ?? "").contains("pagination-prev") })
      let next = try XCTUnwrap(all.first { (attribute("class", of: $0) ?? "").contains("pagination-next") })
      return (attribute("disabled", of: prev) != nil, attribute("disabled", of: next) != nil)
    }

    // Unknown manifest count on page 1: prev disabled, next enabled immediately.
    let unknownFirst = ArtifactView(
      manifestURL: "/testaments/manifest?url=x",
      canvas: { div {}.data("service-id", "https://h/i1") }
    ).build()
    let s1 = try prevNext(in: unknownFirst)
    XCTAssertTrue(s1.prevDisabled)
    XCTAssertFalse(s1.nextDisabled)

    // Unknown manifest count on deep-linked page 4 (startCanvas 3): both prev and next enabled.
    let unknownDeep = ArtifactView(
      manifestURL: "/testaments/manifest?url=x",
      startCanvas: 3,
      canvas: { div {}.data("service-id", "https://h/i4") }
    ).build()
    let s2 = try prevNext(in: unknownDeep)
    XCTAssertFalse(s2.prevDisabled)
    XCTAssertFalse(s2.nextDisabled)

    // Known multi-page count on last page (startCanvas 4 of 5): prev enabled, next disabled.
    let knownLast = ArtifactView(
      manifestURL: "/testaments/manifest?url=x",
      startCanvas: 4,
      pageCount: 5,
      canvas: { div {}.data("service-id", "https://h/i5") }
    ).build()
    let s3 = try prevNext(in: knownLast)
    XCTAssertFalse(s3.prevDisabled)
    XCTAssertTrue(s3.nextDisabled)
  }
}
