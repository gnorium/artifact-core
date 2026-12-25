import DOMBuilder
import HTMLBuilder
import WebTypes
import XCTest

@testable import ArtifactCore

/// The Header switch and the XML switch are radio toggles sharing the
/// markup's column (user, 2026-10-21): neither on, the rendering; XML on,
/// the page's code; Header on, the header's code alone, the markup's pane
/// (and a diff under it) put away; never stacked. The Header switch is
/// offered wherever there is a header, enabled, off at first, after the XML
/// switch where there is one; with no markup (a calibrated, not yet
/// explicated testament) there is no XML switch, and the header's column
/// stands beside the images alone.
final class ArtifactHeaderTests: XCTestCase {
  static let header = """
    <teiHeader><encodingDesc><tagsDecl>
    <rendition xml:id="size-1" scheme="css">font-size:0.8251rem</rendition>
    </tagsDecl></encodingDesc></teiHeader>
    """

  private func elements(in node: DOM.Node) -> [DOM.Element] {
    guard let element = node as? DOM.Element else { return [] }
    return [element] + element.children.flatMap { elements(in: $0) }
  }

  private func classes(_ element: DOM.Element) -> [Substring] {
    element.attributes.first { $0.0 == "class" }.map { $0.1.split(separator: " ") } ?? []
  }

  private func attribute(_ element: DOM.Element, _ name: String) -> String? {
    element.attributes.first { $0.0 == name }?.1
  }

  private func first(_ name: String, in node: DOM.Node) -> DOM.Element? {
    elements(in: node).first { classes($0).contains(Substring(name)) }
  }

  private func withMarkup(header: String?) -> DOM.Node {
    ArtifactView(rawSwitch: true, header: header) {
      div { "Page" }.data("service-id", "https://h/i1")
    } canvas: {
      div {}.data("service-id", "https://h/i1")
    }.build()
  }

  private func framesAlone(header: String?) -> DOM.Node {
    ArtifactView(
      manifestURL: "/testaments/manifest?url=x", rawSwitch: true, header: header,
      canvas: { div {}.data("service-id", "https://h/i1") }
    ).build()
  }

  func testTheHeaderSwitchStandsAfterTheXMLSwitchEnabledAndOff() throws {
    let node = withMarkup(header: Self.header)
    let root = try XCTUnwrap(node as? DOM.Element)
    XCTAssertEqual(attribute(root, "data-header"), "false")
    let start = try XCTUnwrap(first("artifact-footer-start-inner", in: node))
    let switches = start.children.compactMap { $0 as? DOM.Element }
    let xml = try XCTUnwrap(switches.firstIndex { classes($0).contains("artifact-xml-toggle") })
    let header = try XCTUnwrap(switches.firstIndex { classes($0).contains("artifact-header-toggle") })
    XCTAssertEqual(header, xml + 1, "the Header switch is not right after the XML switch")
    let button = try XCTUnwrap(elements(in: switches[header]).first { $0.tag == "button" })
    XCTAssertNil(attribute(button, "disabled"), "the Header switch is drawn disabled")
    XCTAssertNotEqual(attribute(button, "aria-pressed"), "true")
  }

  func testTheHeaderIsAPaneOfItsOwnOverTheMarkup() throws {
    let node = withMarkup(header: Self.header)
    let viewport = try XCTUnwrap(first("artifact-markup-viewport", in: node))
    XCTAssertEqual(attribute(viewport, "data-header-only"), "false")
    let parts = viewport.children.compactMap { $0 as? DOM.Element }
    let top = try XCTUnwrap(parts.first)
    XCTAssertTrue(classes(top).contains("artifact-document-header"), "the header is not at the column's top")
    XCTAssertTrue(parts.dropFirst().contains { classes($0).contains("artifact-markup-box") })
    let pane = try XCTUnwrap(first("artifact-document-header", in: node))
    XCTAssertTrue(pane.render().contains("teiHeader"))
    XCTAssertNotNil(first("code-view", in: pane), "the header is not code")
    XCTAssertFalse(pane.render().contains("contenteditable"), "the header can be edited")
    let markup = try XCTUnwrap(first("artifact-markup", in: node))
    XCTAssertFalse(markup.render().contains("teiHeader"), "the markup's pane holds the header")
  }

  /// The header on takes the whole column: the markup's pane and what
  /// stands under it put away (an overlay excepted, which lays the pane on
  /// the image and puts the header away).
  func testTheHeaderOnHoldsTheColumnAlone() throws {
    var node: DOM.Node?
    let sheets = HTMLGlobalStyle.collecting { node = withMarkup(header: Self.header) }.currentStyleSheets()
    XCTAssertNotNil(node)
    let css = sheets.map { $0.css }.joined(separator: "\n")
    let on = "[data-header='true']:not([data-overlay-active='true']):not([data-overlay-registered='true'])"
    XCTAssertTrue(css.contains("\(on) .artifact-markup-box"), "the header on leaves the markup's pane")
    XCTAssertFalse(css.contains(".artifact-under-markup"), "bottom diff drawer removed")
    XCTAssertTrue(css.contains("[data-header='true'] .artifact-compare-header"), "header diff lives in right compare pane")
  }

  func testWithNoMarkupTheHeaderStandsBesideTheFramesAlone() throws {
    let node = framesAlone(header: Self.header)
    XCTAssertNil(first("artifact-xml-toggle", in: node), "an XML switch with no markup")
    XCTAssertNotNil(first("artifact-header-toggle", in: node))
    let viewport = try XCTUnwrap(first("artifact-markup-viewport", in: node))
    XCTAssertEqual(attribute(viewport, "data-header-only"), "true")
    XCTAssertNotNil(first("artifact-document-header", in: viewport))
    XCTAssertNil(first("artifact-markup", in: node), "a markup pane with no markup")
    XCTAssertNotNil(first("artifact-object", in: node))
  }

  func testNoHeaderNoSwitchNoPane() {
    for node in [withMarkup(header: nil), framesAlone(header: nil)] {
      XCTAssertNil(first("artifact-header-toggle", in: node))
      XCTAssertNil(first("artifact-document-header", in: node))
    }
    XCTAssertNil(first("artifact-markup-viewport", in: framesAlone(header: nil)), "a column with nothing in it")
  }
}
