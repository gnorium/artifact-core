import EmbeddedSwiftUtilities

#if SERVER
  import Foundation
  import CSSBuilder
  import CSSOMBuilder
  import DesignTokens
  import DOMBuilder
  import HTMLBuilder
  import WebComponents
  import WebTypes

  /// An object read page by page: a pager in its footer, markup of
  /// each page and, in its canvas slot, the object's images.
  ///
  /// The pages are the manifest's canvases when the viewer is given one
  /// (their order, labels and sizes), else the markup's own pages. The
  /// canvas slot is an add-in: without it the viewer is a pager over the
  /// markup; with it, each canvas (a ``CanvasView``, or a view wrapping
  /// one) is shown beside the markup while its page is on screen, and
  /// only the canvas on screen reads its image. A canvas the manifest has and
  /// the slot lacks is drawn by the reader when it is paged to. Without a
  /// markup the viewer is the object alone, every canvas drawn so.
  public struct ArtifactView: HTMLContent {
    /// Where the canvases to page are read; empty pages the markup.
    /// The answer is JSON in the viewer's own shape, not a IIIF manifest:
    /// `{"label":…,"canvases":[{"id":…,"w":…,"h":…,"l":…}]}`, each canvas by
    /// its image service, its size and its label—the host's server reads
    /// the manifest and answers so. `{"canvases":[],"error":"…"}` says why
    /// there are none.
    let manifestURL: String
    let style: CSSStyle
    /// Which canvas the viewer opens on, when the page knows better than the
    /// reader's last visit—a deep link to one page of the object.
    ///
    /// ``startService`` names it by image service, which is what a deep link
    /// should carry: a page number only means the same page if the manifest is
    /// ordered the way the page that linked to it was. ``startCanvas`` is the
    /// positional fallback.
    let startCanvas: Int?
    let startService: String?
    /// Initial canvas label rendered on SSR before client hydration loads the manifest.
    let startLabel: String?
    /// Markup of the object, shown beside it: a transcription, a
    /// translation, an apparatus. Any descendant carrying `data-service-id` is
    /// shown only while the canvas with that image service is the one on
    /// screen, so the markup pages with the object.
    let markup: [DOM.Node]
    /// Whether the footer carries a switch from the markup to the code it
    /// was made from—markup, in the usual case. The markup marks its two
    /// layers with `data-layer`, `"rendering"` and `"markup"`, and the
    /// switch swaps them in place.
    let rawSwitch: Bool
    /// What the switch is for, behind an ⓘ beside it, where the page needs to
    /// say—an editor that takes its edits in the code says so here.
    let rawSwitchInfo: String?
    /// The document's header as code (a testament's `<teiHeader>`), where it
    /// has one; nil for none. Its own Header switch in the footer, after the
    /// code switch where there is one (user, 2026-10-21). The two share the
    /// markup's column as radio toggles: neither on, the rendering; XML on,
    /// the page's code; Header on, the header's code alone (no rendered
    /// side, no page's code, no diff), read-only on the code's gray,
    /// numbered from 1. Turning one on turns the other off; never stacked.
    /// The markup's own code never holds the header. Off by default and per
    /// viewer, the viewer wearing its state as `data-header`. It needs no
    /// markup: an object whose pages are images alone (a calibrated, not
    /// yet explicated testament) shows the header in that column beside
    /// them while the switch is on, and the images take the whole width
    /// while it is off.
    let documentHeader: String?
    /// Defer rendering `documentHeader` into `.artifact-document-header` until
    /// the reader's Header switch is toggled, fetching it via `?part=header`.
    let lazyHeader: Bool
    /// What an object or edit did to the document's header (`added`,
    /// `changed`, `removed`), drawn as a ring on the Header switch and on
    /// the header pane; nil where unchanged.
    let headerRing: String?
    /// Switches the host adds to the footer, after the code switch (the
    /// testament's English switch, user 2026-10-18): the host draws them
    /// only where they apply. A switch that shows a layer of the markup
    /// has the class `artifact-english-toggle`, is off by default, and is
    /// the viewer's own, never the page's: each viewer is switched alone,
    /// and the viewer wears its state as `data-translated`.
    let footerSwitches: [DOM.Node]
    /// The object's images, one per canvas, each naming its image service in
    /// `data-service-id`: shown, like the markup, only while its canvas
    /// is on screen, and read only then.
    let canvas: [DOM.Node]
    /// Whether the header carries a switch that shows the canvas slot, the
    /// page images, beside the markup (user, 2026-09-29): only with both
    /// markup and page images (user, 2026-10-09); with no markup
    /// the images are all there is and always show, with no switch. The
    /// reader offers the switch only once its manifest confirms an image
    /// (user, 2026-10-10): never while the manifest is unread.
    /// Off by default: the markup takes the whole width and no page
    /// image is fetched.
    /// The choice holds for the browser session (`sessionStorage`), across
    /// pages of the reader and the site's pages alike, and every reader on
    /// the page follows it. Without the switch the canvas always shows.
    let canvasSwitch: Bool
    /// Controls the host adds to the header, at its end (a Find button).
    let actions: [DOM.Node]
    /// What the host names right after the page's label (user, 2026-11-09:
    /// a quote's source, its testament linked in a tooltip): the label and
    /// it one title, the label fading before it does.
    let afterLabel: [DOM.Node]
    /// A row the host adds under the header's own, the width of the viewer
    /// (a find bar), shown while the host marks the row open
    /// (`data-open="true"` on `.artifact-header-bar`). Closed, it takes no
    /// room: an empty row still took the header's gap under the controls.
    let bar: [DOM.Node]
    /// Whether the header carries the compare/diff toggle (`±`) that opens
    /// the right pane with the previous Parse, unified XML diff, or unified
    /// Header diff (`compareParse`, `compareDiff`, `compareHeader`).
    let compareSwitch: Bool
    /// Whether toggling XML (`</>`) or Header ON while Frame is off
    /// automatically opens the right compare pane on a changed page/header
    /// (true on read-only diff readers, false on editable Revise).
    let compareAuto: Bool
    /// Previous rendered Parse pages shown in the right compare pane when
    /// Parse (or English Parse) is active and `[±]` is on.
    let compareParse: [DOM.Node]
    /// Unified XML diff slots shown in the right compare pane when XML is
    /// active and `[±]` is on.
    let compareDiff: [DOM.Node]
    /// Unified Header diff shown in the right compare pane when Header is
    /// active and `[±]` is on.
    let compareHeader: [DOM.Node]
    /// Whether the footer carries the Split diff toggle (visible and disabled
    /// until `[±]` Compare/Diff is active in XML or Header mode; Unified by default).
    let splitSwitch: Bool
    /// Whether the code pane is editable (Revise), so `Split` starts off per
    /// viewer instead of inheriting `sessionStorage` and stays local.
    let editableCode: Bool
    /// How many pages the markup has, when the host knows: the pager
    /// counts them from the start, before a manifest is read (which may
    /// count its canvases instead). Nil: unknown until the reader counts
    /// them, the pager reading "1 of —" till then (user, 2026-11-17).
    let pageCount: Int?
    /// Whether the markup holds only some of its pages—the one on screen
    /// and those either side—and the host fetches the rest as they are
    /// turned to (a long book: user, 2026-10-11). Each pane then names its
    /// place among the pages (`data-page-index`), and `pageCount` counts
    /// them all. When the reader turns to a page none of whose panes is
    /// drawn, it says so in `artifact-canvas-change` with no pane active;
    /// the host adds the pane and tells it with `artifact-markup-added`.
    let windowed: Bool
    /// The page number printed on the source, where the host knows one (a
    /// quote's Source box's Page, `<biblScope unit="page">`): what the
    /// header names a page that has no image, its name and ordinal being
    /// none (`data-printed-page`). Nil: none.
    let printedPage: String?
    /// Whether the markup's one page follows the image (user, 2026-11-05: a
    /// quote typed against whichever frame of a Source URL is on screen, a
    /// Source box's Quote card): it reads the canvas shown, whichever it
    /// is, beside it as a page's trace is, the slot filled from the
    /// manifest's canvases. Its Images switch is on until turned off, its
    /// choice kept for the session apart from every other reader's: there
    /// is no transcript to read instead (`ArtifactHydration.followingFrameShownKey`).
    let markupFollowsCanvas: Bool
    /// The frames, by number from 1, a page that follows the image
    /// (`markupFollowsCanvas`) belongs to (user, 2026-11-05: a stored typed
    /// quote's, "on paging through it still shows pg 326's quote and diff
    /// why?"): on any other frame its pane is empty, no page active, no
    /// ring and no diff (`data-markup-shown`). Empty: every frame (a Quote
    /// card being typed, which reads whichever frame is on screen).
    let markupFrames: [Int]
    /// Whether the markup is a quote's text as typed (user, 2026-11-05: a
    /// typed quote, in a form or read, stood one tiny line fitted to the
    /// pane): one readable size, the body's, never fitted to a page or the
    /// pane, its line running on past the pane, which scrolls sideways
    /// under it; the wheel the pane's own.
    let typedText: Bool

    /// A reader's code gutter (user, 2026-11-17): as wide as its diff's
    /// "± Diff" icon with 8 either side, or its numbers with 8 either side,
    /// whichever is wider; its numbers a column centered in it, each set to
    /// its end so their units stand in a line.
    static let readerGutter =
      "max(calc(2 * \(spacing8.value) + 0.798em), calc(var(--gutter) + 2 * \(spacing8.value)))"

    public init(
      manifestURL: String = "",
      style: CSSStyle = .default,
      startCanvas: Int? = nil,
      startService: String? = nil,
      startLabel: String? = nil,
      rawSwitch: Bool = false,
      rawSwitchInfo: String? = nil,
      header: String? = nil,
      lazyHeader: Bool = false,
      headerRing: String? = nil,
      canvasSwitch: Bool = false,
      pageCount: Int? = nil,
      windowed: Bool = false,
      printedPage: String? = nil,
      markupFollowsCanvas: Bool = false,
      markupFrames: [Int] = [],
      typedText: Bool = false,
      compareSwitch: Bool = false,
      compareAuto: Bool = false,
      splitSwitch: Bool = false,
      editableCode: Bool = false,
      @HTMLBuilder markup: () -> [DOM.Node] = { [] },
      @HTMLBuilder canvas: () -> [DOM.Node] = { [] },
      @HTMLBuilder footerSwitches: () -> [DOM.Node] = { [] },
      @HTMLBuilder actions: () -> [DOM.Node] = { [] },
      @HTMLBuilder bar: () -> [DOM.Node] = { [] },
      @HTMLBuilder compareParse: () -> [DOM.Node] = { [] },
      @HTMLBuilder compareDiff: () -> [DOM.Node] = { [] },
      @HTMLBuilder compareHeader: () -> [DOM.Node] = { [] },
      @HTMLBuilder afterLabel: () -> [DOM.Node] = { [] }
    ) {
      self.manifestURL = manifestURL
      self.style = style
      self.startCanvas = startCanvas
      self.startService = startService
      self.startLabel = startLabel
      self.rawSwitch = rawSwitch
      self.rawSwitchInfo = rawSwitchInfo
      self.documentHeader = header
      self.lazyHeader = lazyHeader
      self.headerRing = headerRing
      self.canvasSwitch = canvasSwitch
      self.pageCount = pageCount.flatMap { $0 > 0 ? $0 : nil }
      self.windowed = windowed
      self.printedPage = printedPage
      self.markupFollowsCanvas = markupFollowsCanvas
      self.markupFrames = markupFrames
      self.typedText = typedText
      self.compareSwitch = compareSwitch
      self.compareAuto = compareAuto
      self.splitSwitch = splitSwitch
      self.editableCode = editableCode
      self.markup = markup()
      self.canvas = canvas()
      self.footerSwitches = footerSwitches()
      self.actions = actions()
      self.bar = bar()
      self.compareParse = compareParse()
      self.compareDiff = compareDiff()
      self.compareHeader = compareHeader()
      self.afterLabel = afterLabel()
    }

    /// Whether the header shows the page-images switch: only when there are
    /// page images to show. Drawn hidden: the reader shows it once the
    /// manifest confirms an image (`data-canvas-confirmed`).
    private var switchesCanvas: Bool { canvasSwitch && (!canvas.isEmpty || markupFollowsCanvas) && !markup.isEmpty }

    /// Whether the text pane traces the canvas shown: that canvas's own
    /// page of markup, which Detach keeps on the image's part of the page
    /// and Overlay lays on the scan (user, 2026-11-05). Text that follows
    /// whichever canvas is on screen (`markupFollowsCanvas`) or is a quote
    /// as typed (`typedText`) traces none: neither switch, the panes never
    /// synced (`ArtifactHydration`'s `tracesCanvas`).
    private var traced: Bool { switchesCanvas && !markupFollowsCanvas && !typedText }

    /// Whether the viewer holds text alone (user, 2026-11-01: a quote with
    /// no source images): no images to read, none to show. Its chrome is
    /// what text alone needs—XML (its page's code, the body the host built
    /// in memory, never a header: user, 2026-11-02), Reflow, the host's
    /// Find, fullscreen—and a pager only where there is more than one page
    /// to turn.
    private var textOnly: Bool { manifestURL.isEmpty && canvas.isEmpty && !markup.isEmpty }

    /// Whether the viewer offers the Header switch and draws the header
    /// pane: when the document has a header now, or had one before that an
    /// object or edit removed (`headerRing`, `compareHeader`; user, 2026-10-26).
    private var hasHeader: Bool {
      // Text alone has no source document to show the header of: its
      // header is the host's, written for it (a quote's page).
      !textOnly && (documentHeader != nil || lazyHeader || !(headerRing ?? "").isEmpty || !compareHeader.isEmpty)
    }

    /// The header carries no title (user, 2026-10-09): on a biblio page
    /// the work is already the page's heading or its node's description,
    /// and a quote's reader is credited under it. It names the page
    /// on screen at its start (user, 2026-10-10: the canvas label moved
    /// up from the footer, Raw down to the footer's start, so Raw sits at
    /// the bottom left of every box), and the host's controls take its
    /// end.

    /// The page on screen's label, filled by the reader as it is paged;
    /// alone at the row's start, or the start of its title.
    private var canvasLabel: DOM.Node {
      span {
        if let startLabel, !startLabel.isEmpty { startLabel }
      }
        .class("artifact-canvas-label")
        .data("edge-fade-view", "expand")
        .build()
    }

    public func build() -> DOM.Node {
      // An image the reader draws itself, for an image the slot lacks, is
      // styled by the image's own sheet, which the page must link.
      _ = FrameView(serviceID: "").build()

      return div {
        // ── Header ──────────────────────────────────────────────────────────
        header {
          // One row of controls, never wrapped: where a narrow reader cannot
          // hold them all, the row scrolls sideways (user, 2026-09-30).
          div {
          // The page on screen, by its canvas's label, at the row's start
          // (user, 2026-10-10); the host's controls take the rest of the
          // row, at its end. What the host names after the label
          // (`afterLabel`) follows it, the two one title.
          if afterLabel.isEmpty {
            canvasLabel
          } else {
            div {
              canvasLabel
              afterLabel
            }
            .class("artifact-canvas-title")
          }
          if !actions.isEmpty || splitSwitch || compareSwitch || switchesCanvas {
            div {
              actions
              if splitSwitch {
                ToggleButtonView(
                  label: "Split",
                  icon: IconView(icon: { s in Columns2IconView(size: s) }, size: ButtonView.ButtonSize.medium.iconSize),
                  modelValue: false,
                  weight: .subtle,
                  buttonColor: .gray,
                  disabled: true,
                  iconOnly: true,
                  ariaLabel: "Split",
                  title: "Split",
                  size: .medium,
                  class: "artifact-split-toggle"
                )
              }
              if compareSwitch {
                ToggleButtonView(
                  label: "Diff",
                  icon: IconView(
                    icon: { s in DiffIconView(size: s) }, size: ButtonView.ButtonSize.medium.iconSize),
                  modelValue: false,
                  weight: .subtle,
                  buttonColor: .gray,
                  iconOnly: true,
                  ariaLabel: "Diff",
                  title: "Diff",
                  size: .medium,
                  class: "artifact-compare-toggle"
                )
              }
              // The Frame switch is distinct from the adjacent page-navigation arrows.
              if switchesCanvas {
                // Drawn as the footer's switches are (user, 2026-10-20):
                // subtle, bordered, gray.
                ToggleButtonView(
                  label: "Frame",
                  icon: IconView(
                    icon: { s in ImageIconView(size: s) }, size: ButtonView.ButtonSize.medium.iconSize),
                  modelValue: false,
                  weight: .subtle,
                  buttonColor: .gray,
                  iconOnly: true,
                  ariaLabel: "Frame",
                  size: .medium,
                  class: "artifact-canvas-toggle"
                )
              }
            }
            .class("artifact-header-actions")
          }
          }
          .class("artifact-header-row")

          if !bar.isEmpty {
            // The shell's height moves; its inset is the panel's, as an
            // alert's is, so closed it is truly nothing.
            div {
              div { bar }
                .class("artifact-header-bar-panel")
            }
              .class("artifact-header-bar")
              .data("open", false)
          }
        }
        .class("artifact-header")

        // ── Viewer body with prev/next overlaid on edges ─────────────────────
        div {
          // The markup first, the object beside it.
          //
          // The markup is what the page is for: it arrives with the document,
          // it carries the figures cut from the facsimile inline, and it is
          // what a reader reads. The object corroborates it—you look across
          // when you doubt a word. Putting the image first made the thing being
          // checked come before the thing being read, and on a narrow screen it
          // pushed the markup below the fold entirely.
          // The markup of the object, beside the object. It is a sibling of
          // the object rather than a block under the viewer so that the two
          // page together and fullscreen carries both.
          if !markup.isEmpty || hasHeader {
            div {
              // The document's header, as code alone, under its switch
              // (user, 2026-10-21): a pane of its own that takes the column
              // while it shows, the markup's pane (its zoom, its scroll)
              // put away beside it, not redrawn.
              if hasHeader {
                div {
                  if !lazyHeader {
                    CodeView(documentHeader ?? "", showLineNumbers: false, lined: true, colorLinesOnReveal: true)
                  }
                  if splitSwitch && !compareHeader.isEmpty {
                    div {}
                      .class("artifact-split-pane artifact-split-header-previous")
                      .role("region")
                      .ariaLabel("Previous header diff")
                  }
                }
                .class("artifact-document-header")
                .role("region")
                .ariaLabel("Header")
                .data("ring", headerRing ?? "")
                .data("header-lazy", lazyHeader)
              }
              if !markup.isEmpty {
                // The pane in a box of its own, which a host's ring around
                // the pane is drawn on (gnorium-web `TestamentView`), clear
                // of what stands under it.
                div {
                  div { markup }
                    .class("artifact-markup")
                  if splitSwitch {
                    div {}
                      .class("artifact-split-pane artifact-split-previous")
                      .role("region")
                      .ariaLabel("Previous diff")
                  }
                }
                .class("artifact-markup-box")
              }
            }
            .class("artifact-markup-viewport")
            // The header alone, no markup yet: the column is the header's,
            // drawn only while it shows.
            .data("header-only", markup.isEmpty)
            // A sheet opened from the text (a gloss) covers the pane's box
            // from its viewport, which neither scrolls nor zooms: in the pane
            // it sat at the pane's scroll, so a pane scrolled sideways (a
            // zoomed page) cut it off at its left (user, 2026-10-14).
            .data("sheet-host", true)
          }

          // The compare/diff right pane (`±`): mutually exclusive with Frame
          // except in `Before (Frame+Parse) | After (Frame+Parse)` diff overlay.
          // Shows previous rendered Parse in Parse mode, unified XML diff in
          // XML mode, or unified Header diff in Header mode at full height.
          if compareSwitch {
            div {
              div {}
                .class("artifact-compare-frame")
                .ariaHidden(true)
                .setAttribute("inert", "")
              div {
                div {
                  div { compareParse }
                    .class("artifact-compare-parse")
                    .tabindex(0)
                  div { compareDiff }
                    .class("artifact-compare-diff")
                  if !compareHeader.isEmpty {
                    div { compareHeader }
                      .class("artifact-compare-header")
                  }
                  if splitSwitch {
                    div {}
                      .class("artifact-split-pane artifact-split-proposed")
                      .role("region")
                      .ariaLabel("Proposed diff")
                  }
                }
                .class("artifact-compare")
              }
              .class("artifact-compare-box")
            }
            .class("artifact-compare-viewport")
            .data("sheet-host", true)
          }

          // The object: the canvas of the page on screen. A viewer with no
          // markup is the object alone, its slot drawn empty for the
          // reader to fill with the manifest's canvases—a testament not yet
          // read, say, whose pages exist only as images; so is one whose
          // markup follows the image (`markupFollowsCanvas`).
          if !canvas.isEmpty || markup.isEmpty || markupFollowsCanvas {
            div {
              canvas
            }
            .class("artifact-object")
            .data("sheet-host", true)
          }
        }
        .class("artifact-viewer-container")

        // Owned alert host inside the viewer root so image/manifest
        // load errors and their Retry button remain inside the active top
        // layer and Tab cycle in both `:fullscreen` and `[data-fills-window]`.
        div {}
          .class("artifact-error-host")

        // ── Footer ───────────────────────────────────────────────────────────
        let hasFooterStart = (rawSwitch && !markup.isEmpty) || hasHeader
        let overflowID = "artifact-overflow-\(UUID().uuidString.prefix(8))"
        footer {
          div {
            if hasFooterStart {
              ButtonView(
                icon: IconView(
                  icon: { s in AnimatedUpDownChevronView(expanded: true, size: s) },
                  size: ButtonView.ButtonSize.medium.iconSize),
                buttonColor: .gray,
                weight: .subtle,
                size: .medium,
                ariaLabel: "Reader options",
                class: "artifact-footer-overflow-btn"
              )
              .title("Reader options")
              .ariaExpanded(false)
              .ariaControls(overflowID)
            }
            // The switch between the markup and the code it was made from,
            // at the footer's start: the bottom left of the box, as Raw sits
            // on every box (user, 2026-10-10).
            div {
              div {
                div {
            if rawSwitch, !markup.isEmpty {
              // Icons, subtle and bordered as the reactions button is (user,
              // 2026-10-12): the code (`</>`), its lines' flow, and the panes
              // unlinked.
              XMLToggleButtonView(class: "artifact-xml-toggle")
            }
            // The document's header, after the code switch where there is
            // one, the two exclusive (user, 2026-10-21): offered wherever
            // there is a header (or one an object or edit removed: user,
            // 2026-10-26), with no markup too.
            if hasHeader {
              let toggle = HeaderToggleButtonView(class: "artifact-header-toggle").build()
              if let headerRing, !headerRing.isEmpty, let element = toggle as? DOM.Element {
                element.addingAttribute("data-ring", headerRing)
              } else {
                toggle
              }
            }
            if rawSwitch, !markup.isEmpty {
              // The English layer of a non-English page, the viewer's own.
              footerSwitches
              // Both layers' lines (user, 2026-10-12). Off: the rendered
              // page's lines as the scan breaks them (each `<lb/>` a line)
              // and the code's as stored, never wrapped, scrolling
              // sideways. On: the page's lines run on as paragraphs, the
              // code wrapped as plain text. Text alone has it too (user,
              // 2026-11-03): off, each typed line one line as typed, the
              // pane a page's; on, its text runs on.
              ToggleButtonView(
                label: "Reflow",
                icon: IconView(icon: { s in TextWrapIconView(size: s) }, size: ButtonView.ButtonSize.medium.iconSize),
                modelValue: false,
                weight: .subtle,
                buttonColor: .gray,
                iconOnly: true,
                ariaLabel: "Reflow",
                title: "Reflow",
                size: .medium,
                class: "artifact-reflow-toggle"
              )
              // The image and the rendered text kept on the same part of the
              // page (user, 2026-10-12); pressed, each scrolls alone, for a
              // page whose text is not yet the scan's. Disabled where it
              // cannot apply (Raw, Reflow, the images put away), its state
              // kept underneath; disabled and off while the overlay is on,
              // which holds both panes still (user, 2026-10-14). Only where
              // the text traces the canvas (`traced`): typed text has no
              // place on the page to keep or lay (user, 2026-11-05).
              if traced || (compareSwitch && !typedText) {
                ToggleButtonView(
                  label: "Detach",
                  icon: IconView(icon: { s in RefreshClockwiseOffIconView(size: s) }, size: ButtonView.ButtonSize.medium.iconSize),
                  modelValue: false,
                  weight: .subtle,
                  buttonColor: .gray,
                  iconOnly: true,
                  ariaLabel: "Detach",
                  title: "Detach",
                  size: .medium,
                  class: "artifact-detach-toggle"
                )
              }
              if traced {
                ToggleButtonView(
                  label: "Overlay",
                  icon: IconView(icon: { s in LayersIconView(size: s) }, size: ButtonView.ButtonSize.medium.iconSize),
                  modelValue: false, weight: .subtle, buttonColor: .gray,
                  iconOnly: true, ariaLabel: "Overlay", title: "Overlay", size: .medium,
                  class: "artifact-overlay-toggle"
                )
              }
              if let info = rawSwitchInfo {
                // An icon on its own, on par with the row's text, as tall
                // as its 22px line, as the bars' other icons (user,
                // 2026-10-21).
                TooltipView(tooltip: info, class: "artifact-raw-info") {
                  IconView(icon: { size in [InfoIconView(size: size)] }, size: lineHeightSmall22)
                }
              }
            }
                }
                .class("artifact-footer-start-inner")
              }
              .class("artifact-footer-start")
            }
            .id(overflowID)
            .class("artifact-footer-menu")

            div {
            // The page nav, beside fullscreen at the footer's end (user,
            // 2026-10-08): in the header it pushed the row past a phone's
            // width. Text alone on one page has none to turn.
            let initialZeroBased = ArtifactPageInput.clampedStartCanvas(startCanvas, pageCount: pageCount)
            let initialOneBased = initialZeroBased + 1
            if !textOnly || (pageCount ?? 1) > 1 {
            PaginationView(
              // The page it opens on, even before its count is known (a
              // quote's on frame 361 read "1" until its manifest came).
              currentPage: initialOneBased,
              totalPages: pageCount ?? initialOneBased,
              size: .medium,
              showControls: true,
              kind: "artifact",
              totalDisplay: pageCount.map { "\($0)" } ?? "—",
              ariaLabel: "Pages",
              inputAriaLabel: "Page number",
              previousDisabled: initialOneBased <= 1,
              nextDisabled: pageCount.map { initialOneBased >= $0 } ?? false,
              class: "artifact-page-nav"
            )
            }

            // Maximize to go full screen; in full screen the same button
            // leaves it, and shows minimize. Where full screen is refused
            // (a webview, an iPhone) the viewer fills the window instead.
            button {
              IconView(
                icon: { size in [MaximizeIconView(size: size)] }, size: lineHeightSmall22,
                class: "artifact-fullscreen-enter")
              IconView(
                icon: { size in [MinimizeIconView(size: size)] }, size: lineHeightSmall22,
                class: "artifact-fullscreen-exit")
            }
            .type(.button)
            .class("artifact-fullscreen-button")
            .ariaLabel("Enter full screen")
            }
            .class("artifact-footer-end")
          }
          .class("artifact-footer-layout")
        }
        .class("artifact-footer")
        .data("footer-menu-open", false)
      }
      .class("artifact-view")
      .data("manifest-url", manifestURL)
      .data("start-canvas", startCanvas.map { "\($0)" } ?? "")
      .data(
        "current-frame-index",
        ArtifactPageInput.clampedStartCanvas(startCanvas, pageCount: pageCount))
      .data("start-service", startService ?? "")
      .data("style", style.rawValue)
      // Hidden until the reader knows the session's choice, so that a reader
      // left off never shows an empty column first.
      // Text alone has no image pane at all (user, 2026-11-03): its text
      // pane the whole width.
      .data("canvas-shown", !switchesCanvas && !textOnly)
      // The images switch is drawn where the page names an image service,
      // but offered only once the manifest confirms an image (user,
      // 2026-10-10): hidden until the reader says so, and for good where
      // the manifest names none.
      .data("canvas-confirmed", !switchesCanvas)
      // Whether the pager knows its total; the reader says so once it has
      // counted the pages.
      .data("pages-known", pageCount != nil)
      .data("windowed", windowed)
      .data("page-count", pageCount ?? 0)
      .data("printed-page", printedPage ?? "")
      .data("markup-follows-canvas", markupFollowsCanvas)
      // The frames its following page belongs to, and whether the frame it
      // opens on is one: the server's paint as the reader keeps it
      // (`showMarkup`).
      .data("markup-frames", markupFrames.map { "\($0)" }.joined(separator: " "))
      .data(
        "markup-shown",
        !markupFollowsCanvas || markupFrames.isEmpty
          || markupFrames.contains(ArtifactPageInput.clampedStartCanvas(startCanvas, pageCount: pageCount) + 1))
      .data("typed-text", typedText)
      .data("compare-shown", false)
      .data("compare-auto", compareAuto)
      .data("diff-split", false)
      .data("split-switch", splitSwitch)
      .data("editable-code", editableCode)
      // The Header switch's state, off at first (`header`).
      .data("header", false)
      // The English switch's state, which a host's rules within the viewer
      // follow; a viewer with no switch leaves the page's to its ancestors.
      .style {
        artifactLayoutCSS()
        artifactPanesCSS()
        artifactSplitCSS()
        artifactOverlayCSS()
        artifactFrameCompareOverlayCSS()
        artifactControlsCSS()
      }
    }
  }

  extension ArtifactView {
    /// The panes' move into the overlay and out of it.
    static let overlayTransition = ["width", "height", "inset-inline-start", "inset-block-start"]
      .map { $0 + " " + OverlayMotion.timing }.joined(separator: ", ")
    /// The scan under the overlay (user, 2026-10-28): its own opacity
    /// fading to a quarter on the overlay's clock, back to whole going off.
    static let overlayScanFade = "calc(1 - 0.75 * var(--artifact-overlay-progress, 0))"
  }

  extension ArtifactView {
    // The view's style sheet in four parts, out of the builder: whole, it
    // grew past what the type-checker resolves in time (user, 2026-10-28).
    @CSSBuilder
    private func artifactLayoutCSS() -> [CSSOM.CSSRule] {
      selector("&") {
        display(.flex)
        flexDirection(.column)
        width(perc(100))
        height(perc(100))
        boxSizing(.borderBox)
        borderRadius(borderRadiusBase)
        // Clipped, never a scroller (user, 2026-11-05): a box that only
        // clips, as this one and its viewer and panes below do, scrolls
        // sideways under a focus or a scrollIntoView when hidden, and what
        // it holds then stands cut off at its start with nothing to scroll
        // it back. Only the panes inside (`.artifact-markup`, the frame's
        // viewport) and the bars' rows scroll. A clip is no scroll container,
        // so its least size is its content's (a hidden box's was 0): set to
        // 0 here and on every clipped flex box below, or a tall page grew
        // the reader past its height and cut off its own foot and the
        // footer (user, 2026-11-05).
        overflow(.clip)
        minWidth(0)
        minHeight(0)
        border(borderWidthBase, .solid, borderColorSubtle)
        backgroundColor(backgroundColorBase)
      }

      selector(".artifact-header", ".artifact-footer") {
        display(.flex)
        alignItems(.center)
        backgroundColor(backgroundColorBase)
      }
      selector(".artifact-header") {
        // The controls' row, and the host's bar in a row of its own under
        // it.
        flexDirection(.column)
        alignItems(.stretch)
        // No gap: the bar carries the 12 above it as its own inset, so
        // closed to no height it takes no room, and its opening animates
        // its height alone (`ArtifactFindHydration`).
        // The bar is 56 and its controls medium, 40 (user, 2026-10-10):
        // the 8 on every side of them is the row's own, so its label and
        // controls clear the box's rounded corners and its scrollport
        // takes in a control's focus ring, which it would otherwise cut
        // off.
        padding(0)
        borderBlockEnd(borderWidthBase, .solid, borderColorSubtle)
        minHeight(minSizeInteractiveTouch)
      }
      // One row, never wrapped: past its width it scrolls sideways under
      // a swipe, with no scrollbar drawn (the tabs' pattern), and never
      // the page.
      // As tall as the footer whether or not it holds a control (user,
      // 2026-11-05: "header should be as tall as footer"): a medium
      // control and the 8 above and under it, a label alone too.
      descendant(".artifact-header-row") {
        display(.flex)
        alignItems(.center)
        gap(spacing12)
        minWidth(0)
        boxSizing(.borderBox)
        minHeight(ButtonView.ButtonSize.medium.minSize + spacing8 * 2)
        padding(spacing8)
        overflowX(.auto)
        overflowY(.hidden)
        scrollbarWidth(.none)
        pseudoElement(.webkitScrollbar) { display(.none).important() }
      }
      // The host's controls at the row's end (the start in RTL), their
      // own width: the page's label takes the rest of the row, never
      // fading while there is room for it (user, 2026-10-28: grown, the
      // controls took half the row's spare width and the label faded
      // short of them).
      descendant(".artifact-header-actions") {
        display(.flex)
        flexGrow(0)
        flexShrink(0)
        alignItems(.center)
        justifyContent(.flexEnd)
        gap(spacing8)
      }
      // The row above it again: 32 controls, 4 on every side, 8 under
      // the row (its 4 and the panel's 4). The inset is the panel's,
      // never the shell's: a shell's height counts its padding, so
      // animated to 0 it stopped at its padding and stalled there, then
      // grew.
      descendant(".artifact-header-bar") {
        minWidth(0)
      }
      descendant(".artifact-header-bar-panel") {
        minWidth(0)
        padding(spacing8)
      }
      descendant(".artifact-header-bar[data-open='false']") {
        display(.none)
      }
      selector("& .artifact-page-nav", "& .artifact-xml-toggle", "& .artifact-header-toggle", "& .artifact-english-toggle", "& .artifact-reflow-toggle", "& .artifact-detach-toggle", "& .artifact-overlay-toggle", "& .artifact-compare-toggle", "& .artifact-split-toggle") {
        flexShrink(0)
      }
      // Its total unknown, the pager reads "1 of —" till it is known
      // (user, 2026-11-17), never popping in.
      selector("&[data-canvas-confirmed='false'] .artifact-canvas-toggle") {
        display(.none)
      }
      // Beside the switch it explains, the footer's own gap from it.
      descendant(".artifact-raw-info") {
        flexShrink(0)
        display(.inlineFlex)
        alignItems(.center)
      }
      // Raw at the footer's start, the pager and fullscreen at its end:
      // on wide readers the mode toggles sit inline (`display: contents` on
      // `.artifact-footer-menu` and `.artifact-footer-start-inner`); on narrow
      // readers (< 624px container) `.artifact-footer-overflow-btn` animates
      // a compact icon-only second footer row above the pager via CSS Grid
      // `0fr -> 1fr` inside `.artifact-footer-layout` (a descendant of the
      // container so the `@container` rule applies cleanly from frame 0).
      descendant(".artifact-footer-layout") {
        display(.flex)
        alignItems(.center)
        flexWrap(.nowrap)
        gap(spacing8)
        width(perc(100))
        minWidth(0)
      }
      descendant(".artifact-footer-menu") {
        display(.contents)
      }
      descendant(".artifact-footer-start-inner") {
        display(.contents)
      }
      descendant(".artifact-footer-overflow-btn") {
        // Beat `.button-view[data-icon-only='true']` which loads later in `all.css`.
        display(.none).important()
        flexShrink(0)
      }
      descendant(".artifact-footer-end") {
        display(.flex)
        flexShrink(0)
        alignItems(.center)
        gap(spacing8)
        CSS.Property("margin-inline-start", "auto")
      }
      descendant(".artifact-footer-start") {
        display(.flex)
        flex(1, 0, .auto)
        alignItems(.center)
        gap(spacing8)
        overflow(.visible)
      }
      selector("& .artifact-footer-layout > *") {
        flexShrink(0)
      }
      container("artifact-footer (max-width: 623.98px)") {
        descendant(".artifact-footer-layout") {
          flexWrap(.wrap)
          rowGap(px(0))
          columnGap(spacing8)
        }
        // Keep ButtonView's natural medium size (40px, stepping down to 32px
        // via `:root[data-phone-step='down']` right alongside Full Screen and
        // the pager controls so all footer buttons stay the same height and
        // vertically centered).
        descendant(".artifact-footer-overflow-btn") {
          display(.inlineFlex).important()
        }
        descendant(".artifact-footer-menu") {
          order(-1)
          flex(0, 0, perc(100))
          display(.grid)
          gridTemplateRows(fr(0))
          opacity(0)
          visibility(.hidden)
          transition(
            "grid-template-rows \(transitionDurationMedium.value) \(transitionTimingFunctionSystem.value), opacity \(transitionDurationBase.value) \(transitionTimingFunctionSystem.value), visibility \(transitionDurationMedium.value) \(transitionTimingFunctionSystem.value)"
          )
          media(prefersReducedMotion(.reduce)) {
            transition(.none).important()
          }
        }
        selector("& .artifact-footer[data-footer-menu-open='true'] .artifact-footer-menu") {
          gridTemplateRows(fr(1))
          opacity(1)
          visibility(.visible)
        }
        descendant(".artifact-footer-start") {
          display(.block)
          minHeight(0)
          minWidth(0)
          overflow(.hidden)
        }
        descendant(".artifact-footer-start-inner") {
          display(.flex)
          flexDirection(.row)
          flexWrap(.wrap)
          alignItems(.center)
          justifyContent(.flexStart)
          gap(spacing8)
          paddingBlockEnd(spacing8)
          borderBlockEnd(borderWidthBase, .solid, borderColorSubtle)
          marginBlockEnd(spacing8)
        }
        selector("& .artifact-footer-start .toggle-button-view") {
          display(.flex)
          flex(1, 1, px(0))
          minWidth(ButtonView.smallMinSize)
        }
        // Specificity beats `:root[data-phone-step='down'] .button-view[data-icon-only='true'][data-size='medium']`
        // and `button-view.css` loaded later in `all.css`; height is left untouched
        // so all buttons step 40px -> 32px together on narrow phones.
        selector(
          "& .artifact-footer .artifact-footer-start .button-view[data-icon-only='true'][data-size='medium']",
          "& .artifact-footer .artifact-footer-start .button-view"
        ) {
          width(perc(100)).important()
          minWidth(0).important()
          maxWidth(.none).important()
          justifyContent(.center).important()
          borderRadius(borderRadiusPill).important()
        }
      }
      descendant(".artifact-viewer-container") {
        flex(1)
        display(.flex)
        position(.relative)
        width(perc(100))
        minWidth(0)
        minHeight(0)
        maxWidth(perc(100))
        overflow(.clip)
        // Side by side is a comparison; stacked is what fits. On a narrow
        // screen the object takes the top half and its markup the bottom,
        // rather than two columns too thin to read either.
        media(maxWidth(maxWidthBreakpointMobile)) {
          flexDirection(.column).important()
        }
      }
      descendant(".artifact-object") {
        flex(1, 1, perc(50))
        display(.flex)
        position(.relative)
        minWidth(0)
        minHeight(0)
        overflow(.clip)
      }
      descendant(".artifact-error-host") {
        flexShrink(0)
        padding(spacing8)
        backgroundColor(backgroundColorBase)
        borderBlockStart(borderWidthBase, .solid, borderColorSubtle)
        boxSizing(.borderBox)
      }
      descendant(".artifact-error-host:empty") {
        display(.none)
      }
      descendant(".artifact-error-alert") {
        display(.flex)
        alignItems(.flexStart)
        gap(spacing8)
        width(perc(100))
        margin(0)
        padding(spacing16)
        borderWidth(borderWidthBase)
        borderStyle(.solid)
        borderColor(borderColorRed)
        borderRadius(borderRadiusBase)
        backgroundColor(backgroundColorRedSubtle)
        color(colorBase)
        fontFamily(typographyFontSans)
        fontSize(fontSizeMedium16)
        lineHeight(lineHeightMedium26)
        boxSizing(.borderBox)
      }
      descendant(".artifact-error-alert .artifact-error-icon") {
        display(.flex)
        alignItems(.center)
        height(lineHeightMedium26)
        color(colorRed)
        flexShrink(0)
      }
      descendant(".artifact-error-alert .artifact-error-content") {
        display(.flex)
        flexWrap(.wrap)
        alignItems(.center)
        columnGap(spacing12)
        rowGap(spacing4)
        flex(1)
        minWidth(0)
      }
      descendant(".artifact-error-alert .artifact-error-message") {
        flex(1, 1, px(240))
        minWidth(0)
        overflowWrap(.anywhere)
      }
      descendant(".artifact-error-alert .artifact-error-retry") {
        display(.inlineFlex)
        alignItems(.center)
        gap(spacing8)
        padding(spacing8)
        borderWidth(0)
        borderStyle(.none)
        borderRadius(borderRadiusBase)
        backgroundColor(backgroundColorTransparent)
        color(colorBlue)
        fontFamily(typographyFontSans)
        fontSize(fontSizeMedium16)
        fontWeight(fontWeightSemiBold)
        lineHeight(lineHeightSmall22)
        cursor(.pointer)
        boxSizing(.borderBox)
      }
      selector(
        "& .artifact-error-alert .artifact-error-retry:hover",
        "& .artifact-error-alert .artifact-error-retry:focus-visible"
      ) {
        backgroundColor(backgroundColorBlueSubtleHover)
        color(colorBlueHover)
      }
      descendant(".artifact-error-alert .artifact-error-retry:active") {
        backgroundColor(backgroundColorBlueSubtleActive)
      }
      descendant(".artifact-error-alert .artifact-error-retry svg") {
        display(.block)
        flexShrink(0)
      }
      descendant(".artifact-markup-viewport") {
        flex(1, 1, perc(50))
        position(.relative)
        minWidth(0)
        minHeight(0)
        overflow(.clip)
        // The pane, then what the host shows under it (`underMarkup`).
        display(.flex)
        flexDirection(.column)
      }
      // Its 1px edge is always there, transparent until the pane is ringed
      // (the host colors it), and so is the 1px around it the ring's
      // outline is drawn in, outward (user, 2026-11-05: "Draw the ring
      // outside"): the viewer clips its panes at its edge, and an outline
      // drawn inward lay over the page's outermost pixel, now the page
      // has no inset. Ringed or not, the text stands in the same place.
      descendant(".artifact-markup-box") {
        position(.relative)
        border(borderWidthBase, .solid, borderColorTransparent)
        margin(borderWidthBase)
        display(.flex)
        flexDirection(.column)
        flex(1, 1, .auto)
        minHeight(0)
        minWidth(0)
      }
      descendant(".artifact-markup-box > .artifact-markup") {
        width(perc(100))
        flex(1, 1, .auto)
        minHeight(0)
      }
      // A following page off its own frames (`markupFrames`): the pane
      // empty, as the server paints it and the reader keeps it.
      selector("&[data-markup-shown='false'] .artifact-markup .tei-page", "&[data-markup-shown='false'] .artifact-compare-parse .tei-page") {
        display(.none).important()
      }
      // The document's header, under its switch (user, 2026-10-21): code,
      // read-only on the code's own gray, the whole column while it is on,
      // a zone that scrolls both ways. It and the XML switch share the
      // column as radio toggles do: the header on puts the markup's pane
      // away, never stacked with the page's code.
      // Edged and ringed as the markup's box is, the same room around it
      // for the ring's outline, drawn outward: the two share the column.
      descendant(".artifact-document-header") {
        display(.none)
        border(borderWidthBase, .solid, borderColorTransparent)
        margin(borderWidthBase)
      }
      for (state, color) in [("added", borderColorGreen), ("removed", borderColorRed), ("changed", borderColorOrange)] {
        selector("& .artifact-document-header[data-ring='\(state)']") {
          border(borderWidthBase, .solid, color)
          outline(borderWidthBase, .solid, color)
          outlineOffset(px(0))
        }
        // The switch wears the ring only while the header is put away;
        // shown, the pane wears it (user, 2026-10-26).
        selector("&:not([data-header='true']) .artifact-header-toggle[data-ring='\(state)'] > .button-view") {
          borderColor(color).important()
          outline(borderWidthBase, .solid, color).important()
          outlineOffset(px(0)).important()
        }
      }
    }

    @CSSBuilder
    private func artifactPanesCSS() -> [CSSOM.CSSRule] {
      selector("&[data-header='true'] .artifact-document-header") {
        display(.flex)
        flexDirection(.column)
        flex(1, 1, .auto)
        minWidth(0)
        minHeight(0)
        overflow(.auto)
        backgroundColor(backgroundColorNeutralSubtle)
      }
      selector(
        "&[data-header='true']:not([data-overlay-active='true']):not([data-overlay-registered='true']) .artifact-markup-box"
      ) {
        display(.none).important()
      }
      // Right compare pane (`±`): mutually exclusive with Frame, showing
      // Previous Parse, unified XML Diff, or unified Header Diff at full height.
      selector("&:not([data-compare-shown='true']) .artifact-compare-viewport") {
        display(.none)
      }
      descendant(".artifact-compare-viewport") {
        flex(1, 1, perc(50))
        position(.relative)
        minWidth(0)
        minHeight(0)
        overflow(.clip)
        display(.flex)
        flexDirection(.column)
        borderInlineStart(borderWidthBase, .solid, borderColorSubtle)
        backgroundColor(backgroundColorBase)
        media(maxWidth(maxWidthBreakpointMobile)) {
          borderInlineStart(.none).important()
          borderBlockStart(borderWidthBase, .solid, borderColorSubtle).important()
        }
      }
      descendant(".artifact-compare-box") {
        position(.relative)
        border(borderWidthBase, .solid, borderColorTransparent)
        margin(borderWidthBase)
        display(.flex)
        flexDirection(.column)
        flex(1, 1, .auto)
        minHeight(0)
        minWidth(0)
      }
      descendant(".artifact-compare") {
        display(.flex)
        flexDirection(.column)
        flex(1, 1, .auto)
        minWidth(0)
        minHeight(0)
        overflow(.clip)
        backgroundColor(backgroundColorBase)
      }
      descendant(".artifact-compare-parse") {
        display(.flex)
        flexDirection(.column)
        flex(1, 1, .auto)
        minWidth(0)
        minHeight(0)
        overflow(.auto)
        padding(0)
        backgroundColor(backgroundColorBase)
        CSS.Property("touch-action", "pan-x pan-y")
        CSS.Property("overflow-anchor", "none")
        CSS.Property("overscroll-behavior", "contain")
        cursor(.grab)
      }
      descendant(".artifact-compare-diff") {
        display(.none)
      }
      descendant(".artifact-compare-header") {
        display(.none)
      }
      selector(
        "&[data-raw='true'] .artifact-compare-parse",
        "&[data-header='true'] .artifact-compare-parse"
      ) {
        display(.none)
      }
      selector("&[data-raw='true']:not([data-header='true']) .artifact-compare-diff") {
        display(.flex)
        flexDirection(.column)
        flex(1, 1, .auto)
        minWidth(0)
        minHeight(0)
        overflow(.clip)
      }
      selector("&[data-header='true'] .artifact-compare-header") {
        display(.flex)
        flexDirection(.column)
        flex(1, 1, .auto)
        minWidth(0)
        minHeight(0)
        overflow(.clip)
      }
      selector(
        "&[data-overlay-active='true']:not([data-compare-overlay='true']):not([data-frame-compare-overlay='true']) .artifact-compare-viewport",
        "&[data-overlay-registered='true']:not([data-compare-overlay='true']):not([data-frame-compare-overlay='true']) .artifact-compare-viewport"
      ) {
        display(.none).important()
      }
      descendant(".artifact-compare-parse .tei-page-text") {
        overflow(.visible).important()
      }
      selector("&:not([data-reflow='true']) .artifact-compare-parse [data-layer]") {
        width(.maxContent).important()
        maxWidth(.none).important()
      }
      selector("&:not([data-reflow='true']) .artifact-compare-parse .tei-page-text[data-type-area='true']") {
        overflowX(.visible)
      }
      selector("& .artifact-compare-parse [data-layer='rendering']", "& .artifact-compare-parse [data-layer='translated-rendering']") {
        CSS.Property("cursor", "inherit").important()
      }
      descendant(".artifact-compare-parse[data-over-text='true']") { cursor(.text) }
      descendant(".artifact-compare-parse[data-dragging='true']") { cursor(.grabbing) }
      descendant(".artifact-compare-parse[data-dragging='true'] *") { cursor(.grabbing).important() }
      selector("&[data-reflow='true'] .artifact-compare-parse") {
        cursor(.auto)
      }
      // The zone scrolls, never the code within it: its lines as wide as
      // the longest, on the gray the whole way.
      descendant(".artifact-document-header .code-view") {
        flex(1, 0, .auto)
        minWidth(perc(100))
        width(.maxContent)
        maxWidth(.none)
        overflow(.visible)
        borderRadius(0)
      }
      // Reflowed, its long lines wrap as the markup's code's do.
      selector("&[data-reflow='true'] .artifact-document-header .code-view") {
        width(perc(100)).important()
      }
      // Switched off with no markup, the column goes and the images take
      // the whole viewer, as an object's with no markup do.
      selector("&[data-header='false'] .artifact-markup-viewport[data-header-only='true']") {
        display(.none).important()
      }
      selector("&[data-header='false']:has(.artifact-markup-viewport[data-header-only='true']) .artifact-object") {
        CSS.Property("inset-inline-start", "0").important()
        CSS.Property("inset-block-start", "0").important()
        width(perc(100)).important()
        height(perc(100)).important()
      }
      // The overlay lays the markup's pane on the image: the header is
      // put away while it holds them.
      selector("&[data-overlay-active='true'] .artifact-document-header", "&[data-overlay-registered='true'] .artifact-document-header") {
        display(.none).important()
      }
      descendant(".artifact-markup") {
        // Half the surface, whichever way the two are laid out. Without the
        // zero minimums a flex item never shrinks past its content, and a
        // page of verse would take two thirds of the viewer.
        flex(1, 1, perc(50))
        minWidth(0)
        minHeight(0)
        overflow(.auto)
        // No padding of its own (user, 2026-10-10), nor has the markup
        // view (user, 2026-11-05): a state ring drawn on the pane's box
        // (TestamentView) stands just outside the pane, with the canvas
        // shown and put away alike.
        padding(0)
        // The divider sits on the markup's far edge, because the markup
        // comes first: to its right when the two are side by side, under it
        // when they stack. It used to be a leading border, from when the
        // object led and the markup sat to its right.
        borderInlineEnd(borderWidthBase, .solid, borderColorSubtle)
        backgroundColor(backgroundColorBase)
        media(maxWidth(maxWidthBreakpointMobile)) {
          borderInlineEnd(.none).important()
          borderBlockEnd(borderWidthBase, .solid, borderColorSubtle).important()
        }
      }
      // The page images switched off: the markup alone, the whole
      // width, with no divider beside or under it.
      selector("&[data-canvas-shown='false'] .artifact-object") {
        display(.none)
      }
      selector("&[data-canvas-shown='false'] .artifact-markup") {
        borderInlineEnd(.none).important()
        borderBlockEnd(.none).important()
      }
      selector(
        "&:not([data-raw='true']):not([data-reflow='true']):not([data-overlay-active='true']):not([data-overlay-registered='true']) .artifact-markup[data-at-fit='true']",
        "&:not([data-raw='true']):not([data-reflow='true']):not([data-overlay-active='true']):not([data-overlay-registered='true']) .artifact-compare-parse[data-at-fit='true']"
      ) {
        overflow(.hidden)
      }
      // The switch is in the header and the layers are in the pane, so the
      // rule that ties them lives on the viewer, where both are in scope.
      selector("&:has(.artifact-xml-toggle[data-pressed='true']) .artifact-markup [data-layer='rendering']") {
        display(.none)
      }
      // Flex, not block: a layer holding one element also holds the
      // whitespace around it in the markup, and a block container turns that
      // into a line box above and below—a gap that looks like padding
      // nobody asked for. A flex container drops whitespace-only children.
      selector("&:has(.artifact-xml-toggle[data-pressed='true']) .artifact-markup [data-layer='markup']") {
        display(.flex)
        flexDirection(.column)
        width(perc(100))
        minWidth(0)
        maxWidth(perc(100))
        // The markup pane owns both scrollbars. Giving this layer an
        // overflow value creates a second vertical scroller in Raw mode.
        overflow(.visible)
      }
      // Raw XML is intentionally preformatted and can contain very long
      // lines. Let it contribute overflow to `.artifact-markup`, which is
      // the single scroll owner for the entire markup half.
      // The rendered page's lines, Reflow off, overflow into the pane too
      // (user, 2026-10-12): `.artifact-markup` the one scroller for both
      // axes, as under Raw, so its sideways bar stays at the pane's edge
      // at every scroll, never at the foot of a tall page. (TEIView
      // scrolls its own lines where no pane holds it.)
      descendant(".artifact-markup .tei-page-text") {
        overflow(.visible).important()
      }
      // Reflow off, a page's layer is as wide as its longest line: the
      // shape its zoom fits (`ArtifactHydration.Instance.applyZoom`).
      // Two fingers on the pane pinch the text, never the page.
      selector("&:not([data-reflow='true']) .artifact-markup [data-layer]") {
        width(.maxContent).important()
        maxWidth(.none).important()
      }
      // Vertical-script quote and page layers expand horizontally across
      // columns even under Reflow; keep `[data-layer]` unconstrained only when
      // the layer itself or its structural page/text-block container declares
      // vertical writing mode (never matching inline `<bdi>` spans inside a
      // horizontal layer).
      selector(
        "& :is(.artifact-markup, .artifact-compare-parse) .tei-view[data-writing-mode^='vertical'] [data-layer='rendering']",
        "& :is(.artifact-markup, .artifact-compare-parse) .tei-page[data-writing-mode^='vertical'] [data-layer='rendering']",
        "& :is(.artifact-markup, .artifact-compare-parse) [data-layer][style*='writing-mode: vertical']",
        "& :is(.artifact-markup, .artifact-compare-parse) [data-layer][style*='writing-mode:vertical']",
        "& :is(.artifact-markup, .artifact-compare-parse) [data-layer][data-writing-mode^='vertical']",
        "& :is(.artifact-markup, .artifact-compare-parse) [data-layer]:has(> .tei-page-text[data-writing-mode^='vertical'])",
        "& :is(.artifact-markup, .artifact-compare-parse) [data-layer]:has(> .tei-page-text[style*='writing-mode: vertical'])",
        "& :is(.artifact-markup, .artifact-compare-parse) [data-layer]:has(> .tei-page-text[style*='writing-mode:vertical'])"
      ) {
        width(.maxContent).important()
        maxWidth(.none).important()
      }
      selector(
        "& :is(.artifact-markup, .artifact-compare-parse) [data-layer]:has(> .tei-text-block[data-writing-mode^='vertical'])",
        "& :is(.artifact-markup, .artifact-compare-parse) [data-layer]:has(> .tei-text-block[style*='writing-mode: vertical'])",
        "& :is(.artifact-markup, .artifact-compare-parse) [data-layer]:has(> .tei-text-block[style*='writing-mode:vertical'])",
        "& :is(.artifact-markup, .artifact-compare-parse) [data-layer]:has(> .tei-page-text > .tei-text-block[data-writing-mode^='vertical'])",
        "& :is(.artifact-markup, .artifact-compare-parse) [data-layer]:has(> .tei-page-text > .tei-text-block[style*='writing-mode: vertical'])",
        "& :is(.artifact-markup, .artifact-compare-parse) [data-layer]:has(> .tei-page-text > .tei-text-block[style*='writing-mode:vertical'])"
      ) {
        width(.maxContent).important()
        maxWidth(.none).important()
      }
      // The rendered page takes the pane's cursor (the hand where a drag
      // pans, the I-beam over its text), whatever its view sets for itself
      // (an editable reader's, a Revise page's, sets the arrow, user,
      // 2026-10-14); a word with a gloss keeps its own.
      selector("& .artifact-markup [data-layer='rendering']", "& .artifact-markup [data-layer='translated-rendering']") {
        CSS.Property("cursor", "inherit").important()
      }
      descendant(".artifact-markup[data-over-text='true']") { cursor(.text) }
      descendant(".artifact-markup[data-dragging='true']") { cursor(.grabbing) }
      descendant(".artifact-markup[data-dragging='true'] *") { cursor(.grabbing).important() }
      selector("& .artifact-markup") {
        CSS.Property("touch-action", "pan-x pan-y")
        // Its scroll is the reader's or the sync's alone: the browser's
        // anchoring would move it again after each zoom.
        CSS.Property("overflow-anchor", "none")
        // A swipe at its edge stays in it, as the image's does.
        CSS.Property("overscroll-behavior", "contain")
        // Panned by a drag off its text, as the image is: the text keeps
        // its I-beam, the rest of the pane the hand.
        cursor(.grab)
      }
      // Reflowed, it is a text pane that scrolls (user, 2026-10-14): the
      // browser's own cursor, the I-beam over its text; nothing pans.
      // So is its code (user, 2026-10-15): XML on, the browser's own
      // cursor, the I-beam over the code, the arrow elsewhere; nothing
      // pans. `data-raw` is the hydrated state (`showLayers`), never a
      // `:has()` the browser may not reevaluate.
      selector("&[data-reflow='true'] .artifact-markup", "&[data-raw='true'] .artifact-markup") {
        cursor(.auto)
      }
      // No inset on any pane (user, 2026-11-05): the text fills its pane
      // edge to edge as the scan fills its own, the two matching exactly,
      // so the trace stays on the frame (TEIView has none of its own). The
      // white around the text is its page's own (its type area's margins),
      // never the pane's. A page with no margins of its own (a typed quote,
      // a page with no type area) runs to the pane's edge, Reflow on or off
      // alike. Reflowed, the page keeps the scale it has unreflowed
      // (reversing 2026-11-03's fixed inset, which drew it smaller), fitted
      // as the unreflowed page is, edge to edge.
      // The same two positioned panes interpolate into an overlay,
      // rather than switching layout models halfway through the reveal.
      selector("&[data-canvas-shown='true']:has(.artifact-markup-viewport) .artifact-markup-viewport", "&[data-canvas-shown='true']:has(.artifact-markup-viewport) .artifact-object") {
        position(.absolute)
        CSS.Property("inset-block-start", "0")
        CSS.Property("inset-inline-start", "0")
        width(perc(50))
        height(perc(100))
        // On the overlay's one clock and curve (`OverlayMotion`).
        CSS.Property("transition", Self.overlayTransition)
        media(maxWidth(maxWidthBreakpointMobile)) {
          width(perc(100))
          height(perc(50))
        }
        media("(prefers-reduced-motion: reduce)") { CSS.Property("transition", "none") }
      }
      // Before client hydration scales and centers a page (`applyPageScale`),
      // keep the raw unscaled 1:1 SSR markup hidden and suppress its premature
      // scrollbar while script is active (`<html data-js>`) and WASM has not
      // failed (`data-wasm-status='failed'`), avoiding a zoomed-in left-aligned
      // flash during HTML streaming and slow WASM downloads. Unblocks immediately
      // if WASM reports `failed`, or after 45s as a safety cap; no-JS readers
      // see the centered SSR markup immediately.
      selector("&:not([data-artifact-hydrated='true']):not([data-typed-text='true']) .artifact-markup .tei-page") {
        CSS.Property("margin-inline", "auto")
      }
      selector("[data-js]:not([data-wasm-status='failed']) &:not([data-artifact-hydrated='true']):not([data-typed-text='true']) .artifact-markup") {
        overflow(.hidden)
        animation("artifact-hydrate-overflow 0s linear 5s 1 forwards")
      }
      selector("[data-js]:not([data-wasm-status='failed']) &:not([data-artifact-hydrated='true']):not([data-typed-text='true']) .artifact-markup .tei-view") {
        visibility(.hidden)
        opacity(0)
        animation("artifact-hydrate-reveal 0s linear 5s 1 forwards")
      }
      keyframes("artifact-hydrate-overflow") {
        to { overflow(.auto) }
      }
      keyframes("artifact-hydrate-reveal") {
        to {
          visibility(.visible)
          opacity(1)
        }
      }
    }

    @CSSBuilder
    private func artifactSplitCSS() -> [CSSOM.CSSRule] {
      descendant(".artifact-split-pane") {
        display(.none)
        fontFamily(typographyFontMono)
        fontSize(fontSizeMedium16)
        lineHeight(lineHeightSmall22)
        backgroundColor(backgroundColorBase)
        color(colorSubtle)
      }
      selector("&[data-diff-split='true'][data-header='false'] .artifact-markup") {
        display(.none)
      }
      selector("&[data-diff-split='true'][data-header='false'] .artifact-split-previous") {
        display(.block)
        flex(1, 1, .auto)
        minWidth(0)
        minHeight(0)
        overflow(.auto)
      }
      selector("&[data-diff-split='true'][data-header='true'] .artifact-document-header") {
        overflow(.clip)
      }
      selector("&[data-diff-split='true'][data-header='true'] .artifact-document-header > .code-view") {
        display(.none)
      }
      selector("&[data-diff-split='true'][data-header='true'] .artifact-split-header-previous") {
        display(.block)
        flex(1, 1, .auto)
        minWidth(0)
        minHeight(0)
        overflow(.auto)
      }
      selector(
        "&[data-diff-split='true'] .artifact-markup-box",
        "&[data-diff-split='true'] .artifact-document-header"
      ) {
        borderColor(borderColorTransparent).important()
        outline(.none).important()
      }
      selector(
        "&[data-diff-split='true'] .artifact-compare-diff",
        "&[data-diff-split='true'] .artifact-compare-header",
        "&[data-diff-split='true'] .artifact-compare-parse"
      ) {
        display(.none).important()
      }
      selector("&[data-diff-split='true'] .artifact-split-proposed") {
        display(.block)
        flex(1, 1, .auto)
        minWidth(0)
        minHeight(0)
        overflow(.auto)
      }
      for (state, color) in [("added", borderColorGreen), ("removed", borderColorRed), ("changed", borderColorOrange), ("stale", borderColorOrange)] {
        selector("& .artifact-compare-box[data-ring='\(state)']") {
          border(borderWidthBase, .solid, color)
          outline(borderWidthBase, .solid, color)
          outlineOffset(px(0))
        }
      }
      descendant(".artifact-split-lines") {
        display(.flex)
        flexDirection(.column)
        minWidth(0)
      }
      selector("&:not([data-reflow='true']) .artifact-split-lines") {
        width(.maxContent)
        minWidth(perc(100))
      }
      selector("&[data-reflow='true'] .artifact-split-lines") {
        width(.auto)
      }
      descendant(".artifact-split-pane .diff-row") {
        display(.flex)
        alignItems(.baseline)
        gap(spacing8)
        minHeight(lineHeightSmall22)
        paddingInline(spacing8)
        boxSizing(.borderBox)
      }
      selector("&:not([data-reflow='true']) .artifact-split-pane .diff-content") {
        whiteSpace(.pre)
        overflowWrap(.normal)
        flexShrink(0)
      }
      selector("&[data-reflow='true'] .artifact-split-pane .diff-content") {
        minWidth(0)
        whiteSpace(.preWrap)
        overflowWrap(.anywhere)
      }
      descendant(".artifact-split-pane .diff-sign") {
        flexShrink(0)
        width(ch(1))
        whiteSpace(.pre)
        userSelect(.none)
      }
      descendant(".artifact-split-pane .diff-gap") {
        minHeight(lineHeightSmall22)
        paddingInline(spacing8)
        userSelect(.none)
        color(colorSubtle)
      }
      descendant(".artifact-split-num") {
        CSS.Property("min-width", "var(--split-num-width, 2ch)")
        textAlign(.end)
        color(colorSubtle)
        CSS.Property("font-variant-numeric", "tabular-nums")
        userSelect(.none)
        flexShrink(0)
      }
      selector("& .artifact-split-pane .diff-row[data-diff-line='removed']") {
        backgroundColor(backgroundColorRedSubtle)
        color(colorBase)
      }
      selector("& .artifact-split-pane .diff-row[data-diff-line='inserted']") {
        backgroundColor(backgroundColorGreenSubtle)
        color(colorBase)
      }
      selector("& .artifact-split-pane .diff-row[data-diff-line='spacer']") {
        backgroundColor(backgroundColorNeutralSubtle)
        userSelect(.none)
      }
#if SERVER
        // Syntax roles inside Split diff panes (cloned `.diff-content` spans);
        // `.diff-changed` rules below keep changed spans `colorOnSolid` white.
        CodeSyntax.highlightCSS("& .artifact-split-pane .diff-content")
      #endif
      selector("& .artifact-split-pane .diff-row[data-diff-line='removed'] .diff-changed") {
        backgroundColor(backgroundColorRed)
        color(colorOnSolid)
        borderRadius(borderRadiusMinimal)
        webkitBoxDecorationBreak(.clone)
        boxDecorationBreak(.clone)
      }
      selector("& .artifact-split-pane .diff-row[data-diff-line='inserted'] .diff-changed") {
        backgroundColor(backgroundColorGreen)
        color(colorOnSolid)
        borderRadius(borderRadiusMinimal)
        webkitBoxDecorationBreak(.clone)
        boxDecorationBreak(.clone)
      }
      descendant(".artifact-split-pane .diff-changed-break") {
        display(.inlineBlock)
        width(ch(1))
        height(em(1))
        verticalAlign(.textBottom)
      }
      // Parse `[±]`: Previous Parse sits left (top on <=720px), Proposed Parse right (bottom),
      // positioned like `Parse | Frame` so `[Overlay]` smoothly slides both panes together
      // into one full-width stacked pane on the same transition clock.
      selector(
        "&[data-compare-shown='true']:not([data-raw='true']):not([data-header='true']):not([data-diff-split='true']) .artifact-compare-viewport",
        "&[data-compare-shown='true']:not([data-raw='true']):not([data-header='true']):not([data-diff-split='true']) .artifact-markup-viewport"
      ) {
        position(.absolute)
        CSS.Property("inset-block-start", "0")
        CSS.Property("inset-inline-start", "0")
        width(perc(50))
        height(perc(100))
        CSS.Property("transition", Self.overlayTransition)
        media(maxWidth(maxWidthBreakpointMobile)) {
          width(perc(100))
          height(perc(50))
        }
        media("(prefers-reduced-motion: reduce)") { CSS.Property("transition", "none") }
      }
      selector("&[data-compare-shown='true']:not([data-raw='true']):not([data-header='true']):not([data-diff-split='true']):not([data-compare-overlay='true']) .artifact-compare-viewport") {
        borderInlineStart(.none).important()
        borderInlineEnd(borderWidthBase, .solid, borderColorSubtle)
        media(maxWidth(maxWidthBreakpointMobile)) {
          borderInlineEnd(.none).important()
          borderBlockStart(.none).important()
          borderBlockEnd(borderWidthBase, .solid, borderColorSubtle).important()
        }
      }
      selector("&[data-compare-shown='true']:not([data-raw='true']):not([data-header='true']):not([data-diff-split='true']) .artifact-markup-viewport") {
        CSS.Property("inset-inline-start", "50%")
        media(maxWidth(maxWidthBreakpointMobile)) {
          CSS.Property("inset-inline-start", "0")
          CSS.Property("inset-block-start", "50%")
        }
      }
    }

    @CSSBuilder
    private func artifactOverlayCSS() -> [CSSOM.CSSRule] {
      selector("&[data-canvas-shown='true']:has(.artifact-markup-viewport) .artifact-object") {
        CSS.Property("inset-inline-start", "50%")
        media(maxWidth(maxWidthBreakpointMobile)) {
          CSS.Property("inset-inline-start", "0")
          CSS.Property("inset-block-start", "50%")
        }
      }
      selector(
        "&[data-overlay-active='true']:not([data-frame-compare-overlay='true']) .artifact-object",
        "&[data-overlay-active='true']:not([data-frame-compare-overlay='true']) .artifact-markup-viewport"
      ) {
        CSS.Property("inset-inline-start", "0").important()
        CSS.Property("inset-block-start", "0").important()
        width(perc(100)).important()
        height(perc(100)).important()
      }
      selector("&[data-overlay-active='true'] .artifact-viewer-container") {
        display(.block)
      }
      selector(
        "&[data-overlay-active='true']:not([data-frame-compare-overlay='true']) .artifact-object",
        "&[data-overlay-active='true']:not([data-frame-compare-overlay='true']) .artifact-markup-viewport"
      ) {
        position(.absolute)
        width(perc(100)).important()
        height(perc(100)).important()
      }
      selector("&[data-overlay-active='true'] .artifact-markup-viewport") {
        zIndex(zIndexStacking1)
      }
      // The overlay draws structure over a faint scan (user, 2026-10-28:
      // the scan at a quarter, `overlayScanFade`): from overlay on
      // until off has run, the text on no ground of its own, the scan
      // fading under it to a quarter and back on the overlay's one clock
      // (`--artifact-overlay-progress`).
      selector("&[data-overlay-fading='true'] .artifact-markup") {
        backgroundColor(.transparent).important()
      }
      selector("&[data-overlay-fading='true'] .artifact-object") {
        CSS.Property("opacity", Self.overlayScanFade)
      }
      // A pane that is not the rendering putting the overlay away (the
      // XML, the header, Reflow: `overlayAside`), on the overlay's own
      // exit (user, 2026-10-26): the panes slide apart and the image fades
      // in under it as on any Overlay off; in the moving column the
      // edition fades out while that pane—the header and its diff, the
      // XML's code and the page's diff—fades in where it will rest, on the
      // same clock (`--artifact-overlay-progress`, 1 to 0 on the way out).
      // The edition's box is out of the column's flow meanwhile, over it,
      // so the incoming panes lay out as they will stand. Put away, the
      // edition fades back in on its way onto the scan.
      selector("&[data-overlay-put-away='true'][data-overlay-fading='true'] .artifact-markup-box") {
        position(.absolute).important()
        CSS.Property("inset", "0").important()
        zIndex(zIndexStacking1)
        CSS.Property("opacity", "var(--artifact-overlay-progress, 0)")
      }
      selector(
        "&[data-overlay-put-away='true'][data-overlay-fading='true'][data-header='true'] .artifact-document-header"
      ) {
        display(.flex).important()
        CSS.Property("opacity", "calc(1 - var(--artifact-overlay-progress, 0))")
      }
      // The XML's code, in a box of its own in the column (`xmlHandoff`),
      // the edition's own box leaving over it.
      selector("&[data-overlay-put-away='true'][data-overlay-fading='true'] .artifact-xml-handoff") {
        display(.flex).important()
        flexDirection(.column)
        flex(1, 1, .auto)
        minHeight(0)
        overflow(.hidden)
        backgroundColor(backgroundColorNeutralSubtle)
        CSS.Property("opacity", "calc(1 - var(--artifact-overlay-progress, 0))")
      }
      descendant(".artifact-xml-handoff") { display(.none) }
      // A code pane (the XML's, the header's, the XML's stand-in on its
      // way in) has no inset either (user, 2026-11-05: "rm padding from
      // xml pane too"), as the frame and the text have none: its lines run
      // from the pane's edge, the first at its top.
      // Inside `.artifact-markup` (which is itself the zoom/pan scrollport),
      // a type-area page's outer box is its leaf's size while any unfitted
      // line overhang remains visible rather than clipped mid-word by a
      // nested inner horizontal scroll container (`Title page (p. 1)`, 2026-12-01).
      selector("&:not([data-reflow='true']) .artifact-markup .tei-page-text[data-type-area='true']") {
        overflowX(.visible)
      }
      selector("& .artifact-markup .code-view", "& .artifact-document-header .code-view", "& .artifact-xml-handoff .code-view") {
        padding(0)
      }
      // Its numbered lines each hold their number inside their own box, the
      // gutter their own padding (the number's 4 either side, CodeView's):
      // a line laid out as it comes into view paints within its box alone
      // (below), and a number drawn outside it was clipped away (user,
      // 2026-10-27); so too a line's ground runs the whole row.
      selector("& .artifact-markup .code-view[data-lined='true'] .code-code", "& .artifact-document-header .code-view[data-lined='true'] .code-code", "& .artifact-xml-handoff .code-view[data-lined='true'] .code-code") {
        CSS.Property("padding-inline-start", "0")
      }
      selector("& .artifact-markup .code-view[data-lined='true'] .code-line", "& .artifact-document-header .code-view[data-lined='true'] .code-line", "& .artifact-xml-handoff .code-view[data-lined='true'] .code-line") {
        // Its gutter (`readerGutter`), where its diff's "Diff" word and text
        // start below it (PassageDiffSyncView).
        CSS.Property("padding-inline-start", Self.readerGutter)
      }
      selector(
        "& .artifact-markup .code-view[data-lined='true'] .code-line::before",
        "& .artifact-document-header .code-view[data-lined='true'] .code-line::before",
        "& .artifact-xml-handoff .code-view[data-lined='true'] .code-line::before",
        "& .artifact-markup .code-view[data-lined='true'] .code-gutter-lines > span",
        "& .artifact-document-header .code-view[data-lined='true'] .code-gutter-lines > span",
        "& .artifact-xml-handoff .code-view[data-lined='true'] .code-gutter-lines > span"
      ) {
        CSS.Property("inset-inline-start", "0")
        CSS.Property("width", Self.readerGutter)
        CSS.Property("box-sizing", "border-box")
        CSS.Property("padding-inline", "calc((\(Self.readerGutter) - var(--gutter)) / 2)")
        textAlign(.end)
      }
      // A code line whose box the image shows as the pointer is on it
      // (`markRegionLine`): its ground a selected line's, gutter to edge,
      // its number in the text's color, as the editor marks the line its
      // caret is on.
      descendant(".code-line[data-region-hover='true']") { backgroundColor(backgroundColorCurrentLine) }
      descendant(".code-line[data-region-hover='true']::before") { color(colorBase) }
      // Single-pane Parse-over-Parse Diff Overlay (`[±]` + `[Overlay]`):
      // slides Previous Parse (bottom, faded to 0.25) and Proposed Parse (top,
      // crisp 1.0 with diff ring and `.artifact-structure` change boxes) into
      // one full-width stacked pane, matching `Parse | Frame` overlay.
      selector(
        "&[data-compare-overlay='true'] .artifact-compare-viewport",
        "&[data-compare-overlay='true'] .artifact-markup-viewport"
      ) {
        CSS.Property("inset-inline-start", "0").important()
        CSS.Property("inset-block-start", "0").important()
        width(perc(100)).important()
        height(perc(100)).important()
      }
      selector("&[data-compare-shown='true'][data-overlay-fading='true']:not([data-raw='true']):not([data-header='true']):not([data-frame-compare-overlay='true']) .artifact-compare-viewport") {
        zIndex(zIndexStacking0)
        borderInlineEnd(.none).important()
        borderBlockEnd(.none).important()
        pointerEvents(.none)
        CSS.Property("opacity", Self.overlayScanFade)
      }
      selector("&[data-compare-shown='true'][data-overlay-fading='true']:not([data-raw='true']):not([data-header='true']) .artifact-markup-viewport") {
        zIndex(zIndexStacking1)
      }
      selector(
        "&[data-compare-shown='true'][data-overlay-fading='true']:not([data-raw='true']):not([data-header='true']) .artifact-compare",
        "&[data-compare-shown='true'][data-overlay-fading='true']:not([data-raw='true']):not([data-header='true']) .artifact-compare-parse"
      ) {
        backgroundColor(.transparent).important()
      }
      selector("&[data-compare-shown='true'][data-overlay-fading='true']:not([data-raw='true']):not([data-header='true']) .artifact-compare-parse") {
        overflow(.hidden).important()
      }
      selector("&[data-compare-shown='true'][data-overlay-fading='true']:not([data-raw='true']):not([data-header='true']) .artifact-markup .tei-page-text") {
        CSS.Property("isolation", "isolate")
      }
      selector(
        "&[data-overlay-active='true']:not([data-compare-overlay='true']) .artifact-markup",
        "&[data-overlay-registered='true']:not([data-compare-overlay='true']) .artifact-markup"
      ) {
        overflow(.hidden).important()
        backgroundColor(.transparent).important()
        borderInlineEnd(.none).important()
        borderBlockEnd(.none).important()
      }
      selector(
        "&[data-overlay-active='true']:not([data-overlay-fading='true']):not([data-compare-overlay='true']):not([data-frame-compare-overlay='true']) .artifact-object"
      ) {
        CSS.Property("opacity", "0.25")
      }
      selector("&[data-overlay-active='true'] .frame-viewport") { CSS.Property("touch-action", "none") }
      selector("& .artifact-detach-toggle[data-pressed='true'] .button-view:disabled") {
        backgroundColor(backgroundColorBlue).important()
        borderColor(backgroundColorBlue).important()
        CSS.Property("opacity", "0.5")
      }
    }

    @CSSBuilder
    private func artifactFrameCompareOverlayCSS() -> [CSSOM.CSSRule] {
      // Side-by-side `Before (Frame+Parse) | After (Frame+Parse)` Diff Overlay:
      // Left 50% (top 50% on mobile) renders Previous Parse (1.0 opacity) over a
      // 0.25-opacity Scan inside `.artifact-compare-viewport`; Right 50% (bottom
      // 50% on mobile) stacks `.artifact-object` (0.25 scan) and Proposed Parse
      // (`.artifact-markup-viewport`, 1.0 opacity with diff ring).
      descendant(".artifact-compare-frame") {
        display(.none)
      }
      selector("&[data-frame-compare-overlay='true'] .artifact-compare-viewport") {
        position(.absolute)
        CSS.Property("inset-block-start", "0")
        CSS.Property("inset-inline-start", "0")
        width(perc(50))
        height(perc(100))
        zIndex(zIndexStacking1)
        boxSizing(.borderBox)
        borderInlineStart(.none).important()
        borderInlineEnd(borderWidthBase, .solid, borderColorSubtle)
        media(maxWidth(maxWidthBreakpointMobile)) {
          width(perc(100))
          height(perc(50))
          borderInlineEnd(.none).important()
          borderBlockStart(.none).important()
          borderBlockEnd(borderWidthBase, .solid, borderColorSubtle).important()
        }
      }
      selector("&[data-frame-compare-overlay='true'] .artifact-compare-frame") {
        display(.flex)
        position(.absolute)
        inset(0)
        width(perc(100))
        height(perc(100))
        minWidth(0)
        minHeight(0)
        overflow(.clip)
        zIndex(zIndexStacking0)
        pointerEvents(.none)
        CSS.Property("opacity", Self.overlayScanFade)
      }
      selector(".artifact-compare-frame [data-service-id][data-active='false']") {
        display(.none)
      }
      selector("&[data-frame-compare-overlay='true'] .artifact-compare-box") {
        zIndex(zIndexStacking1)
      }
      selector(
        "&[data-frame-compare-overlay='true'] .artifact-compare",
        "&[data-frame-compare-overlay='true'] .artifact-compare-parse"
      ) {
        backgroundColor(.transparent).important()
      }
      selector("&[data-frame-compare-overlay='true'] .artifact-compare-parse") {
        overflow(.hidden).important()
        CSS.Property("touch-action", "none")
      }
      selector("&[data-frame-compare-overlay='true'] .artifact-compare-parse .tei-page-text") {
        CSS.Property("isolation", "isolate")
      }
      selector(
        "&[data-frame-compare-overlay='true'] .artifact-object",
        "&[data-frame-compare-overlay='true'] .artifact-markup-viewport"
      ) {
        position(.absolute)
        CSS.Property("inset-block-start", "0").important()
        CSS.Property("inset-inline-start", "50%").important()
        width(perc(50)).important()
        height(perc(100)).important()
        media(maxWidth(maxWidthBreakpointMobile)) {
          CSS.Property("inset-inline-start", "0").important()
          CSS.Property("inset-block-start", "50%").important()
          width(perc(100)).important()
          height(perc(50)).important()
        }
      }
      // Starting state when `.artifact-object` enters side-by-side diff overlay
      // from full-width Parse-over-Parse (`[Frame]` ON): pinned at full-width
      // for one style pass, then released so CSS `overlayTransition` glides it
      // to 50% in exact lockstep with `.artifact-markup-viewport`.
      selector("&[data-frame-compare-overlay='true'] .artifact-object[data-transition-from='full']") {
        CSS.Property("inset-block-start", "0").important()
        CSS.Property("inset-inline-start", "0").important()
        width(perc(100)).important()
        height(perc(100)).important()
        CSS.Property("transition", "none").important()
      }
      selector("&[data-frame-compare-overlay='true'] .artifact-object") {
        zIndex(zIndexStacking0)
      }
      selector("&[data-frame-compare-overlay='true'] .artifact-markup-viewport") {
        zIndex(zIndexStacking1)
      }
      selector("&[data-frame-compare-overlay='true'] .artifact-markup") {
        overflow(.hidden).important()
        CSS.Property("touch-action", "none")
        borderInlineEnd(.none).important()
        borderBlockEnd(.none).important()
      }
      // Align the Parse loading spinner (`.testament-page-loading`) dead-center
      // over the underlying 0.25 scan's `.frame-spinner` (`position: absolute;
      // inset: 0; padding: 0`) so both layers' spinners stack concentrically and
      // turn in lockstep (`loader.js` locks `-sector-spin` animations to t=0).
      selector(
        "&[data-overlay-active='true'] .testament-page-loading",
        "&[data-overlay-fading='true'] .testament-page-loading",
        "&[data-overlay-registered='true'] .testament-page-loading",
        "&[data-frame-compare-overlay='true'] .testament-page-loading"
      ) {
        position(.absolute)
        inset(0)
        minHeight(0)
        padding(0)
      }
    }

    @CSSBuilder
    private func artifactControlsCSS() -> [CSSOM.CSSRule] {
      selector("& .artifact-detach-toggle[data-pressed='true'] .button-view:disabled .button-icon", "& .artifact-detach-toggle[data-pressed='true'] .button-view:disabled .button-label") {
        color(colorOnSolid).important()
      }
      // A page whose main text block was measured on its scan (user,
      // 2026-10-14), from overlay on until overlay off has run: the
      // edition's page on top, never scrolled (its zoom and pan the
      // overlay's own), the scan's structure drawn behind the edition's
      // glyphs and above the faded scan (`.artifact-structure`).
      selector("&[data-overlay-registered='true'] .artifact-markup-viewport") {
        zIndex(zIndexStacking1)
      }
      selector("&[data-overlay-registered='true'] .artifact-markup") {
        overflow(.hidden).important()
        CSS.Property("touch-action", "none")
      }
      selector("&[data-overlay-registered='true'] .artifact-markup .tei-page-text") {
        CSS.Property("isolation", "isolate")
      }
      // The structure overlay's scene (`drawStructure`), in the layer's
      // own pixels: the edition's outlines solid, the scan's dashed, a
      // stroke the screen's width whatever the zoom; quiet within the
      // tolerance, the diff's colors past it—orange a pair off, green an
      // edition line the scan lacks, red a scan line the edition lacks.
      descendant(".artifact-structure") {
        // Fading in as the scan fades out, on the same clock.
        CSS.Property("opacity", "var(--artifact-overlay-progress, 1)")
        position(.absolute)
        CSS.Property("left", "0")
        CSS.Property("top", "0")
        width(0)
        height(0)
        overflow(.visible)
        pointerEvents(.none)
        zIndex(-1)
      }
      descendant(".artifact-structure svg") {
        position(.absolute)
        CSS.Property("left", "0")
        CSS.Property("top", "0")
        width(px(1))
        height(px(1))
        overflow(.visible)
      }
      selector("& .artifact-structure rect", "& .artifact-structure polygon") {
        CSS.Property("fill", "none")
        CSS.Property("stroke", borderColorSubtle.value)
        CSS.Property("stroke-width", borderWidthBase.value)
        CSS.Property("vector-effect", "non-scaling-stroke")
      }
      descendant(".artifact-structure [data-side='scan']") {
        CSS.Property("stroke-dasharray", spacing4.value + " " + spacing4.value)
      }
      selector("& .artifact-structure [data-state='off']", "& .artifact-structure [data-state='extra']", "& .artifact-structure [data-state='missing']") {
        CSS.Property("stroke-width", "calc(2 * " + borderWidthBase.value + ")")
      }
      descendant(".artifact-structure [data-state='off']") { CSS.Property("stroke", colorOrange.value) }
      descendant(".artifact-structure [data-state='extra']") { CSS.Property("stroke", colorGreen.value) }
      descendant(".artifact-structure [data-state='missing']") { CSS.Property("stroke", colorRed.value) }
      // The edition's word the scan's under the pointer is (user,
      // 2026-10-14; 2026-12-12: blue ink on Parse, matching Parse's own
      // hover/open state, while the raster scan wears the translucent blue
      // band). Suppress flaky WebKit `:hover` blue paint inside hydrated
      // scaled markup so selection-end terms cannot stay blue after unhover;
      // explicit `data-corresponding` / open / focus-visible states govern.
      selector(
        "[data-wasm-status='started'] & .artifact-markup .tei-word[role='button']:hover:not([data-corresponding='true']):not([aria-expanded='true']):not([data-gloss-active='true']):not(:focus-visible)",
        "[data-wasm-status='started'] & .artifact-markup [data-gloss-element]:hover:not([data-corresponding='true']):not([aria-expanded='true']):not(:focus-visible)",
        "[data-wasm-status='started'] & .artifact-compare-parse .tei-word[role='button']:hover:not([data-corresponding='true']):not([aria-expanded='true']):not([data-gloss-active='true']):not(:focus-visible)",
        "[data-wasm-status='started'] & .artifact-compare-parse [data-gloss-element]:hover:not([data-corresponding='true']):not([aria-expanded='true']):not(:focus-visible)"
      ) {
        color(.inherit)
      }
      selector(
        "& .artifact-markup .tei-word[data-corresponding='true']",
        "& .artifact-markup [data-gloss-element][data-corresponding='true']",
        "& .artifact-compare-parse .tei-word[data-corresponding='true']",
        "& .artifact-compare-parse [data-gloss-element][data-corresponding='true']"
      ) {
        color(colorBlue)
      }
      // The code in the pane on the page's ground, gutter and all, as an
      // editor's (Xcode's) is (user, 2026-10-12); a code block in prose
      // keeps the code's gray, to stand apart from it.
      selector("& .artifact-markup .code-view", "& .artifact-markup .code-view .code-gutter") {
        backgroundColor(backgroundColorBase).important()
      }
      // An editor's too (a Revise page's, CodeEditorView): in a form field
      // it is its own sideways scrollport (2026-10-28), but in the pane the
      // pane is the one scroller, both ways, so its lines scroll with the
      // pane and its diff's box follows the pane, never a box nested in it.
      selector(
        "& .artifact-markup [data-layer='markup'] .code-view",
        "& .artifact-markup [data-layer='markup'] .code-editor-view"
      ) {
        width(perc(100))
        minWidth(0)
        maxWidth(perc(100))
        overflow(.visible)
      }
      // The code itself keeps the width of its longest line (CodeView's
      // own): the block above holds the row at the pane's width, so the
      // line overflows into the pane's scroller rather than widening the
      // row, and the text's box still spans its text—what a selection
      // dragged past the pane's edge extends into.
      // Only the markup and the canvas of the page on screen. The rest
      // stay in the document so that paging is a class change, not a fetch.
      selector(
        ".artifact-markup [data-service-id][data-active='false']",
        ".artifact-compare-parse [data-service-id][data-active='false']",
        ".artifact-object [data-service-id][data-active='false']"
      ) {
        display(.none)
      }
      // 56, as the header: 40 controls, 8 on every side of them. The
      // pager and fullscreen at the row's end, the start in RTL.
      // Never squeezed by the viewer's column: a header grown tall (its
      // find bar open) takes the markup's room, never the pager's.
      // One row, never wrapped and never wider than the viewer (user,
      // 2026-11-03): where its controls do not fit, it scrolls sideways
      // under its own plain scrollbar, and the page never widens for it.
      // Resting height of one chrome row (header or closed footer), tracked
      // as a CSS variable so hosts can lock `.artifact-viewer-container` height
      // and let the outer `.artifact-view` grow when the footer menu or header
      // bar expands.
      selector("&") {
        CSS.Property(
          "--artifact-row-height",
          "calc(\(ButtonView.ButtonSize.medium.minSize.value) + \(spacing8.value) * 2 + \(borderWidthBase.value))"
        )
      }
      // Packed from its start, so the start is never cut off out of reach.
      // No edge fade on the footer now that narrow containers collapse mode
      // toggles into the animated vertical menu.
      descendant(".artifact-footer") {
        containerType(.inlineSize)
        containerName("artifact-footer")
        display(.block)
        flexShrink(0)
        padding(spacing8)
        minWidth(0)
        overflow(.visible)
        minHeight(minSizeInteractiveTouch)
        boxSizing(.borderBox)
        borderBlockStart(borderWidthBase, .solid, borderColorSubtle)
      }
      // At the header row's own padding, nothing added (user, 2026-11-05:
      // "label without padding would look wack, remove additional padding
      // we added but not 0 it, keep header overall padding"): the inset
      // that lined it up with the text's old 16 is gone with that inset.
      descendant(".artifact-canvas-label") {
        fontSize(fontSizeMedium16)
        color(colorBase)
        flex(1)
        minWidth(0)
      }
      edgeFadeView("& .artifact-canvas-label")
      // The label and what the host names after it (`afterLabel`): the
      // title takes the label's room, the label its own width, fading
      // where the row is too narrow, and what follows it never shrunk.
      descendant(".artifact-canvas-title") {
        display(.flex)
        alignItems(.center)
        gap(spacing8)
        flex(1)
        minWidth(0)
      }
      selector("& .artifact-canvas-title > .artifact-canvas-label") {
        flexGrow(0)
        flexBasis("auto")
      }
      selector("& .artifact-canvas-title > :not(.artifact-canvas-label)") {
        flexShrink(0)
      }
      selector(".artifact-fullscreen-button") {
        display(.flex)
        alignItems(.center)
        justifyContent(.center)
        width(minSizeInteractiveTouch)
        height(minSizeInteractiveTouch)
        boxSizing(.borderBox)
        borderRadius(borderRadiusCircle)
        border(borderWidthBase, .solid, borderColorBase)
        backgroundColor(backgroundColorBase)
        color(colorBase)
        cursor(.pointer)
        flexShrink(0)
      }
      selector(".artifact-fullscreen-button:hover:not(:disabled)") {
        backgroundColor(backgroundColorInteractiveSubtleHover)
      }
      selector(".artifact-fullscreen-button:active:not(:disabled)") {
        backgroundColor(backgroundColorInteractiveSubtleActive)
        color(colorEmphasized)
        borderColor(borderColorBase)
      }
      selector(".artifact-fullscreen-button:focus-visible") {
        outline(borderWidthThick, .solid, borderColorBlueFocus)
        outlineOffset(borderWidthBase)
      }
      media(maxWidth(maxWidthBreakpointPhoneNarrow)) {
        selector("\(ButtonView.phoneStep) & .artifact-fullscreen-button") {
          width(ButtonView.smallMinSize).important()
          height(ButtonView.smallMinSize).important()
        }
      }
      // In a part drawn disabled (a frozen tree node's reader,
      // `DisabledRegion`), as a disabled subtle gray button.
      selector(":where([data-disabled-region='true']) & .artifact-fullscreen-button") {
        backgroundColor(backgroundColorDisabled)
        borderColor(borderColorDisabled)
        color(colorDisabled)
        cursor(cursorNotAllowed)
      }
      selector(
        "& .artifact-fullscreen-exit", "&:fullscreen .artifact-fullscreen-enter",
        "&[data-fills-window='true'] .artifact-fullscreen-enter"
      ) {
        display(.none)
      }
      selector("&:fullscreen .artifact-fullscreen-exit", "&[data-fills-window='true'] .artifact-fullscreen-exit") {
        display(.flex)
      }
      // Full screen refused (`ArtifactHydration.Instance.toggleFullscreen`): the
      // viewer over the whole window, above the page, as full screen
      // would show it. Important over the size a host gives it (the
      // testament reader's `max(64dvh, 480px)`, the phone's min-content).
      // On the theme's background, as in full screen (user, 2026-10-30),
      // whatever ground a host gives it. The attribute is "true" while it
      // fills the window and "leaving" while it shrinks back to its place
      // (`ArtifactHydration.Instance.setFillsWindow`): fixed over the page in both.
      selector("&[data-fills-window]", "&:fullscreen") {
        backgroundColor(backgroundColorBase).important()
        border(.none)
        borderRadius(borderRadiusSharp)
      }
      selector("&[data-fills-window]") {
        position(.fixed)
        CSS.Property("inset", "0")
        // Its layer where the browser has no top layer to give (no Popover
        // API); in the top layer the z-index counts for nothing.
        zIndex(zIndexOverlay)
        width(perc(100)).important()
        height(perc(100)).important()
        CSS.Property("min-width", "0").important()
        CSS.Property("max-width", "none").important()
        // Its growth and its shrinking are a transform from its place on
        // the page (FLIP: the inverse transform set, then released), about
        // the window's top-left corner, where its place is measured from.
        CSS.Property("transform-origin", "0 0")
      }
      // The move itself (user, 2026-10-30): the transform transitions on
      // the system's medium clock and the user-motion curve while the
      // reader is on its way in or out; nothing moves for those who ask
      // for reduced motion, the mode just switches.
      selector("&[data-fills-window][data-fills-window-moving='true']") {
        transition(.transform, transitionDurationMedium, transitionTimingFunctionUser)
        CSS.Property("will-change", "transform")
        media(prefersReducedMotion(.reduce)) { transition(.none).important() }
      }
      // The page behind it holds still while it fills the window (user,
      // 2026-10-30), as behind full screen: no scroll of the document, its
      // wheel and its touch going nowhere; released as it leaves, with the
      // attribute.
      selector(":root:has(&[data-fills-window])", ":root:has(&[data-fills-window]) body") {
        overflow(.hidden)
        CSS.Property("overscroll-behavior", "none")
      }
      // While it fills the window the reader is in the top layer, a manual
      // popover (`ArtifactHydration.Instance.setFillsWindow`): over everything on the
      // page whatever stacking context its host stands it in. Its z-index
      // above counts only inside such a context—an accordion raised on
      // focus-within held the reader under a ground drawn on the root
      // (2026-10-30)—and only the top layer is above them all. The
      // browser's own popover box is undone: its margin, its padding, its
      // color (the border, the overflow and the ground are the reader's
      // own rules).
      selector("&[popover]") {
        margin(px(0))
        padding(px(0))
        CSS.Property("color", "inherit")
      }
      // The ground behind the growing reader: the theme's background over
      // the whole window, fading in as the reader grows and out as it
      // shrinks (user, 2026-10-30). The reader's own backdrop, in the top
      // layer right under it, so that nothing on the page can come between;
      // there from the popover's showing, unseen, so that it has an
      // opacity to transition from.
      selector("&[popover]::backdrop") {
        backgroundColor(backgroundColorBase)
        opacity(0)
        transition(.opacity, transitionDurationMedium, transitionTimingFunctionUser)
        media(prefersReducedMotion(.reduce)) { transition(.none).important() }
      }
      selector("&[data-fills-window='true']::backdrop") {
        opacity(1)
      }
      // The viewer is as wide as its place gives it, never wider (user,
      // 2026-11-03): nothing in it (the header's row, the footer's, the
      // pane and its unwrapped lines) widens it, or the page, whatever it
      // holds; each scrolls inside it instead.
      selector("& > *") { CSS.Property("contain", "inline-size") }
      media(maxWidth(maxWidthBreakpointPhoneNarrow)) {
        // Option B (`ButtonView.phoneStep`): fullscreen small with every
        // medium button; its icon stays on the 22px line, as theirs does.
        selector("\(ButtonView.phoneStep) & .artifact-fullscreen-button") {
          width(ButtonView.smallMinSize).important()
          height(ButtonView.smallMinSize).important()
        }
        // The header row steps down with its controls: a small control and
        // the 8 above and under it, 48, never a medium one's 56.
        selector("\(ButtonView.phoneStep) & .artifact-header-row") {
          minHeight(ButtonView.smallMinSize + spacing8 * 2).important()
        }
        selector("\(ButtonView.phoneStep) &") {
          CSS.Property(
            "--artifact-row-height",
            "calc(\(ButtonView.smallMinSize.value) + \(spacing8.value) * 2 + \(borderWidthBase.value))"
          )
        }
      }
    }

  }

  extension ArtifactView {
    public enum CSSStyle: String, Sendable {
      case `default`
      case dark
      case minimal
    }
  }
#endif

/// Pure, WASM-safe parser for the artifact reader's editable page-number box.
///
/// Trims ASCII whitespace (`0x20`, `0x09`, `0x0A`, `0x0D`) and requires every
/// remaining byte to be an ASCII decimal digit (`0`–`9`), rejecting values like
/// `-2`, `1.5`, `1e2`, `+3`, or `12a`. Overflowing positive integers clamp to
/// `total`; values below `1` or non-positive `total` return `nil`.
public enum ArtifactPageInput {
  public static func parse(_ raw: String, total: Int) -> Int? {
    guard total > 0 else { return nil }
    let bytes = Array(raw.utf8)
    var start = 0
    var end = bytes.count
    while start < end && isASCIIWhitespace(bytes[start]) { start += 1 }
    while end > start && isASCIIWhitespace(bytes[end - 1]) { end -= 1 }
    guard start < end else { return nil }

    var page = 0
    var overflowed = false
    var index = start
    while index < end {
      let byte = bytes[index]
      guard byte >= 48 && byte <= 57 else { return nil }
      if !overflowed {
        let (timesTen, mulOverflow) = page.multipliedReportingOverflow(by: 10)
        let (next, addOverflow) = timesTen.addingReportingOverflow(Int(byte - 48))
        if mulOverflow || addOverflow || next > total {
          page = total
          overflowed = true
        } else {
          page = next
        }
      }
      index += 1
    }
    guard page >= 1 else { return nil }
    return page > total ? total : page
  }

  /// Reader keyboard action returned by `readerKeyAction(...)`.
  public enum ReaderKeyAction: Sendable, Equatable {
    case none
    case exitFillsWindow
    case trapFillsWindowTab
    case turnPage(delta: Int)
  }

  /// Pure, WASM-safe gate deciding which reader keyboard action (Escape, Tab
  /// trap, or ArrowLeft/ArrowRight page turn) a global `keydown` event should
  /// trigger. Returns `.none` immediately whenever an external modal owns
  /// interaction, regardless of whether the viewer is inline, in native
  /// fullscreen, or filling the window.
  public static func readerKeyAction(
    key: String,
    metaKey: Bool,
    ctrlKey: Bool,
    altKey: Bool,
    shiftKey: Bool,
    fillsWindow: Bool,
    isRootFullscreen: Bool,
    hasExternalModal: Bool,
    documentHasOtherFullscreen: Bool,
    otherViewerFillsWindow: Bool,
    inEditableControl: Bool,
    targetIsPane: Bool,
    targetInsidePane: Bool,
    targetIsInteractiveInPane: Bool,
    hasExpandedSelectionInPane: Bool
  ) -> ReaderKeyAction {
    if hasExternalModal { return .none }
    if fillsWindow && stringEquals(key, "Escape") {
      return .exitFillsWindow
    }
    if fillsWindow && stringEquals(key, "Tab") && !metaKey && !ctrlKey && !altKey {
      return .trapFillsWindowTab
    }
    guard stringEquals(key, "ArrowLeft") || stringEquals(key, "ArrowRight") else { return .none }
    if !fillsWindow && !isRootFullscreen {
      if documentHasOtherFullscreen || otherViewerFillsWindow { return .none }
    }
    guard shouldHandlePageTurnKey(
      key: key,
      metaKey: metaKey,
      ctrlKey: ctrlKey,
      altKey: altKey,
      shiftKey: shiftKey,
      inEditableControl: inEditableControl,
      targetIsPane: targetIsPane,
      targetInsidePane: targetInsidePane,
      targetIsInteractiveInPane: targetIsInteractiveInPane,
      hasExpandedSelectionInPane: hasExpandedSelectionInPane)
    else { return .none }
    return stringEquals(key, "ArrowLeft") ? .turnPage(delta: -1) : .turnPage(delta: 1)
  }

  /// Pure, WASM-safe gate deciding whether a global `window` `keydown` event
  /// should turn viewer pages on `ArrowLeft`/`ArrowRight`.
  ///
  /// Rejects modified shortcuts (including `Shift+Arrow` selection extension),
  /// editable controls, pane-self focus, non-collapsed selections inside a
  /// parse/compare pane, and focused interactive/code descendants inside a pane.
  public static func shouldHandlePageTurnKey(
    key: String,
    metaKey: Bool,
    ctrlKey: Bool,
    altKey: Bool,
    shiftKey: Bool,
    inEditableControl: Bool,
    targetIsPane: Bool,
    targetInsidePane: Bool,
    targetIsInteractiveInPane: Bool,
    hasExpandedSelectionInPane: Bool
  ) -> Bool {
    guard !metaKey && !ctrlKey && !altKey && !shiftKey else { return false }
    guard stringEquals(key, "ArrowLeft") || stringEquals(key, "ArrowRight") else { return false }
    if inEditableControl { return false }
    if targetIsPane { return false }
    if hasExpandedSelectionInPane { return false }
    if targetInsidePane && targetIsInteractiveInPane { return false }
    return true
  }

  /// Pure, WASM-safe parser for declared document page counts (`data-page-count`),
  /// returning `0` on empty, negative, or non-digit strings and clamping positive
  /// overflows to `Int.max` so windowed pagination never traps or allocates dense
  /// storage for large declared counts.
  public static func parsePageCount(_ raw: String) -> Int {
    let bytes = Array(raw.utf8)
    var start = 0
    var end = bytes.count
    while start < end && isASCIIWhitespace(bytes[start]) { start += 1 }
    while end > start && isASCIIWhitespace(bytes[end - 1]) { end -= 1 }
    guard start < end else { return 0 }

    var value = 0
    var overflowed = false
    var index = start
    while index < end {
      let byte = bytes[index]
      guard byte >= 48 && byte <= 57 else { return 0 }
      if !overflowed {
        let (timesTen, mulOverflow) = value.multipliedReportingOverflow(by: 10)
        let (next, addOverflow) = timesTen.addingReportingOverflow(Int(byte - 48))
        if mulOverflow || addOverflow {
          value = Int.max
          overflowed = true
        } else {
          value = next
        }
      }
      index += 1
    }
    return value
  }

  /// Pure, WASM-safe parser for non-negative 0-based frame indices carried in
  /// `data-current-frame-index`, `data-page-index`, or `data-start-canvas`.
  /// Rejects negative strings (including `Int.min`), empty strings, and
  /// non-digits; clamps overflowing positive digit strings to `Int.max - 1` so
  /// downstream `+ 1` conversion to 1-based frame numbers cannot trap on `wasm32`.
  public static func parseNonNegativeIndex(_ raw: String) -> Int? {
    let bytes = Array(raw.utf8)
    var start = 0
    var end = bytes.count
    while start < end && isASCIIWhitespace(bytes[start]) { start += 1 }
    while end > start && isASCIIWhitespace(bytes[end - 1]) { end -= 1 }
    guard start < end else { return nil }

    var value = 0
    var overflowed = false
    let limit = Int.max - 1
    var index = start
    while index < end {
      let byte = bytes[index]
      guard byte >= 48 && byte <= 57 else { return nil }
      if !overflowed {
        let (timesTen, mulOverflow) = value.multipliedReportingOverflow(by: 10)
        let (next, addOverflow) = timesTen.addingReportingOverflow(Int(byte - 48))
        if mulOverflow || addOverflow || next > limit {
          value = limit
          overflowed = true
        } else {
          value = next
        }
      }
      index += 1
    }
    return value
  }

  /// Resolves the authoritative committed 0-based frame index from viewer
  /// state attributes (`data-current-frame-index`, falling back to the active
  /// `.tei-page`'s `data-page-index`, then `data-start-canvas`), clamping to
  /// `>= 0` and NEVER reading or subtracting from `.page-box`.
  public static func committedIndex(
    currentFrameIndex: String?,
    activePageIndex: String? = nil,
    startCanvas: String? = nil
  ) -> Int {
    if let raw = currentFrameIndex, let idx = parseNonNegativeIndex(raw) {
      return idx
    }
    if let raw = activePageIndex, let idx = parseNonNegativeIndex(raw) {
      return idx
    }
    if let raw = startCanvas, let idx = parseNonNegativeIndex(raw) {
      return idx
    }
    return 0
  }

  /// Clamps a zero-based `startCanvas` index into the valid zero-based range
  /// before any 1-based conversion (`startCanvas + 1`) so `Int.max` never
  /// overflows.
  public static func clampedStartCanvas(_ startCanvas: Int?, pageCount: Int?) -> Int {
    let zeroBased = max(0, startCanvas ?? 0)
    if let pageCount, pageCount > 0 {
      return min(zeroBased, pageCount - 1)
    }
    return min(zeroBased, Int.max - 1)
  }

  private static func isASCIIWhitespace(_ byte: UInt8) -> Bool {
    byte == 0x20 || byte == 0x09 || byte == 0x0A || byte == 0x0D
  }
}

/// Logical CSS properties and fingerprint formatting used when comparing
/// `.tei-rule` elements across horizontal and vertical writing modes.
public enum ArtifactRuleComparison {
  public static let styleProperty = "border-block-start-style"
  public static let widthProperty = "border-block-start-width"
  public static let colorProperty = "border-block-start-color"

  public static func fingerprint(style: String, width: String) -> String {
    var bytes: [UInt8] = []
    bytes.reserveCapacity(style.utf8.count + 1 + width.utf8.count)
    bytes.append(contentsOf: style.utf8)
    bytes.append(0x7C)  // '|'
    bytes.append(contentsOf: width.utf8)
    return String(decoding: bytes, as: UTF8.self)
  }

  public static func fingerprint(style: String, width: String, color: String) -> String {
    var bytes: [UInt8] = []
    bytes.reserveCapacity(style.utf8.count + width.utf8.count + color.utf8.count + 2)
    bytes.append(contentsOf: style.utf8)
    bytes.append(0x7C)  // '|'
    bytes.append(contentsOf: width.utf8)
    bytes.append(0x7C)  // '|'
    bytes.append(contentsOf: color.utf8)
    return String(decoding: bytes, as: UTF8.self)
  }

  /// Resolves CSS `currentColor` (ASCII case-insensitive) against an element's
  /// computed `color` so SVG strokes/fills and rules compare by effective ink.
  public static func resolvePaint(_ value: String, currentColor: String) -> String {
    let bytes = Array(value.utf8)
    if bytes.count == 12 {
      let target: [UInt8] = [99, 117, 114, 114, 101, 110, 116, 99, 111, 108, 111, 114]  // "currentcolor"
      var match = true
      var i = 0
      while i < 12 {
        let b = bytes[i]
        let lower = (b >= 65 && b <= 90) ? (b + 32) : b
        if lower != target[i] { match = false; break }
        i += 1
      }
      if match { return currentColor }
    }
    return value
  }
}

/// Authoritative manifest schema error check delegating directly to
/// `ArtifactManifest.parse` so the parser and hydration handler share one
/// classification for unread/empty/`null` vs malformed payloads.
internal enum ArtifactManifestSchema {
  static func isPermanentSchemaError(_ json: String?) -> Bool {
    ArtifactManifest.parse(json).schemaError
  }
}

/// Pure, WASM-safe state machine for the hydration frame switch and manifest
/// recovery lifecycle: keeps the switch reference alive (`suspended`) across
/// unread responses, retryable errors, and manual-retry schema errors so a
/// later valid response confirms the switch and opens the requested frame.
internal struct ArtifactManifestSwitchState: Sendable, Equatable {
  enum ToggleState: Sendable, Equatable {
    case unconfirmed
    case suspended
    case confirmed
    case dropped
  }

  enum Outcome: Sendable, Equatable {
    case retryAutomatically(hasError: Bool)
    case showManualRetryError(schemaError: Bool)
    case settledNoImages
    case confirmed(pageCount: Int)
  }

  var toggle: ToggleState = .unconfirmed
  var manifestLoaded = false
  var manifestPending = false

  var hasToggleReference: Bool { toggle != .dropped }
  var isConfirmed: Bool { toggle == .confirmed }

  mutating func apply(_ manifest: ArtifactManifest) -> Outcome {
    if manifest.schemaError {
      manifestLoaded = false
      manifestPending = false
      if toggle != .dropped { toggle = .suspended }
      return .showManualRetryError(schemaError: true)
    }
    switch manifest.canvasSwitch {
    case .pending:
      manifestLoaded = false
      manifestPending = true
      if toggle != .dropped { toggle = .suspended }
      let hasError: Bool
      if let err = manifest.error {
        hasError = !stringIsEmpty(err)
      } else {
        hasError = false
      }
      return .retryAutomatically(hasError: hasError)
    case .none:
      manifestLoaded = true
      manifestPending = false
      let hasError: Bool
      if let err = manifest.error {
        hasError = !stringIsEmpty(err)
      } else {
        hasError = false
      }
      if hasError {
        if toggle != .dropped { toggle = .suspended }
        return .showManualRetryError(schemaError: false)
      }
      toggle = .dropped
      return .settledNoImages
    case .confirmed:
      manifestLoaded = true
      manifestPending = false
      if toggle != .dropped { toggle = .confirmed }
      return .confirmed(pageCount: manifest.pages.count)
    }
  }
}

/// Pure, WASM-safe failure and retry state for primary and comparison image
/// slots, keeping manifest blankness immutable and isolating comparison
/// failures from an intact primary frame.
internal struct ArtifactFrameLoadState: Sendable, Equatable {
  enum NoImageOutcome: Sendable, Equatable {
    case recordFailure(isComparison: Bool)
    case hideFrame(isComparison: Bool)
  }

  var primaryFailed = false
  var comparisonFailed = false

  var hasFailure: Bool { primaryFailed || comparisonFailed }

  mutating func handleNoImage(drawable: Bool, isComparison: Bool) -> NoImageOutcome {
    if drawable {
      if isComparison {
        comparisonFailed = true
      } else {
        primaryFailed = true
      }
      return .recordFailure(isComparison: isComparison)
    }
    if isComparison {
      comparisonFailed = false
    } else {
      primaryFailed = false
    }
    return .hideFrame(isComparison: isComparison)
  }

  /// Updates the slot's failure flag and returns `true` when the slot just
  /// recovered from a failed state.
  mutating func setFailed(_ failed: Bool, isComparison: Bool) -> Bool {
    let wasFailed = isComparison ? comparisonFailed : primaryFailed
    if isComparison {
      comparisonFailed = failed
    } else {
      primaryFailed = failed
    }
    return wasFailed && !failed
  }

  mutating func consumeRetry() -> (primary: Bool, comparison: Bool) {
    let plan = (primary: primaryFailed, comparison: comparisonFailed)
    primaryFailed = false
    comparisonFailed = false
    return plan
  }
}

/// Pure, WASM-safe page-service directory supporting both bounded dense arrays
/// (authoritative manifests and non-windowed markup) and O(materialized) sparse
/// storage (`count + [Int: String]`) for windowed documents with huge declared
/// page counts.
internal struct ArtifactPageIndex: Sendable {
  private var dense: [String]
  private var sparseTotal: Int
  private var sparseEntries: [Int: String]
  let isSparse: Bool

  init(dense: [String] = []) {
    self.dense = dense
    self.sparseTotal = dense.count
    self.sparseEntries = [:]
    self.isSparse = false
  }

  init(sparseCount: Int, services: [Int: String] = [:]) {
    let clampedCount = max(0, sparseCount)
    var filtered: [Int: String] = [:]
    for (idx, sid) in services where idx >= 0 && idx < clampedCount && !stringIsEmpty(sid) {
      filtered[idx] = sid
    }
    self.dense = []
    self.sparseTotal = clampedCount
    self.sparseEntries = filtered
    self.isSparse = true
  }

  var count: Int { isSparse ? sparseTotal : dense.count }
  var isEmpty: Bool { count == 0 }
  var materializedCount: Int { isSparse ? sparseEntries.count : dense.count }
  var denseServices: [String] { isSparse ? [] : dense }

  func service(at index: Int) -> String {
    guard index >= 0, index < count else { return "" }
    if isSparse {
      return sparseEntries[index] ?? ""
    }
    return dense[index]
  }

  mutating func setService(_ service: String, at index: Int) {
    guard index >= 0, index < count else { return }
    if isSparse {
      if stringIsEmpty(service) {
        sparseEntries.removeValue(forKey: index)
      } else {
        sparseEntries[index] = service
      }
    } else {
      dense[index] = service
    }
  }

  func occurrenceOf(service: String, atIndex index: Int) -> Int {
    guard !stringIsEmpty(service) else { return 0 }
    let limit = min(max(0, index), count)
    if isSparse {
      var seen = 0
      for (idx, sid) in sparseEntries where idx < limit && stringEquals(sid, service) {
        seen += 1
      }
      return seen
    }
    var seen = 0
    var i = 0
    while i < limit {
      if stringEquals(dense[i], service) { seen += 1 }
      i += 1
    }
    return seen
  }

  func frameIndex(ofService service: String, occurrence: Int? = nil) -> Int? {
    guard !stringIsEmpty(service) else { return nil }
    let wanted = occurrence ?? 0
    guard wanted >= 0 else { return nil }
    if isSparse {
      var matches: [Int] = []
      for (idx, sid) in sparseEntries where stringEquals(sid, service) {
        matches.append(idx)
      }
      matches.sort()
      return wanted < matches.count ? matches[wanted] : nil
    }
    var seen = 0
    for i in dense.indices where stringEquals(dense[i], service) {
      if seen == wanted { return i }
      seen += 1
    }
    return nil
  }

  func resolveNavigationTarget(_ target: ArtifactNavigationTarget) -> Int? {
    guard count > 0 else { return nil }
    if let idx = target.canvasIndex, idx >= 0, idx < count {
      if stringIsEmpty(target.serviceID) || stringEquals(service(at: idx), target.serviceID) {
        return idx
      }
    }
    if !stringIsEmpty(target.serviceID) {
      return frameIndex(ofService: target.serviceID, occurrence: target.occurrence)
    }
    return nil
  }

  func allEmptyOrFragmentOnly() -> Bool {
    if isSparse {
      for (_, sid) in sparseEntries {
        if !stringIsEmpty(sid) && !stringStartsWith(sid, "#") {
          return false
        }
      }
      return true
    }
    for sid in dense {
      if !stringIsEmpty(sid) && !stringStartsWith(sid, "#") {
        return false
      }
    }
    return true
  }

  /// Resolves the display label for `index` without allocating an O(count)
  /// vector when backed by sparse windowed pagination.
  func resolveSparseLabel(
    at index: Int,
    manifestURL: String,
    hostPrintedPage: String,
    windowed: Bool,
    fetchPanes: () -> [ArtifactPaneMatcher.PaneLabelEntry]
  ) -> String {
    guard index >= 0, index < count else { return "" }
    let host = stringTrim(hostPrintedPage)
    if count == 1, !stringIsEmpty(host) { return host }
    if count <= ArtifactManifest.maxCanvasCount {
      let panes = fetchPanes()
      if panes.count >= count {
        var expanded = [String](repeating: "", count: count)
        for (idx, sid) in sparseEntries where idx >= 0 && idx < count {
          expanded[idx] = sid
        }
        if let printed = ArtifactPaneMatcher.printedLabels(
          count: count,
          hostPrintedPage: host,
          panes: panes,
          serviceIDs: expanded,
          windowed: windowed),
          index < printed.count
        {
          return printed[index]
        }
      }
    }
    if stringIsEmpty(manifestURL) && allEmptyOrFragmentOnly() {
      return ""
    }
    return intToString(min(index, Int.max - 1) + 1)
  }
}

/// Pending viewer navigation target captured before manifest readiness checks
/// so `artifact-show-service` events arriving mid-load are never dropped.
internal struct ArtifactNavigationTarget: Sendable {
  let serviceID: String
  let occurrence: Int?
  let canvasIndex: Int?
  var requestedAtGeneration: Int

  init(serviceID: String, occurrence: Int? = nil, canvasIndex: Int? = nil, requestedAtGeneration: Int = 0) {
    self.serviceID = serviceID
    self.occurrence = occurrence
    self.canvasIndex = canvasIndex
    self.requestedAtGeneration = requestedAtGeneration
  }

  /// Accepts either a plain service ID string (existing `ArtifactFindView`
  /// contract) or a compact JSON object `{"service":"...","canvasIndex":N,"occurrence":M}`.
  static func parse(_ raw: String, requestedAtGeneration: Int = 0) -> ArtifactNavigationTarget? {
    let trimmed = stringTrim(raw)
    guard !stringIsEmpty(trimmed) else { return nil }
    if stringStartsWith(trimmed, "{") {
      var service = ""
      var occurrence: Int?
      var canvasIndex: Int?
      for (key, value) in jsonObjectMembers(trimmed) {
        if stringEquals(key, "service") || stringEquals(key, "serviceID") {
          service = jsonStringLiteral(value) ?? ""
        } else if stringEquals(key, "occurrence") {
          occurrence = ArtifactPageInput.parseNonNegativeIndex(stringTrim(value))
        } else if stringEquals(key, "canvasIndex") || stringEquals(key, "index") {
          canvasIndex = ArtifactPageInput.parseNonNegativeIndex(stringTrim(value))
        }
      }
      if stringIsEmpty(service) && canvasIndex == nil { return nil }
      return ArtifactNavigationTarget(
        serviceID: service, occurrence: occurrence, canvasIndex: canvasIndex,
        requestedAtGeneration: requestedAtGeneration)
    }
    return ArtifactNavigationTarget(serviceID: trimmed, requestedAtGeneration: requestedAtGeneration)
  }
}

/// Pure, WASM-safe navigation state separating unresolved requested targets and
/// saved canvas positions from provisional parse-only fallback state.
internal struct ArtifactNavigationState: Sendable {
  enum Source: Sendable, Equatable {
    case initial
    case programmatic
    case manual
  }

  enum PageAuthority: Sendable, Equatable {
    case unloaded
    case provisional
    case authoritative
  }

  enum MismatchBehavior: Sendable, Equatable {
    case ignore
    case fallbackInBoundsIndex
    case clampCanvasIndex
  }

  struct Request: Sendable {
    var target: ArtifactNavigationTarget
    var source: Source
    var mismatch: MismatchBehavior
  }

  enum ImmediateAction: Sendable, Equatable {
    case load(index: Int, persist: Bool)
    case loadProvisional(index: Int)
    case deferUntilReady(displayIndex: Int?)
    case ignore
  }

  var initialTarget: ArtifactNavigationTarget?
  var pendingRequest: Request?
  var savedIndex: Int
  var committedIndex: Int? = nil
  var authority: PageAuthority = .unloaded
  var hasExplicitUserNavigation = false
  var requestedIndex: Int?

  init(
    startService: String = "",
    startOccurrence: Int? = nil,
    startCanvas: Int? = nil,
    savedIndex: Int = 0
  ) {
    let cleanSaved = max(0, savedIndex)
    self.savedIndex = cleanSaved
    if !stringIsEmpty(startService) || startCanvas != nil {
      let target = ArtifactNavigationTarget(
        serviceID: startService, occurrence: startOccurrence, canvasIndex: startCanvas)
      self.initialTarget = target
      self.pendingRequest = Request(target: target, source: .initial, mismatch: .clampCanvasIndex)
      self.requestedIndex = startCanvas.map { max(0, $0) }
    } else {
      self.initialTarget = nil
      self.pendingRequest = nil
      self.requestedIndex = cleanSaved
    }
  }

  func displayIndex(currentFrameIndex: Int) -> Int {
    if authority == .unloaded, let req = requestedIndex {
      return min(max(0, req), Int.max - 1)
    }
    return min(max(0, currentFrameIndex), Int.max - 1)
  }

  /// Whether committing `targetIndex` from the page input box should issue a
  /// navigation request. Suppresses duplicate `requestNavigation` calls when
  /// `Enter` followed by `blur`/`change` re-submits the already-pending manual
  /// target while `manifestPending` is true (whether loaded provisionally or
  /// deferred), while still allowing an explicit commit to supersede an older
  /// programmatic, initial, or different-index pending target.
  func shouldCommitPageInput(
    targetIndex: Int,
    currentFrameIndex: Int,
    explicit: Bool
  ) -> Bool {
    if let pending = pendingRequest, pending.source == .manual,
      let pendingIndex = pending.target.canvasIndex, pendingIndex == targetIndex
    {
      return false
    }
    let currentDisplay = displayIndex(currentFrameIndex: currentFrameIndex)
    if targetIndex != currentDisplay { return true }
    guard explicit, let pending = pendingRequest else { return false }
    if pending.source != .manual { return true }
    if let pendingIndex = pending.target.canvasIndex {
      return pendingIndex != targetIndex
    }
    return true
  }

  /// Computes the target index for a relative prev/next navigation (`delta`)
  /// from the currently displayed frame index (never from an unclamped
  /// pending authoritative manifest target once provisional pages are shown).
  func relativeTarget(
    currentFrameIndex: Int,
    delta: Int,
    serviceCount: Int,
    manifestPending: Bool,
    pagesInitialized: Bool,
    parseFollowsFrame: Bool
  ) -> Int? {
    guard delta != 0 else { return nil }
    let base = displayIndex(currentFrameIndex: currentFrameIndex)
    let rawNext: Int
    if delta < 0 {
      guard base > 0 else { return nil }
      rawNext = max(0, base + delta)
    } else {
      let (sum, overflow) = base.addingReportingOverflow(delta)
      rawNext = overflow ? Int.max - 1 : min(sum, Int.max - 1)
    }
    let settled = authority == .authoritative
      || (!manifestPending && pagesInitialized && serviceCount > 0)
    if settled || (!parseFollowsFrame && serviceCount > 0) {
      guard rawNext >= 0, rawNext < serviceCount else { return nil }
    }
    return rawNext
  }

  mutating func request(
    _ target: ArtifactNavigationTarget,
    source: Source,
    mismatch: MismatchBehavior,
    serviceIDs: [String],
    pagesInitialized: Bool,
    manifestPending: Bool,
    parseFollowsFrame: Bool
  ) -> ImmediateAction {
    request(
      target, source: source, mismatch: mismatch,
      pages: ArtifactPageIndex(dense: serviceIDs),
      pagesInitialized: pagesInitialized,
      manifestPending: manifestPending,
      parseFollowsFrame: parseFollowsFrame)
  }

  mutating func request(
    _ target: ArtifactNavigationTarget,
    source: Source,
    mismatch: MismatchBehavior,
    pages: ArtifactPageIndex,
    pagesInitialized: Bool,
    manifestPending: Bool,
    parseFollowsFrame: Bool
  ) -> ImmediateAction {
    if source == .manual {
      hasExplicitUserNavigation = true
    }
    let req = Request(target: target, source: source, mismatch: mismatch)
    let isSettled = pagesInitialized && !pages.isEmpty && !manifestPending

    if isSettled {
      if let resolved = Self.resolve(req, in: pages) {
        pendingRequest = nil
        if authority == .authoritative || !parseFollowsFrame || source == .manual {
          initialTarget = nil
        }
        requestedIndex = resolved
        let persist = authority == .authoritative || !parseFollowsFrame
        if persist {
          committedIndex = resolved
        }
        return .load(index: resolved, persist: persist)
      }
      if source == .manual {
        pendingRequest = nil
      }
      return .ignore
    }

    pendingRequest = req
    if source == .manual {
      initialTarget = nil
      if let idx = target.canvasIndex {
        requestedIndex = min(max(0, idx), Int.max - 1)
      }
    }
    if source == .manual, authority == .provisional, !parseFollowsFrame,
      !pages.isEmpty, let idx = target.canvasIndex, idx >= 0, idx < pages.count
    {
      let service = pages.service(at: idx)
      if !stringIsEmpty(service) && stringIsEmpty(target.serviceID) {
        let occ = pages.occurrenceOf(service: service, atIndex: idx)
        pendingRequest = Request(
          target: ArtifactNavigationTarget(
            serviceID: service, occurrence: occ, canvasIndex: idx,
            requestedAtGeneration: target.requestedAtGeneration),
          source: .manual,
          mismatch: mismatch)
      }
      return .loadProvisional(index: idx)
    }
    return .deferUntilReady(displayIndex: source == .manual ? requestedIndex : nil)
  }

  mutating func prepareForAuthoritativeReload(
    currentFrameIndex: Int, serviceIDs: [String], pagesInitialized: Bool
  ) {
    prepareForAuthoritativeReload(
      currentFrameIndex: currentFrameIndex,
      pages: ArtifactPageIndex(dense: serviceIDs),
      pagesInitialized: pagesInitialized)
  }

  mutating func prepareForAuthoritativeReload(
    currentFrameIndex: Int, pages: ArtifactPageIndex, pagesInitialized: Bool
  ) {
    guard authority == .authoritative, pagesInitialized,
      currentFrameIndex >= 0, currentFrameIndex < pages.count
    else { return }
    committedIndex = currentFrameIndex
    guard case .none = pendingRequest else { return }
    let service = pages.service(at: currentFrameIndex)
    let target: ArtifactNavigationTarget
    if !stringIsEmpty(service) {
      let occ = pages.occurrenceOf(service: service, atIndex: currentFrameIndex)
      target = ArtifactNavigationTarget(
        serviceID: service, occurrence: occ, canvasIndex: currentFrameIndex)
    } else {
      target = ArtifactNavigationTarget(serviceID: "", canvasIndex: currentFrameIndex)
    }
    pendingRequest = Request(target: target, source: .initial, mismatch: .clampCanvasIndex)
  }

  mutating func resolveOpen(
    in serviceIDs: [String],
    authoritative: Bool,
    manifestSettled: Bool,
    parseFollowsFrame: Bool
  ) -> (index: Int, persist: Bool)? {
    resolveOpen(
      in: ArtifactPageIndex(dense: serviceIDs),
      authoritative: authoritative,
      manifestSettled: manifestSettled,
      parseFollowsFrame: parseFollowsFrame)
  }

  mutating func resolveOpen(
    in pages: ArtifactPageIndex,
    authoritative: Bool,
    manifestSettled: Bool,
    parseFollowsFrame: Bool
  ) -> (index: Int, persist: Bool)? {
    guard !pages.isEmpty else { return nil }
    authority = authoritative ? .authoritative : .provisional
    let shouldConsume = authoritative || (manifestSettled && !parseFollowsFrame)
    let shouldPersist = authoritative || (manifestSettled && !parseFollowsFrame)

    func resolveFallback() -> Int {
      if let initial = initialTarget {
        if let matched = pages.resolveNavigationTarget(initial) {
          return matched
        }
        if let idx = initial.canvasIndex {
          return max(0, min(idx, pages.count - 1))
        }
      }
      if let committed = committedIndex {
        return max(0, min(committed, pages.count - 1))
      }
      return max(0, min(savedIndex, pages.count - 1))
    }

    let resolvedIndex: Int
    if let pending = pendingRequest {
      if let matched = Self.resolve(pending, in: pages) {
        resolvedIndex = matched
      } else {
        resolvedIndex = resolveFallback()
      }
      if shouldConsume {
        pendingRequest = nil
        initialTarget = nil
      }
    } else {
      resolvedIndex = resolveFallback()
      if shouldConsume {
        initialTarget = nil
      }
    }

    if shouldConsume || manifestSettled {
      requestedIndex = resolvedIndex
    }
    if shouldPersist {
      committedIndex = resolvedIndex
    }
    return (index: resolvedIndex, persist: shouldPersist)
  }

  private static func resolve(_ req: Request, in pages: ArtifactPageIndex) -> Int? {
    guard !pages.isEmpty else { return nil }
    if let exact = pages.resolveNavigationTarget(req.target) {
      return exact
    }
    switch req.mismatch {
    case .ignore:
      return nil
    case .fallbackInBoundsIndex:
      if let idx = req.target.canvasIndex, idx >= 0, idx < pages.count {
        return idx
      }
      return nil
    case .clampCanvasIndex:
      if let idx = req.target.canvasIndex {
        return max(0, min(idx, pages.count - 1))
      }
      return nil
    }
  }
}

/// Ref-counted, WASM-safe ownership tracker for fallback fills-window `inert`
/// locks on background siblings. Supports temporarily suspending and restoring
/// fills-window-owned `inert` when a sibling wrapper (such as `.gloss-sheet-view`)
/// is opened inside an active fills-window viewer, without disturbing external
/// `inert` attributes or independent viewers' locks.
public struct FillsWindowInertTracker: Sendable {
  public enum AcquireAction: Sendable, Equatable {
    case applyInert
    case incrementExisting
    case recordSuspended
    case skipExternal
  }

  public enum ReconcileAction: Sendable, Equatable {
    case applyInert
    case removeInert
    case noop
  }

  /// Active viewer IDs currently holding fills-window `inert` on each element ID.
  private var owners: [Int32: [Int32]] = [:]
  /// Viewer IDs whose fills-window `inert` lock on each element ID is temporarily
  /// suspended while that element is hosted inside an active viewer.
  private var suspendedOwners: [Int32: [Int32]] = [:]

  public init() {}

  public func activeOwnerCount(for elementID: Int32) -> Int {
    owners[elementID]?.count ?? 0
  }

  public func suspendedOwnerCount(for elementID: Int32) -> Int {
    suspendedOwners[elementID]?.count ?? 0
  }

  public mutating func acquire(
    elementID: Int32,
    viewerID: Int32,
    alreadyInert: Bool,
    hasFillsWindowMarker: Bool
  ) -> AcquireAction {
    let existingActive = owners[elementID] ?? []
    let existingSuspended = suspendedOwners[elementID] ?? []
    if existingActive.contains(viewerID) {
      return .incrementExisting
    }
    if existingSuspended.contains(viewerID) {
      return .recordSuspended
    }
    if alreadyInert {
      if hasFillsWindowMarker || !existingActive.isEmpty {
        var updated = existingActive
        updated.append(viewerID)
        owners[elementID] = updated
        return .incrementExisting
      }
      return .skipExternal
    }
    if !existingSuspended.isEmpty {
      var updated = existingSuspended
      updated.append(viewerID)
      suspendedOwners[elementID] = updated
      return .recordSuspended
    }
    var updated = existingActive
    updated.append(viewerID)
    owners[elementID] = updated
    return .applyInert
  }

  /// Releases `viewerID` from all tracked elements (both active and suspended),
  /// returning element IDs that previously had active fills-window `inert` from
  /// `viewerID` and now have zero active fills-window owners.
  public mutating func releaseViewer(_ viewerID: Int32) -> [Int32] {
    var unmark: [Int32] = []
    let ownerKeys = Array(owners.keys)
    for elementID in ownerKeys {
      guard var list = owners[elementID], let pos = list.firstIndex(of: viewerID) else { continue }
      list.remove(at: pos)
      if list.isEmpty {
        owners[elementID] = nil
        unmark.append(elementID)
      } else {
        owners[elementID] = list
      }
    }
    let suspendedKeys = Array(suspendedOwners.keys)
    for elementID in suspendedKeys {
      guard var list = suspendedOwners[elementID], let pos = list.firstIndex(of: viewerID) else { continue }
      list.remove(at: pos)
      if list.isEmpty {
        suspendedOwners[elementID] = nil
      } else {
        suspendedOwners[elementID] = list
      }
    }
    return unmark
  }

  /// Reconciles fills-window `inert` ownership on `elementID` for the set of
  /// active fills-window viewers enclosing its current host (`activeViewerIDs`):
  /// - viewers in `activeViewerIDs` are temporarily moved from `owners` to `suspendedOwners`;
  /// - viewers in `suspendedOwners` no longer in `activeViewerIDs` are restored to `owners`;
  /// - external `inert` (not owned by any fills-window viewer) is never touched.
  public mutating func reconcile(
    elementID: Int32,
    activeViewerIDs: [Int32],
    hasInert: Bool,
    hasFillsWindowMarker: Bool
  ) -> ReconcileAction {
    var active = owners[elementID] ?? []
    var suspended = suspendedOwners[elementID] ?? []
    guard !active.isEmpty || !suspended.isEmpty else {
      return .noop
    }
    let hadActive = !active.isEmpty
    var remainingActive: [Int32] = []
    var newlySuspended: [Int32] = []
    for viewerID in active {
      if activeViewerIDs.contains(viewerID) {
        if !suspended.contains(viewerID) { newlySuspended.append(viewerID) }
      } else {
        remainingActive.append(viewerID)
      }
    }
    var remainingSuspended: [Int32] = []
    for viewerID in suspended {
      if activeViewerIDs.contains(viewerID) {
        remainingSuspended.append(viewerID)
      } else if !remainingActive.contains(viewerID) {
        remainingActive.append(viewerID)
      }
    }
    for viewerID in newlySuspended {
      if !remainingSuspended.contains(viewerID) {
        remainingSuspended.append(viewerID)
      }
    }
    active = remainingActive
    suspended = remainingSuspended
    owners[elementID] = active.isEmpty ? nil : active
    suspendedOwners[elementID] = suspended.isEmpty ? nil : suspended

    if active.isEmpty {
      if hadActive && hasFillsWindowMarker {
        return .removeInert
      }
      return .noop
    }
    if !hasInert {
      return .applyInert
    }
    return .noop
  }
}

/// Document-wide fullscreen transition coordinator owning one shared request
/// generation and active fallback owner across all sibling viewers, so
/// concurrent native refusals invalidate superseded requests and synchronously
/// release previous inert locks before admitting another viewer.
internal struct ArtifactFullscreenCoordinator: Sendable {
  private var generation = 0
  private var pendingViewerID: Int32? = nil
  private(set) var activeFallbackViewerID: Int32? = nil

  mutating func beginRequest(for viewerID: Int32) -> Int {
    generation &+= 1
    pendingViewerID = viewerID
    return generation
  }

  /// Invalidates a pending fullscreen request (all requests when `viewerID`
  /// is `nil`, or only `viewerID`'s request when specified).
  mutating func invalidateRequest(for viewerID: Int32? = nil) {
    if let viewerID, pendingViewerID != viewerID { return }
    generation &+= 1
    pendingViewerID = nil
  }

  /// Consumes a native fullscreen callback for `viewerID`. Returns `true`
  /// only when `ticket` still owns the document-wide request generation and
  /// native fullscreen was neither granted nor already active.
  mutating func takeFallback(
    _ ticket: Int, for viewerID: Int32, granted: Bool, fullscreen: Bool
  ) -> Bool {
    guard ticket == generation, pendingViewerID == viewerID else { return false }
    generation &+= 1
    pendingViewerID = nil
    return !granted && !fullscreen
  }

  /// Admits `viewerID` as the sole active fallback fills-window owner,
  /// returning any previous owner's viewer ID whose inert locks and fallback
  /// state must be synchronously released first.
  mutating func admitFallback(for viewerID: Int32) -> Int32? {
    invalidateRequest(for: viewerID)
    let previous = activeFallbackViewerID
    activeFallbackViewerID = viewerID
    if let previous, previous != viewerID {
      return previous
    }
    return nil
  }

  /// Records native fullscreen entry for `viewerID`, invalidating pending
  /// requests and returning any active fallback owner that must be evicted.
  mutating func didEnterNativeFullscreen(for viewerID: Int32) -> Int32? {
    invalidateRequest()
    let previous = activeFallbackViewerID
    activeFallbackViewerID = nil
    return previous
  }

  /// Releases fallback ownership if `viewerID` currently holds it.
  mutating func releaseFallback(for viewerID: Int32) {
    if activeFallbackViewerID == viewerID {
      activeFallbackViewerID = nil
    }
  }
}

/// Per-viewer pre-transition viewport snapshot paired with frame identity and
/// gesture revision so newer reader gestures during animated transitions are
/// never overwritten at settlement.
struct ArtifactFullscreenTransition {
  enum SettlementSync {
    case preserveParseGesture
    case syncParseToFrame(ViewerZoom.Region)
    case none
  }

  private var generation = 0
  var primary: ViewerZoom.CapturedRegion?
  var comparison: ViewerZoom.CapturedRegion?

  mutating func beginRequest() -> Int {
    generation &+= 1
    return generation
  }

  mutating func invalidateRequest() {
    generation &+= 1
  }

  mutating func takeFallback(_ ticket: Int, granted: Bool, fullscreen: Bool) -> Bool {
    guard ticket == generation else { return false }
    invalidateRequest()
    return !granted && !fullscreen
  }

  /// Populates missing captures and replaces captures invalidated by a newer
  /// reader gesture or frame switch (for example, on reversed transitions).
  mutating func refreshStale(
    primary livePrimary: ViewerZoom.CapturedRegion?,
    comparison liveComparison: ViewerZoom.CapturedRegion?
  ) {
    if let existing = primary {
      if let live = livePrimary,
        !existing.isValid(forFrameID: live.frameID, gestureRevision: live.gestureRevision)
      {
        primary = live
      }
    } else {
      primary = livePrimary
    }
    if let existing = comparison {
      if let live = liveComparison,
        !existing.isValid(forFrameID: live.frameID, gestureRevision: live.gestureRevision)
      {
        comparison = live
      }
    } else {
      comparison = liveComparison
    }
  }

  func validPrimary(for live: ViewerZoom.CapturedRegion?) -> ViewerZoom.CapturedRegion? {
    guard let existing = primary else { return nil }
    guard let live else { return existing }
    return existing.isValid(forFrameID: live.frameID, gestureRevision: live.gestureRevision) ? existing : nil
  }

  func validComparison(for live: ViewerZoom.CapturedRegion?) -> ViewerZoom.CapturedRegion? {
    guard let existing = comparison else { return nil }
    guard let live else { return existing }
    return existing.isValid(forFrameID: live.frameID, gestureRevision: live.gestureRevision) ? existing : nil
  }

  mutating func takeRegions() -> (primary: ViewerZoom.CapturedRegion?, comparison: ViewerZoom.CapturedRegion?) {
    defer {
      primary = nil
      comparison = nil
    }
    return (primary, comparison)
  }

  static func settlementSync(
    syncs: Bool,
    parsePanning: Bool,
    pendingParseMatch: Bool,
    frameRegion: ViewerZoom.Region?
  ) -> SettlementSync {
    guard syncs else { return .none }
    if parsePanning || pendingParseMatch { return .preserveParseGesture }
    guard let frameRegion else { return .none }
    return .syncParseToFrame(frameRegion)
  }
}

/// Pure, WASM-safe parser for `artifact-find-highlights` event payloads:
/// `"<pageNodeID>|<group1>,<group2>|<currentGroup>"` where each group is
/// space-separated `"line:word"` places; empty detail clears highlights.
struct ArtifactFindHighlightsPayload: Sendable {
  let pageNodeID: Int32
  let allGroups: [[String]]
  let currentGroup: [String]

  static let empty = ArtifactFindHighlightsPayload(pageNodeID: -1, allGroups: [], currentGroup: [])

  static func parse(_ detail: String) -> ArtifactFindHighlightsPayload {
    guard !stringIsEmpty(detail) else { return .empty }
    let parts = stringSplit(detail, separator: "|")
    guard parts.count == 3,
      let pageID = parseInt(parts[0]),
      pageID >= 0, pageID <= Int(Int32.max)
    else { return .empty }
    var parsedAll: [[String]] = []
    for group in stringSplit(parts[1], separator: ",") where !stringIsEmpty(group) {
      let places = stringSplit(group, separator: " ").filter { !stringIsEmpty($0) }
      if !places.isEmpty { parsedAll.append(places) }
    }
    let current = stringSplit(parts[2], separator: " ").filter { !stringIsEmpty($0) }
    return ArtifactFindHighlightsPayload(
      pageNodeID: Int32(pageID),
      allGroups: parsedAll,
      currentGroup: current)
  }

  func appliesTo(activePageNodeID: Int32) -> Bool {
    pageNodeID >= 0 && activePageNodeID == pageNodeID && (!allGroups.isEmpty || !currentGroup.isEmpty)
  }
}

/// Active find-highlight state bound to its originating rendering layer name
/// and DOM node ID so translation switches and live rendering replacements
/// invalidate stale payloads rather than projecting across layers.
struct ArtifactFindHighlightState: Sendable {
  var payload: ArtifactFindHighlightsPayload = .empty
  var layerName: String = ""
  var layerNodeID: Int32 = -1

  mutating func apply(
    detail: String,
    activeLayerName: String,
    activeLayerNodeID: Int32
  ) {
    let parsed = ArtifactFindHighlightsPayload.parse(detail)
    if parsed.pageNodeID < 0 || (parsed.allGroups.isEmpty && parsed.currentGroup.isEmpty) {
      clear()
      return
    }
    payload = parsed
    layerName = activeLayerName
    layerNodeID = activeLayerNodeID
  }

  mutating func clear() {
    payload = .empty
    layerName = ""
    layerNodeID = -1
  }

  mutating func invalidateIfLayerChanged(
    activeLayerName: String,
    activeLayerNodeID: Int32
  ) {
    guard payload.pageNodeID >= 0 else { return }
    if !stringEquals(layerName, activeLayerName)
      || (layerNodeID >= 0 && activeLayerNodeID >= 0 && layerNodeID != activeLayerNodeID)
    {
      clear()
    }
  }

  func appliesTo(
    activePageNodeID: Int32,
    activeLayerName: String,
    activeLayerNodeID: Int32
  ) -> Bool {
    guard payload.appliesTo(activePageNodeID: activePageNodeID) else { return false }
    guard stringEquals(layerName, activeLayerName) else { return false }
    if layerNodeID >= 0 && activeLayerNodeID >= 0 && layerNodeID != activeLayerNodeID {
      return false
    }
    return true
  }
}

#if SERVER
  extension ArtifactFullscreenTransition.SettlementSync: Equatable {}
  extension ArtifactFindHighlightsPayload: Equatable {}
  extension ArtifactFindHighlightState: Equatable {}
  extension ArtifactComparison.ColumnPair: Equatable {}
#endif

/// Pure, WASI-safe canvas-to-pane matcher: matches strictly by
/// explicit page index or `(serviceID, occurrence)` and permits positional
/// fallback ONLY when pane identity is genuinely absent.
internal enum ArtifactPaneMatcher {
  struct PaneIdentity: Sendable {
    let position: Int
    let serviceID: String
    let pageIndex: Int?
    let occurrence: Int?
  }

  /// Resolves a pane's original SSR-drawn service ID, preferring
  /// `data-drawn-service-id` (preserved before `parseFollowsFrame` updates
  /// `data-service-id`) and falling back to `data-service-id`.
  static func drawnServiceID(drawnAttribute: String?, serviceAttribute: String?) -> String {
    if let drawn = drawnAttribute {
      return drawn
    }
    return serviceAttribute ?? ""
  }

  static func occurrenceOf(service: String, atIndex index: Int, in serviceIDs: [String]) -> Int {
    ArtifactPageIndex(dense: serviceIDs).occurrenceOf(service: service, atIndex: index)
  }

  static func frameIndex(
    ofService service: String, in serviceIDs: [String], occurrence: Int? = nil
  ) -> Int? {
    ArtifactPageIndex(dense: serviceIDs).frameIndex(ofService: service, occurrence: occurrence)
  }

  static func resolveNavigationTarget(
    _ target: ArtifactNavigationTarget, in serviceIDs: [String]
  ) -> Int? {
    ArtifactPageIndex(dense: serviceIDs).resolveNavigationTarget(target)
  }

  /// Resolves the single pane position matching canvas `targetIndex` with
  /// `targetService` in `serviceIDs`, returning `nil` when no pane validly
  /// identifies that canvas (never showing pane C on canvas B).
  static func matchPane(
    targetIndex: Int,
    targetService: String,
    serviceIDs: [String],
    panes: [PaneIdentity],
    windowed: Bool
  ) -> Int? {
    matchPane(
      targetIndex: targetIndex,
      targetService: targetService,
      pages: ArtifactPageIndex(dense: serviceIDs),
      panes: panes,
      windowed: windowed)
  }

  static func matchPane(
    targetIndex: Int,
    targetService: String,
    pages: ArtifactPageIndex,
    panes: [PaneIdentity],
    windowed: Bool
  ) -> Int? {
    // 1. Explicit pageIndex match consistent with targetService.
    for pane in panes {
      if let pageIndex = pane.pageIndex, pageIndex == targetIndex {
        if stringIsEmpty(pane.serviceID) || stringIsEmpty(targetService)
          || stringEquals(pane.serviceID, targetService)
        {
          return pane.position
        }
      }
    }
    // 2. Service + occurrence match for repeated service IDs.
    if !stringIsEmpty(targetService) {
      let targetOcc = pages.occurrenceOf(service: targetService, atIndex: targetIndex)
      var seenForService = 0
      for pane in panes where stringEquals(pane.serviceID, targetService) {
        let paneOcc = pane.occurrence ?? seenForService
        seenForService += 1
        if let explicitPage = pane.pageIndex, explicitPage != targetIndex { continue }
        if paneOcc == targetOcc {
          return pane.position
        }
      }
    }
    // 3. Positional fallback ONLY when identity is genuinely absent (empty serviceID).
    for pane in panes where !windowed && pane.pageIndex == nil && stringIsEmpty(pane.serviceID) {
      if pane.position == targetIndex {
        return pane.position
      }
    }
    return nil
  }

  /// Maps a pane back to its canvas index without colliding repeated service IDs.
  static func canvasIndex(
    for pane: PaneIdentity,
    occurrence: Int,
    in serviceIDs: [String],
    windowed: Bool
  ) -> Int? {
    canvasIndex(for: pane, occurrence: occurrence, pages: ArtifactPageIndex(dense: serviceIDs), windowed: windowed)
  }

  static func canvasIndex(
    for pane: PaneIdentity,
    occurrence: Int,
    pages: ArtifactPageIndex,
    windowed: Bool
  ) -> Int? {
    if let pageIndex = pane.pageIndex {
      guard pageIndex >= 0, pageIndex < pages.count else { return nil }
      let atPage = pages.service(at: pageIndex)
      if stringIsEmpty(pane.serviceID) || stringIsEmpty(atPage)
        || stringEquals(atPage, pane.serviceID) {
        return pageIndex
      }
      return nil
    }
    if !stringIsEmpty(pane.serviceID) {
      return pages.frameIndex(ofService: pane.serviceID, occurrence: pane.occurrence ?? occurrence)
    }
    let place = windowed ? (pane.pageIndex ?? -1) : pane.position
    return (place >= 0 && place < pages.count) ? place : nil
  }

  struct PaneLabelEntry: Sendable {
    let identity: PaneIdentity
    let label: String
  }

  /// Whether a manifest canvas label is meaningful (non-empty and not a bare
  /// hyphen, en-dash, or em-dash placeholder).
  static func isMeaningfulLabel(_ raw: String) -> Bool {
    let trimmed = stringTrim(raw)
    return !stringIsEmpty(trimmed) && !stringEquals(trimmed, "-") && !stringEquals(trimmed, "–")
      && !stringEquals(trimmed, "—")
  }

  /// Computes printed labels for all `count` canvases in a single O(N) pass:
  /// indexes canvas occurrences per service ID once, then scans `panes` once
  /// with O(1) service-occurrence counts (zero nested loops or String.hashValue).
  static func printedLabels(
    count: Int,
    hostPrintedPage: String,
    panes: [PaneLabelEntry],
    serviceIDs: [String],
    windowed: Bool
  ) -> [String]? {
    guard count > 0 else { return nil }
    let host = stringTrim(hostPrintedPage)
    if count == 1, !stringIsEmpty(host) { return [host] }

    var serviceToCanvases = OverlayRegistration.StringIndexTable(capacity: serviceIDs.count)
    var canvasLists: [[Int]] = []
    for i in serviceIDs.indices {
      let sid = serviceIDs[i]
      guard !stringIsEmpty(sid) else { continue }
      if let listIdx = serviceToCanvases.value(for: sid) {
        canvasLists[listIdx].append(i)
      } else {
        serviceToCanvases.insert(sid, value: canvasLists.count)
        canvasLists.append([i])
      }
    }

    var labels = [String](repeating: "", count: count)
    var paneServiceCounts = OverlayRegistration.StringIndexTable(capacity: panes.count)
    var counts: [Int] = []

    for entry in panes {
      let identity = entry.identity
      let service = identity.serviceID
      let seenForService: Int
      if !stringIsEmpty(service) {
        if let countIdx = paneServiceCounts.value(for: service) {
          seenForService = counts[countIdx]
          counts[countIdx] = seenForService + 1
        } else {
          seenForService = 0
          paneServiceCounts.insert(service, value: counts.count)
          counts.append(1)
        }
      } else {
        seenForService = 0
      }

      let place: Int?
      if let pageIndex = identity.pageIndex {
        if pageIndex >= 0, pageIndex < serviceIDs.count,
          stringIsEmpty(service) || stringIsEmpty(serviceIDs[pageIndex])
            || stringEquals(serviceIDs[pageIndex], service)
        {
          place = pageIndex
        } else {
          place = nil
        }
      } else if !stringIsEmpty(service) {
        let wantedOcc = identity.occurrence ?? seenForService
        if let listIdx = serviceToCanvases.value(for: service),
          wantedOcc >= 0, wantedOcc < canvasLists[listIdx].count
        {
          place = canvasLists[listIdx][wantedOcc]
        } else {
          place = nil
        }
      } else {
        let fallbackPlace = windowed ? -1 : identity.position
        place = (fallbackPlace >= 0 && fallbackPlace < serviceIDs.count) ? fallbackPlace : nil
      }

      guard let resolved = place, resolved >= 0, resolved < count else { continue }
      labels[resolved] = stringTrim(entry.label)
    }

    return labels.allSatisfy({ !stringIsEmpty($0) }) ? labels : nil
  }

  /// Resolves the complete label vector for `serviceIDs` once (manifest labels
  /// when every canvas has a meaningful one; else complete printed pane labels
  /// via lazy `fetchPanes`; else empty strings for text-only viewers without a
  /// manifest URL, or 1-based ordinals).
  static func resolveFrameLabels(
    serviceIDs: [String],
    frameLabels: [String],
    manifestURL: String,
    hostPrintedPage: String,
    windowed: Bool,
    fetchPanes: () -> [PaneLabelEntry]
  ) -> [String] {
    let count = serviceIDs.count
    guard count > 0 else { return [] }
    if frameLabels.count >= count {
      var allMeaningful = true
      for i in 0..<count {
        if !isMeaningfulLabel(frameLabels[i]) {
          allMeaningful = false
          break
        }
      }
      if allMeaningful {
        var resolved: [String] = []
        resolved.reserveCapacity(count)
        for i in 0..<count {
          resolved.append(stringTrim(frameLabels[i]))
        }
        return resolved
      }
    }
    let host = stringTrim(hostPrintedPage)
    if count == 1, !stringIsEmpty(host) { return [host] }
    if let printed = printedLabels(
      count: count,
      hostPrintedPage: host,
      panes: fetchPanes(),
      serviceIDs: serviceIDs,
      windowed: windowed)
    {
      return printed
    }
    if stringIsEmpty(manifestURL) {
      var allTextOnly = true
      for sid in serviceIDs {
        if !stringIsEmpty(sid) && !stringStartsWith(sid, "#") {
          allTextOnly = false
          break
        }
      }
      if allTextOnly {
        return [String](repeating: "", count: count)
      }
    }
    var ordinals: [String] = []
    ordinals.reserveCapacity(count)
    for i in 0..<count {
      ordinals.append(intToString(i + 1))
    }
    return ordinals
  }
}

/// Pure, WASI-safe helpers for bidirectional visual run measurement.
internal enum BidiRunMeasurement {
  /// Returns `true` when UTF-8 `bytes` contain any right-to-left script scalar
  /// (Hebrew, Arabic, Syriac, Thaana, NKo, presentation forms) or bidi control
  /// formatting scalar (`LRM`/`RLM`/embeddings/overrides/isolates).
  static func containsBidiOrRTL(_ bytes: [UInt8]) -> Bool {
    var i = 0
    let count = bytes.count
    while i < count {
      let b0 = bytes[i]
      if b0 < 0x80 {
        i += 1
        continue
      }
      var scalar: UInt32 = 0
      if (b0 & 0xE0) == 0xC0, i + 1 < count {
        scalar = (UInt32(b0 & 0x1F) << 6) | UInt32(bytes[i + 1] & 0x3F)
        i += 2
      } else if (b0 & 0xF0) == 0xE0, i + 2 < count {
        scalar = (UInt32(b0 & 0x0F) << 12) | (UInt32(bytes[i + 1] & 0x3F) << 6)
          | UInt32(bytes[i + 2] & 0x3F)
        i += 3
      } else if (b0 & 0xF8) == 0xF0, i + 3 < count {
        scalar = (UInt32(b0 & 0x07) << 18) | (UInt32(bytes[i + 1] & 0x3F) << 12)
          | (UInt32(bytes[i + 2] & 0x3F) << 6) | UInt32(bytes[i + 3] & 0x3F)
        i += 4
      } else {
        i += 1
        continue
      }
      if (scalar >= 0x0590 && scalar <= 0x08FF)
        || scalar == 0x200E || scalar == 0x200F
        || (scalar >= 0x202A && scalar <= 0x202E)
        || (scalar >= 0x2066 && scalar <= 0x2069)
        || (scalar >= 0xFB1D && scalar <= 0xFDFF)
        || (scalar >= 0xFE70 && scalar <= 0xFEFC)
        || (scalar >= 0x10800 && scalar <= 0x10FFF)
        || (scalar >= 0x1EE00 && scalar <= 0x1EEFF)
      {
        return true
      }
    }
    return false
  }

  /// Returns `true` when UTF-8 `bytes` contain scripts or marks whose glyph
  /// shaping depends on neighbor context (combining marks, RTL/cursive scripts,
  /// Indic/Brahmic/Southeast Asian conjuncts and vowel signs, Mongolian/Manchu
  /// contextual forms, Ethiopic, Hangul jamo, joiners, or variation selectors),
  /// so isolated edge-scalar Canvas measurement cannot reflect shaped DOM ink.
  static func requiresComplexShaping(_ bytes: [UInt8]) -> Bool {
    var i = 0
    let count = bytes.count
    while i < count {
      let b0 = bytes[i]
      if b0 < 0x80 {
        i += 1
        continue
      }
      var scalar: UInt32 = 0
      if (b0 & 0xE0) == 0xC0, i + 1 < count {
        scalar = (UInt32(b0 & 0x1F) << 6) | UInt32(bytes[i + 1] & 0x3F)
        i += 2
      } else if (b0 & 0xF0) == 0xE0, i + 2 < count {
        scalar = (UInt32(b0 & 0x0F) << 12) | (UInt32(bytes[i + 1] & 0x3F) << 6)
          | UInt32(bytes[i + 2] & 0x3F)
        i += 3
      } else if (b0 & 0xF8) == 0xF0, i + 3 < count {
        scalar = (UInt32(b0 & 0x07) << 18) | (UInt32(bytes[i + 1] & 0x3F) << 12)
          | (UInt32(bytes[i + 2] & 0x3F) << 6) | UInt32(bytes[i + 3] & 0x3F)
        i += 4
      } else {
        i += 1
        continue
      }
      if (scalar >= 0x0300 && scalar <= 0x036F)
        || (scalar >= 0x0590 && scalar <= 0x109F)
        || (scalar >= 0x1100 && scalar <= 0x139F)
        || (scalar >= 0x1700 && scalar <= 0x1AFF)
        || (scalar >= 0x1B00 && scalar <= 0x1C4F)
        || (scalar >= 0x1DC0 && scalar <= 0x1DFF)
        || scalar == 0x200C || scalar == 0x200D
        || scalar == 0x200E || scalar == 0x200F
        || (scalar >= 0x202A && scalar <= 0x202E)
        || (scalar >= 0x2066 && scalar <= 0x2069)
        || (scalar >= 0x20D0 && scalar <= 0x20FF)
        || (scalar >= 0x2D80 && scalar <= 0x2DDF)
        || (scalar >= 0xA800 && scalar <= 0xA9DF)
        || (scalar >= 0xAA00 && scalar <= 0xAB2F)
        || (scalar >= 0xABC0 && scalar <= 0xABFF)
        || (scalar >= 0xD7B0 && scalar <= 0xD7FF)
        || (scalar >= 0xFB1D && scalar <= 0xFE2F)
        || (scalar >= 0xFE70 && scalar <= 0xFEFC)
        || (scalar >= 0x10800 && scalar <= 0x11FFF)
        || (scalar >= 0x1EE00 && scalar <= 0x1EEFF)
        || (scalar >= 0xE0100 && scalar <= 0xE01EF)
      {
        return true
      }
    }
    return false
  }

  /// Unions all participating non-empty visual client rects.
  static func visualUnion(of rects: [InkExtent.MeasuredRect]) -> InkExtent.MeasuredRect? {
    var minLeft = Double.infinity
    var minTop = Double.infinity
    var maxRight = -Double.infinity
    var maxBottom = -Double.infinity
    for r in rects {
      guard r.left.isFinite, r.top.isFinite, r.right.isFinite, r.bottom.isFinite,
        r.right > r.left, r.bottom > r.top
      else { continue }
      if r.left < minLeft { minLeft = r.left }
      if r.top < minTop { minTop = r.top }
      if r.right > maxRight { maxRight = r.right }
      if r.bottom > maxBottom { maxBottom = r.bottom }
    }
    guard minLeft.isFinite, minTop.isFinite, maxRight > minLeft, maxBottom > minTop else {
      return nil
    }
    return InkExtent.MeasuredRect(left: minLeft, top: minTop, right: maxRight, bottom: maxBottom)
  }
}

/// Pure, WASI-safe helpers for Parse-over-Parse visual comparison.
internal enum ArtifactComparison {
  /// Strict upper bound for unchanged visual geometry: differences `< 1.5` px
  /// are within tolerance; `>= 1.5` px are marked changed.
  static let geometryTolerance = 1.5

  static func isGeometryClose(
    _ a: StructureRow, _ b: StructureRow, tolerance: Double = geometryTolerance
  ) -> Bool {
    guard a.left.isFinite, a.right.isFinite, a.top.isFinite, a.bottom.isFinite,
      b.left.isFinite, b.right.isFinite, b.top.isFinite, b.bottom.isFinite,
      tolerance.isFinite, tolerance > 0
    else { return false }
    return abs(a.left - b.left) < tolerance
      && abs(a.right - b.right) < tolerance
      && abs(a.top - b.top) < tolerance
      && abs(a.bottom - b.bottom) < tolerance
  }

  /// Strict weak ordering over horizontal visual items: `(exactTop, exactLeft, sourceIndex)`
  /// — guaranteed transitive and irreflexive.
  static func strictHorizontalLess(
    topA: Double, leftA: Double, indexA: Int,
    topB: Double, leftB: Double, indexB: Int
  ) -> Bool {
    if topA != topB { return topA < topB }
    if leftA != leftB { return leftA < leftB }
    return indexA < indexB
  }

  /// Strict weak ordering over vertical visual items:
  /// `(exactMidX [rtl?desc:asc], exactTop, exactLeft, sourceIndex)`.
  static func strictVerticalLess(
    midXA: Double, topA: Double, leftA: Double, indexA: Int,
    midXB: Double, topB: Double, leftB: Double, indexB: Int,
    rightToLeft: Bool
  ) -> Bool {
    if midXA != midXB { return rightToLeft ? (midXA > midXB) : (midXA < midXB) }
    if topA != topB { return topA < topB }
    if leftA != leftB { return leftA < leftB }
    return indexA < indexB
  }

  /// Resolves stable column partition identity (`data-tei-column`,
  /// falling back to positional ordinal when absent).
  static func columnKey(dataAttribute: String?, fallbackIndex: Int) -> String {
    if let raw = dataAttribute {
      let trimmed = stringTrim(raw)
      if !stringIsEmpty(trimmed) { return trimmed }
    }
    return intToString(fallbackIndex)
  }

  /// Descriptor for one `.tei-column` scoped to its spread page and `.tei-columns`
  /// group so subsequent column sections and facing spread pages never collide.
  struct ColumnDescriptor: Sendable {
    let spreadPageIndex: Int
    let columnGroupAttribute: String?
    let fallbackGroupIndex: Int
    let columnAttribute: String?
    let fallbackColumnIndex: Int
  }

  /// One paired (or unmatched) column entry produced by `pairColumns`.
  struct ColumnPair: Sendable {
    let proposedIndex: Int?
    let previousIndex: Int?
  }

  /// Length-prefixed injective composite key over
  /// `(spreadPageIndex, columnGroup, localColumnOrdinal)`.
  static func scopedColumnKey(
    spreadPageIndex: Int,
    columnGroupAttribute: String?,
    fallbackGroupIndex: Int,
    columnAttribute: String?,
    fallbackColumnIndex: Int
  ) -> String {
    let group: String
    if let rawGroup = columnGroupAttribute {
      let trimmed = stringTrim(rawGroup)
      group = !stringIsEmpty(trimmed) ? trimmed : intToString(fallbackGroupIndex)
    } else {
      group = intToString(fallbackGroupIndex)
    }
    let local = columnKey(dataAttribute: columnAttribute, fallbackIndex: fallbackColumnIndex)
    let safeSpread = max(0, spreadPageIndex)
    return stringJoin(
      [
        "s", intToString(safeSpread),
        ":g", intToString(group.utf8.count), ":", group,
        ":c", intToString(local.utf8.count), ":", local,
      ],
      separator: "")
  }

  static func scopedColumnKey(for descriptor: ColumnDescriptor) -> String {
    scopedColumnKey(
      spreadPageIndex: descriptor.spreadPageIndex,
      columnGroupAttribute: descriptor.columnGroupAttribute,
      fallbackGroupIndex: descriptor.fallbackGroupIndex,
      columnAttribute: descriptor.columnAttribute,
      fallbackColumnIndex: descriptor.fallbackColumnIndex)
  }

  /// Pairs proposed and previous columns by composite
  /// `(spreadPageIndex, columnGroup, localColumnOrdinal)` using a WASI-safe
  /// UTF-8 byte trie (`MarkupRegion.ByteMap`). Preserves duplicate keys in
  /// occurrence order and retains unmatched column groups so added/removed
  /// column sections are diffed accurately.
  static func pairColumns(
    proposed: [ColumnDescriptor],
    previous: [ColumnDescriptor]
  ) -> [ColumnPair] {
    var slotByKey = MarkupRegion.ByteMap<Int>()
    var proposedBuckets: [[Int]] = []
    var previousBuckets: [[Int]] = []

    func slot(for descriptor: ColumnDescriptor) -> Int {
      let keyBytes = Array(scopedColumnKey(for: descriptor).utf8)
      if let existing = slotByKey.value(for: keyBytes) {
        return existing
      }
      let next = proposedBuckets.count
      slotByKey.insertIfAbsent(keyBytes, value: next)
      proposedBuckets.append([])
      previousBuckets.append([])
      return next
    }

    for (idx, desc) in proposed.enumerated() {
      let s = slot(for: desc)
      proposedBuckets[s].append(idx)
    }
    for (idx, desc) in previous.enumerated() {
      let s = slot(for: desc)
      previousBuckets[s].append(idx)
    }

    var pairs: [ColumnPair] = []
    for s in 0..<proposedBuckets.count {
      let propList = proposedBuckets[s]
      let prevList = previousBuckets[s]
      let count = max(propList.count, prevList.count)
      for i in 0..<count {
        pairs.append(
          ColumnPair(
            proposedIndex: i < propList.count ? propList[i] : nil,
            previousIndex: i < prevList.count ? prevList[i] : nil))
      }
    }
    return pairs
  }

  /// Binary searches sorted row intervals using a non-decreasing prefix max of
  /// row end coordinates to find the first row index overlapping `position`
  /// in `O(log R)`.
  static func firstCandidateRow(prefixMaxEnds: [Double], position: Double) -> Int {
    var lo = 0
    var hi = prefixMaxEnds.count
    while lo < hi {
      let mid = lo + (hi - lo) / 2
      if prefixMaxEnds[mid] < position {
        lo = mid + 1
      } else {
        hi = mid
      }
    }
    return lo
  }

  /// Binary searches a sorted coordinate array for the first index `>= target`
  /// in `O(log N)`.
  static func lowerBound(_ sorted: [Double], target: Double) -> Int {
    var lo = 0
    var hi = sorted.count
    while lo < hi {
      let mid = lo + (hi - lo) / 2
      if sorted[mid] < target {
        lo = mid + 1
      } else {
        hi = mid
      }
    }
    return lo
  }

  /// Computes `translate` CSS px offsets compensating for both `screenScale`
  /// and an element's own CSS `zoom` (since `zoom` multiplies `<length>`
  /// values inside `transform: translate*()` on the same element).
  static func overlayTranslateOffset(
    deltaScreenX: Double, deltaScreenY: Double,
    screenScaleX: Double, screenScaleY: Double,
    elementZoom: Double
  ) -> (x: Double, y: Double) {
    let z = (elementZoom.isFinite && elementZoom > 0) ? elementZoom : 1.0
    let sx = (screenScaleX.isFinite && screenScaleX > 0) ? screenScaleX : 1.0
    let sy = (screenScaleY.isFinite && screenScaleY > 0) ? screenScaleY : 1.0
    return (deltaScreenX / (sx * z), deltaScreenY / (sy * z))
  }

  /// Computes the updated `translate` CSS px position on the scroll-only fast
  /// path for an overlay target scaled by `elementZoom`.
  static func overlayScrollTranslate(
    originX: Double, originY: Double,
    scrollDeltaX: Double, scrollDeltaY: Double,
    elementZoom: Double
  ) -> (x: Double, y: Double) {
    let z = (elementZoom.isFinite && elementZoom > 0) ? elementZoom : 1.0
    return (originX - scrollDeltaX / z, originY - scrollDeltaY / z)
  }

  /// Projects physical rows into logical `(inline, block)` space for `axis`
  /// before calling `StructurePairing.pair`, preserving indices into the
  /// physical arrays across horizontal, `vertical-lr`, and `vertical-rl`.
  static func pairRows(
    edition: [StructureRow], scan: [StructureRow], leading: Double, axis: InkExtent.WritingAxis
  ) -> [StructurePairing.Match]? {
    let logicalEdition = edition.map { OverlayRegistration.logicalRow($0, axis: axis) }
    let logicalScan = scan.map { OverlayRegistration.logicalRow($0, axis: axis) }
    return StructurePairing.pair(edition: logicalEdition, scan: logicalScan, leading: leading)
  }
}

/// Pure, WASM-safe bookkeeping for one-shot figure `"load"` listeners, keyed by
/// bridge node ID (`Int32`) and listener handle (`Int32`).
///
/// Tracks only valid registrations (`nodeID >= 0`, `handle >= 0`), supports
/// one-shot removal by `(nodeID, handle)` (never Swift object identity `===`),
/// and prunes disconnected/evicted nodes across windowed page eviction cycles.
public struct FigureListenerBookkeeping: Sendable {
  public struct Entry: Sendable {
    public let nodeID: Int32
    public let handle: Int32

    public init(nodeID: Int32, handle: Int32) {
      self.nodeID = nodeID
      self.handle = handle
    }
  }

  public private(set) var entries: [Entry] = []

  public init() {}

  public var count: Int { entries.count }
  public var isEmpty: Bool { entries.isEmpty }

  /// Records `(nodeID, handle)` when both are non-negative; ignores failed
  /// registrations (`< 0`) and duplicate `(nodeID, handle)` pairs.
  @discardableResult
  public mutating func add(nodeID: Int32, handle: Int32) -> Bool {
    guard nodeID >= 0, handle >= 0 else { return false }
    for entry in entries where entry.nodeID == nodeID && entry.handle == handle {
      return false
    }
    entries.append(Entry(nodeID: nodeID, handle: handle))
    return true
  }

  /// Removes a single `(nodeID, handle)` entry (for example, when a one-shot
  /// `"load"` callback fires). Returns `true` if a matching entry was removed.
  @discardableResult
  public mutating func remove(nodeID: Int32, handle: Int32) -> Bool {
    var kept: [Entry] = []
    kept.reserveCapacity(entries.count)
    var removed = false
    for entry in entries {
      if entry.nodeID == nodeID && entry.handle == handle {
        removed = true
        continue
      }
      kept.append(entry)
    }
    entries = kept
    return removed
  }

  /// Retains only entries for which `isConnected(nodeID)` returns `true`,
  /// returning all dropped entries in order so the caller can clean up any
  /// listener still attached to a node moved outside the viewer root.
  @discardableResult
  public mutating func prune(isConnected: (Int32) -> Bool) -> [Entry] {
    var kept: [Entry] = []
    kept.reserveCapacity(entries.count)
    var pruned: [Entry] = []
    for entry in entries {
      if isConnected(entry.nodeID) {
        kept.append(entry)
      } else {
        pruned.append(entry)
      }
    }
    entries = kept
    return pruned
  }

  /// Drains and returns all tracked entries (used on viewer `detach()`).
  public mutating func removeAll() -> [Entry] {
    let drained = entries
    entries = []
    return drained
  }
}

#if SERVER
  extension FigureListenerBookkeeping.Entry: Equatable {}
#endif

/// Pure, WASM-safe handle bookkeeping for `ArtifactHydration.Instance.whenNear`:
/// replaces any prior `IntersectionObserver` handle, signals immediate fallback
/// execution when already near the viewport or when observer registration fails
/// (`< 0`), and fires one-shot intersection callbacks at most once.
public struct ArtifactNearObserver: Sendable {
  public private(set) var handle: Int32 = -1

  public init() {}

  /// Replaces any prior observer handle via `unobserve`, then registers a new
  /// observer when not `isAlreadyNear`. Returns `true` when the caller should
  /// invoke `action()` immediately (already near, or `observe()` returned `< 0`).
  @discardableResult
  public mutating func register(
    isAlreadyNear: Bool,
    unobserve: (Int32) -> Void,
    observe: () -> Int32
  ) -> Bool {
    if handle >= 0 {
      let previous = handle
      handle = -1
      unobserve(previous)
    }
    if isAlreadyNear {
      return true
    }
    let registered = observe()
    if registered < 0 {
      handle = -1
      return true
    }
    handle = registered
    return false
  }

  /// Consumes an intersection callback: if `near` and an observer is active,
  /// clears the handle, calls `unobserve`, and returns `true` so the caller
  /// invokes `action()` once outside the `inout` mutation.
  public mutating func consumeIntersection(
    near: Bool,
    unobserve: (Int32) -> Void
  ) -> Bool {
    guard near, handle >= 0 else { return false }
    let active = handle
    handle = -1
    unobserve(active)
    return true
  }

  /// Unobserves and clears any active handle (used on viewer `detach()`).
  public mutating func cancel(unobserve: (Int32) -> Void) {
    guard handle >= 0 else { return }
    let active = handle
    handle = -1
    unobserve(active)
  }
}

/// Pure, WASM-safe parser for `artifact-crop-mode` JSON payloads:
/// `{"services":["svc1",...],"crops":{"svc1":{"x":100,"y":200,"w":300,"h":400}},"restore":true}`.
/// Uses only UTF-8 byte scanning with zero Foundation or Unicode stdlib calls.
public enum ArtifactCropMode {
  public struct Box: Sendable, Equatable {
    public let x: Int
    public let y: Int
    public let w: Int
    public let h: Int

    public init?(x: Int, y: Int, w: Int, h: Int) {
      guard x >= 0, x <= 999, y >= 0, y <= 999, w >= 1, w <= 1000 - x, h >= 1, h <= 1000 - y else {
        return nil
      }
      self.x = x
      self.y = y
      self.w = w
      self.h = h
    }
  }

  public struct Entry: Sendable {
    public let service: String
    public let box: Box

    public init(service: String, box: Box) {
      self.service = service
      self.box = box
    }
  }

  public struct Payload: Sendable {
    public let services: [String]
    public let crops: [Entry]
    public let restore: Bool

    public init(services: [String], crops: [Entry], restore: Bool) {
      self.services = services
      self.crops = crops
      self.restore = restore
    }
  }

  public static func parse(_ raw: String) -> Payload? {
    let bytes = Array(raw.utf8)
    var i = 0
    skipWhitespace(bytes, &i)
    if i == bytes.count {
      return Payload(services: [], crops: [], restore: false)
    }
    guard bytes[i] == 0x7B else { return nil }  // '{'
    i += 1
    var services: [String] = []
    var crops: [Entry] = []
    var restore = false
    skipWhitespace(bytes, &i)
    if i < bytes.count, bytes[i] == 0x7D {  // '}'
      i += 1
      skipWhitespace(bytes, &i)
      return i == bytes.count ? Payload(services: [], crops: [], restore: false) : nil
    }
    while i < bytes.count {
      skipWhitespace(bytes, &i)
      guard let key = parseString(bytes, &i) else { return nil }
      skipWhitespace(bytes, &i)
      guard i < bytes.count, bytes[i] == 0x3A else { return nil }  // ':'
      i += 1
      skipWhitespace(bytes, &i)
      if utf8EqualsASCII(key, "services") {
        guard let parsed = parseStringArray(bytes, &i) else { return nil }
        for svc in parsed where !svc.utf8.isEmpty {
          if !containsUTF8(services, svc) {
            services.append(svc)
          }
        }
      } else if utf8EqualsASCII(key, "crops") {
        guard let parsed = parseCropsObject(bytes, &i) else { return nil }
        crops = parsed
      } else if utf8EqualsASCII(key, "restore") {
        guard let flag = parseBool(bytes, &i) else { return nil }
        restore = flag
      } else {
        guard skipJSONValue(bytes, &i) else { return nil }
      }
      skipWhitespace(bytes, &i)
      guard i < bytes.count else { return nil }
      if bytes[i] == 0x2C {  // ','
        i += 1
        continue
      }
      if bytes[i] == 0x7D {  // '}'
        i += 1
        skipWhitespace(bytes, &i)
        return i == bytes.count ? Payload(services: services, crops: crops, restore: restore) : nil
      }
      return nil
    }
    return nil
  }

  private static func isWS(_ b: UInt8) -> Bool {
    b == 0x20 || b == 0x09 || b == 0x0A || b == 0x0D
  }

  private static func skipWhitespace(_ bytes: [UInt8], _ i: inout Int) {
    while i < bytes.count && isWS(bytes[i]) { i += 1 }
  }

  private static func utf8EqualsASCII(_ value: String, _ ascii: StaticString) -> Bool {
    let a = Array(value.utf8)
    let count = ascii.utf8CodeUnitCount
    guard a.count == count else { return false }
    return ascii.withUTF8Buffer { ptr in
      for idx in 0..<count where a[idx] != ptr[idx] { return false }
      return true
    }
  }

  private static func utf8Equals(_ lhs: String, _ rhs: String) -> Bool {
    let a = Array(lhs.utf8)
    let b = Array(rhs.utf8)
    guard a.count == b.count else { return false }
    for idx in 0..<a.count where a[idx] != b[idx] { return false }
    return true
  }

  private static func containsUTF8(_ list: [String], _ target: String) -> Bool {
    for item in list where utf8Equals(item, target) { return true }
    return false
  }

  private static func matchLiteral(_ bytes: [UInt8], _ i: inout Int, _ literal: StaticString) -> Bool {
    let count = literal.utf8CodeUnitCount
    guard i + count <= bytes.count else { return false }
    let matched = literal.withUTF8Buffer { ptr in
      for idx in 0..<count where bytes[i + idx] != ptr[idx] { return false }
      return true
    }
    if matched { i += count }
    return matched
  }

  private static func parseBool(_ bytes: [UInt8], _ i: inout Int) -> Bool? {
    if matchLiteral(bytes, &i, "true") { return true }
    if matchLiteral(bytes, &i, "false") { return false }
    return nil
  }

  private static func hexValue(_ b: UInt8) -> UInt32? {
    if b >= 0x30 && b <= 0x39 { return UInt32(b - 0x30) }
    if b >= 0x41 && b <= 0x46 { return UInt32(b - 0x41 + 10) }
    if b >= 0x61 && b <= 0x66 { return UInt32(b - 0x61 + 10) }
    return nil
  }

  private static func parseHex4(_ bytes: [UInt8], _ i: inout Int) -> UInt32? {
    guard i + 4 <= bytes.count else { return nil }
    guard let d0 = hexValue(bytes[i]),
      let d1 = hexValue(bytes[i + 1]),
      let d2 = hexValue(bytes[i + 2]),
      let d3 = hexValue(bytes[i + 3])
    else { return nil }
    i += 4
    return (d0 << 12) | (d1 << 8) | (d2 << 4) | d3
  }

  private static func appendScalar(_ scalar: UInt32, to out: inout [UInt8]) {
    if scalar <= 0x7F {
      out.append(UInt8(scalar))
    } else if scalar <= 0x7FF {
      out.append(UInt8(0xC0 | (scalar >> 6)))
      out.append(UInt8(0x80 | (scalar & 0x3F)))
    } else if scalar <= 0xFFFF {
      out.append(UInt8(0xE0 | (scalar >> 12)))
      out.append(UInt8(0x80 | ((scalar >> 6) & 0x3F)))
      out.append(UInt8(0x80 | (scalar & 0x3F)))
    } else if scalar <= 0x10FFFF {
      out.append(UInt8(0xF0 | (scalar >> 18)))
      out.append(UInt8(0x80 | ((scalar >> 12) & 0x3F)))
      out.append(UInt8(0x80 | ((scalar >> 6) & 0x3F)))
      out.append(UInt8(0x80 | (scalar & 0x3F)))
    }
  }

  private static func parseString(_ bytes: [UInt8], _ i: inout Int) -> String? {
    guard i < bytes.count, bytes[i] == 0x22 else { return nil }  // '"'
    i += 1
    var out: [UInt8] = []
    while i < bytes.count {
      let b = bytes[i]
      if b == 0x22 {
        i += 1
        return String(decoding: out, as: UTF8.self)
      }
      if b < 0x20 { return nil }
      if b == 0x5C {  // '\\'
        i += 1
        guard i < bytes.count else { return nil }
        let esc = bytes[i]
        i += 1
        switch esc {
        case 0x22: out.append(0x22)
        case 0x5C: out.append(0x5C)
        case 0x2F: out.append(0x2F)
        case 0x62: out.append(0x08)
        case 0x66: out.append(0x0C)
        case 0x6E: out.append(0x0A)
        case 0x72: out.append(0x0D)
        case 0x74: out.append(0x09)
        case 0x75:  // 'u'
          guard let unit = parseHex4(bytes, &i) else { return nil }
          if unit >= 0xD800 && unit <= 0xDBFF {
            guard i + 2 <= bytes.count, bytes[i] == 0x5C, bytes[i + 1] == 0x75 else { return nil }
            i += 2
            guard let low = parseHex4(bytes, &i), low >= 0xDC00 && low <= 0xDFFF else { return nil }
            let scalar = 0x10000 + ((unit - 0xD800) << 10) + (low - 0xDC00)
            appendScalar(scalar, to: &out)
          } else if unit >= 0xDC00 && unit <= 0xDFFF {
            return nil
          } else {
            appendScalar(unit, to: &out)
          }
        default:
          return nil
        }
      } else {
        out.append(b)
        i += 1
      }
    }
    return nil
  }

  private static func parseNonNegativeInt(_ bytes: [UInt8], _ i: inout Int) -> Int? {
    guard i < bytes.count else { return nil }
    if bytes[i] == 0x2D { return nil }  // '-'
    let start = i
    if bytes[i] == 0x30 {
      i += 1
      if i < bytes.count && bytes[i] >= 0x30 && bytes[i] <= 0x39 { return nil }
    } else {
      guard bytes[i] >= 0x31 && bytes[i] <= 0x39 else { return nil }
      while i < bytes.count && bytes[i] >= 0x30 && bytes[i] <= 0x39 { i += 1 }
    }
    guard i > start else { return nil }
    if i < bytes.count && (bytes[i] == 0x2E || bytes[i] == 0x65 || bytes[i] == 0x45) {
      return nil
    }
    var value = 0
    for idx in start..<i {
      let (timesTen, mulOvf) = value.multipliedReportingOverflow(by: 10)
      let (next, addOvf) = timesTen.addingReportingOverflow(Int(bytes[idx] - 0x30))
      if mulOvf || addOvf { return nil }
      value = next
    }
    return value
  }

  private static func parseStringArray(_ bytes: [UInt8], _ i: inout Int) -> [String]? {
    guard i < bytes.count, bytes[i] == 0x5B else { return nil }  // '['
    i += 1
    var out: [String] = []
    skipWhitespace(bytes, &i)
    if i < bytes.count, bytes[i] == 0x5D {
      i += 1
      return out
    }
    while i < bytes.count {
      skipWhitespace(bytes, &i)
      guard let item = parseString(bytes, &i) else { return nil }
      out.append(item)
      skipWhitespace(bytes, &i)
      guard i < bytes.count else { return nil }
      if bytes[i] == 0x2C {
        i += 1
        continue
      }
      if bytes[i] == 0x5D {
        i += 1
        return out
      }
      return nil
    }
    return nil
  }

  private static func parseBoxObject(_ bytes: [UInt8], _ i: inout Int) -> Box? {
    guard i < bytes.count, bytes[i] == 0x7B else { return nil }
    i += 1
    var x: Int?
    var y: Int?
    var w: Int?
    var h: Int?
    skipWhitespace(bytes, &i)
    if i < bytes.count, bytes[i] == 0x7D {
      return nil
    }
    while i < bytes.count {
      skipWhitespace(bytes, &i)
      guard let key = parseString(bytes, &i) else { return nil }
      skipWhitespace(bytes, &i)
      guard i < bytes.count, bytes[i] == 0x3A else { return nil }
      i += 1
      skipWhitespace(bytes, &i)
      if utf8EqualsASCII(key, "x") {
        guard let v = parseNonNegativeInt(bytes, &i) else { return nil }
        x = v
      } else if utf8EqualsASCII(key, "y") {
        guard let v = parseNonNegativeInt(bytes, &i) else { return nil }
        y = v
      } else if utf8EqualsASCII(key, "w") {
        guard let v = parseNonNegativeInt(bytes, &i) else { return nil }
        w = v
      } else if utf8EqualsASCII(key, "h") {
        guard let v = parseNonNegativeInt(bytes, &i) else { return nil }
        h = v
      } else {
        guard skipJSONValue(bytes, &i) else { return nil }
      }
      skipWhitespace(bytes, &i)
      guard i < bytes.count else { return nil }
      if bytes[i] == 0x2C {
        i += 1
        continue
      }
      if bytes[i] == 0x7D {
        i += 1
        guard let rx = x, let ry = y, let rw = w, let rh = h else { return nil }
        return Box(x: rx, y: ry, w: rw, h: rh)
      }
      return nil
    }
    return nil
  }

  private static func parseCropsObject(_ bytes: [UInt8], _ i: inout Int) -> [Entry]? {
    guard i < bytes.count, bytes[i] == 0x7B else { return nil }
    i += 1
    var out: [Entry] = []
    skipWhitespace(bytes, &i)
    if i < bytes.count, bytes[i] == 0x7D {
      i += 1
      return out
    }
    while i < bytes.count {
      skipWhitespace(bytes, &i)
      guard let service = parseString(bytes, &i) else { return nil }
      skipWhitespace(bytes, &i)
      guard i < bytes.count, bytes[i] == 0x3A else { return nil }
      i += 1
      skipWhitespace(bytes, &i)
      guard let box = parseBoxObject(bytes, &i) else { return nil }
      if !service.utf8.isEmpty {
        out.removeAll { utf8Equals($0.service, service) }
        out.append(Entry(service: service, box: box))
      }
      skipWhitespace(bytes, &i)
      guard i < bytes.count else { return nil }
      if bytes[i] == 0x2C {
        i += 1
        continue
      }
      if bytes[i] == 0x7D {
        i += 1
        return out
      }
      return nil
    }
    return nil
  }

  private static func skipJSONValue(_ bytes: [UInt8], _ i: inout Int, depth: Int = 0) -> Bool {
    guard depth < 16, i < bytes.count else { return false }
    let b = bytes[i]
    if b == 0x22 {
      if case .some = parseString(bytes, &i) { return true }
      return false
    }
    if b == 0x74 { return matchLiteral(bytes, &i, "true") }
    if b == 0x66 { return matchLiteral(bytes, &i, "false") }
    if b == 0x6E { return matchLiteral(bytes, &i, "null") }
    if b == 0x7B {
      i += 1
      skipWhitespace(bytes, &i)
      if i < bytes.count, bytes[i] == 0x7D { i += 1; return true }
      while i < bytes.count {
        skipWhitespace(bytes, &i)
        guard case .some = parseString(bytes, &i) else { return false }
        skipWhitespace(bytes, &i)
        guard i < bytes.count, bytes[i] == 0x3A else { return false }
        i += 1
        skipWhitespace(bytes, &i)
        guard skipJSONValue(bytes, &i, depth: depth + 1) else { return false }
        skipWhitespace(bytes, &i)
        guard i < bytes.count else { return false }
        if bytes[i] == 0x2C { i += 1; continue }
        if bytes[i] == 0x7D { i += 1; return true }
        return false
      }
      return false
    }
    if b == 0x5B {
      i += 1
      skipWhitespace(bytes, &i)
      if i < bytes.count, bytes[i] == 0x5D { i += 1; return true }
      while i < bytes.count {
        skipWhitespace(bytes, &i)
        guard skipJSONValue(bytes, &i, depth: depth + 1) else { return false }
        skipWhitespace(bytes, &i)
        guard i < bytes.count else { return false }
        if bytes[i] == 0x2C { i += 1; continue }
        if bytes[i] == 0x5D { i += 1; return true }
        return false
      }
      return false
    }
    if b == 0x2D || (b >= 0x30 && b <= 0x39) {
      let start = i
      if bytes[i] == 0x2D { i += 1 }
      guard i < bytes.count else { return false }
      if bytes[i] == 0x30 {
        i += 1
      } else if bytes[i] >= 0x31 && bytes[i] <= 0x39 {
        while i < bytes.count && bytes[i] >= 0x30 && bytes[i] <= 0x39 { i += 1 }
      } else {
        return false
      }
      if i < bytes.count && bytes[i] == 0x2E {
        i += 1
        guard i < bytes.count && bytes[i] >= 0x30 && bytes[i] <= 0x39 else { return false }
        while i < bytes.count && bytes[i] >= 0x30 && bytes[i] <= 0x39 { i += 1 }
      }
      if i < bytes.count && (bytes[i] == 0x65 || bytes[i] == 0x45) {
        i += 1
        if i < bytes.count && (bytes[i] == 0x2B || bytes[i] == 0x2D) { i += 1 }
        guard i < bytes.count && bytes[i] >= 0x30 && bytes[i] <= 0x39 else { return false }
        while i < bytes.count && bytes[i] >= 0x30 && bytes[i] <= 0x39 { i += 1 }
      }
      return i > start
    }
    return false
  }
}

/// Single source of truth for per-service crop permissions and committed crop
/// boxes so repeated occurrences of one image service stay synchronized across
/// materialized and future frames while emitting one outward change event per
/// user action.
internal struct ArtifactCropStore: Sendable {
  private(set) var allowedServices: [String] = []
  private(set) var committedCrops: [ArtifactCropMode.Entry] = []

  func isAllowed(_ service: String) -> Bool {
    for allowed in allowedServices where stringEquals(allowed, service) { return true }
    return false
  }

  func crop(for service: String) -> ArtifactCropMode.Box? {
    for entry in committedCrops where stringEquals(entry.service, service) {
      return entry.box
    }
    return nil
  }

  static func eventDetail(service: String, box: ArtifactCropMode.Box?) -> String {
    guard let box else { return service }
    return stringJoin(
      [service, intToString(box.x), intToString(box.y), intToString(box.w), intToString(box.h)],
      separator: " ")
  }

  @discardableResult
  mutating func setCommitted(_ entry: ArtifactCropMode.Entry) -> Bool {
    var updated: [ArtifactCropMode.Entry] = []
    for existing in committedCrops where !stringEquals(existing.service, entry.service) {
      updated.append(existing)
    }
    updated.append(entry)
    committedCrops = updated
    return true
  }

  @discardableResult
  mutating func removeCommitted(for service: String) -> Bool {
    var removed = false
    var remaining: [ArtifactCropMode.Entry] = []
    for existing in committedCrops {
      if stringEquals(existing.service, service) {
        removed = true
      } else {
        remaining.append(existing)
      }
    }
    committedCrops = remaining
    return removed
  }

  /// Records a user commit (`box != nil`) or clear (`box == nil`) for
  /// `service` and returns the single outward `artifact-crop-change` detail.
  mutating func applyUserCrop(service: String, box: ArtifactCropMode.Box?) -> String {
    if let box {
      setCommitted(ArtifactCropMode.Entry(service: service, box: box))
    } else {
      _ = removeCommitted(for: service)
    }
    return Self.eventDetail(service: service, box: box)
  }

  /// Applies an `artifact-crop-mode` payload and returns the unique list of
  /// services whose previously committed crop was cleared because they are no
  /// longer crop-allowed (empty when `payload.restore` is `true`).
  mutating func applyMode(_ payload: ArtifactCropMode.Payload) -> [String] {
    allowedServices = payload.services
    var clearedDisallowed: [String] = []
    if payload.restore {
      var next: [ArtifactCropMode.Entry] = []
      for entry in payload.crops where isAllowed(entry.service) {
        next.append(entry)
      }
      committedCrops = next
    } else {
      var kept: [ArtifactCropMode.Entry] = []
      for entry in committedCrops {
        if isAllowed(entry.service) {
          kept.append(entry)
        } else {
          clearedDisallowed.append(entry.service)
        }
      }
      committedCrops = kept
      for entry in payload.crops where isAllowed(entry.service) {
        setCommitted(entry)
      }
    }
    return clearedDisallowed
  }

  /// Clears one service (or all services when `service` is empty) and returns
  /// the unique list of services that actually held a committed crop.
  mutating func clear(service: String) -> [String] {
    if stringIsEmpty(service) {
      let cleared = committedCrops.map { $0.service }
      committedCrops = []
      return cleared
    }
    return removeCommitted(for: service) ? [service] : []
  }
}

/// Transformed scan line retaining its baseline segment endpoints
/// `(x1, y1, x2, y2)` in layer space until the owning group's writing axis is
/// known, preventing mixed-direction marginal notes from projecting baselines
/// onto the wrong axis.
internal struct LaidScanLine {
  var row: OverlayRegistration.ScanRow
  var baselineSegment: (x1: Double, y1: Double, x2: Double, y2: Double)?

  func projected(for axis: InkExtent.WritingAxis) -> OverlayRegistration.ScanRow {
    var projectedRow = row
    if let seg = baselineSegment {
      let endpoints = [seg.x1, seg.y1, seg.x2, seg.y2]
      projectedRow.baselineEndpoints = endpoints
      projectedRow.box.baseline = OverlayRegistration.projectBaseline(endpoints, axis: axis)
    } else if axis.isVertical {
      projectedRow.baselineEndpoints = []
      projectedRow.box.baseline = (row.box.left + row.box.right) / 2
    } else {
      projectedRow.baselineEndpoints = []
      projectedRow.box.baseline = nil
    }
    return projectedRow
  }

  static func project(_ lines: [LaidScanLine], for axis: InkExtent.WritingAxis) -> [OverlayRegistration.ScanRow] {
    lines.map { $0.projected(for: axis) }
  }
}

/// Tab-order stop filtering matching `WebComponents`'s `TabFocus` rules
/// (non-negative `tabindex`, `visibility: visible`, not inside `[hidden]` or
/// `[inert]`, and non-empty rendered box).
internal enum ArtifactTabFocus {
  static func isTabStop(tabIndex: String?, visibility: String) -> Bool {
    if let tabIndex, let index = parseInt(stringTrim(tabIndex)), index < 0 { return false }
    return stringEquals(visibility, "visible")
  }
}

#if CLIENT
  import CSSBuilder
  import CSSOMBuilder
  import DesignTokens
  import DOMBuilder
  import HTMLBuilder
  import WebAPIs
  import WebTypes
  import WebComponents

  extension ArtifactTabFocus {
    static func stops(in root: DOM.Element) -> [DOM.Element] {
      root.querySelectorAll(
        ":is(button, a[href], area[href], summary, input, select, textarea, [contenteditable]:not([contenteditable='false']), [tabindex]):not(:disabled):not([disabled]):not(input[type='hidden'])"
      ).filter { element in
        guard element.closest("[hidden], [inert]") == nil,
          let rect = element.getBoundingClientRect(), rect.width > 0 || rect.height > 0
        else { return false }
        return isTabStop(
          tabIndex: element.getAttribute("tabindex"),
          visibility: window.getComputedStyle(element).getPropertyValue("visibility"))
      }
    }
  }

  extension ArtifactPageInput {
    /// Reads the viewer's authoritative committed 0-based canvas index from
    /// `data-current-frame-index` (falling back to the active `.tei-page`'s
    /// `data-page-index` or `data-start-canvas`), clamped to `>= 0`.
    /// Never reads the uncommitted user-editable `.page-box` input.
    public static func committedIndex(of viewer: DOM.Element) -> Int {
      committedIndex(
        currentFrameIndex: viewer.getAttribute(data("current-frame-index")),
        activePageIndex: viewer.querySelector(".artifact-markup .tei-page[data-active='true']")?.getAttribute(data("page-index")),
        startCanvas: viewer.getAttribute(data("start-canvas")))
    }
  }

  public final class ArtifactHydration: @unchecked Sendable {
    public static nonisolated(unsafe) var instance: ArtifactHydration?

    /// One reader per viewer: a page may hold several (a record's rows each
    /// load their own), and a form may swap its viewer for another.
    private var instances: [Instance] = []
    static var activeCount: Int {
      var count = 0
      for reader in instance?.instances ?? [] where reader.isInDocument { count += 1 }
      return count
    }

    public static func hydrateIfPresent() {
      guard document.querySelector(".artifact-view") != nil
      else { return }
      hydrate(in: document.body)
    }

    public init() {}

    /// Where the page-images switch keeps its state: for the browser
    /// session, so it holds across the reader's pages and the site's, and is
    /// off again in a new session. Storage refused reads as off.
    static let frameShownKey = "gnorium:artifact-page-frames"
    /// The same, for a reader whose page follows the image (a Quote card's,
    /// `markupFollowsCanvas`): on until turned off, its own (user,
    /// 2026-11-05), never another reader's.
    static let followingFrameShownKey = "gnorium:artifact-quote-frames"
    /// Reflow's choice, kept for the session as the page images' is.
    static let reflowKey = "gnorium:artifact-reflow"
    /// Detach's choice, kept for the session; synced until detached.
    static let detachKey = "gnorium:artifact-detach"
    /// Split diff mode, kept for the session; Unified (`false`) by default.
    static let diffSplitKey = "gnorium:artifact-diff-split"

    /// Every reader's diff layout (Split vs Unified), persisted for the session.
    /// Editable Revise readers keep Split local so typing stays in the editor.
    static func splitDiff(_ on: Bool) {
      sessionStorage.setItem(diffSplitKey, on ? "true" : "false")
      for reader in instance?.instances ?? [] where !reader.editableCode {
        reader.setDiffSplit(on)
      }
    }

    /// Every reader's panes detached or synced, as one reader's Detach was
    /// pressed, and the choice kept for the session.
    static func detach(_ on: Bool) {
      sessionStorage.setItem(detachKey, on ? "true" : "false")
      for reader in instance?.instances ?? [] { reader.setDetached(on) }
    }

    /// Every reader's markup reflowed or set by its lines, as one reader's
    /// Reflow was pressed, and the choice kept for the session.
    static func reflow(_ on: Bool) {
      sessionStorage.setItem(reflowKey, on ? "true" : "false")
      for reader in instance?.instances ?? [] { reader.setReflow(on) }
    }

    /// The page images shown or put away in every reader on the page of
    /// its kind (one whose page follows the image, `following`, or any
    /// other), as one reader's switch was pressed, and the choice kept for
    /// the session.
    static func showFrames(_ shown: Bool, following: Bool = false) {
      sessionStorage.setItem(following ? followingFrameShownKey : frameShownKey, shown ? "true" : "false")
      for reader in instance?.instances ?? [] where reader.parseFollowsFrame == following {
        reader.setFrameShown(shown)
      }
    }

    /// The viewers under `root`, which may be a fragment swapped in after the
    /// page's own pass. A viewer already reading is left alone, and a reader
    /// whose viewer has left the document lets go of the window it listened
    /// to—its arrow keys would otherwise turn the pages of nothing.
    /// Detaches any viewer whose root element has left the document.
    public static func prune() {
      guard let hydration = instance else { return }
      hydration.instances = hydration.instances.filter { reader in
        if reader.isInDocument { return true }
        reader.detach()
        return false
      }
    }

    /// Synchronously releases a previous fallback fills-window owner's state
    /// and inert locks before admitting another viewer.
    static func evictFillsWindowOwner(_ viewerID: Int32) {
      guard let hydration = instance else { return }
      for reader in hydration.instances where reader.viewerID == viewerID {
        reader.evictFillsWindowForSibling()
      }
    }

    public static func hydrate(in root: DOM.Element) {
      let hydration = instance ?? ArtifactHydration()
      instance = hydration
      prune()
      // Skip unloaded placeholder shells (e.g. collapsed AttestationView and
      // RecordNodeView spinner frames whose parent has `data-loaded="false"`)
      // and hydrate visible viewers before off-screen ones so the reader on
      // screen scales and fetches its manifest first.
      let viewportHeight = window.innerHeight
      var visible: [DOM.Element] = []
      var offscreen: [DOM.Element] = []
      for viewer in root.querySelectorAll(".artifact-view") {
        guard !stringEquals(viewer.dataset["artifact-hydrated"] ?? "false", "true") else { continue }
        guard !stringEquals(viewer.parentElement?.dataset["loaded"] ?? "", "false") else { continue }
        let manifestURL = viewer.dataset["manifest-url"] ?? ""
        // An empty viewer—a form with nothing chosen yet—has nothing to
        // read: canvases and no manifest to page them by.
        guard !stringIsEmpty(manifestURL) || viewer.querySelector(".artifact-object") == nil else { continue }
        if let rect = viewer.getBoundingClientRect(), rect.height > 0, rect.bottom > 0, rect.top < viewportHeight {
          visible.append(viewer)
        } else {
          offscreen.append(viewer)
        }
      }
      for viewer in visible + offscreen {
        let manifestURL = viewer.dataset["manifest-url"] ?? ""
        let instance = Instance(
          root: viewer,
          manifestURL: manifestURL,
          startFrame: ArtifactPageInput.parseNonNegativeIndex(viewer.dataset["start-canvas"] ?? ""),
          startService: viewer.dataset["start-service"] ?? ""
        )
        // Reveal `.tei-view` only after `Instance.init` has activated and fitted
        // the initial SSR page (`activateInitialParse` + `applyPageScale`), so
        // an unscaled 1:1 frame never paints while `/manifest` is in flight.
        viewer.setAttribute(data("artifact-hydrated"), "true")
        hydration.instances.append(instance)
      }
    }
  }

  /// The manifests a page reads, each read once and shared by every
  /// reader that names it (2026-11-05: a Revise page of forty quote cards
  /// asked for its few manifests ninety times and was refused): an answer
  /// kept by its address, a read under way answering every reader that asks
  /// for it meanwhile. An answer that read nothing this time
  /// (`ArtifactManifest.CanvasSwitch.pending`: no answer, unread, too many
  /// reads) is not kept: the next ask, a reader's retry, reads again.
  /// Every in-flight read has a bounded deadline so a stalled fetch drains
  /// waiting subscribers cleanly, skips detached subscribers, and permits
  /// subsequent retries instead of blocking indefinitely.
  enum ManifestReads {
    private static let maxEntries = 32
    private static let maxBytes = 8 * 1024 * 1024
    private static let timeoutMs: Double = 30_000

    struct Subscriber {
      let isAlive: @Sendable () -> Bool
      let deliver: @Sendable (String?) -> Void
    }

    struct WaitingEntry {
      let id: Int
      let url: String
      var timerID: Int32
      var subscribers: [Subscriber]
    }

    nonisolated(unsafe) static var answers: [(url: String, json: String)] = []
    nonisolated(unsafe) static var totalBytes = 0
    nonisolated(unsafe) static var nextRequestID = 0
    nonisolated(unsafe) static var waiting: [WaitingEntry] = []

    static func forget(_ url: String) {
      if let at = answers.firstIndex(where: { stringEquals($0.url, url) }) {
        totalBytes -= answers[at].json.utf8.count
        answers.remove(at: at)
      }
    }

    static func read(
      _ url: String,
      isAlive: @escaping @Sendable () -> Bool = { true },
      _ callback: @escaping @Sendable (String?) -> Void
    ) {
      if let at = answers.firstIndex(where: { stringEquals($0.url, url) }) {
        let kept = answers.remove(at: at)
        answers.append(kept)
        if isAlive() { callback(kept.json) }
        return
      }
      if let at = waiting.firstIndex(where: { stringEquals($0.url, url) }) {
        waiting[at].subscribers.removeAll { !$0.isAlive() }
        waiting[at].subscribers.append(Subscriber(isAlive: isAlive, deliver: callback))
        return
      }
      nextRequestID += 1
      let requestID = nextRequestID
      let timerID = window.setTimeout(timeoutMs) {
        Self.complete(requestID: requestID, url: url, json: nil)
      }
      waiting.append(
        WaitingEntry(
          id: requestID,
          url: url,
          timerID: timerID,
          subscribers: [Subscriber(isAlive: isAlive, deliver: callback)]
        )
      )
      window.fetch(url) { response in
        Self.complete(
          requestID: requestID, url: url,
          json: ArtifactManifest.responsePayload(ok: response.ok, body: response.jsonString))
      }
    }

    private static func complete(requestID: Int, url: String, json: String?) {
      guard let at = waiting.firstIndex(where: { $0.id == requestID }) else { return }
      let entry = waiting.remove(at: at)
      if entry.timerID >= 0 {
        window.clearTimeout(entry.timerID)
      }
      if let json, ArtifactManifest.shouldCacheResponse(ok: true, body: json) {
        let bytes = json.utf8.count
        if bytes <= maxBytes {
          if let existing = answers.firstIndex(where: { stringEquals($0.url, url) }) {
            totalBytes -= answers[existing].json.utf8.count
            answers.remove(at: existing)
          }
          while !answers.isEmpty && (answers.count >= maxEntries || totalBytes + bytes > maxBytes) {
            totalBytes -= answers.removeFirst().json.utf8.count
          }
          answers.append((url: url, json: json))
          totalBytes += bytes
        }
      }
      for subscriber in entry.subscribers {
        guard subscriber.isAlive() else { continue }
        subscriber.deliver(json)
      }
    }
  }

  /// One viewer, reading one object. An instance, not a namespace: a page
  /// may hold several viewers, and a second one used to take over the
  /// first's state—its canvases appended to the first's list and its pages
  /// turned by the first's arrows.
  ///
  /// It keeps the pages: which is on screen, the pager, the markup and
  /// the canvas that go with it. Each canvas reads its own image
  /// (`FrameView`), made the first time it is shown.
  extension ArtifactHydration {
    /// Temporarily releases fills-window-owned `inert` on `element` (such as a
    /// reparented `.gloss-sheet-view`) for every active fills-window viewer
    /// enclosing `activeContext`, preserving independently imposed `inert`
    /// counts and unrelated fills-window viewers.
    public static func suspendFillsWindowInert(for element: DOM.Element, activeContext: DOM.Element?) {
      Instance.reconcileFillsWindowInert(for: element, activeContext: activeContext)
    }

    /// Restores fills-window-owned `inert` on `element` for any enclosing
    /// fills-window viewers that are still active when the hosted sheet closes.
    public static func restoreFillsWindowInert(for element: DOM.Element) {
      Instance.reconcileFillsWindowInert(for: element, activeContext: nil)
    }

    final class Instance: @unchecked Sendable {
    private var pageNav: DOM.Element?
    private var pageInput: DOM.Element?
    private var pageTotal: DOM.Element?
    private var frameLabelEl: DOM.Element?
    private var prevBtn: DOM.Element?
    private var nextBtn: DOM.Element?

    /// The pages, by the image service each reads (dense for authoritative
    /// manifests and non-windowed markup, sparse `count + [Int: String]` for
    /// windowed markup), with their sizes and labels where a manifest gives
    /// them.
    private var pages = ArtifactPageIndex()
    private var frameWidths: [Int] = []
    /// Each canvas's plain images in place of its service, tried in order,
    /// where it has them (`ArtifactManifest.Page.images`): by the manifest's
    /// place.
    private var plainImages: [[String]] = []
    /// Whether each canvas's service may stand in where none of its plain
    /// images loads (`ArtifactManifest.Page.live`): by the manifest's place.
    private var liveImages: [Bool] = []
    /// Whether each canvas is shown with no image (`ArtifactManifest.Page
    /// .blank`): immutable after manifest load.
    private var blankPages: [Bool] = []
    private var frameHeights: [Int] = []
    private var frameLabels: [String] = []
    /// Cached resolved label vector for dense `pages`; invalidated on manifest
    /// replacement, markup insertion, rendering replacement, and detach.
    private var cachedFrameLabels: [String]?
    private var frameIndex: Int = 0

    private var manifestURL: String = ""
    /// Whether the markup holds only some of its pages (`ArtifactView.windowed`).
    private var windowed = false
    /// Unified navigation state separating unresolved requested targets and
    /// saved canvas positions from provisional parse-only fallback state.
    private var navigation = ArtifactNavigationState()
    private var manifestLoaded = false
    private var manifestPending = false
    /// The markup's panes drawn now: a windowed reader's change as it is
    /// paged, so they are read afresh each time.
    private var parsePanes: [DOM.Element] { root.querySelectorAll(".artifact-markup [data-service-id]") }
    /// The right compare pane's previous Parse pages, matching `parsePanes`.
    private var comparePanes: [DOM.Element] { root.querySelectorAll(".artifact-compare-parse [data-service-id]") }
    private var compareParsePane: DOM.Element? { root.querySelector(".artifact-compare-parse") }
    private var compareToggle: DOM.Element?
    private var compareShown = false
    private var compareAuto = false
    private var compareAutoOpened = false
    private var splitToggle: DOM.Element?
    private var splitOn = false
    var editableCode = false
    private var frameBeforeAutoCompare = false
    private var userDismissedCompareInCode = false
    private var lastCompareAvailable = false
    private var splitResizeHandle: Int32 = -1
    private var splitResizePane: DOM.Element?
    private var splitScrollListeners: [(DOM.Element, Int32)] = []
    private var matchedSplitLeft: (x: Double, y: Double)?
    private var matchedSplitRight: (x: Double, y: Double)?
    private var compareFlipTimer: Int32 = -1
    private var paneTransitionFrame: Int32 = -1
    private var flipTargets: [DOM.Element] = []
    private var flipFadeTarget: DOM.Element?
    private var overlayFlipActive = false
    private var compareZoom: Double?
    private var compareAtFit: Bool?
    private var lastCompareFit = ViewerZoom.actualSize
    private var lastCompareFitPaneSize = (width: 0.0, height: 0.0)
    private var matchedCompareScroll: (x: Double, y: Double)?
    private var detachedParseCenter: ViewerZoom.DetachedPageCenter?
    private var detachedCompareCenter: ViewerZoom.DetachedPageCenter?
    private var compareResizeHandle: Int32 = -1
    private var comparePanStart: (x: Double, y: Double, left: Double, top: Double)?
    private var comparePanMoveListener: Int32 = -1
    private var comparePanUpListener: Int32 = -1
    private var comparePanBlurListener: Int32 = -1
    private var comparePanMoved = false
    private var comparePinchStart: ViewerZoom.TouchPinch?
    private var compareTouchStart: (x: Double, y: Double)?
    private var compareGesture = ViewerZoom.Pinch()
    private var compareSyncQueued = false
    private var compareMatch = ViewerZoom.PendingMatch()
    private var compareLastPaneSize = (width: 0.0, height: 0.0)
    /// The canvas slot, when the viewer has one, and the canvases read so far,
    /// keyed strictly by canvas index so repeated service IDs never alias.
    private var object: DOM.Element?
    private var frameViews: [(index: Int, view: FrameView)] = []
    private var shownFrame: FrameView?
    /// Secondary scan canvas slot inside `.artifact-compare-viewport` for
    /// `Before (Frame+Parse) | After (Frame+Parse)` diff overlay.
    private var compareFrameSlot: DOM.Element?
    private var compareFrameViews: [(index: Int, view: FrameView)] = []
    private var shownCompareFrame: FrameView?
    private var compareOverlayQueued = false
    /// Previous Parse layer's screen place & zoom when entering or leaving Parse-over-Parse overlay.
    private var compareOverlayFrom: (zoom: Double, x: Double, y: Double)?
    /// Previous Parse layer's place relative to its pane before entering Parse-over-Parse overlay.
    private var compareOverlayBefore: (zoom: Double, x: Double, y: Double)?
    /// Previous Parse pane's scroll offset before entering Parse-over-Parse overlay (restored when detached).
    private var compareOverlayScrollStart = (x: 0.0, y: 0.0)
    /// Proposed Parse pane's scroll offset at the moment exit begins (interpolated smoothly back to `overlayScrollStart`).
    private var overlayExitScrollStart = (x: 0.0, y: 0.0)
    /// Single source of truth for crop permissions and committed crop boxes
    /// keyed by image service so repeated occurrences stay synchronized.
    private var cropStore = ArtifactCropStore()
    /// Suppresses emitting `artifact-crop-change` while applying restored crop
    /// state (`restore == true`).
    private var suppressingCropChange = false
    /// The page-images switch, when the viewer has one, and whether the
    /// canvas shows: always without the switch.
    private var frameToggle: DOM.Element?
    private var frameShown = true

    private func storageKey() -> String { "gnorium:artifact-canvas:\(manifestURL)" }
    /// Where the reader was last on this manifest; markup paged without
    /// one opens at its start. Suppresses persistence of provisional fallback
    /// indices (and any `markupFollowsCanvas` fallback index).
    private func saveFrameIndex() {
      guard !stringIsEmpty(manifestURL) else { return }
      guard navigation.authority == .authoritative
        || (manifestLoaded && !manifestPending && !parseFollowsFrame)
      else { return }
      guard !(parseFollowsFrame && manifestFailed) else { return }
      localStorage.setItem(storageKey(), "\(frameIndex)")
      navigation.savedIndex = frameIndex
    }
    private func savedFrameIndex() -> Int {
      guard !stringIsEmpty(manifestURL) else { return 0 }
      return ArtifactPageInput.parseNonNegativeIndex(localStorage.getItem(storageKey()) ?? "") ?? 0
    }

    /// The window and document listeners, observers, and timers, so a reader
    /// whose viewer has left the page can let go of them.
    private var keyDownListener: Int32 = -1
    private var footerResizeHandle: Int32 = -1
    private var observedFooter: DOM.Element?
    private var fullscreenListener: Int32 = -1
    private var paneResizeHandle: Int32 = -1
    private var paneMutationHandle: Int32 = -1
    private var manifestRetryTimer: Int32 = -1
    private var errorEl: DOM.Element?
    private var errorRetryEl: DOM.Element?
    private var errorRetryListener: Int32 = -1
    private var errorAction: (() -> Void)?
    private var frameLoadState = ArtifactFrameLoadState()
    private var showingFrameError = false
    private var wasFullscreen = false
    private var fullscreenTransition = ArtifactFullscreenTransition()
    private var fullscreenSettlementGeneration = 0
    private var markupRegionCache: (codeID: Int32, zones: String, textBytes: [UInt8], index: MarkupRegion.DocumentIndex)?
    private let root: DOM.Element
    var viewerID: Int32 { root.id }
    /// Reused off-screen `<canvas>` and 2D context for ink/space measurement so
    /// repeated overlays never leak detached elements in `loader.js`.
    private var measureCanvas: DOM.Element?
    private var measureContext2D: DOM.CanvasRenderingContext2D?

    private func measurementContext() -> DOM.CanvasRenderingContext2D? {
      if let ctx = measureContext2D { return ctx }
      let canvas = measureCanvas ?? document.createElement("canvas")
      measureCanvas = canvas
      let ctx = canvas.getContext("2d")
      measureContext2D = ctx
      return ctx
    }

    /// Whether the viewer is still on the page. A form that swaps its body
    /// takes the old viewer with it, and nothing tells the reader.
    var isInDocument: Bool { document.body.contains(root) }

    private var figureLoadListeners = FigureListenerBookkeeping()

    private final class LoadListenerBox: @unchecked Sendable {
      var handle: Int32 = -1
    }

    private func pruneFigureLoadListeners() {
      let root = self.root
      let pruned = figureLoadListeners.prune { nodeID in
        let image = DOM.Element(id: nodeID)
        return image.isConnected && root.contains(image)
      }
      for entry in pruned {
        let image = DOM.Element(id: entry.nodeID)
        if image.isConnected {
          image.removeEventListener("load", entry.handle)
        }
      }
    }

    private func watchFigureLoadOnce(_ image: DOM.Element, onLoad: @escaping @Sendable () -> Void) {
      pruneFigureLoadListeners()
      let box = LoadListenerBox()
      let imageID = image.id
      let handle = image.addEventListener("load", { [self, image, box] _ in
        let h = box.handle
        if h >= 0 {
          box.handle = -1
          image.removeEventListener("load", h)
          self.figureLoadListeners.remove(nodeID: imageID, handle: h)
        }
        guard self.isInDocument, image.isConnected, self.root.contains(image) else { return }
        onLoad()
      }, capture: false, passive: true)
      box.handle = handle
      if handle >= 0 {
        figureLoadListeners.add(nodeID: imageID, handle: handle)
      }
    }

    /// Let go of everything outside the viewer. The viewer's own listeners
    /// went with it; the window's, document's, observers', and timers' did not.
    func detach() {
      for entry in figureLoadListeners.removeAll() {
        DOM.Element(id: entry.nodeID).removeEventListener("load", entry.handle)
      }
      if keyDownListener >= 0 {
        window.removeEventListener(.keydown, keyDownListener)
        keyDownListener = -1
      }
      if fullscreenListener >= 0 {
        document.removeEventListener(.fullscreenchange, fullscreenListener)
        fullscreenListener = -1
      }
      if footerResizeHandle >= 0 {
        observedFooter?.unobserveResize(footerResizeHandle)
        footerResizeHandle = -1
      }
      observedFooter = nil
      if selectionListener >= 0 {
        document.removeEventListener("selectionchange", selectionListener)
        selectionListener = -1
      }
      if parseUpListener >= 0 {
        window.removeEventListener(.mouseup, parseUpListener)
        parseUpListener = -1
      }
      if parseBlurListener >= 0 {
        window.removeEventListener("blur", parseBlurListener)
        parseBlurListener = -1
      }
      cancelPaneGestures()
      cancelDrag(redraw: false)
      let root = self.root
      nearObserver.cancel { handle in
        root.unobserveIntersection(handle)
      }
      if paneResizeHandle >= 0 {
        parsePane?.unobserveResize(paneResizeHandle)
        paneResizeHandle = -1
      }
      if compareResizeHandle >= 0 {
        compareParsePane?.unobserveResize(compareResizeHandle)
        compareResizeHandle = -1
      }
      unbindSplitSync()
      cancelHardFlip()
      if paneMutationHandle >= 0 {
        parsePane?.unobserveMutations(paneMutationHandle)
        paneMutationHandle = -1
      }
      if let watch = leafWatch {
        watch.leaf.unobserveResize(watch.handle)
        leafWatch = nil
      }
      if let watch = compareLeafWatch {
        watch.leaf.unobserveResize(watch.handle)
        compareLeafWatch = nil
      }
      if manifestRetryTimer >= 0 {
        window.clearTimeout(manifestRetryTimer)
        manifestRetryTimer = -1
      }
      manifestGeneration &+= 1
      frameLoadState = ArtifactFrameLoadState()
      detachedParseCenter = nil
      detachedCompareCenter = nil
      findHighlightState.clear()
      clearObjectError(restoreFocus: false)
      Self.fullscreenCoordinator.invalidateRequest(for: root.id)
      fullscreenTransition.invalidateRequest()
      if fillsWindow || leavesWindow { clearFillsWindow(restoreFocus: false, refit: false) }
      Self.fullscreenCoordinator.releaseFallback(for: root.id)
      releaseFillsWindowBackgroundInert()
      xmlHandoff(false)
      navigation.pendingRequest = nil
      invalidateFrameLabels()
      _ = fullscreenTransition.takeRegions()
      markupRegionCache = nil
      measureContext2D = nil
      measureCanvas?.forgetIfDetached()
      measureCanvas = nil
      for (_, canvas) in frameViews { canvas.detach() }
      frameViews = []
      shownFrame = nil
      for (_, canvas) in compareFrameViews { canvas.detach() }
      compareFrameViews = []
      shownCompareFrame = nil
    }

    init(
      root: DOM.Element,
      manifestURL: String,
      startFrame: Int? = nil,
      startService: String = ""
    ) {
      self.root = root
      // As drawn: text alone shows no image pane (user, 2026-11-03).
      if stringEquals(root.dataset["canvas-shown"] ?? "", "false") { frameShown = false }
      self.manifestURL = manifestURL
      self.navigation = ArtifactNavigationState(
        startService: startService,
        startOccurrence: nil,
        startCanvas: startFrame,
        savedIndex: savedFrameIndex())
      windowed = stringEquals(root.dataset["windowed"] ?? "false", "true")
      editableCode = stringEquals(root.dataset["editable-code"] ?? "false", "true")
      object = root.querySelector(".artifact-object")
      compareFrameSlot = root.querySelector(".artifact-compare-frame")
      compareFrameSlot?.setAttribute("aria-hidden", "true")
      compareFrameSlot?.setAttribute("inert", "")
      pageNav = root.querySelector(".artifact-page-nav")
      pageInput = root.querySelector(".artifact-page-nav .page-box")
      pageTotal = root.querySelector(".artifact-page-nav .pagination-total")
      frameLabelEl = root.querySelector(".artifact-canvas-label")
      prevBtn = root.querySelector(".artifact-page-nav .pagination-prev")
      nextBtn = root.querySelector(".artifact-page-nav .pagination-next")

      setupControls()
      setupHeaderSwitch()
      setupReflowSwitch()
      setupSyncSwitch()
      setupCompareSwitch()
      setupSplitSwitch()
      setupZoom()
      setupCompareZoom()
      setupFrameSwitch()
      setupOverlay()
      // Activate the SSR starting `.tei-page` synchronously before `setupLayers()`
      // calls `applyZoom`, so the initial page scales and centers at 0ms without
      // waiting on the async `/testaments/manifest` round-trip.
      activateInitialParse()
      syncPendingPageTurns(displayIndex: navigation.displayIndex(currentFrameIndex: frameIndex))
      setupLayers()
      lastCompareAvailable = compareAvailable
      if rawVisible || headerVisible { updateAutoCompare() }
      setupCorrespondence()
      setupRegions()
      // A host that marks a quote's words itself (a Source box's sentence,
      // gnorium-web `QuoteSentenceSelection`) says so: the scan shows them.
      _ = root.addEventListener("artifact-quote-change") { [self] _ in self.showQuote() }
      // Find-in-page matches projected onto the scan (`ArtifactFindHydration`):
      // `<pageNodeID>|<group1>,<group2>|<currentGroup>` where each group is
      // space-separated `line:word` places; empty detail clears scan find highlights.
      _ = root.addEventListener("artifact-find-highlights") { [self] (event: Event) in
        self.applyFindHighlights(event.detail)
      }
      // Live preview swaps replace `[data-layer='rendering']` in place: drop
      // cached word handles so correspondence and highlights bind to the fresh DOM.
      _ = root.addEventListener("artifact-rendering-replaced") { [self] _ in
        self.invalidateFrameLabels()
        self.clearCorrespondence()
        self.wordLinks = nil
        self.compareWordLinks = nil
        self.markupRegionCache = nil
        self.pruneFigureLoadListeners()
        self.overlayTarget = OverlayTarget()
        self.invalidateStructure()
        self.findHighlightState.invalidateIfLayerChanged(
          activeLayerName: self.activeRenderingLayerName,
          activeLayerNodeID: self.activeRenderingLayerElement()?.id ?? -1)
        self.showQuote()
        self.showFind()
        if self.overlayOn && !self.overlayApplies {
          self.pressOverlay(false)
          self.setOverlay(false)
        } else if self.overlayOn || self.overlayLeaving {
          self.setOverlayRegistered(
            self.framesShown && (!self.compareActive || self.frameDiffOverlayActive) && self.pageHasParse
              && self.overlayZone() != nil)
          self.drawStructure()
          self.scheduleZoom()
        } else if !self.codeShown {
          self.scheduleZoom()
        }
        self.reflectSyncApplies()
      }
      // A host turns the reader to a page by its image service (a find
      // bar's match): routed through `requestNavigation` so events arriving
      // before manifest readiness are queued and resolved once ready.
      _ = root.addEventListener("artifact-show-service") { [self] (event: Event) in
        guard let target = ArtifactNavigationTarget.parse(
          event.detail, requestedAtGeneration: self.manifestGeneration)
        else { return }
        self.requestNavigation(target, source: .programmatic, mismatch: .ignore)
      }
      // A crop box (a call's, on an attached canvas): `artifact-crop-mode`
      // carries JSON `{"services":[...],"crops":{...},"restore":bool}`.
      // `artifact-crop-clear` takes the box off one service (empty: all).
      // Each box drawn, moved or cleared is told as `artifact-crop-change`,
      // "<service> x y w h" in the 0–1000 space, or "<service>" cleared.
      _ = root.addEventListener("artifact-crop-mode") { [self] (event: Event) in
        guard let payload = ArtifactCropMode.parse(event.detail) else { return }
        let clearedDisallowed = self.cropStore.applyMode(payload)
        let previousSuppress = self.suppressingCropChange
        self.suppressingCropChange = true
        for (_, canvas) in self.frameViews {
          let allowed = self.cropStore.isAllowed(canvas.serviceID)
          canvas.setCropping(allowed)
          if allowed, let box = self.cropStore.crop(for: canvas.serviceID) {
            canvas.setCrop(x: box.x, y: box.y, width: box.w, height: box.h)
          } else {
            canvas.clearCrop(notify: false)
          }
        }
        self.suppressingCropChange = previousSuppress
        if !payload.restore {
          for service in clearedDisallowed {
            self.root.dispatchEvent(
              CustomEvent(type: "artifact-crop-change", detail: ArtifactCropStore.eventDetail(service: service, box: nil)))
          }
        }
      }
      _ = root.addEventListener("artifact-crop-clear") { [self] (event: Event) in
        let cleared = self.cropStore.clear(service: event.detail)
        for (_, canvas) in self.frameViews
        where stringIsEmpty(event.detail) || stringEquals(canvas.serviceID, event.detail) {
          canvas.clearCrop(notify: false)
        }
        for service in cleared {
          self.root.dispatchEvent(
            CustomEvent(type: "artifact-crop-change", detail: ArtifactCropStore.eventDetail(service: service, box: nil)))
        }
      }
      // Or by its place in the sequence (0-based), as a roster of the
      // canvases names it: `artifact-show-canvas`.
      _ = root.addEventListener("artifact-show-canvas") { [self] (event: Event) in
        if let index = ArtifactPageInput.parseNonNegativeIndex(event.detail) {
          let target = ArtifactNavigationTarget(
            serviceID: "", canvasIndex: index, requestedAtGeneration: self.manifestGeneration)
          self.requestNavigation(target, source: .programmatic, mismatch: .ignore)
        }
      }
      // Or by a markup page, "<index> <service>", as an evidence roster
      // names it: by its image where the pages hold it, else by its place
      // among the markup's pages, which a windowed reader may not have
      // drawn yet.
      _ = root.addEventListener("artifact-show-markup") { [self] (event: Event) in
        let parts = stringSplit(event.detail, separator: " ")
        let service = parts.count > 1 ? parts[1] : ""
        let indexOpt = parts.first.flatMap { ArtifactPageInput.parseNonNegativeIndex($0) }
        guard !stringIsEmpty(service) || indexOpt != nil else { return }
        let target = ArtifactNavigationTarget(
          serviceID: service, canvasIndex: indexOpt, requestedAtGeneration: self.manifestGeneration)
        self.requestNavigation(target, source: .programmatic, mismatch: .fallbackInBoundsIndex)
      }
      // A windowed reader's host has drawn a pane: show it if it is the
      // page on screen, its layers as the switches stand.
      _ = root.addEventListener("artifact-markup-added") { [self] _ in
        self.invalidateFrameLabels()
        self.wordLinks = nil
        self.compareWordLinks = nil
        self.markupRegionCache = nil
        self.overlayTarget = OverlayTarget()
        self.compareOverlayTarget = OverlayTarget()
        self.invalidateStructure()
        self.invalidateCompareStructure()
        self.pruneFigureLoadListeners()
        for pane in self.parsePanes {
          if let index = ArtifactPageInput.parseNonNegativeIndex(pane.dataset["page-index"] ?? ""),
            self.manifestFailed, index >= 0, index < self.pages.count,
            stringIsEmpty(self.pages.service(at: index))
          {
            self.pages.setService(self.drawnServiceID(of: pane), at: index)
          }
        }
        if case .some = root.querySelector(".artifact-markup [data-layer='translated-rendering']") {
          self.translatable = true
        }
        self.showCompareParse(for: self.frameIndex)
        self.showLayers()
        self.showParse(for: self.frameIndex)
        self.reflectCompareShown()
        self.showQuote()
        self.showFind()
        if self.frameDiffOverlayActive {
          self.showCompareFrame(self.frameIndex)
          self.applyCompareOverlay()
        } else if self.syncs, let region = self.shownFrame?.region {
          self.applyMatchText(frameRegion: region)
        }
      }
      _ = root.addEventListener("artifact-zones-loaded") { [self] _ in
        self.invalidateFrameLabels()
        self.wordLinks = nil
        self.compareWordLinks = nil
        self.markupRegionCache = nil
        self.overlayTarget = OverlayTarget()
        self.compareOverlayTarget = OverlayTarget()
        self.invalidateStructure()
        self.invalidateCompareStructure()
        self.showQuote()
        self.showFind()
        if self.overlayOn || self.overlayLeaving {
          self.setOverlayRegistered(
            self.framesShown && (!self.compareActive || self.frameDiffOverlayActive) && self.pageHasParse
              && self.overlayZone() != nil)
          self.drawStructure()
          self.scheduleZoom()
          if self.frameDiffOverlayActive { self.scheduleCompareOverlay() }
        }
      }
      if stringIsEmpty(manifestURL) {
        pageParse()
      } else if parseFollowsFrame {
        // A quote's reader (its page follows the image: a stored quote's, a
        // Quote card's) reads its manifest once it comes near the screen:
        // a page of forty quotes reads none it does not show.
        let url = manifestURL
        whenNear { [self] in self.loadManifest(url: url) }
      } else {
        loadManifest(url: manifestURL)
      }
    }

    /// The observer waiting for the viewer to come near the screen (`whenNear`).
    private var nearObserver = ArtifactNearObserver()

    /// `action` once the viewer is on screen or within a screen of it (an
    /// `IntersectionObserver` whose margin is the screen's height), at once
    /// where it already is or if observer registration fails (`< 0`); a viewer
    /// with no box (in a closed accordion) waits till it has one.
    private func whenNear(_ action: @escaping @Sendable () -> Void) {
      let root = self.root
      let height = window.innerHeight
      let alreadyNear: Bool
      if let rect = root.getBoundingClientRect(), rect.height > 0, rect.bottom > -height, rect.top < 2 * height {
        alreadyNear = true
      } else {
        alreadyNear = false
      }
      let runNow = nearObserver.register(
        isAlreadyNear: alreadyNear,
        unobserve: { handle in
          root.unobserveIntersection(handle)
        },
        observe: {
          let margin = stringJoin([intToString(Int(height)), "px 0px"], separator: "")
          return root.observeIntersection(rootMargin: margin) { [self] near in
            if self.nearObserver.consumeIntersection(
              near: near,
              unobserve: { handle in
                root.unobserveIntersection(handle)
              })
            {
              action()
            }
          }
        })
      if runNow {
        action()
      }
    }

    /// The code switch changes the markup, not the image viewport.  Keep
    /// that state in the hydrated view instead of relying on `:has()`: that
    /// selector is not consistently reevaluated when `aria-pressed` changes
    /// in every browser context that hosts the reader.
    ///
    /// Markup with a translation follows its page's language switch too,
    /// which is not the viewer's: the page sets `data-translated` on
    /// an ancestor and tells each viewer with a `markup-translated` event.
    /// A viewer fetched in after the switch was pressed reads the attribute
    /// as it stands.
    private func setupLayers() {
      let raw = root.querySelector(".artifact-xml-toggle")
      if case .some = root.querySelector(".artifact-markup [data-layer='translated-rendering']") {
        translatable = true
      }
      rawVisible = stringEquals(raw?.getAttribute("data-pressed") ?? "false", "true")
      translationVisible = stringEquals(
        root.closest("[data-translated]")?.getAttribute(data("translated")) ?? "false", "true")
      showLayers()
      _ = raw?.addEventListener("toggle-button-update") { [self] (event: Event) in
        let wasFrameDiffOverlay = self.frameDiffOverlayActive
        self.rawVisible = stringEquals(event.detail, "true")
        if self.rawVisible {
          self.userDismissedCompareInCode = false
          self.overlayAside(wasFrameDiffOverlay: wasFrameDiffOverlay)
          self.showLayers()
          self.showQuote()
          self.showFind()
          // The XML and the header share the column (user, 2026-10-21): the
          // XML on turns the header off, by its own switch's press, so every
          // listener hears it.
          if self.headerVisible {
            self.root.querySelector(".artifact-header-toggle button")?.click()
          }
          self.reflectCompareShown()
          self.updateAutoCompare()
        } else {
          // Resolve any temporary auto-opened comparison (and restore Frame if
          // auto-compare hid it) before restoring the rendering layer and
          // re-entering the saved overlay.
          self.reflectCompareShown()
          self.updateAutoCompare()
          self.showLayers()
          self.overlayAside()
          if self.syncs, let region = self.shownFrame?.region {
            self.matchText(to: region)
          }
          self.showQuote()
          self.showFind()
          if self.compareActive && !self.codeShown {
            self.showCompareLayers()
          }
        }
      }
      _ = root.addEventListener("markup-translated") { [self] (event: Event) in
        self.translationVisible = stringEquals(event.detail, "true")
        self.clearCorrespondence()
        self.wordLinks = nil
        self.compareWordLinks = nil
        self.overlayTarget = OverlayTarget()
        self.compareOverlayTarget = OverlayTarget()
        self.invalidateStructure()
        self.invalidateCompareStructure()
        self.showLayers()
        self.reflectSplitDiff()
      }
      // Expand/collapse the narrow-container mode toggles vertically in document flow,
      // and reset automatically when the reader widens past the container breakpoint.
      if let trigger = root.querySelector(".artifact-footer-overflow-btn"),
        let footer = root.querySelector(".artifact-footer")
      {
        let chevron = AnimatedUpDownChevronInstance(element: trigger)
        _ = trigger.addEventListener(.click) { _ in
          let isOpen = stringEquals(footer.getAttribute(data("footer-menu-open")) ?? "false", "true")
          let next = !isOpen
          footer.setAttribute(data("footer-menu-open"), next ? "true" : "false")
          trigger.setAttribute(.ariaExpanded, next)
          chevron?.morph(toExpanded: !next)
        }
        observedFooter = footer
        footerResizeHandle = footer.observeResize { width, _ in
          guard width >= 624.0 else { return }
          let menuOpen = stringEquals(footer.getAttribute(data("footer-menu-open")) ?? "false", "true")
          let expanded = stringEquals(trigger.getAttribute("aria-expanded") ?? "false", "true")
          guard menuOpen || expanded else { return }
          footer.setAttribute(data("footer-menu-open"), "false")
          trigger.setAttribute(.ariaExpanded, false)
          chevron?.morph(toExpanded: true)
        }
      }
      // A viewer with an English switch of its own is switched by it alone
      // (user, 2026-10-18): off at first, whatever the page around it says,
      // and told to the host as the page's switch tells it.
      if let english = root.querySelector(".artifact-english-toggle") {
        translationVisible = stringEquals(english.getAttribute("data-pressed") ?? "false", "true")
        root.setAttribute(data("translated"), translationVisible ? "true" : "false")
        showLayers()
        _ = english.addEventListener("toggle-button-update") { [self] (event: Event) in
          let state = stringEquals(event.detail, "true") ? "true" : "false"
          self.root.setAttribute(data("translated"), state)
          self.root.dispatchEvent(CustomEvent(type: "markup-translated", detail: state))
        }
      }
    }

    /// The Header switch (user, 2026-10-21): the document's header, as
    /// code, alone in the markup's column while it is on (`data-header`);
    /// off at first. It and the XML switch are exclusive, radio toggles
    /// sharing the column: the header on turns the XML off.
    private func setupHeaderSwitch() {
      guard let toggle = root.querySelector(".artifact-header-toggle") else { return }
      setHeader(stringEquals(toggle.getAttribute("data-pressed") ?? "false", "true"))
      _ = toggle.addEventListener("toggle-button-update") { [self] (event: Event) in
        self.setHeader(stringEquals(event.detail, "true"))
      }
    }

    /// Whether the header holds the markup's column (`data-header`).
    private var headerVisible = false

    private func setHeader(_ on: Bool) {
      guard let toggle = root.querySelector(".artifact-header-toggle") else { return }
      let wasFrameDiffOverlay = frameDiffOverlayActive
      headerVisible = on
      if on { userDismissedCompareInCode = false }
      root.setAttribute(data("header"), on ? "true" : "false")
      toggle.setAttribute("data-pressed", on ? "true" : "false")
      toggle.querySelector("button")?.setAttribute("aria-pressed", on ? "true" : "false")
      showFind()
      // The XML off by its own switch's press, so every listener (a host's
      // diff zone) hears it.
      if on, rawVisible {
        root.querySelector(".artifact-xml-toggle button")?.click()
      }
      if on {
        // The header is no page to lay on the scan (user, 2026-10-26).
        overlayAside(wasFrameDiffOverlay: wasFrameDiffOverlay)
        // The markup's pane put away takes the overlay and the sync with it,
        // as the XML does.
        reflectSyncApplies()
        reflectCompareShown()
        updateAutoCompare()
      } else {
        // Resolve any temporary auto-opened comparison (and restore Frame if
        // auto-compare hid it) before re-entering the saved overlay.
        reflectCompareShown()
        updateAutoCompare()
        overlayAside()
        reflectSyncApplies()
      }
      if compareActive && !codeShown { showCompareLayers() }
      reflectSplitDiff()
      // With no markup its column comes and goes beside the images: the
      // image on screen fitted to the room it has now.
      if case .none = parsePane { shownFrame?.refit() }
    }

    private struct PutAwayOverlaySnapshot {
      let page: String
      let beforeOverlay: (scale: Double?, atFit: Bool)?
      let scrollStart: (x: Double, y: Double)
      let compareScrollStart: (x: Double, y: Double)
      let editionBefore: (zoom: Double, x: Double, y: Double)?
      let compareOverlayBefore: (zoom: Double, x: Double, y: Double)?
    }

    /// Whether a pane that is not the rendering put the overlay away
    /// (`overlayAside`): every such pane put away, the overlay comes back.
    private var overlayPutAway = false
    /// Whether `frameDiffOverlayActive` was active when `overlayAside()` put
    /// the overlay away, so leaving XML/Header/Reflow restores both panes.
    private var frameBeforeOverlayPutAway = false
    /// Preserved pre-overlay rendering zoom/scroll snapshot across temporary
    /// XML/Header transitions so scroll and zoom restoration survives exit.
    private var putAwayOverlaySnapshot: PutAwayOverlaySnapshot?

    private func overlayAside(wasFrameDiffOverlay: Bool = false) {
      let aside = codeShown || reflowOn
      if aside, overlayOn {
        overlayPutAway = true
        frameBeforeOverlayPutAway = wasFrameDiffOverlay || frameDiffOverlayActive
        if codeShown {
          putAwayOverlaySnapshot = PutAwayOverlaySnapshot(
            page: stringIsEmpty(overlayPage) ? activePageKey : overlayPage,
            beforeOverlay: beforeOverlay ?? leavingBefore,
            scrollStart: overlayScrollStart,
            compareScrollStart: compareOverlayScrollStart,
            editionBefore: editionBefore,
            compareOverlayBefore: compareOverlayBefore)
        } else {
          putAwayOverlaySnapshot = nil
        }
        if !frameBeforeOverlayPutAway {
          root.setAttribute(data("overlay-put-away"), "true")
          if rawVisible { xmlHandoff(true) }
        }
        pressOverlay(false)
        setOverlay(false, exitingFrameDiffOverlay: frameBeforeOverlayPutAway)
      } else if !aside, overlayPutAway {
        overlayPutAway = false
        let restoreFrame = frameBeforeOverlayPutAway
        frameBeforeOverlayPutAway = false
        let snapshot = putAwayOverlaySnapshot
        putAwayOverlaySnapshot = nil
        let current = activePageKey
        let matchingSnapshot: PutAwayOverlaySnapshot? =
          if let snapshot, !stringIsEmpty(snapshot.page), stringEquals(snapshot.page, current) {
            snapshot
          } else {
            nil
          }
        reflectSyncApplies()
        var restoredOverlay = false
        if restoreFrame, !overlayOn, pageHasFrame, frameToggle != nil, frameConfirmed {
          root.removeAttribute(data("overlay-put-away"))
          if compareActive, (pageHasParse || compareHasParse) {
            enterFrameDiffOverlay(fromParseOverlay: false, animate: false, preservedSnapshot: matchingSnapshot)
            restoredOverlay = true
          } else if pageHasParse {
            frameShown = true
            reflectFrameShown()
            if frameIndex < pages.count { showFrame(frameIndex) }
            pressOverlay(true)
            setOverlay(true, preservedSnapshot: matchingSnapshot)
            restoredOverlay = true
          }
        } else if !overlayOn, overlayApplies, (framesShown || compareActive) {
          pressOverlay(true)
          setOverlay(true, preservedSnapshot: matchingSnapshot)
          restoredOverlay = true
        } else {
          root.removeAttribute(data("overlay-put-away"))
        }
        if !restoredOverlay, let matchingSnapshot {
          overlayPage = ""
          if let before = matchingSnapshot.beforeOverlay {
            setRenderingScale(before.scale, atFit: before.atFit)
          }
          applyZoom(about: nil)
          if let pane = parsePane {
            pane.scrollLeft = matchingSnapshot.scrollStart.x
            pane.scrollTop = matchingSnapshot.scrollStart.y
            matchedScroll = (pane.scrollLeft, pane.scrollTop)
          }
          if compareActive && !compareSyncs, let comparePane = compareParsePane {
            comparePane.scrollLeft = matchingSnapshot.compareScrollStart.x
            comparePane.scrollTop = matchingSnapshot.compareScrollStart.y
            matchedCompareScroll = (comparePane.scrollLeft, comparePane.scrollTop)
          }
        }
      }
    }

    /// The XML fading in as the edition leaves the scan (`overlayAside`):
    /// the page's code and its diff, as the column will show them, copied
    /// into a box of their own beside the edition's (`artifact-xml-handoff`,
    /// laid out where they will rest), gone once it has landed and the
    /// column shows the page's own.
    /// Strips duplicate IDs, form-control `name`s, `contenteditable`, and
    /// interactivity from a deep-cloned XML handoff node so a temporary visual
    /// fade-in box can never submit duplicate form fields or trap focus.
    private func sanitizeHandoffClone(_ clone: DOM.Element) {
      clone.removeAttribute("id")
      clone.removeAttribute("name")
      clone.removeAttribute("contenteditable")
      for el in clone.querySelectorAll("[id]") {
        el.removeAttribute("id")
      }
      for el in clone.querySelectorAll("[name]") {
        el.removeAttribute("name")
      }
      for el in clone.querySelectorAll("[contenteditable]") {
        el.removeAttribute("contenteditable")
      }
      for el in clone.querySelectorAll("input, textarea, select, button, fieldset") {
        el.setAttribute("disabled", "")
        el.setAttribute("tabindex", "-1")
      }
    }

    private func xmlHandoff(_ on: Bool) {
      for old in root.querySelectorAll(".artifact-xml-handoff") {
        old.remove()
        old.forgetIfDetached()
      }
      guard on, let viewport = root.querySelector(".artifact-markup-viewport"),
        let page = root.querySelector(".artifact-markup .tei-page[data-active='true']"),
        let code = page.querySelector(
          stringJoin(["[data-layer='", translatable && translationVisible ? "translated-markup" : "markup", "']"], separator: ""))
      else { return }
      let box = document.createElement("div")
      box.setAttribute("class", "artifact-xml-handoff")
      box.setAttribute("aria-hidden", "true")
      box.setAttribute("inert", "")
      let copy = code.cloneNode(deep: true)
      sanitizeHandoffClone(copy)
      copy.style.display(.block)
      box.appendChild(copy)
      // Into the column where the code stands.
      viewport.appendChild(box)
    }

    // MARK: - Regions

    /// The region the page's markup names where the caret or the selection
    /// is in its code (an editor's, or a read-only Raw's) and where the
    /// pointer rests (a read-only Raw's), drawn on the canvas on screen: the
    /// pointer's over the caret's. A canvas put away draws nothing and is
    /// not opened for it.
    ///
    /// A bbox under the caret in an editor is edited on the canvas too: its
    /// box's corners resize it and its body moves it (`FrameView`'s crop
    /// box), and with the caret in its value the arrows nudge it by 1 (with
    /// Shift, 10) and with Alt resize it; each change is written into the
    /// bbox, one edit a drag or a key, as typing would be.
    private var caretRegion: MarkupRegion?
    private var hoverRegion: MarkupRegion?
    /// The editor whose caret names `caretRegion`, when one does, and where
    /// its caret stands (a byte of its text).
    private var caretEditor: DOM.Element?
    private var caretOffset = 0
    /// A drag under way on the canvas, written into the bbox as it goes
    /// (outside the editor's history): the text node, where the value
    /// starts and how long it is now (UTF-16), and the value it began as.
    private var dragNode: DOM.Text?
    private var dragStart = 0
    private var dragLength = 0
    private var dragOriginal = ""
    /// The region whose value the drag writes (a bbox's or a zone's corners).
    private var dragRegion: MarkupRegion?
    private var selectionListener: Int32 = -1

    /// The code of the page on screen, under Raw: its editor, or its
    /// read-only blocks (the page's and its translation's).
    private static let rawCode = ".artifact-markup .tei-page[data-active='true'] .tei-page-raw .code-code"

    private func setupRegions() {
      // Once a frame at most (user, 2026-10-15): typing fires an input and
      // a selection change a key, and each read the whole page's code.
      selectionListener = document.addEventListener("selectionchange") { [self] _ in self.followCaretSoon() }
      // Typing moves the caret, and changes what it is on even where it
      // stays.
      _ = root.addEventListener(.input) { [self] _ in
        self.markupRegionCache = nil
        self.followCaretSoon()
      }
      _ = root.addEventListener(.mousemove) { [self] e in self.followPointer(x: e.clientX, y: e.clientY) }
      _ = root.addEventListener(.mouseleave) { [self] _ in
        self.setRegion(hover: nil)
        self.markRegionLine(nil)
      }
      // Before the editor's own keys, which keep the arrows to themselves.
      _ = root.addEventListener(
        .keydown,
        { [self] e in
          guard !e.metaKey && !e.ctrlKey else { return }
          if self.nudge(key: e.key, shift: e.shiftKey, alt: e.altKey, target: e.target) {
            e.preventDefault()
            e.stopPropagation()
          }
        }, capture: true)
    }

    private var caretFollowing = false

    private func followCaretSoon() {
      guard !caretFollowing else { return }
      caretFollowing = true
      _ = window.requestAnimationFrame { [self] in
        self.caretFollowing = false
        self.followCaret()
      }
    }

    /// Whether a region named in `code` can be drawn: the scan shown.
    /// Otherwise the code is not read for one—a whole page's text at every
    /// key and every move of the pointer (user, 2026-10-15).
    private func drawsRegions(of code: DOM.Element) -> Bool {
      framesShown
    }

    private func followCaret() {
      // A drag writes the value as it goes; the drag is what it says.
      if case .some = dragNode { return }
      guard let selection = window.getSelection(), let node = selection.focusNode else {
        setRegion(caret: nil, editor: nil)
        return
      }
      for code in root.querySelectorAll(Self.rawCode) where code.contains(node) {
        guard drawsRegions(of: code) else {
          setRegion(caret: nil, editor: code.hasAttribute("data-code-editing") ? code : nil)
          return
        }
        let caret = offset(in: code, node: node, offset: selection.focusOffset)
        caretOffset = caret
        setRegion(
          caret: region(in: code, caret: caret), editor: code.hasAttribute("data-code-editing") ? code : nil)
        return
      }
      setRegion(caret: nil, editor: nil)
    }

    private func followPointer(x: Double, y: Double) {
      guard rawVisible else {
        if regionLine != nil {
          setRegion(hover: nil)
          markRegionLine(nil)
        }
        return
      }
      guard let position = document.caretPositionFromPoint(x, y), let node = position.offsetNode else {
        setRegion(hover: nil)
        markRegionLine(nil)
        return
      }
      for code in root.querySelectorAll(Self.rawCode) where !code.hasAttribute("data-code-editing") && code.contains(node) {
        guard drawsRegions(of: code) else { break }
        // The line under the pointer, wherever on it (its white space before
        // and after its text too): the box its text names, where the
        // pointer's own place names none (user, 2026-10-27).
        let element = (node as? DOM.Element) ?? node.parentElement
        let line = document.elementFromPoint(x, y)?.closest(".code-line") ?? element?.closest(".code-line")
        var found = region(in: code, caret: offset(in: code, node: node, offset: position.offset))
        if case .none = found, let line, code.contains(line) {
          let start = offset(in: code, node: line, offset: 0)
          let leading = Array(line.textContent.utf8).prefix { $0 == 32 || $0 == 9 }.count
          found = region(in: code, caret: start + leading + 1)
        }
        setRegion(hover: found)
        // The line that names it lit as its box is on the image.
        if case .some = found { markRegionLine(line) } else { markRegionLine(nil) }
        return
      }
      setRegion(hover: nil)
      markRegionLine(nil)
    }

    /// The code line whose box the image shows on hover (`followPointer`):
    /// its ground a selected line's, one line at a time.
    private var regionLine: DOM.Element?

    private func markRegionLine(_ line: DOM.Element?) {
      if let old = regionLine, line.map({ $0.id != old.id }) ?? true { old.removeAttribute(data("region-hover")) }
      line?.setAttribute(data("region-hover"), "true")
      regionLine = line
    }

    /// A point of the code as a byte of its text: the text before it
    /// counted.
    private func offset(in code: DOM.Element, node: DOM.Node, offset: Int) -> Int {
      let before = document.createRange()
      before.setStart(code, 0)
      before.setEnd(node, offset)
      return before.toString().utf8.count
    }

    /// Returns a per-revision cached `MarkupRegion.DocumentIndex` for `code`,
    /// building its UTF-8 byte-keyed zone map once per revision.
    private func cachedRegionIndex(for code: DOM.Element, zones: String) -> MarkupRegion.DocumentIndex {
      let bytes = Array(code.textContent.utf8)
      if let cached = markupRegionCache, cached.codeID == code.id,
        stringEquals(cached.zones, zones), MarkupRegion.bytesEqual(cached.textBytes, bytes)
      {
        return cached.index
      }
      let built = MarkupRegion.DocumentIndex(bytes, zones: zones)
      markupRegionCache = (code.id, zones, bytes, built)
      return built
    }

    /// What the code names at a byte of its text, read against the page's
    /// zones using the per-revision UTF-8 byte-keyed index.
    private func region(in code: DOM.Element, caret: Int) -> MarkupRegion? {
      let zones = code.closest(".tei-page")?.getAttribute(data("zones")) ?? ""
      return cachedRegionIndex(for: code, zones: zones).region(at: caret)
    }

    private func setRegion(caret region: MarkupRegion?, editor: DOM.Element?) {
      let sameEditor: Bool
      if case .some(let a) = caretEditor, case .some(let b) = editor {
        sameEditor = a.id == b.id
      } else if case .none = caretEditor, case .none = editor {
        sameEditor = true
      } else {
        sameEditor = false
      }
      caretEditor = editor
      guard !sameEditor || !Self.same(caretRegion, region) else {
        caretRegion = region
        return
      }
      caretRegion = region
      drawRegion()
    }

    private func setRegion(hover region: MarkupRegion?) {
      guard !Self.same(hoverRegion, region) else { return }
      hoverRegion = region
      drawRegion()
    }

    private static func same(_ a: MarkupRegion?, _ b: MarkupRegion?) -> Bool {
      if case .some(let a) = a, case .some(let b) = b { return a.isSame(as: b) }
      if case .none = a, case .none = b { return true }
      return false
    }

    private func drawRegion() {
      guard let canvas = shownFrame else { return }
      if case .some(let region) = hoverRegion {
        canvas.showRegion(x: region.x, y: region.y, width: region.width, height: region.height)
      } else if case .some(let region) = caretRegion {
        if case .some = caretEditor, region.editable {
          canvas.editRegion(
            x: region.x, y: region.y, width: region.width, height: region.height, vertices: region.points)
        } else {
          canvas.showRegion(x: region.x, y: region.y, width: region.width, height: region.height)
        }
      } else {
        canvas.clearRegion()
      }
    }

    /// The bbox under the editor's caret, as its text now stands: the text
    /// node holding its value, and the value's place there (UTF-16).
    private func editedValue(
      in codeOverride: DOM.Element? = nil, caret caretOverride: Int? = nil
    ) -> (node: DOM.Text, start: Int, length: Int, region: MarkupRegion, value: String)? {
      guard let code = codeOverride ?? caretEditor else { return nil }
      let offsetToUse = caretOverride ?? caretOffset
      let index = cachedRegionIndex(for: code, zones: "")
      let text = index.text
      guard case .some(let region) = index.region(at: offsetToUse), region.editable else {
        return nil
      }
      // Bytes to UTF-16 code units: a byte that starts a character is one,
      // two for one of four bytes.
      func units(_ upTo: Int) -> Int {
        var count = 0
        var index = 0
        while index < upTo {
          let byte = text[index]
          if byte & 0xC0 != 0x80 { count += byte >= 0xF0 ? 2 : 1 }
          index += 1
        }
        return count
      }
      let start = units(region.valueStart)
      let end = units(region.valueEnd)
      var before = 0
      let walker = document.createTreeWalker(code, DOM.NodeFilter.SHOW_TEXT)
      while let next = walker.nextNode() {
        guard let node = next as? DOM.Text else { continue }
        var length = 0
        for byte in node.data.utf8 where byte & 0xC0 != 0x80 { length += byte >= 0xF0 ? 2 : 1 }
        if start >= before && end <= before + length {
          return (
            node, start - before, end - start, region,
            String(decoding: text[region.valueStart..<region.valueEnd], as: UTF8.self)
          )
        }
        before += length
      }
      return nil
    }

    /// A value written over the bbox under the caret as one edit of the
    /// editor (its undo takes it back), the caret left at its end, still in
    /// the attribute.
    private func write(_ value: String, node: DOM.Text, start: Int, length: Int) {
      guard let code = caretEditor else { return }
      code.focus(DOM.FocusOptions(preventScroll: true))
      window.getSelection()?.setBaseAndExtent(node, start, node, start + length)
      document.execCommand("insertText", value: value)
    }

    /// A drag on the canvas, written into the bbox: validates non-degenerate
    /// geometry before mutating live text or committing undo history.
    private func regionEdited(x: Int, y: Int, width: Int, height: Int, done: Bool) {
      dragged(done: done) { $0.validatedWriting(x: x, y: y, width: width, height: height) }
    }

    /// A polygon zone's vertex dragged on the canvas: validates non-degenerate
    /// polygon area before mutating live text or committing undo history.
    private func vertexEdited(_ index: Int, x: Int, y: Int, done: Bool) {
      dragged(done: done) { $0.validatedWriting(vertex: index, toX: x, y: y) }
    }

    private func dragged(done: Bool, value make: (MarkupRegion) -> String?) {
      if case .none = dragNode {
        guard let edited = editedValue() else { return }
        guard let candidate = make(edited.region) else { return }
        dragNode = edited.node
        dragStart = edited.start
        dragLength = edited.length
        dragOriginal = edited.value
        dragRegion = edited.region
        markupRegionCache = nil
        var length = 0
        for byte in candidate.utf8 where byte & 0xC0 != 0x80 { length += byte >= 0xF0 ? 2 : 1 }
        if !done {
          edited.node.replaceData(edited.start, edited.length, candidate)
          dragLength = length
          return
        }
        dragNode = nil
        dragRegion = nil
        dragOriginal = ""
        dragStart = 0
        dragLength = 0
        if stringEquals(candidate, edited.value) {
          drawRegion()
          return
        }
        write(candidate, node: edited.node, start: edited.start, length: edited.length)
        return
      }
      guard let region = dragRegion, let node = dragNode else { return }
      guard let value = make(region) else {
        if done { cancelDrag() }
        return
      }
      markupRegionCache = nil
      var length = 0
      for byte in value.utf8 where byte & 0xC0 != 0x80 { length += byte >= 0xF0 ? 2 : 1 }
      if !done {
        node.replaceData(dragStart, dragLength, value)
        dragLength = length
        return
      }
      var originalLength = 0
      for byte in dragOriginal.utf8 where byte & 0xC0 != 0x80 { originalLength += byte >= 0xF0 ? 2 : 1 }
      node.replaceData(dragStart, dragLength, dragOriginal)
      let start = dragStart
      let original = dragOriginal
      dragNode = nil
      dragRegion = nil
      dragOriginal = ""
      dragStart = 0
      dragLength = 0
      if stringEquals(value, original) {
        drawRegion()
        return
      }
      write(value, node: node, start: start, length: originalLength)
    }

    private func cancelDrag(redraw: Bool = true) {
      if let node = dragNode {
        markupRegionCache = nil
        node.replaceData(dragStart, dragLength, dragOriginal)
      }
      dragNode = nil
      dragRegion = nil
      dragOriginal = ""
      dragStart = 0
      dragLength = 0
      if redraw { drawRegion() }
    }

    /// The arrows, with the caret in an editor's bbox value: validates that
    /// `event.target`, `document.activeElement`, and a collapsed selection
    /// belong to the active editor, and resolves the span synchronously
    /// before validating geometry.
    private func nudge(key: String, shift: Bool, alt: Bool, target: DOM.Element?) -> Bool {
      guard stringStartsWith(key, "Arrow"), rawVisible, let target,
        let selection = window.getSelection(), selection.isCollapsed,
        let focusNode = selection.focusNode
      else { return false }
      var activeCode: DOM.Element?
      for code in root.querySelectorAll(Self.rawCode)
      where code.hasAttribute("data-code-editing") && code.contains(target) && code.contains(focusNode) {
        if let active = document.activeElement, active.id == code.id || code.contains(active) {
          activeCode = code
          break
        }
      }
      guard let code = activeCode, drawsRegions(of: code) else { return false }
      let liveOffset = offset(in: code, node: focusNode, offset: selection.focusOffset)
      let liveRegion = region(in: code, caret: liveOffset)
      caretEditor = code
      caretOffset = liveOffset
      caretRegion = liveRegion
      guard case .some(let shown) = liveRegion, shown.holds(liveOffset),
        let edited = editedValue(in: code, caret: liveOffset)
      else { return false }
      let step = shift ? 10 : 1
      let dx = stringEquals(key, "ArrowLeft") ? -step : stringEquals(key, "ArrowRight") ? step : 0
      let dy = stringEquals(key, "ArrowUp") ? -step : stringEquals(key, "ArrowDown") ? step : 0
      var box = edited.region
      if alt {
        box = MarkupRegion(
          x: box.x, y: box.y, width: max(1, min(1000 - box.x, box.width + dx)),
          height: max(1, min(1000 - box.y, box.height + dy)))
      } else {
        box = MarkupRegion(
          x: max(0, min(1000 - box.width, box.x + dx)), y: max(0, min(1000 - box.height, box.y + dy)),
          width: box.width, height: box.height)
      }
      if box.x == edited.region.x && box.y == edited.region.y
        && box.width == edited.region.width && box.height == edited.region.height
      {
        return true
      }
      guard let updated = edited.region.validatedWriting(x: box.x, y: box.y, width: box.width, height: box.height) else {
        return true
      }
      guard !stringEquals(updated, edited.value) else { return true }
      markupRegionCache = nil
      write(updated, node: edited.node, start: edited.start, length: edited.length)
      return true
    }

    /// Whether the manifest has confirmed an image, so the switch is
    /// offered: until then it stays hidden and the images off.
    private var frameConfirmed = false
    /// The reads again of an unread manifest so far (backoff counter only).
    private var manifestRetries = 0
    /// Whether `pages` and its parallel page arrays have been populated
    /// by either `pageParse()` or a manifest response.
    private var pagesInitialized = false
    /// Monotonic token so stale in-flight manifest callbacks are ignored.
    private var manifestGeneration = 0

    /// The page images, off until the manifest confirms one, then off
    /// unless this session turned them on (`confirmCanvasSwitch`).
    private func setupFrameSwitch() {
      guard let toggle = root.querySelector(".artifact-canvas-toggle") else { return }
      frameToggle = toggle
      frameShown = false
      reflectFrameShown()
      let following = parseFollowsFrame
      _ = toggle.addEventListener("toggle-button-update") { (event: Event) in
        ArtifactHydration.showFrames(stringEquals(event.detail, "true"), following: following)
      }
    }

    /// The manifest named an image: the switch offered, as this session
    /// left it; a reader whose page follows the image, on until turned off.
    private func confirmFrameSwitch() {
      guard let _ = frameToggle, !frameConfirmed else { return }
      frameConfirmed = true
      root.setAttribute(data("canvas-confirmed"), "true")
      if !compareShown {
        frameShown =
          parseFollowsFrame
          ? stringEquals(sessionStorage.getItem(ArtifactHydration.followingFrameShownKey) ?? "true", "true")
          : stringEquals(sessionStorage.getItem(ArtifactHydration.frameShownKey) ?? "false", "true")
      }
      reflectFrameShown()
    }

    /// The manifest answered with no image: the switch stays hidden for
    /// good, and the images show only where there is no markup to read
    /// instead—a reader with markup keeps them off, as its default has it,
    /// so a selection dragged past the pane's edge finds no image pane to
    /// run into.
    private func dropFrameSwitch() {
      guard let _ = frameToggle else { return }
      frameToggle = nil
      frameConfirmed = false
      root.setAttribute(data("canvas-confirmed"), "false")
      frameShown = parsePanes.isEmpty
      root.setAttribute(data("canvas-shown"), frameShown ? "true" : "false")
    }

    /// A manifest fetch failed with a retryable error: hide the switch and
    /// images without discarding `frameToggle`, so a subsequent manual Retry
    /// that succeeds can confirm and show the switch.
    private func suspendFrameSwitch() {
      guard let _ = frameToggle else { return }
      frameConfirmed = false
      root.setAttribute(data("canvas-confirmed"), "false")
      frameShown = parsePanes.isEmpty
      root.setAttribute(data("canvas-shown"), frameShown ? "true" : "false")
    }

    /// The page images shown, the page on screen's canvas read; or put
    /// away, its tiles let go. A switch not yet offered follows nothing:
    /// it reads the session's choice when it is.
    func setFrameShown(_ shown: Bool) {
      guard let _ = frameToggle, frameConfirmed else { return }
      clearCorrespondence()
      frameBeforeOverlayPutAway = false
      let wasOverlayOn = overlayOn
      // Parse-over-Parse onion-skin diff overlay -> Before (Frame+Parse) | After (Frame+Parse):
      // keep `[±]` ON and smoothly transition layout boxes into side-by-side overlaid diff.
      if shown && compareShown && wasOverlayOn && !codeShown && !reflowOn {
        if pageHasFrame {
          enterFrameDiffOverlay(fromParseOverlay: true, animate: true)
        } else {
          frameShown = true
          reflectFrameShown()
        }
        return
      }
      // Before (Frame+Parse) | After (Frame+Parse) -> Parse-over-Parse onion-skin diff overlay:
      // keep `[±]` and `[Overlay]` ON, release both scans, and glide both Parse panes
      // proportionally from 50% to 100% width across the CSS `overlayTransition` clock.
      if !shown && frameDiffOverlayActive {
        cancelHardFlip()
        xmlHandoff(false)
        overlayMotion += 1
        overlayLeaving = false
        overlayZoomBegan = 0
        shownFrame?.hide()
        shownFrame = nil
        frameLoadState.primaryFailed = false
        reflectFrameLoadFailure()
        hideCompareFrame()
        frameShown = false
        setOverlayRegistered(false)
        overlayFrom = nil
        compareOverlayFrom = nil
        clearCompareOverlayTransform()
        compareOverlayWarp = nil
        drawCompareStructure()
        invalidateStructure()
        invalidateCompareStructure()
        setRenderingScale(nil, atFit: true)
        reflectFrameShown()
        reflectCompareShown()
        fadeOverlay()
        showCompareLayers()
        runPaneTransitionLoop(fadeIn: nil)
        return
      }
      let leavingCompare = shown && compareShown && !codeShown
      let preserveParseRegion: ViewerZoom.Region? =
        (shown && !frameShown && !wasOverlayOn && !codeShown && !reflowOn && !typedParse && syncOn)
        ? textRegion()
        : nil
      let beforeRect = (leavingCompare && !wasOverlayOn) ? captureElementRect(root.querySelector(".artifact-markup-viewport")) : nil
      if shown && compareShown {
        if codeShown {
          userDismissedCompareInCode = true
          frameBeforeAutoCompare = false
        }
        compareShown = false
        compareAutoOpened = false
        hideCompareFrame()
        clearCompareOverlayTransform()
        reflectCompareShown()
      }
      guard shown != frameShown else {
        reflectFrameShown()
        if leavingCompare && !wasOverlayOn, let viewport = root.querySelector(".artifact-markup-viewport") {
          animateHardFlip(target: viewport, from: beforeRect)
        }
        return
      }
      // The images put away take the overlay with them, as its own switch
      // does (user, 2026-10-18): the overlay lays the text on the scan, and
      // with no scan the pane is the text's own again. Back on, the overlay
      // comes back as it was.
      if !shown, overlayOn, !compareActive {
        overlayBeforeFramesOff = true
        pressOverlay(false)
        setOverlay(false)
      }
      frameShown = shown
      reflectFrameShown()
      if shown {
        if frameIndex < pages.count { showFrame(frameIndex, matchingParse: preserveParseRegion) }
        if leavingCompare && !wasOverlayOn, let viewport = root.querySelector(".artifact-markup-viewport") {
          animateHardFlip(target: viewport, from: beforeRect)
        }
        if leavingCompare && wasOverlayOn {
          // Switching directly from Parse-over-Parse overlay to Parse-over-Frame overlay.
          if pageHasFrame && pageHasParse {
            invalidateStructure()
            setOverlayRegistered(overlayZone() != nil)
            shownFrame?.refit()
            scheduleZoom()
          } else {
            pressOverlay(false)
            setOverlay(false)
          }
        } else if overlayBeforeFramesOff {
          overlayBeforeFramesOff = false
          if overlayApplies && !codeShown && !reflowOn {
            pressOverlay(true)
            setOverlay(true)
          }
        }
      } else {
        shownFrame?.hide()
        shownFrame = nil
        frameLoadState.primaryFailed = false
        reflectFrameLoadFailure()
        hideCompareFrame()
      }
    }

    /// Whether the overlay was on when the images were put away: turned
    /// back on with them (`setCanvasShown`).
    private var overlayBeforeFramesOff = false

    /// The overlay's switch shown as `on`, as the reader sets the overlay
    /// itself (`setCanvasShown`, `reflectPageMarkup`), never by a press.
    private func pressOverlay(_ on: Bool) {
      guard let toggle = root.querySelector(".artifact-overlay-toggle") else { return }
      toggle.setAttribute("data-pressed", on ? "true" : "false")
      toggle.querySelector("button")?.setAttribute("aria-pressed", on ? "true" : "false")
    }

    /// Whether `idx` names a drawable page using the shared manifest predicate.
    private func isDrawableFrame(_ idx: Int) -> Bool {
      guard idx >= 0, idx < pages.count else { return false }
      let width = idx < frameWidths.count ? frameWidths[idx] : 0
      let height = idx < frameHeights.count ? frameHeights[idx] : 0
      let images = idx < plainImages.count ? plainImages[idx] : []
      let live = idx >= liveImages.count || liveImages[idx]
      return ArtifactManifest.isDrawablePage(
        serviceID: pages.service(at: idx),
        width: width, height: height,
        blank: isBlank(idx), live: live, hasImages: !images.isEmpty)
    }

    /// Whether the page on screen has an image to show: delegates to the shared
    /// drawable-page predicate once pages are initialized.
    private var pageHasFrame: Bool {
      if !pagesInitialized && !manifestFailed {
        return !isBlank(frameIndex)
      }
      return isDrawableFrame(frameIndex)
    }

    /// Whether the page images are on screen: the person's switch on
    /// (`canvasShown`, kept as they left it) and an image to show. A page
    /// with none shows its text alone, as with the images off, only while it
    /// is on screen: the next page with one shows it as the switch says
    /// (user, 2026-10-17).
    private var framesShown: Bool { frameShown && pageHasFrame }

    /// The viewer's column and the switch, as the state is: the switch's
    /// wrapper (which its styles read) and its button (which assistive
    /// technology reads). On a page with no image to show the switch reads
    /// off and is disabled, never hidden, its label kept: the images come
    /// back on a page that has one, the person's choice kept underneath
    /// (user, 2026-10-17).
    private func reflectFrameShown() {
      reflectSyncApplies()
      let shown = framesShown
      root.setAttribute(data("canvas-shown"), shown ? "true" : "false")
      frameToggle?.setAttribute("data-pressed", shown ? "true" : "false")
      root.dispatchEvent(CustomEvent(type: "artifact-canvas-shown", detail: shown ? "true" : "false"))
      guard let button = frameToggle?.querySelector("button") else { return }
      button.setAttribute("aria-pressed", shown ? "true" : "false")
      if pageHasFrame {
        button.removeAttribute("disabled")
        button.removeAttribute("aria-disabled")
      } else {
        button.setAttribute("disabled", "")
        button.setAttribute("aria-disabled", "true")
      }
    }

    private var reflowToggle: DOM.Element?
    private var detachToggle: DOM.Element?
    private var syncOn = true

    private func setupSyncSwitch() {
      guard let toggle = root.querySelector(".artifact-detach-toggle") else { return }
      detachToggle = toggle
      setDetached(stringEquals(sessionStorage.getItem(ArtifactHydration.detachKey) ?? "false", "true"))
      _ = toggle.addEventListener("toggle-button-update") { (event: Event) in
        ArtifactHydration.detach(stringEquals(event.detail, "true"))
      }
    }

    /// Each pane alone, or synced again (the text brought to the image's
    /// part of the page at once, or the previous Parse brought to the
    /// proposed Parse when compare is open, or both overlaid panes synced).
    func setDetached(_ detached: Bool) {
      guard let toggle = detachToggle else { return }
      _ = frameMatch.take()
      compareMatch = ViewerZoom.PendingMatch()
      textMatchAnimation += 1
      syncOn = !detached
      toggle.setAttribute("data-pressed", detached ? "true" : "false")
      toggle.querySelector("button")?.setAttribute("aria-pressed", detached ? "true" : "false")
      reflectSyncApplies()
      if !detached {
        if frameDiffOverlayActive {
          if compareOverlayCanMove, let region = shownFrame?.region {
            shownCompareFrame?.show(region: region, keepSessionZoom: false)
            applyCompareOverlay()
          }
        } else if compareSyncs {
          matchCompareToParse()
        } else if let region = shownFrame?.region {
          animateTextMatch(to: region)
        }
      }
    }

    /// Side-by-side `Before (Frame+Parse) | After (Frame+Parse)` diff overlay
    /// (`[Frame]` + `[±]` + `[Overlay]`): Previous Parse over 0.25 Scan on the
    /// left, Proposed Parse over 0.25 Scan on the right.
    private var frameDiffOverlayActive: Bool {
      overlayOn && compareActive && framesShown && !codeShown && !headerVisible && !reflowOn
        && (pageHasParse || compareHasParse)
    }

    /// Single-pane Parse-over-Parse diff overlay (`[±]` + `[Overlay]` with
    /// `[Frame]` off): stacks Proposed Parse directly on top of Previous Parse
    /// (faded to 0.25) in one full-width pane with orange/green/red
    /// `.artifact-structure` boxes.
    private var parseDiffOverlayActive: Bool {
      overlayOn && compareActive && !framesShown && !codeShown && !headerVisible && !reflowOn
        && (pageHasParse || compareHasParse)
    }

    private var parseDiffOverlayLeaving: Bool {
      overlayLeaving && compareActive && !framesShown && !codeShown && !headerVisible && !reflowOn && !overlayRegistered
    }

    private func reflectSyncApplies() {
      // Held while the edition fades out in place, as a pane takes its
      // place (`overlayAside`): nothing moves until it is gone.
      let frameDiffOverlay = frameDiffOverlayActive
      let parseDiffOverlay = parseDiffOverlayActive
      let active =
        (overlayOn && !codeShown && !headerVisible && !reflowOn && framesShown && pageHasParse)
        || parseDiffOverlay || frameDiffOverlay
      root.setAttribute(data("overlay-active"), active ? "true" : "false")
      root.setAttribute(data("compare-overlay"), parseDiffOverlay ? "true" : "false")
      root.setAttribute(data("frame-compare-overlay"), frameDiffOverlay ? "true" : "false")
      if let comparePane = compareParsePane {
        let blockFocus = parseDiffOverlay || parseDiffOverlayLeaving
        comparePane.setAttribute("tabindex", blockFocus ? "-1" : "0")
        if blockFocus { comparePane.blur() }
      }
      for (_, canvas) in frameViews { canvas.syncInteractivity() }
      for (_, canvas) in compareFrameViews { canvas.syncInteractivity() }
      // The overlay's switch disabled, as Detach's is, where it cannot
      // apply: Raw, the Header, Reflow, a single pane alone (neither Frame
      // nor Compare open), or a page with nothing to overlay.
      if let button = root.querySelector(".artifact-overlay-toggle button") {
        if codeShown || headerVisible || reflowOn || (!framesShown && !compareActive) || !overlayApplies {
          button.setAttribute("disabled", "")
          button.setAttribute("aria-disabled", "true")
        } else {
          button.removeAttribute("disabled")
          button.removeAttribute("aria-disabled")
        }
      }
      // Single-pane overlays lock Detach off; side-by-side `Before (Frame+Parse) |
      // After (Frame+Parse)` keeps Sync/Detach enabled to link or unlink both panes.
      let singleOverlay = overlayOn && !frameDiffOverlay
      let detached = !syncOn && !singleOverlay
      detachToggle?.setAttribute("data-pressed", detached ? "true" : "false")
      detachToggle?.querySelector("button")?.setAttribute("aria-pressed", detached ? "true" : "false")
      guard let button = detachToggle?.querySelector("button") else { return }
      if codeShown || reflowOn || (!framesShown && !compareActive) || singleOverlay {
        button.setAttribute("disabled", "")
        button.setAttribute("aria-disabled", "true")
      } else {
        button.removeAttribute("disabled")
        button.removeAttribute("aria-disabled")
      }
    }

    /// Reflow, as this session left it: the markup's lines and its code's,
    /// which pages fetched later follow (TEIView's and CodeView's CSS read
    /// `data-reflow`).
    private func setupReflowSwitch() {
      guard let toggle = root.querySelector(".artifact-reflow-toggle") else { return }
      reflowToggle = toggle
      setReflow(stringEquals(sessionStorage.getItem(ArtifactHydration.reflowKey) ?? "false", "true"))
      _ = toggle.addEventListener("toggle-button-update") { (event: Event) in
        ArtifactHydration.reflow(stringEquals(event.detail, "true"))
      }
    }

    func setReflow(_ on: Bool) {
      guard let toggle = reflowToggle else { return }
      let wasFrameDiffOverlay = frameDiffOverlayActive
      root.setAttribute(data("reflow"), on ? "true" : "false")
      reflowedPass = nil
      // A text pane's own cursor, never the pan's (`setupZoom`).
      if on {
        parsePane?.removeAttribute(data("over-text"))
        endPan()
        panStart = nil
      }
      toggle.setAttribute("data-pressed", on ? "true" : "false")
      toggle.querySelector("button")?.setAttribute("aria-pressed", on ? "true" : "false")
      if on {
        overlayAside(wasFrameDiffOverlay: wasFrameDiffOverlay)
        // The overlay's structure is the unreflowed page's alone (`drawStructure`).
        drawStructure()
        // The grid of a page set in its type area is Reflow off's alone.
        showLayers()
      } else {
        // Restore the unreflowed scaled page layout before `overlayAside`
        // re-enters the overlay so `editionBefore` captures the true box.
        showLayers()
        overlayAside()
        drawStructure()
      }
      reflectSplitDiff()
    }

    private var rawVisible = false
    /// The markup's column holds code, the page's (XML) or the header's:
    /// no rendering to overlay or sync.
    private var codeShown: Bool { rawVisible || headerVisible }
    private var translationVisible = false
    /// Whether the markup has a translated layer to show at all.
    private var translatable = false

    /// The active rendering layer name (`rendering` or `translated-rendering`),
    /// independent of whether XML code is temporarily shown.
    private var activeRenderingLayerName: String {
      (translatable && translationVisible) ? "translated-rendering" : "rendering"
    }

    private func activeRenderingLayerElement() -> DOM.Element? {
      root.querySelector(
        stringJoin([".artifact-markup .tei-page[data-active='true'] [data-layer='", activeRenderingLayerName, "']"], separator: ""))
    }

    /// The layer each page shows, by the two switches.
    private var shownLayerName: String {
      let translated = translatable && translationVisible
      return translated
        ? (codeLayerShown ? "translated-markup" : "translated-rendering") : (codeLayerShown ? "markup" : "rendering")
    }

    /// Whether the pages show their code: the XML on, once the overlay it
    /// put away has left the scan (`overlayAside`)—until then the edition
    /// is the rendering, moved and faded as it leaves.
    private var codeLayerShown: Bool { rawVisible && !(overlayPutAway && (overlayOn || overlayLeaving)) }
    /// The shown page is a quote's text as typed (`ArtifactView.typedText`:
    /// one typed in, gnorium-web `QuoteTyped`, or one read): it opens at
    /// one readable size, never fitted (`applyZoomLayout`); the plain wheel
    /// the pane's own, a pinch its zoom (`wheel`).
    private var typedLayerShown: Bool {
      guard !codeShown, shownLayer() != nil else { return false }
      return typedParse
    }

    /// Whether the markup is a quote's text as typed (`ArtifactView.typedText`).
    private var typedParse: Bool { stringEquals(root.getAttribute(data("typed-text")) ?? "", "true") }

    /// The one layer of each page that shows, by two switches (user,
    /// 2026-10-07): the language switch picks the markup or its
    /// translation, Raw picks either's text or its code. A page with no
    /// translation shows nothing under either: emptiness, never a dash.
    private func showLayers() {
      // XML on or off, said on the reader (`data-raw`): its cursor, and the
      // page's diff under it (gnorium-web `TestamentView`), read it there
      // rather than by `:has()`, which Safari did not reevaluate as the
      // toggle was pressed (user, 2026-10-15).
      root.setAttribute(data("raw"), rawVisible ? "true" : "false")
      clearCorrespondence()
      if rawVisible {
        parsePane?.removeAttribute(data("over-text"))
        endPan()
        panStart = nil
      }
      reflectSyncApplies()
      let layer = shownLayerName
      for pane in root.querySelectorAll(".artifact-markup .tei-page") {
        for element in pane.querySelectorAll("[data-layer]") {
          let name = element.getAttribute(data("layer")) ?? ""
          // Each layer is a flex column: the rendered page's paragraphs
          // stand apart by its gap (user, 2026-10-11).
          if !stringEquals(name, layer) {
            element.style.display(.none)
            element.closest("[data-page-scale='true']")?.style.display(.none)
          } else {
            showLayer(element)
            // Its scale box a box while the page is scaled, none of its own
            // while it flows (`restoreFlow`).
            if let scaleBox = element.closest("[data-page-scale='true']") {
              if reflowOn { scaleBox.style.display(.contents) } else { scaleBox.style.display(.block) }
            }
          }
        }
      }
      showCompareLayers()
      findHighlightState.invalidateIfLayerChanged(
        activeLayerName: activeRenderingLayerName,
        activeLayerNodeID: activeRenderingLayerElement()?.id ?? -1)
      showQuote()
      showFind()
      applyZoom(about: nil)
      scheduleZoom()
    }

    /// A layer shown as its own rules lay it out: a page set in its type area
    /// as its grid (`TEIView`: the type area, its marginalia around it, user
    /// 2026-10-14), unless reflowed; any other as a flex column. An inline
    /// flex on such a page dropped its grid, and set a head note at its foot.
    private func showLayer(_ element: DOM.Element) {
      if !reflowOn, stringEquals(element.getAttribute(data("type-area")) ?? "", "true") {
        element.style.display(.grid)
      } else {
        element.style.display(.flex)
      }
    }

    // MARK: - Zoom

    /// The text zooms as the image does (`FrameView`, user, 2026-10-12),
    /// so a page's lines can be laid against its scan: from the fit of the
    /// whole page (`FrameView.fitToViewport`'s) to its actual size,
    /// 100% (`ViewerZoom.actualSize`), its page top-aligned, the rendered
    /// page centered across the pane as the image is, the code filling it,
    /// scrolled with no gap where it is larger. Its fit: the whole page's
    /// where it is larger than the pane, else its actual size. Unlike the image, which opens at
    /// its fit, the text opens at its actual size: text is read at its
    /// size. A sized box (`data-page-scale`) reserves the rendered page's scaled extent while
    /// a transform preserves its typography. Reflow and code use CSS zoom. Each layer keeps its own
    /// zoom (the rendered page's, the code's) for the session, Reflow on or
    /// off: reflowed, zooming out wraps the text wider and shorter, and its
    /// fit is the zoom at which its whole height fits the pane.
    ///
    /// Each layer's zoom, nil until set or read back, and whether it is at
    /// its fit, which it follows as the pane, the page or Reflow changes
    /// (a dictionary of them would hash its String keys, which embedded
    /// WASM cannot).
    /// Each layer's desired zoom scale over fit (`> 1` when zoomed in, `nil`
    /// when unset, at fit, or explicitly at actual size via `0`), and whether
    /// it is explicitly at fit (`true` on user zoom-out to fit, `false` when
    /// zoomed or reset to actual size, `nil` when unset).
    private var renderingScale: Double?
    private var parseScale: Double?
    private var renderingAtFit: Bool?
    private var parseAtFit: Bool?
    /// Text typed in's zoom (`typedLayerShown`), nil at its own size: the
    /// reader's pinch alone sets it (`zoom(to:about:)`), never a sync with
    /// the image or the session's zoom.
    private var typedZoom: Double?
    private var zoomQueued = false
    /// The zoom a Safari pinch began at (WebKit's `gesturestart`).
    private var parseGesture = ViewerZoom.Pinch()
    /// A pinch's two fingers' starting separation, zoom, and anchored content point.
    private var pinchStart: ViewerZoom.TouchPinch?
    /// The session's zoom of a layer: "fit", or a relative scale over fit (`zoom / fit`).
    private static let zoomKey = "gnorium:artifact-zoom:"

    private var parsePane: DOM.Element? { root.querySelector(".artifact-markup") }
    private var reflowOn: Bool { stringEquals(root.getAttribute(data("reflow")) ?? "", "true") }
    /// Whether the markup's one page follows the image (`ArtifactView.markupFollowsCanvas`).
    var parseFollowsFrame: Bool {
      stringEquals(root.getAttribute(data("markup-follows-canvas")) ?? "", "true")
    }
    /// The frames its following page belongs to, by number from 1
    /// (`ArtifactView.markupFrames`); none for every frame.
    private var parseFrames: [Int] {
      stringSplit(root.getAttribute(data("markup-frames")) ?? "", separator: " ").compactMap { parseInt($0) }
    }
    private var overlayOn = false
    private var beforeOverlay: (scale: Double?, atFit: Bool)?
    private var overlayZoomStart = 1.0
    private var overlayZoomBegan = 0.0
    private var overlayScrollStart = (x: 0.0, y: 0.0)
    private var overlayMotion = 0
    /// Overlay turned off, the panes still on their way apart: the text
    /// and the scan slide into their own panes at the zoom the reader chose
    /// in the overlay (user, 2026-10-14), or the text to its own pane's fit
    /// where they never zoomed there (user, 2026-10-17).
    private var overlayLeaving = false
    /// Whether the reader has the overlay's image zoomed past its fit.
    private var overlayZoomed = false
    /// Whether the reader zoomed or panned while the overlay was open.
    private var overlayMoved = false
    /// The room the overlay fits the page in: the text pane's own room
    /// for its fit (`applyPageScale`), its inset from the pane's box and its
    /// size, so a page fitted in the overlay is fitted as its pane fits it,
    /// and the zoom overlay off keeps fits there exactly, never a scrollbar
    /// taller (the pane's whole client box did, its text's inset not kept).
    private var overlayRoom = (x: 0.0, y: 0.0, width: 0.0, height: 0.0)
    /// Whether the overlay lays the scan's structure over the text by the page's
    /// main text block (`overlayZone`), from overlay on until overlay off
    /// has run (user, 2026-10-14): the edition's page
    /// and the structure's reach in view (`OverlayViewport`), its zoom and place
    /// the overlay's own rather than the pane's zoom and scroll.
    private var overlayRegistered = false
    /// Where the layer was in the window, and its zoom, when the overlay's
    /// motion began: what the motion leaves from.
    private var overlayFrom: (zoom: Double, x: Double, y: Double)?
    /// The panes' size at the motion's last frame (parse + frame), to tell when they stop.
    private var overlayPanes = (0.0, 0.0, 0.0, 0.0)
    private func setupOverlay() {
      guard let toggle = root.querySelector(".artifact-overlay-toggle") else { return }
      _ = toggle.addEventListener("toggle-button-update") { [self] event in
        self.setOverlay(stringEquals(event.detail, "true"))
      }
      reflectSyncApplies()
    }

    /// Whether the page on screen has markup of its own (`TEIView`'s
    /// `data-has-markup`, `TEIRenderer.hasMarkup`): a page laid in blank,
    /// not yet explicated, renders nothing for the overlay to lay (user,
    /// 2026-10-17). A page not drawn yet is taken to have it until it is.
    private var pageHasParse: Bool {
      guard let page = root.querySelector(".artifact-markup .tei-page[data-active='true']") else { return true }
      return !stringEquals(page.getAttribute(data("has-markup")) ?? "true", "false")
    }

    private var compareHasParse: Bool {
      guard let page = root.querySelector(".artifact-compare-parse .tei-page[data-active='true']") else { return false }
      return !stringEquals(page.getAttribute(data("has-markup")) ?? "true", "false")
    }

    /// Whether the overlay has two active layers to stack: Proposed Parse over
    /// Frame when Frame is open, or Proposed Parse over Previous Parse when
    /// Compare (`[±]`) is open.
    private var overlayApplies: Bool {
      if compareActive { return pageHasParse || compareHasParse }
      return framesShown && pageHasParse
    }

    /// The page on screen turned, or left with no image: on one the overlay
    /// does not apply to (`overlayApplies`) it goes off, its switch
    /// disabled; back on one it applies to, enabled. On a page with no image
    /// the text shows alone and the images switch is disabled; back on one
    /// with an image, the images show as the switch was left
    /// (`reflectCanvasShown`, user, 2026-10-17).
    /// The active page's identifier when the overlay was entered, so turning
    /// to a different page while the overlay is on invalidates the old page's
    /// saved pre-overlay zoom, scroll, and box (`reflectPageParse`).
    private var overlayPage = ""

    private var activePageKey: String {
      guard
        let page = root.querySelector(".artifact-markup .tei-page[data-active='true']")
          ?? root.querySelector(".artifact-compare-parse .tei-page[data-active='true']")
      else { return "" }
      let service = page.getAttribute(data("service-id")) ?? ""
      let pageID = stringIsEmpty(service) ? (page.getAttribute("id") ?? "") : service
      return stringJoin([intToString(frameIndex), pageID], separator: "#")
    }

    private func reflectPageParse(deferDraw: Bool = false) {
      if overlayOn && !overlayApplies {
        pressOverlay(false)
        setOverlay(false)
      } else if overlayOn {
        overlayZoomed = false
        overlayMoved = false
        let current = activePageKey
        if !stringIsEmpty(current) && !stringEquals(current, overlayPage) {
          overlayPage = current
          beforeOverlay = (nil, true)
          overlayScrollStart = (0, 0)
          compareOverlayScrollStart = (0, 0)
          editionBefore = nil
          compareOverlayFrom = nil
          compareOverlayBefore = nil
          overlayTarget = OverlayTarget()
          compareOverlayTarget = OverlayTarget()
          invalidateStructure()
          invalidateCompareStructure()
        }
        setOverlayRegistered(
          framesShown && (!compareActive || frameDiffOverlayActive) && pageHasParse && overlayZone() != nil)
        if frameDiffOverlayActive {
          clearCompareOverlayTransform()
        } else if parseDiffOverlayActive {
          hideCompareFrame()
          if !deferDraw {
            drawCompareStructure()
            syncCompareParseOverlay(scrollOnly: false)
            drawStructure()
          }
        } else {
          hideCompareFrame()
          if !deferDraw {
            drawCompareStructure()
          }
          clearCompareOverlayTransform()
        }
      }
      reflectFrameShown()
      reflectCompareShown()
      updateAutoCompare()
    }

    private func compareLayerPlace() -> (zoom: Double, x: Double, y: Double)? {
      guard let box = shownCompareLayer()?.getBoundingClientRect() else { return nil }
      return (currentCompareZoom(), box.x, box.y)
    }

    /// The overlay on or off: by its switch, or off as the reader turns to
    /// a page with no markup of its own or no image (`reflectPageMarkup`,
    /// user, 2026-10-17).
    private func setOverlay(
      _ on: Bool, exitingFrameDiffOverlay: Bool = false, preservedSnapshot: PutAwayOverlaySnapshot? = nil
    ) {
      cancelHardFlip()
      clearCorrespondence()
      if on || !stringEquals(root.getAttribute(data("overlay-put-away")) ?? "", "true") {
        xmlHandoff(false)
      }
      if !on && (exitingFrameDiffOverlay || frameDiffOverlayActive || (overlayOn && frameShown && compareShown)) {
        // Exiting `Before (Frame+Parse) | After (Frame+Parse)` via `[Overlay]` OFF
        // (or via XML/Header/Reflow put-away) lands cleanly with `[Frame]` off
        // (three un-overlaid panes cannot sit side by side).
        overlayMotion += 1
        overlayLeaving = false
        overlayOn = false
        frameShown = false
        shownFrame?.hide()
        shownFrame = nil
        frameLoadState.primaryFailed = false
        hideCompareFrame()
        reflectFrameLoadFailure()
        fadeOverlay()
        xmlHandoff(false)
        root.removeAttribute(data("overlay-put-away"))
        setOverlayRegistered(false)
        compareOverlayFrom = nil
        compareOverlayBefore = nil
        clearCompareOverlayTransform()
        compareOverlayWarp = nil
        drawCompareStructure()
        drawStructure()
        if let before = beforeOverlay {
          setRenderingScale(before.scale, atFit: before.atFit)
        } else {
          setRenderingScale(nil, atFit: true)
        }
        beforeOverlay = nil
        leavingBefore = nil
        editionBefore = nil
        reflectFrameShown()
        reflectCompareShown()
        showFind()
        if !codeShown {
          overlayPage = ""
          applyZoom(about: nil)
          if let pane = parsePane {
            pane.scrollLeft = overlayScrollStart.x
            pane.scrollTop = overlayScrollStart.y
            matchedScroll = (pane.scrollLeft, pane.scrollTop)
          }
          showCompareLayers()
          if compareActive && !compareSyncs, let comparePane = compareParsePane {
            comparePane.scrollLeft = compareOverlayScrollStart.x
            comparePane.scrollTop = compareOverlayScrollStart.y
            matchedCompareScroll = (comparePane.scrollLeft, comparePane.scrollTop)
          }
          scheduleZoom()
        }
        return
      }
      let useCompareOverlay = compareActive && !framesShown && !codeShown && !headerVisible && !reflowOn
      // The structure is measured here, the layer at rest, before the motion scales it.
      if on {
        if !useCompareOverlay { _ = self.currentStructure() }
      }
      if on && !self.overlayOn {
        let wasLeaving = self.overlayLeaving
        self.overlayTarget = OverlayTarget()
        self.overlayZoomed = false
        self.overlayMoved = false
        self.overlayZoomStart = self.currentZoom()
        self.overlayZoomBegan = window.performance.now()
        self.overlayLeaving = false
        self.overlayPage = self.activePageKey
        if let preserved = preservedSnapshot {
          self.overlayScrollStart = preserved.scrollStart
          self.compareOverlayScrollStart = preserved.compareScrollStart
          self.beforeOverlay = preserved.beforeOverlay ?? self.capturedZoomBeforeOverlay()
          if useCompareOverlay {
            self.editionBefore = nil
            self.compareOverlayFrom = self.compareLayerPlace()
            if let before = preserved.compareOverlayBefore {
              self.compareOverlayBefore = before
            } else if let from = self.compareOverlayFrom, let paneBox = self.compareParsePane?.getBoundingClientRect() {
              self.compareOverlayBefore = (from.zoom, from.x - paneBox.x, from.y - paneBox.y)
            } else {
              self.compareOverlayBefore = nil
            }
            self.setOverlayRegistered(false)
            self.setRenderingScale(nil, atFit: true)
          } else if let _ = self.overlayZone() {
            self.overlayFrom = self.layerPlace()
            if let before = preserved.editionBefore {
              self.editionBefore = before
            } else if let from = self.overlayFrom, let paneBox = self.parsePane?.getBoundingClientRect() {
              self.editionBefore = (from.zoom, from.x - paneBox.x, from.y - paneBox.y)
            } else {
              self.editionBefore = nil
            }
            self.setOverlayRegistered(true)
          } else {
            self.editionBefore = nil
            self.setRenderingScale(nil, atFit: true)
          }
        } else if wasLeaving {
          // Re-entering overlay mid-exit: preserve the original pre-overlay
          // zoom, scroll, and box rather than overwriting them with the
          // mid-exit overlay coordinates.
          if case .none = self.beforeOverlay {
            self.beforeOverlay = self.leavingBefore ?? (nil, true)
          }
          if useCompareOverlay {
            self.compareOverlayFrom = self.compareLayerPlace()
            self.setOverlayRegistered(false)
            self.setRenderingScale(nil, atFit: true)
          } else if let _ = self.overlayZone() {
            self.overlayFrom = self.layerPlace()
            self.setOverlayRegistered(true)
          } else {
            self.setRenderingScale(nil, atFit: true)
          }
        } else {
          self.overlayScrollStart = (self.parsePane?.scrollLeft ?? 0, self.parsePane?.scrollTop ?? 0)
          self.beforeOverlay = self.capturedZoomBeforeOverlay()
          if useCompareOverlay {
            self.editionBefore = nil
            self.compareOverlayScrollStart = (self.compareParsePane?.scrollLeft ?? 0, self.compareParsePane?.scrollTop ?? 0)
            self.compareOverlayFrom = self.compareLayerPlace()
            if let from = self.compareOverlayFrom, let paneBox = self.compareParsePane?.getBoundingClientRect() {
              self.compareOverlayBefore = (from.zoom, from.x - paneBox.x, from.y - paneBox.y)
            } else {
              self.compareOverlayBefore = nil
            }
            self.setOverlayRegistered(false)
            self.setRenderingScale(nil, atFit: true)
          } else if let _ = self.overlayZone() {
            // Laid by the page's text block, from what the text shows now,
            // the pane's zoom and scroll kept for the way back; the image
            // leaving from what it shows.
            // The edition leaves from where the reader had it, in its pane,
            // and comes back there; the image stays as its pane shows it.
            self.compareOverlayScrollStart = (0, 0)
            self.overlayFrom = self.layerPlace()
            if let from = self.overlayFrom, let paneBox = self.parsePane?.getBoundingClientRect() {
              self.editionBefore = (from.zoom, from.x - paneBox.x, from.y - paneBox.y)
            }
            self.setOverlayRegistered(true)
          } else {
            // Without one, the text fits its whole page and the scan stays
            // as the reader left it.
            self.compareOverlayScrollStart = (0, 0)
            self.editionBefore = nil
            self.setRenderingScale(nil, atFit: true)
          }
        }
      } else if !on, let before = self.beforeOverlay {
        self.leavingBefore = before
        self.overlayZoomStart = self.currentZoom()
        self.overlayExitScrollStart = (self.parsePane?.scrollLeft ?? 0, self.parsePane?.scrollTop ?? 0)
        self.overlayZoomBegan = window.performance.now()
        self.overlayLeaving = true
        if useCompareOverlay {
          self.compareOverlayFrom = self.compareLayerPlace()
          self.setRenderingScale(before.scale, atFit: before.atFit)
        } else if self.overlayRegistered {
          // The panes slide apart at the zoom the reader chose in the
          // overlay, each keeping the spot the reader was looking at
          // (user, 2026-10-14); never zoomed there, the text to its own
          // pane's fit (user, 2026-10-17).
          // The edition slides from where it lies on the image back to
          // where the reader had it (`editionBefore`); the image stays.
          self.overlayFrom = self.layerPlace()
        } else {
          self.setRenderingScale(before.scale, atFit: before.atFit)
        }
        self.beforeOverlay = nil
      }
      self.overlayOn = on
      self.showFind()
      self.reflectSyncApplies()
      self.fadeOverlay()
      if on && self.parseDiffOverlayActive {
        self.invalidateStructure()
      }
      self.scheduleZoom()
      self.overlayMotion += 1
      let ticket = self.overlayMotion
      self.overlayPanes = (-1, -1, -1, -1)
      @Sendable func frame(_ stableCount: Int) {
        guard self.overlayOn == on, self.overlayMotion == ticket, self.isInDocument else { return }
        self.applyZoom(about: nil)
        // Run until the motion has, and both panes' own moves with it (their
        // CSS transition starts a frame later): its end is then exact. Use a
        // 0.1px epsilon with two consecutive stable frames so 120Hz ease-in-out
        // tails never finish early while a generous deadline caps fractional-DPR jitter.
        let box = self.root.querySelector(".artifact-markup-viewport")?.getBoundingClientRect()
        let frameBox = self.root.querySelector(".artifact-object")?.getBoundingClientRect()
        let size = (box?.width ?? 0, box?.height ?? 0, frameBox?.width ?? 0, frameBox?.height ?? 0)
        let moving = abs(size.0 - self.overlayPanes.0) > 0.1 || abs(size.1 - self.overlayPanes.1) > 0.1
          || abs(size.2 - self.overlayPanes.2) > 0.1 || abs(size.3 - self.overlayPanes.3) > 0.1
        self.overlayPanes = size
        let nextStable = (self.overlayProgress >= 1 && !moving) ? stableCount + 1 : 0
        let overdue = window.performance.now() - self.overlayZoomBegan >= OverlayMotion.milliseconds * 3
        if (self.overlayProgress < 1 || moving || nextStable < 2) && !overdue {
          _ = window.requestAnimationFrame { frame(nextStable) }
        } else if !on {
          // The panes apart at their normal sizes: keep `data-overlay-registered="true"`
          // (`overflow: hidden`) while resizing `scaleBox` so classic scrollbars cannot
          // pop in and deadlock `clientWidth`/`clientHeight` before releasing registration.
          self.overlayLeaving = false
          // The fade done with (`fadeOverlay`: none once off has run); the
          // XML's stand-in gone, the column's own code shown.
          self.fadeOverlay()
          self.xmlHandoff(false)
          // The XML that put it away shown now it has landed.
          if self.rawVisible { self.showLayers() }
          let registered = self.overlayRegistered
          self.clearOverlayRegistrationState()
          self.compareOverlayFrom = nil
          self.compareOverlayBefore = nil
          self.clearCompareOverlayTransform()
          // Sync the Frame canvas to its final split-pane dimensions before
          // reading its live region so Parse never aligns against a stale size.
          self.shownFrame?.syncViewport()
          if self.syncs {
            if let layer = self.shownLayer(), self.hasParseContent(layer) {
              self.setRenderingScale(nil, atFit: true)
            }
            self.applyZoom(about: nil)
            if let region = self.shownFrame?.region {
              self.applyMatchText(frameRegion: region)
            } else {
              self.matchFrame()
            }
            // Re-verify one frame later in case a browser settles a final
            // subpixel transition or scrollbar clamp after the last rAF.
            let exitGesture = self.parseGestureGeneration
            _ = window.requestAnimationFrame { [self] in
              guard self.overlayMotion == ticket, !self.overlayOn, !self.overlayLeaving,
                self.syncs, self.isInDocument,
                self.parseGestureGeneration == exitGesture,
                self.panStart == nil, !self.pendingFrameMatch
              else { return }
              self.shownFrame?.syncViewport()
              if let region = self.shownFrame?.region {
                if region.scale <= Self.wholeScale {
                  self.setRenderingScale(nil, atFit: true)
                  self.applyZoom(about: nil)
                  if let pane = self.parsePane {
                    pane.scrollLeft = 0
                    pane.scrollTop = 0
                    self.matchedScroll = (0, 0)
                  }
                } else {
                  self.applyMatchText(frameRegion: region)
                }
              }
            }
          } else if registered, !self.codeShown {
            if let before = self.leavingBefore {
              self.setRenderingScale(before.scale, atFit: before.atFit)
            } else {
              self.setRenderingScale(nil, atFit: true)
            }
            self.applyZoom(about: nil)
            if let pane = self.parsePane {
              if self.storedScale().atFit {
                pane.scrollLeft = 0
                pane.scrollTop = 0
              } else {
                pane.scrollLeft = self.overlayScrollStart.x
                pane.scrollTop = self.overlayScrollStart.y
              }
              self.matchedScroll = (pane.scrollLeft, pane.scrollTop)
            }
          } else if self.compareActive && !self.codeShown {
            self.applyZoom(about: nil)
            if let pane = self.parsePane {
              pane.scrollLeft = self.overlayScrollStart.x
              pane.scrollTop = self.overlayScrollStart.y
              self.matchedScroll = (pane.scrollLeft, pane.scrollTop)
            }
            self.applyCompareZoom(about: nil)
            if self.compareSyncs {
              self.matchCompareToParse()
            } else if let comparePane = self.compareParsePane {
              comparePane.scrollLeft = self.compareOverlayScrollStart.x
              comparePane.scrollTop = self.compareOverlayScrollStart.y
              self.matchedCompareScroll = (comparePane.scrollLeft, comparePane.scrollTop)
            }
          } else {
            self.applyZoom(about: nil)
          }
          self.root.setAttribute(data("overlay-registered"), "false")
          self.reflectSyncApplies()
          self.drawStructure()
          self.leavingBefore = nil
          self.editionBefore = nil
          self.overlayPage = ""
          self.overlayMoved = false
        } else {
          // Back on the scan: an edition that faded out as a pane took its
          // place has faded back in (`overlayAside`).
          self.root.removeAttribute(data("overlay-put-away"))
          if self.parseDiffOverlayActive {
            self.syncCompareParseOverlay(scrollOnly: false)
            self.drawStructure()
          }
        }
      }
      _ = window.requestAnimationFrame { frame(0) }
    }

    /// The edition's place before the overlay, in its pane (its zoom, and
    /// its layer's top-left from the pane's box's): where overlay off
    /// slides it back to (user, 2026-10-28).
    private var editionBefore: (zoom: Double, x: Double, y: Double)?
    /// The edition's stored zoom before the overlay, put back once it has
    /// slid home.
    private var leavingBefore: (scale: Double?, atFit: Bool)?

    /// The edition laid on the image (user, 2026-10-28: the image stays
    /// as its pane shows it; the edition slides and zooms onto the image's
    /// text block): the layer's zoom and its top-left in the window that
    /// set its rendered text block where registration lays the scan's
    /// (`OverlayRegistration.laid`, taken the other way): at the type's
    /// scale, the image's zoom over the rendered em per scan pixel; across
    /// by the edge the block is set from (`overlayTarget.anchor`); down
    /// the page by the text block's top and the lines' median baseline
    /// (`registrationShift`), which moves the edition, never the image.
    /// Nil where the image has no place yet or the page no text block.
    private func editionOnFrame(_ layer: DOM.Element, compare: Bool = false) -> (zoom: Double, x: Double, y: Double)? {
      let frame = compare ? shownCompareFrame : shownFrame
      let activePage = compare
        ? root.querySelector(".artifact-compare-parse .tei-page[data-active='true']")
        : root.querySelector(".artifact-markup .tei-page[data-active='true']")
      guard let placement = frame?.placement, let zone = overlayZone(in: activePage),
        let measured = textBlock(in: layer, drawnAt: compare ? currentCompareZoom() : currentZoom(), compare: compare),
        measured.count == 4, measured[2] > measured[0], measured[3] > measured[1]
      else { return nil }
      let target = compare ? compareOverlayTarget : overlayTarget
      let shiftState = compare ? compareRegistrationShift : registrationShift
      let corners = (0..<8).map { zone[$0] / Self.zoneExtent * ($0 % 2 == 0 ? placement.width : placement.height) }
      let across = ((corners[2] - corners[0]) * (corners[2] - corners[0]) + (corners[3] - corners[1]) * (corners[3] - corners[1])).squareRoot()
      let down = ((corners[6] - corners[0]) * (corners[6] - corners[0]) + (corners[7] - corners[1]) * (corners[7] - corners[1])).squareRoot()
      guard across > 0, down > 0 else { return nil }
      let scanEm = OverlayRegistration.scanEm(activePage?.getAttribute(data("scan-em")) ?? "", width: placement.width)
      // The layer's pixels per scan pixel at its zoom 1: the type's scale.
      let typeScale = scanEm > 0 && target.em > 0 ? target.em / scanEm : 0
      let zoom: Double
      if typeScale > 0 {
        zoom = placement.zoom / typeScale
      } else if target.axis.isVertical {
        if target.spans {
          zoom = down * placement.zoom / (measured[3] - measured[1])
        } else {
          zoom = across * placement.zoom / (measured[2] - measured[0])
        }
      } else if target.spans {
        zoom = across * placement.zoom / (measured[2] - measured[0])
      } else {
        zoom = down * placement.zoom / (measured[3] - measured[1])
      }
      guard zoom > 0 else { return nil }
      // The scan's text block's top edge on screen.
      let width = across * placement.zoom
      let left = placement.x + placement.panX + corners[0] * placement.zoom
      let top = placement.y + placement.panY + corners[1] * placement.zoom
      let anchor: OverlayAnchor
      if target.axis.isRightToLeftColumns {
        anchor = .right
      } else if target.axis.isVertical {
        anchor = .left
      } else if typeScale <= 0 && target.spans {
        anchor = target.axis.isHorizontalRTL ? .right : .left
      } else {
        anchor = target.anchor
      }
      let x: Double
      switch anchor {
      case .left: x = left - measured[0] * zoom
      case .right: x = left + width - measured[2] * zoom
      case .center: x = left + width / 2 - (measured[0] + measured[2]) / 2 * zoom
      }
      let read = !stringIsEmpty(target.page) && stringEquals(shiftState.key, target.page)
      let shift = read ? (shiftState.dx, shiftState.dy) : (0, 0)
      return (zoom, x - shift.0 * zoom, top - (measured[1] + shift.1) * zoom)
    }

    private func laid(
      _ box: [Double], zone: [Double], size: (width: Double, height: Double), unit: Double = 1, compare: Bool = false
    ) -> [Double] {
      let activePage = compare
        ? root.querySelector(".artifact-compare-parse .tei-page[data-active='true']")
        : root.querySelector(".artifact-markup .tei-page[data-active='true']")
      let target = compare ? compareOverlayTarget : overlayTarget
      let shiftState = compare ? compareRegistrationShift : registrationShift
      let scanEm = OverlayRegistration.scanEm(activePage?.getAttribute(data("scan-em")) ?? "", width: size.width)
      let typeScale = scanEm > 0 && target.em > 0 ? target.em * unit / scanEm : 0
      var laid = OverlayRegistration.laid(
        box, zone: zone, size: size, spans: target.spans, typeScale: typeScale, anchor: target.anchor,
        axis: target.axis)
      // By its lines (`registrationShift`), once the page's structure has read them.
      if laid.count == 4, !stringIsEmpty(target.page), stringEquals(shiftState.key, target.page) {
        laid[0] += shiftState.dx * unit
        laid[2] += shiftState.dx * unit
        laid[1] += shiftState.dy * unit
        laid[3] += shiftState.dy * unit
      }
      return laid
    }

    private var registrationShift: (key: String, dx: Double, dy: Double) = ("", 0, 0)
    private var structureGeneration = 0
    private var compareRegistrationShift: (key: String, dx: Double, dy: Double) = ("", 0, 0)
    private var compareStructureGeneration = 0
    private var comparisonUnavailable = false
    private var compareComparisonUnavailable = false
    private var unavailableStructureKey = ""
    private var compareUnavailableStructureKey = ""
    private var comparisonUnavailableReflected = false

    private func setComparisonUnavailable(_ unavailable: Bool, compare: Bool, key: String = "") {
      if compare {
        compareComparisonUnavailable = unavailable
        compareUnavailableStructureKey = unavailable ? key : ""
      } else {
        comparisonUnavailable = unavailable
        unavailableStructureKey = unavailable ? key : ""
      }
      let active = comparisonUnavailable || compareComparisonUnavailable
      guard active != comparisonUnavailableReflected else { return }
      comparisonUnavailableReflected = active
      if active {
        root.setAttribute(data("comparison-unavailable"), "true")
        root.querySelector(".artifact-overlay-toggle")?.setAttribute(data("comparison-unavailable"), "true")
      } else {
        root.removeAttribute(data("comparison-unavailable"))
        root.querySelector(".artifact-overlay-toggle")?.removeAttribute(data("comparison-unavailable"))
      }
    }

    private func invalidateStructure() {
      structure = nil
      registrationShift = ("", 0, 0)
      setComparisonUnavailable(false, compare: false)
      structureGeneration += 1
    }

    private func invalidateCompareStructure() {
      compareStructure = nil
      compareRegistrationShift = ("", 0, 0)
      setComparisonUnavailable(false, compare: true)
      compareStructureGeneration += 1
    }

    /// The shown layer's size unzoomed, its scale box's.
    private func naturalSize(of layer: DOM.Element) -> (width: Double, height: Double)? {
      let zoom = currentZoom()
      guard zoom > 0, let box = layer.getBoundingClientRect() else { return nil }
      return (box.width / zoom, box.height / zoom)
    }

    /// The shown canvas's image size in its pixels, nil until known.
    private var shownFrameSize: (width: Double, height: Double)? {
      guard frameIndex < frameWidths.count, frameIndex < frameHeights.count, frameWidths[frameIndex] > 0,
        frameHeights[frameIndex] > 0
      else { return nil }
      return (Double(frameWidths[frameIndex]), Double(frameHeights[frameIndex]))
    }

    /// The space a zone's corners are in, over the whole image.
    private static let zoneExtent = 1000.0

    private func clearOverlayRegistrationState() {
      overlayRegistered = false
      overlayFrom = nil
      overlayWarp = nil
      overlayPanState = nil
      for scaleBox in root.querySelectorAll(".artifact-markup [data-page-scale='true']") {
        _ = scaleBox.style.removeProperty("transform")
        _ = scaleBox.style.removeProperty("transform-origin")
      }
    }

    private func setOverlayRegistered(_ registered: Bool) {
      if registered {
        overlayRegistered = true
        root.setAttribute(data("overlay-registered"), "true")
      } else {
        clearOverlayRegistrationState()
        root.setAttribute(data("overlay-registered"), "false")
      }
    }

    /// The overlay's fade on its one clock and curve (user, 2026-10-14):
    /// coming on, the scan fades out under the text and the structure's
    /// lines fade in; going off, the reverse; the text itself never fades.
    /// `--artifact-overlay-progress` (0 the scan alone, 1 the structure
    /// alone) on the viewer while it runs or rests, none once off has run.
    private func fadeOverlay() {
      guard overlayOn || overlayLeaving else {
        root.removeAttribute(data("overlay-fading"))
        _ = root.style.removeProperty("--artifact-overlay-progress")
        return
      }
      root.setAttribute(data("overlay-fading"), "true")
      root.style.setProperty(
        "--artifact-overlay-progress", doubleToString(overlayOn ? overlayProgress : 1 - overlayProgress))
    }

    /// The overlay's motion so far, on its curve: 0 to 1.
    private var overlayProgress: Double {
      if window.matchMedia("(prefers-reduced-motion: reduce)") { return 1 }
      return OverlayMotion.eased((window.performance.now() - overlayZoomBegan) / OverlayMotion.milliseconds)
    }

    /// The shown layer's place in the window and its zoom.
    private func layerPlace() -> (zoom: Double, x: Double, y: Double)? {
      guard let box = shownLayer()?.getBoundingClientRect() else { return nil }
      return (currentZoom(), box.x, box.y)
    }

    /// The shown page's text block on its scan (`TEIView`'s
    /// `data-text-block`): its four corners, x and y in turn, in the 0–1000
    /// space; nil where it was not measured.
    private func overlayZone(in pageOverride: DOM.Element? = nil) -> [Double]? {
      guard let page = pageOverride ?? root.querySelector(".artifact-markup .tei-page[data-active='true']"),
        let text = page.getAttribute(data("text-block")), !stringIsEmpty(text)
      else { return nil }
      var values: [Double] = []
      for point in stringSplit(text, separator: " ") {
        for value in stringSplit(point, separator: ",") {
          guard let number = parseDouble(value) else { return nil }
          values.append(number)
        }
      }
      return values.count == 8 ? values : nil
    }

    /// The scan box matching `textBlock` for pane sync only. A figure
    /// supplies the anchor even when the page has no measured text block.
    private func figureUnionZone(in pageOverride: DOM.Element? = nil) -> [Double]? {
      guard let page = pageOverride ?? root.querySelector(".artifact-markup .tei-page[data-active='true']") else {
        return nil
      }
      var bounds = InkExtent()
      func include(_ box: [Double]) {
        guard box[0] >= 0, box[1] >= 0, box[2] <= Self.zoneExtent, box[3] <= Self.zoneExtent else { return }
        bounds.take(left: box[0], top: box[1], right: box[2], bottom: box[3])
      }
      figures: for figure in page.querySelectorAll(".tei-figure[data-zone]") {
        var values: [Double] = []
        for point in stringSplit(figure.getAttribute(data("zone")) ?? "", separator: " ") {
          for value in stringSplit(point, separator: ",") where !stringIsEmpty(value) {
            guard let number = parseDouble(value) else { continue figures }
            values.append(number)
          }
        }
        if values.count == 4 {
          include(values)
        } else if values.count == 8, let box = OverlayRegistration.polygonBox(values) {
          include(box)
        }
      }
      guard bounds.box != nil else { return nil }
      // A spine also sets lettering between its ornaments. Include its
      // anchored text in the same extent as the rendered ink.
      let block = page.querySelector(".tei-text-block") ?? page
      if block.querySelector(".tei-line:not(.tei-figure):not(.tei-line-gap)") != nil {
        // TEIView marks element indices only when word marking is enabled.
        let marked = block.querySelector("[data-gloss-element]:not(.tei-figure)") != nil
        for element in OverlayRegistration.parseElementZones(page.getAttribute(data("element-zones")) ?? "") {
          if marked {
            let selector = stringJoin(["[data-gloss-element='", intToString(element.elementIndex), "']"], separator: "")
            guard block.querySelector(selector) != nil else { continue }
          }
          for box in element.boxes { include(box) }
        }
      }
      return [bounds.left, bounds.top, bounds.right, bounds.top, bounds.right, bounds.bottom, bounds.left, bounds.bottom]
    }

    /// The page's rendered text block in the window: the ink box of all
    /// its type area sets—its text (`InkExtent`: its glyphs' ink, not their
    /// font boxes nor a line's trailing letter-spacing), its rules, its
    /// figures and its printed boxes (those that draw a border)—as its four
    /// corners clockwise from the top-left, x and y in turn, within the
    /// type area's measure. The scan's
    /// zone is the box around all the page prints and holds in writing, as
    /// the edition sets it all in its type area (user, 2026-10-14). Measured
    /// once a page in the layer's own pixels (`overlayTarget`) and placed
    /// where the layer now is, so the overlay's motion reads no text a
    /// frame. gnorium-python's `layout_preview` measures the same box, rule
    /// for rule, on the explication's render (`_TEXT_BLOCK`): a change here
    /// is made there too.
    private func renderedTextBlock(in layer: DOM.Element) -> [Double]? {
      guard let box = layer.getBoundingClientRect(), let measured = textBlock(in: layer, drawnAt: currentZoom()) else {
        return nil
      }
      let zoom = currentZoom()
      let left = box.x + measured[0] * zoom
      let top = box.y + measured[1] * zoom
      let right = box.x + measured[2] * zoom
      let bottom = box.y + measured[3] * zoom
      return [left, top, right, top, right, bottom, left, bottom]
    }

    /// The page's rendered text block (`renderedTextBlock`) in its layer's
    /// own pixels (left, top, right, bottom), the layer drawn at `zoom`:
    /// measured once a page and kept (`overlayTarget` / `compareOverlayTarget`).
    private func textBlock(in layer: DOM.Element, drawnAt stated: Double, compare: Bool = false) -> [Double]? {
      guard let page = layer.closest(".tei-page"), let box = layer.getBoundingClientRect(), box.width > 0 else {
        return nil
      }
      // The scale it is drawn at, its box over its own width: what it is
      // measured in, kept for the page. The zoom its attribute states can
      // run ahead of its transform (a page turned to, measured before its
      // scale is set), and a box kept in it was off by their ratio (the
      // title page's 2.5 times, user 2026-10-28: the panes' sync zoomed
      // the image far past the text).
      let zoom = layer.offsetWidth > 0 ? box.width / layer.offsetWidth : stated
      let id = pageCacheKey(page: page, layer: layer)
      let cached = compare ? compareOverlayTarget : overlayTarget
      if !stringEquals(cached.page, id) || cached.box.count != 4 {
        let textBlockElement = layer.querySelector(".tei-text-block") ?? layer
        let blockAxis = writingAxis(of: textBlockElement)
        // Its em in its own pixels (a transform scales the layer, never its
        // type): the registration's type scale (`laid`).
        let em = pixels(window.getComputedStyle(textBlockElement).getPropertyValue("font-size"))
        // A derived text block (a page with no main text: the work's type area
        // placed on its scan, gnorium-python `layout_measure.derived_corners`)
        // is the type area itself, laid on it whole; its marginalia keep their
        // measured offsets from it.
        if let derived = page.getAttribute(data("text-block-derived")), stringEquals(derived, "true"),
          textBlockElement.id != layer.id, let edges = textBlockElement.getBoundingClientRect(), zoom > 0
        {
          let derivedAnchor: OverlayAnchor = blockAxis.isRightToLeftColumns
            ? .right : (blockAxis.isVertical ? .left : .center)
          let built = OverlayTarget(
            page: id,
            box: [
              (edges.left - box.x) / zoom, (edges.top - box.y) / zoom, (edges.right - box.x) / zoom,
              (edges.bottom - box.y) / zoom,
            ],
            spans: true,
            em: em,
            anchor: derivedAnchor,
            axis: blockAxis
          )
          if compare { compareOverlayTarget = built } else { overlayTarget = built }
          return built.box
        }
        // A figure's image, not yet loaded where it loads lazily, is
        // measured again once it has (as a drawing once inlined).
        for image in textBlockElement.querySelectorAll(".tei-figure-image:not([data-measured-on-load])") {
          image.setAttribute(data("measured-on-load"), "true")
          watchFigureLoadOnce(image) { [self] in
            if compare {
              self.compareOverlayTarget = OverlayTarget()
              self.invalidateCompareStructure()
              self.scheduleCompareOverlay()
            } else {
              self.overlayTarget = OverlayTarget()
              self.invalidateStructure()
              self.scheduleZoom()
            }
          }
        }
        var ink = InkExtent()
        // How each line is set (`StructureAlignment`, as the structure's
        // edition rows read it): the edge the scan is laid on across
        // (`OverlayRegistration.anchor`).
        var alignments: [StructureAlignment] = []
        if let context = measurementContext() {
          let walker = document.createTreeWalker(textBlockElement, DOM.NodeFilter.SHOW_TEXT)
          let range = document.createRange()
          while let next = walker.nextNode() {
            guard let node = next as? DOM.Text, let parent = node.parentElement else { continue }
            let lines = inkLines(of: node, in: parent, context: context, range: range)
            for line in lines {
              ink.take(left: line.left, top: line.top, right: line.right, bottom: line.bottom)
            }
            let alignment = Self.alignment(of: window.getComputedStyle(parent))
            for _ in lines { alignments.append(alignment) }
          }
        }
        for drawn in textBlockElement.querySelectorAll(".tei-rule, .tei-figure-image, .tei-figure-drawing > svg, .tei-box") {
          // A box draws ink only where it draws a border: one that sets
          // its lines' margins or measure alone draws nothing.
          if drawn.classList.contains("tei-box") && !drawsBorder(drawn) { continue }
          if let rect = drawn.getBoundingClientRect() {
            ink.take(left: rect.left, top: rect.top, right: rect.right, bottom: rect.bottom)
          }
        }
        // Never wider than the type area: a line set wider than its measure
        // (a face wider than the print's) runs past it, and the scan's text
        // block is the measure's. A block whose ink reaches both of the
        // type area's sides within a word space of its face (its lines
        // justified to the measure) spans it (`laid`). In vertical writing
        // modes the inline measure runs along Y, so clamp and test top/bottom.
        var spans = false
        if textBlockElement.id != layer.id, let edges = textBlockElement.getBoundingClientRect() {
          let style = window.getComputedStyle(textBlockElement)
          if blockAxis.isVertical {
            ink.top = max(ink.top, edges.top)
            ink.bottom = min(ink.bottom, edges.bottom)
          } else {
            ink.left = max(ink.left, edges.left)
            ink.right = min(ink.right, edges.right)
          }
          if let context = measurementContext() {
            context.font = stringJoin(
              [
                style.getPropertyValue("font-style"),
                style.getPropertyValue("font-weight"),
                style.getPropertyValue("font-size"),
                style.getPropertyValue("font-family"),
              ], separator: " ")
            context.fontStretch = style.getPropertyValue("font-stretch")
            context.direction = blockAxis.isHorizontalRTL ? "rtl" : "ltr"
            let space = context.measureText(" ").width * zoom
            if blockAxis.isVertical {
              spans = ink.top - edges.top <= space && edges.bottom - ink.bottom <= space
            } else {
              spans = ink.left - edges.left <= space && edges.right - ink.right <= space
            }
          }
        }
        guard let measured = ink.box, zoom > 0 else { return nil }
        let built = OverlayTarget(
          page: id,
          box: [
            (measured[0] - box.x) / zoom, (measured[1] - box.y) / zoom, (measured[2] - box.x) / zoom,
            (measured[3] - box.y) / zoom,
          ],
          spans: spans,
          em: em,
          anchor: OverlayRegistration.anchor(alignments),
          axis: blockAxis
        )
        if compare { compareOverlayTarget = built } else { overlayTarget = built }
        return built.box
      }
      return cached.box
    }

    /// The edges a line is set by, from its element's computed text-align
    /// and direction (gnorium-python `layout_preview._LINES`).
    static func alignment(of style: ComputedStyle) -> StructureAlignment {
      let align = style.getPropertyValue("text-align")
      let rightToLeft = stringEquals(style.getPropertyValue("direction"), "rtl")
      return stringEquals(align, "justify") ? .justified
        : stringEquals(align, "center") ? .center
        : stringEquals(align, "right") || (stringEquals(align, "end") && !rightToLeft)
          || (stringEquals(align, "start") && rightToLeft) ? .right : .left
    }

    /// Whether an element draws a border on any side: a style other than
    /// none, at a width.
    private func drawsBorder(_ element: DOM.Element) -> Bool {
      let style = window.getComputedStyle(element)
      for side in ["top", "right", "bottom", "left"] {
        let drawn = !stringEquals(
          style.getPropertyValue(stringJoin(["border-", side, "-style"], separator: "")), "none")
        if drawn,
          let width = parseDouble(
            stringReplace(style.getPropertyValue(stringJoin(["border-", side, "-width"], separator: "")), "px", "")),
          width > 0
        {
          return true
        }
      }
      return false
    }

    /// A text node's ink (`InkExtent`), line by line: on each line it is
    /// set on, its font box as drawn less the font's ascent and descent and
    /// plus its glyphs' (`measureText` in the node's computed font), and
    /// across from its first and last glyphs' ink—a glyph a code point that
    /// is no space, tab or line end. The node's own lines where it is set on
    /// one; else its glyphs grouped by the line each is set on.
    private func measureInk(
      of node: DOM.Text, in parent: DOM.Element, context: DOM.CanvasRenderingContext2D, range: DOM.Range,
      into ink: inout InkExtent
    ) {
      for line in inkLines(of: node, in: parent, context: context, range: range) {
        ink.take(left: line.left, top: line.top, right: line.right, bottom: line.bottom)
      }
    }

    /// A text node's ink line by line (`measureInk`'s rule), each line's box
    /// in the window.
    private func inkLines(
      of node: DOM.Text, in parent: DOM.Element, context: DOM.CanvasRenderingContext2D, range: DOM.Range
    ) -> [StructureRow] {
      inkLinesWithText(of: node, in: parent, context: context, range: range).map { $0.row }
    }

    /// Snapshot- and generation-pinned cache key shared across `WordLinks`,
    /// `Structure`, `OverlayTarget`, and `registrationShift`.
    private func pageCacheKey(page: DOM.Element, layer: DOM.Element) -> String {
      OverlayRegistration.cacheKey(
        serviceID: page.getAttribute(data("service-id")) ?? "",
        layer: layer.getAttribute(data("layer")) ?? "",
        snapshot: page.getAttribute(data("page-snapshot")) ?? "",
        paneGen: page.getAttribute(data("pane-gen")) ?? "")
    }

    /// Resolves the computed writing axis and direction of an element, falling
    /// back to its structural `.tei-page-text`, `.tei-text-block`, or
    /// non-inline `[dir]` wrapper when `writing-mode` or `dir` is scoped inside
    /// a page container. Never allows inline `<bdi>` / `.tei-lang-span` phrases
    /// to classify a horizontal layer as vertical.
    private func writingAxis(of element: DOM.Element) -> InkExtent.WritingAxis {
      let ownStyle = window.getComputedStyle(element)
      let own = InkExtent.WritingAxis.from(
        cssWritingMode: ownStyle.getPropertyValue("writing-mode"),
        direction: ownStyle.getPropertyValue("direction"))
      if own.isVertical { return own }
      if let pageText = element.querySelector(":scope > .tei-page-text") {
        let ptStyle = window.getComputedStyle(pageText)
        let pt = InkExtent.WritingAxis.from(
          cssWritingMode: ptStyle.getPropertyValue("writing-mode"),
          direction: ptStyle.getPropertyValue("direction"))
        if pt.isVertical || pt.isHorizontalRTL { return pt }
      }
      if let textBlock = element.querySelector(":scope > .tei-text-block, :scope > .tei-page-text > .tei-text-block") {
        let tbStyle = window.getComputedStyle(textBlock)
        let tb = InkExtent.WritingAxis.from(
          cssWritingMode: tbStyle.getPropertyValue("writing-mode"),
          direction: tbStyle.getPropertyValue("direction"))
        if tb.isVertical || tb.isHorizontalRTL { return tb }
      }
      if !own.isHorizontalRTL,
        let dirRoot = element.querySelector(
          ":scope > [dir]:not(bdi):not(.tei-lang-span), :scope > .tei-text-block > [dir]:not(bdi):not(.tei-lang-span), :scope > .tei-page-text > [dir]:not(bdi):not(.tei-lang-span)")
      {
        let dirStyle = window.getComputedStyle(dirRoot)
        let sub = InkExtent.WritingAxis.from(
          cssWritingMode: dirStyle.getPropertyValue("writing-mode"),
          direction: dirStyle.getPropertyValue("direction"))
        if sub.isHorizontalRTL { return sub }
      }
      return own
    }

    /// Resolves whether an element's layout direction is right-to-left, falling
    /// back to its descendant `.tei-text-block` or `[dir]` wrapper when scoped there.
    private func isRightToLeft(of element: DOM.Element) -> Bool {
      if writingAxis(of: element).isHorizontalRTL { return true }
      if stringEquals(window.getComputedStyle(element).getPropertyValue("direction"), "rtl") {
        return true
      }
      if let textBlock = element.querySelector(".tei-text-block"),
        stringEquals(window.getComputedStyle(textBlock).getPropertyValue("direction"), "rtl")
      {
        return true
      }
      return false
    }

    private func inkLinesWithText(
      of node: DOM.Text, in parent: DOM.Element, context: DOM.CanvasRenderingContext2D, range: DOM.Range
    ) -> [(row: StructureRow, text: String)] {
      var found: [(row: StructureRow, text: String)] = []
      let bytes = Array(node.data.utf8)
      // Step by grapheme clusters in UTF-16 code units (the range's) and
      // UTF-8 bytes (its text's) so combining marks, variation selectors,
      // ZWJ sequences, and virama/coeng conjuncts stay attached to their base.
      let glyphs = InkExtent.graphemeClusters(in: node.data)
      guard !glyphs.isEmpty else { return [] }
      func drawn(_ start: Int, _ end: Int) -> DOM.Rect? {
        range.setStart(node, start)
        range.setEnd(node, end)
        return range.getBoundingClientRect()
      }
      func drawnClientRects(_ start: Int, _ end: Int) -> [InkExtent.MeasuredRect] {
        range.setStart(node, start)
        range.setEnd(node, end)
        return range.getClientRects()
          .filter { $0.width > 0 && $0.height > 0 }
          .map { InkExtent.MeasuredRect(left: $0.left, top: $0.top, right: $0.right, bottom: $0.bottom) }
      }
      func text(_ from: Int, _ to: Int) -> String {
        String(decoding: bytes[from..<to], as: UTF8.self)
      }
      let style = window.getComputedStyle(parent)
      let cssDirection = style.getPropertyValue("direction")
      let cssWritingMode = style.getPropertyValue("writing-mode")
      let cssTextOrientation = style.getPropertyValue("text-orientation")
      let isRTL = stringEquals(cssDirection, "rtl")
      let axis = InkExtent.WritingAxis.from(
        cssWritingMode: cssWritingMode, direction: cssDirection)
      context.font = stringJoin(
        [
          style.getPropertyValue("font-style"),
          style.getPropertyValue("font-weight"),
          style.getPropertyValue("font-size"),
          style.getPropertyValue("font-family"),
        ], separator: " ")
      context.fontStretch = style.getPropertyValue("font-stretch")
      context.fontVariantCaps = style.getPropertyValue("font-variant-caps")
      context.fontKerning = style.getPropertyValue("font-kerning")
      context.direction = isRTL ? "rtl" : "ltr"
      let complexShaping = BidiRunMeasurement.requiresComplexShaping(bytes)
      range.setStart(node, 0)
      range.setEnd(node, node.length)
      if axis.isVertical {
        let boxes = range.getClientRects().filter { $0.width > 0 && $0.height > 0 }
        let clientRects = boxes.map {
          InkExtent.MeasuredRect(left: $0.left, top: $0.top, right: $0.right, bottom: $0.bottom)
        }
        guard !clientRects.isEmpty else { return [] }
        let oneLine = InkExtent.isSingleLine(clientRects, axis: axis)
        var runs: [InkExtent.GlyphRun] = []
        if oneLine, let firstGlyph = glyphs.first, let lastGlyph = glyphs.last {
          if glyphs.count == 1 {
            if let rect = drawn(firstGlyph.start, firstGlyph.end), rect.width > 0, rect.height > 0 {
              let measured = InkExtent.MeasuredRect(
                left: rect.left, top: rect.top, right: rect.right, bottom: rect.bottom)
              runs = [
                InkExtent.GlyphRun(
                  start: firstGlyph.start, end: firstGlyph.end,
                  from: firstGlyph.from, to: firstGlyph.to,
                  firstRect: measured, lastRect: measured)
              ]
            }
          } else if let firstDOM = drawn(firstGlyph.start, firstGlyph.end),
            let lastDOM = drawn(lastGlyph.start, lastGlyph.end),
            firstDOM.width > 0, firstDOM.height > 0, lastDOM.width > 0, lastDOM.height > 0,
            firstDOM.left < lastDOM.right, lastDOM.left < firstDOM.right
          {
            let firstRect = InkExtent.MeasuredRect(
              left: firstDOM.left, top: firstDOM.top, right: firstDOM.right, bottom: firstDOM.bottom)
            let lastRect = InkExtent.MeasuredRect(
              left: lastDOM.left, top: lastDOM.top, right: lastDOM.right, bottom: lastDOM.bottom)
            runs = [
              InkExtent.GlyphRun(
                start: firstGlyph.start, end: lastGlyph.end,
                from: firstGlyph.from, to: lastGlyph.to,
                firstRect: firstRect, lastRect: lastRect)
            ]
          }
        }
        if runs.isEmpty {
          var measuredGlyphs: [(start: Int, end: Int, from: Int, to: Int, rect: InkExtent.MeasuredRect)] = []
          for glyph in glyphs {
            guard let rect = drawn(glyph.start, glyph.end), rect.width > 0, rect.height > 0 else { continue }
            measuredGlyphs.append(
              (
                glyph.start, glyph.end, glyph.from, glyph.to,
                InkExtent.MeasuredRect(left: rect.left, top: rect.top, right: rect.right, bottom: rect.bottom)
              ))
          }
          runs = InkExtent.groupGlyphs(measuredGlyphs, axis: axis)
        }
        for run in runs {
          let runRects = drawnClientRects(run.start, run.end)
          let domUnion = BidiRunMeasurement.visualUnion(of: runRects)
          guard let box: InkExtent.MeasuredRect = domUnion ?? drawn(run.start, run.end).map({
            InkExtent.MeasuredRect(left: $0.left, top: $0.top, right: $0.right, bottom: $0.bottom)
          }) else { continue }
          let slice = text(run.from, run.to)
          let runTop = min(box.top, min(run.firstRect.top, run.lastRect.top))
          let runBottom = max(box.bottom, max(run.firstRect.bottom, run.lastRect.bottom))
          guard runBottom > runTop, box.right > box.left else { continue }
          let upright = complexShaping
            || InkExtent.isUprightVerticalRun(
              slice, cssWritingMode: cssWritingMode, textOrientation: cssTextOrientation)
          let col: (left: Double, top: Double, right: Double, bottom: Double, baseline: Double)?
          if upright {
            col = InkExtent.verticalColumn(
              drawnLeft: box.left, drawnRight: box.right,
              firstGlyphTop: runTop, lastGlyphBottom: runBottom,
              upright: true)
          } else {
            let metrics = context.measureText(slice)
            col = InkExtent.verticalColumn(
              drawnLeft: box.left, drawnRight: box.right,
              firstGlyphTop: runTop, lastGlyphBottom: runBottom,
              fontAscent: metrics.fontBoundingBoxAscent, fontDescent: metrics.fontBoundingBoxDescent,
              inkAscent: metrics.actualBoundingBoxAscent, inkDescent: metrics.actualBoundingBoxDescent,
              upright: false)
          }
          guard let col else { continue }
          var row = StructureRow(left: col.left, top: col.top, right: col.right, bottom: col.bottom)
          row.baseline = col.baseline
          found.append((row, slice))
        }
        return found
      }
      let boxes = range.getClientRects().filter { $0.height > 0 }
      let clientRects = boxes.map {
        InkExtent.MeasuredRect(left: $0.left, top: $0.top, right: $0.right, bottom: $0.bottom)
      }
      guard !clientRects.isEmpty else { return [] }
      let hasBidi = BidiRunMeasurement.containsBidiOrRTL(bytes) || isRTL || boxes.count > 1
      let useDOMBounds = hasBidi || complexShaping
      let oneLine = !useDOMBounds && InkExtent.isSingleLine(clientRects, axis: axis)
      // Each line: its span (UTF-16, UTF-8), its rows, its visual leftmost and
      // rightmost glyphs, and visual union bounds of all client rects.
      var lines: [(
        start: Int, end: Int, from: Int, to: Int, top: Double, bottom: Double,
        visualLeft: Double, visualRight: Double,
        leftGlyph: (Int, Int, Double), rightGlyph: (Int, Int, Double)
      )] = []
      for (index, glyph) in glyphs.enumerated() {
        if oneLine && index > 0 && index < glyphs.count - 1 { continue }
        guard let rect = drawn(glyph.start, glyph.end), rect.height > 0 else { continue }
        let entry = (glyph.from, glyph.to, rect.left)
        if let last = lines.last, rect.top < last.bottom, last.top < rect.bottom {
          let i = lines.count - 1
          lines[i].start = min(lines[i].start, glyph.start)
          lines[i].end = max(lines[i].end, glyph.end)
          lines[i].from = min(lines[i].from, glyph.from)
          lines[i].to = max(lines[i].to, glyph.to)
          if rect.left < lines[i].visualLeft {
            lines[i].visualLeft = rect.left
            lines[i].leftGlyph = entry
          }
          if rect.right > lines[i].visualRight {
            lines[i].visualRight = rect.right
            lines[i].rightGlyph = entry
          }
          lines[i].top = min(lines[i].top, rect.top)
          lines[i].bottom = max(lines[i].bottom, rect.bottom)
        } else {
          lines.append((
            glyph.start, glyph.end, glyph.from, glyph.to, rect.top, rect.bottom,
            rect.left, rect.right, entry, entry
          ))
        }
      }
      for line in lines {
        guard let box = drawn(line.start, line.end) else { continue }
        let slice = text(line.from, line.to)
        let metrics = context.measureText(slice)
        let scale = InkExtent.scale(
          drawnHeight: box.height, fontAscent: metrics.fontBoundingBoxAscent,
          fontDescent: metrics.fontBoundingBoxDescent)
        if useDOMBounds {
          var left = line.visualLeft
          var right = line.visualRight
          let runRects = drawnClientRects(line.start, line.end)
          if let runUnion = BidiRunMeasurement.visualUnion(of: runRects) {
            left = min(left, runUnion.left)
            right = max(right, runUnion.right)
          }
          let lineRects = clientRects.filter { $0.top < line.bottom && line.top < $0.bottom }
          if let union = BidiRunMeasurement.visualUnion(of: lineRects) {
            left = min(left, union.left)
            right = max(right, union.right)
          }
          var top = box.top
          var bottom = box.bottom
          var baseline: Double?
          if let scale {
            let rows = InkExtent.vertical(
              drawnTop: box.top, drawnBottom: box.bottom, fontAscent: metrics.fontBoundingBoxAscent,
              fontDescent: metrics.fontBoundingBoxDescent, inkAscent: metrics.actualBoundingBoxAscent,
              inkDescent: metrics.actualBoundingBoxDescent, scale: scale)
            if rows.bottom > rows.top {
              top = rows.top
              bottom = rows.bottom
            }
            baseline = box.top + metrics.fontBoundingBoxAscent * scale
          }
          if right > left, bottom > top {
            var row = StructureRow(left: left, top: top, right: right, bottom: bottom)
            row.baseline = baseline
            found.append((row, slice))
          }
          continue
        }
        guard let scale else { continue }
        let rows = InkExtent.vertical(
          drawnTop: box.top, drawnBottom: box.bottom, fontAscent: metrics.fontBoundingBoxAscent,
          fontDescent: metrics.fontBoundingBoxDescent, inkAscent: metrics.actualBoundingBoxAscent,
          inkDescent: metrics.actualBoundingBoxDescent, scale: scale)
        var left = Double.infinity
        var right = -Double.infinity
        for (from, to, drawnLeft) in [line.leftGlyph, line.rightGlyph] {
          let glyph = context.measureText(text(from, to))
          let across = InkExtent.horizontal(
            drawnLeft: drawnLeft, inkLeft: glyph.actualBoundingBoxLeft, inkRight: glyph.actualBoundingBoxRight,
            scale: scale)
          left = min(left, across.left)
          right = max(right, across.right)
        }
        if right > left, rows.bottom > rows.top {
          // Its baseline: the font box's top plus the font's ascent, as
          // scaled (gnorium-python `layout_preview._INK_LINES`).
          var row = StructureRow(left: left, top: rows.top, right: right, bottom: rows.bottom)
          row.baseline = box.top + metrics.fontBoundingBoxAscent * scale
          found.append((row, slice))
        }
      }
      return found
    }

    /// The shown page's rendered text block in its layer's own pixels
    /// (left, top, right, bottom), by its page's image and its layer.
    /// Its em there too (its type area's type, the work's body): the
    /// registration's type scale (`laid`).
    private struct OverlayTarget {
      var page: String = ""
      var box: [Double] = []
      var spans: Bool = false
      var em: Double = 0
      var anchor: OverlayAnchor = .center
      var axis: InkExtent.WritingAxis = .horizontalLTR
    }

    private var overlayTarget = OverlayTarget()
    private var compareOverlayTarget = OverlayTarget()

    /// The overlay's viewport onto the shown layer (`OverlayViewport`) in the
    /// pane's room as it is now (`overlayRoom`): the whole scan image, the
    /// edition's text block tilted and shifted onto the scan's (user,
    /// 2026-10-26), its corners taken through the registration into the
    /// layer's own pixels (`natural` the layer's size unzoomed, the whole of it where
    /// no registration stands); the reader's zoom held between its fit and
    /// the larger of the text's and the scan's actual sizes.
    private func overlayViewport(
      layer: DOM.Element, natural: (width: Double, height: Double), in room: (width: Double, height: Double)
    ) -> OverlayViewport {
      var content = (left: 0.0, top: 0.0, right: natural.width, bottom: natural.height)
      var actual = ViewerZoom.actualSize
      if let zone = overlayZone(), let size = shownFrameSize, let measured = textBlock(in: layer, drawnAt: 1) {
        let box = laid(measured, zone: zone, size: size)
        let target = [box[0], box[1], box[2], box[1], box[2], box[3], box[0], box[3]]
        let corners = (0..<8).map { zone[$0] / Self.zoneExtent * ($0 % 2 == 0 ? size.width : size.height) }
        if let laid = Homography(from: corners, to: target) {
          var bounds = (left: Double.infinity, top: Double.infinity, right: -Double.infinity, bottom: -Double.infinity)
          for (x, y) in [(0.0, 0.0), (size.width, 0.0), (size.width, size.height), (0.0, size.height)] {
            let point = laid.apply(x: x, y: y)
            bounds = (min(bounds.left, point.x), min(bounds.top, point.y), max(bounds.right, point.x), max(bounds.bottom, point.y))
          }
          content = bounds
        }
        let zoneSpan = ((corners[2] - corners[0]) * (corners[2] - corners[0]) + (corners[3] - corners[1]) * (corners[3] - corners[1])).squareRoot()
        if box[2] > box[0] { actual = max(actual, zoneSpan / (box[2] - box[0])) }
      }
      return OverlayViewport(content: content, width: room.width, height: room.height, actual: actual)
    }

    /// The layer where the overlay lays it (user, 2026-10-28): the image
    /// stays as its pane shows it, and the edition slides and zooms onto
    /// the image's text block (`editionOnFrame`), from where the reader had
    /// it; at rest there, following the image as the reader zooms and pans
    /// it (`zoomOverlay`, `panOverlay`); going off, back to where it was
    /// (`editionBefore`). Set by the layer's scale and its scale box's
    /// translation, the pane never scrolled. `room` (its inset from the
    /// pane's box and its size) fits the page where the image has no
    /// place yet.
    private func placeOverlay(
      _ layer: DOM.Element, scaleBox: DOM.Element, in pane: DOM.Element, natural: (width: Double, height: Double),
      room: (x: Double, y: Double, width: Double, height: Double), fit: Double, resting: Double
    ) {
      setPaneAtFit(pane, false)
      guard let paneBox = pane.getBoundingClientRect() else { return }
      overlayRoom = room
      let viewport = overlayViewport(layer: layer, natural: natural, in: (room.width, room.height))
      let origin = (x: paneBox.x + room.x, y: paneBox.y + room.y)
      let progress = overlayProgress
      _ = scaleBox.style.removeProperty("transform")
      var view: (zoom: Double, x: Double, y: Double)
      let from = overlayFrom.map { (zoom: $0.zoom, x: $0.x - origin.x, y: $0.y - origin.y) } ?? viewport.fitted
      func between(_ a: Double, _ b: Double) -> Double { a + (b - a) * progress }
      // On the image: where its text block is as the image's pane shows it
      // (`editionOnFrame`), the overlay's room fitting it where the image
      // has no place yet.
      if overlayOn && progress >= 1, let page = layer.closest(".tei-page") {
        let key = pageCacheKey(page: page, layer: layer)
        if shownFrame != nil, overlayZone(in: page) != nil, !stringEquals(registrationShift.key, key) {
          _ = currentStructure()
        }
      }
      let onFrame = editionOnFrame(layer).map { (zoom: $0.zoom, x: $0.x - origin.x, y: $0.y - origin.y) } ?? viewport.fitted
      if overlayOn && progress >= 1 {
        view = onFrame
      } else if overlayOn {
        view = (between(from.zoom, onFrame.zoom), between(from.x, onFrame.x), between(from.y, onFrame.y))
      } else {
        // Out: from where it lay on the image back to its split-pane target.
        // When Sync is on and the reader zoomed or panned inside the overlay,
        // glide straight to the Frame's live spot instead of pulling back to
        // a stale pre-overlay scroll and snapping at landing.
        let fittedBack = (
          zoom: fit,
          x: max(0.0, (room.width - natural.width * fit) / 2),
          y: max(0.0, (room.height - natural.height * fit) / 2)
        )
        let syncedBack: (zoom: Double, x: Double, y: Double)? = {
          guard syncOn && tracesFrame && overlayMoved, let region = shownFrame?.region else { return nil }
          if !hasParseContent(layer) || region.scale <= Self.wholeScale { return fittedBack }
          let tx: Double
          let ty: Double
          let targetZoom: Double
          let layerW = layer.offsetWidth > 0 ? layer.offsetWidth : natural.width
          let layerH = layer.offsetHeight > 0 ? layer.offsetHeight : natural.height
          if let sizing = shownFrame?.sizing, let zone = overlayZone(),
            let block = textBlock(in: layer, drawnAt: 1),
            let transform = OverlayRegistration.SyncTransform(
              textBlock: block, scanZone: zone, scanSize: (sizing.width, sizing.height)),
            sizing.fit > 0, sizing.viewportWidth > 0, region.scale > 0,
            pane.clientWidth > 0, layerW > 0, layerH > 0, fit > 0,
            let mapped = transform.mapScanToText(
              x: region.centerX * sizing.width, y: region.centerY * sizing.height)
          {
            tx = mapped.x / layerW
            ty = mapped.y / layerH
            let frameZoom = region.scale * sizing.fit
            let mappedZoom = (Double(pane.clientWidth) / sizing.viewportWidth) * frameZoom * mapped.scale
            if !mappedZoom.isFinite || mappedZoom / fit <= Self.wholeScale { return fittedBack }
            let limit = region.maxScale > 0 ? max(fit, mappedZoom * (region.maxScale / region.scale)) : maxZoom(fit: fit)
            targetZoom = max(fit, min(limit, mappedZoom))
          } else {
            tx = region.centerX
            ty = region.centerY
            let mappedZoom = fit * region.scale
            let limit = region.maxScale > 0 ? max(fit, fit * region.maxScale) : maxZoom(fit: fit)
            targetZoom = max(fit, min(limit, mappedZoom))
          }
          let span = max(natural.width, natural.height)
          if (targetZoom - fit) * span < 1 { return fittedBack }
          let targetW = natural.width * targetZoom
          let targetH = natural.height * targetZoom
          let availW = targetH > room.height && pane.clientWidth > 0 ? min(room.width, pane.clientWidth) : room.width
          let availH = targetW > room.width && pane.clientHeight > 0 ? min(room.height, pane.clientHeight) : room.height
          let centerX = pane.clientWidth > 0 ? pane.clientWidth / 2 - room.x : room.width / 2
          let x = targetW <= availW
            ? min(max(0.0, availW - targetW), max(0.0, centerX - tx * targetW))
            : min(0.0, max(room.width - targetW, centerX - tx * targetW))
          let centerY = pane.clientHeight > 0 ? pane.clientHeight / 2 - room.y : room.height / 2
          let y = targetH <= availH
            ? min(max(0.0, availH - targetH), max(0.0, centerY - ty * targetH))
            : min(0.0, max(room.height - targetH, centerY - ty * targetH))
          return (zoom: targetZoom, x: x, y: y)
        }()
        let back = syncedBack
          ?? editionBefore.map { (zoom: $0.zoom, x: paneBox.x + $0.x - origin.x, y: paneBox.y + $0.y - origin.y) }
          ?? fittedBack
        view = (between(from.zoom, back.zoom), between(from.x, back.x), between(from.y, back.y))
      }
      scaleBox.style.setProperty("width", stringJoin([doubleToString(natural.width * view.zoom), "px"], separator: ""))
      scaleBox.style.setProperty("height", stringJoin([doubleToString(natural.height * view.zoom), "px"], separator: ""))
      scaleBox.style.setProperty("margin-inline-start", "0")
      scaleBox.style.setProperty("margin-block-start", "0")
      layer.style.setProperty("transform", stringJoin(["scale(", doubleToString(view.zoom), ")"], separator: ""))
      layer.setAttribute(data("zoom"), doubleToString(view.zoom))
      pane.scrollLeft = 0
      pane.scrollTop = 0
      overlayWarp = nil
      overlayPanState = nil
      if let base = layer.getBoundingClientRect(), let unmoved = scaleBox.getBoundingClientRect() {
        let shift = (x: origin.x + view.x - base.x, y: origin.y + view.y - base.y)
        let plain = stringJoin(["translate3d(", doubleToString(shift.x), "px, ", doubleToString(shift.y), "px, 0)"], separator: "")
        scaleBox.style.setProperty("transform", plain)
        var turnedMatrix: [Double]? = nil
        // Turned as the scan is photographed (user, 2026-10-28: the image
        // stays as it is, the edition laid on it): the leveled block the
        // registration lays on the image's text block taken to that
        // block's own four corners, the edition and its structure with
        // it, eased in and out with the slide.
        let warp = overlayOn ? progress : 1 - progress
        if warp > 0, let quads = frameZoneQuads() {
          var from: [Double] = []
          var to: [Double] = []
          for corner in 0..<4 {
            let leveled = (x: quads.leveled[2 * corner], y: quads.leveled[2 * corner + 1])
            from.append(leveled.x - unmoved.x - shift.x)
            from.append(leveled.y - unmoved.y - shift.y)
            to.append(leveled.x + (quads.photographed[2 * corner] - leveled.x) * warp - unmoved.x)
            to.append(leveled.y + (quads.photographed[2 * corner + 1] - leveled.y) * warp - unmoved.y)
          }
          if let turned = Homography(from: from, to: to) {
            let cssM = turned.cssMatrix3D
            var entries: [String] = []
            for value in cssM { entries.append(doubleToString(value)) }
            let matrix = stringJoin(["matrix3d(", stringJoin(entries, separator: ", "), ")"], separator: "")
            scaleBox.style.setProperty("transform-origin", "0 0")
            scaleBox.style.setProperty("transform", matrix)
            overlayWarp = (scaleBox, plain)
            turnedMatrix = cssM
          }
        }
        if overlayOn && progress >= 1 && !overlayLeaving, let canvas = shownFrame {
          overlayPanState = OverlayPanState(
            scaleBox: scaleBox, panOrigin: canvas.panPosition, frameZoom: canvas.currentZoom,
            shift: shift, matrix: turnedMatrix)
        }
      }
      lastFit = fit
      matchedScroll = (pane.scrollLeft, pane.scrollTop)
      drawStructure()
    }

    /// The edition's scale box while the overlay turns it onto the image
    /// (`placeOverlay`), and its transform unturned: what the structure is
    /// measured under, its rows the layout's own, never a turned box's
    /// bounds.
    private var overlayWarp: (scaleBox: DOM.Element, plain: String)?
    private var compareOverlayWarp: (scaleBox: DOM.Element, plain: String)?

    /// Cached rested overlay registration transform for zero-reflow GPU panning:
    /// panning the underlying scan shifts every projected point by the exact
    /// clamped pan delta `(adx, ady)`, updating `translate3d` or pre-multiplying
    /// the cached `matrix3d` in 6 flops without touching layout or Homography.
    private struct OverlayPanState {
      let scaleBox: DOM.Element
      let panOrigin: (x: Double, y: Double)
      let frameZoom: Double
      let shift: (x: Double, y: Double)
      let matrix: [Double]?
    }
    private var overlayPanState: OverlayPanState?
    private var compareOverlayPanState: OverlayPanState?

    private func applyOverlayPanTransform(
      _ state: OverlayPanState, currentPan: (x: Double, y: Double), compare: Bool
    ) -> Bool {
      guard state.scaleBox.isConnected else { return false }
      let adx = currentPan.x - state.panOrigin.x
      let ady = currentPan.y - state.panOrigin.y
      let sx = state.shift.x + adx
      let sy = state.shift.y + ady
      let plain = stringJoin(["translate3d(", doubleToString(sx), "px, ", doubleToString(sy), "px, 0)"], separator: "")
      if var m = state.matrix, m.count == 16 {
        m[0] += adx * m[3]
        m[4] += adx * m[7]
        m[12] += adx * m[15]
        m[1] += ady * m[3]
        m[5] += ady * m[7]
        m[13] += ady * m[15]
        var entries: [String] = []
        for value in m { entries.append(doubleToString(value)) }
        state.scaleBox.style.setProperty("transform-origin", "0 0")
        state.scaleBox.style.setProperty(
          "transform", stringJoin(["matrix3d(", stringJoin(entries, separator: ", "), ")"], separator: ""))
        if compare {
          compareOverlayWarp = (state.scaleBox, plain)
        } else {
          overlayWarp = (state.scaleBox, plain)
        }
      } else {
        state.scaleBox.style.setProperty("transform", plain)
      }
      return true
    }

    private func frameZoneQuads(compare: Bool = false) -> (photographed: [Double], leveled: [Double])? {
      let frameSource = compare ? shownCompareFrame : shownFrame
      let page = compare
        ? root.querySelector(".artifact-compare-parse .tei-page[data-active='true']")
        : root.querySelector(".artifact-markup .tei-page[data-active='true']")
      guard let frame = frameSource?.placement, let zone = overlayZone(in: page) else { return nil }
      var photographed: [Double] = []
      for index in 0..<8 {
        let pixel = zone[index] / Self.zoneExtent * (index % 2 == 0 ? frame.width : frame.height)
        photographed.append((index % 2 == 0 ? frame.x + frame.panX : frame.y + frame.panY) + pixel * frame.zoom)
      }
      let across = ((photographed[2] - photographed[0]) * (photographed[2] - photographed[0])
        + (photographed[3] - photographed[1]) * (photographed[3] - photographed[1])).squareRoot()
      let down = ((photographed[6] - photographed[0]) * (photographed[6] - photographed[0])
        + (photographed[7] - photographed[1]) * (photographed[7] - photographed[1])).squareRoot()
      let left = photographed[0], top = photographed[1]
      return (photographed, [left, top, left + across, top, left + across, top + down, left, top + down])
    }

    private var activeComparePage: DOM.Element? {
      root.querySelector(".artifact-compare-parse .tei-page[data-active='true']")
    }

    /// Whether the right (Proposed) pane in overlay can zoom/pan its scan
    /// without separating from its Parse layer: either Proposed Parse is
    /// registered onto the scan (`editionOnFrame != nil`) or the page has no
    /// Proposed Parse content to desync (blank page in `frameDiffOverlayActive`).
    private var overlayCanMove: Bool {
      guard let frame = shownFrame, frame.placement != nil else { return false }
      if !pageHasParse { return frameDiffOverlayActive }
      guard let layer = shownLayer() else { return false }
      if !hasParseContent(layer) { return frameDiffOverlayActive }
      return overlayRegistered && editionOnFrame(layer) != nil
    }

    /// Whether the left (Before) pane in `frameDiffOverlayActive` can zoom/pan
    /// its scan without separating from Previous Parse: either Previous Parse
    /// is registered onto the scan (`editionOnFrame(compare: true) != nil`) or
    /// Previous Parse is blank (newly added page).
    private var compareOverlayCanMove: Bool {
      guard frameDiffOverlayActive, let frame = shownCompareFrame, frame.placement != nil else { return false }
      guard compareHasParse, let layer = shownCompareLayer(), hasParseContent(layer) else { return true }
      return overlayZone(in: activeComparePage) != nil && editionOnFrame(layer, compare: true) != nil
    }

    /// Whether the overlay is at rest, laid by registration: the reader's
    /// zoom and pan move the text and the structure over it as one (user,
    /// 2026-10-14). Disabled during FLIP and on unregistered Parse pages so
    /// the scan never moves independently of its Parse.
    private var overlayRests: Bool {
      overlayOn && !overlayLeaving && !overlayFlipActive && overlayProgress >= 1 && overlayCanMove
    }

    private var compareOverlayRests: Bool {
      frameDiffOverlayActive && !overlayLeaving && !overlayFlipActive && overlayProgress >= 1 && compareOverlayCanMove
    }

    /// The overlay zoomed by `factor` about `anchor` (a point of the right
    /// pane's box): the image is the overlay's ground, the edition laid on it
    /// follows, and in `frameDiffOverlayActive` with Sync on, the left pane
    /// follows in lockstep when registered or blank.
    private func zoomOverlayBy(factor: Double, about anchor: (x: Double, y: Double)) {
      guard !overlayFlipActive, overlayCanMove, let canvas = shownFrame,
        let paneBox = parsePane?.getBoundingClientRect(), factor > 0
      else { return }
      canvas.zoomInOverlay(by: factor, clientX: paneBox.x + anchor.x, clientY: paneBox.y + anchor.y)
      overlayZoomed = !(canvas.isAtFit)
      overlayMoved = true
      applyZoom(about: nil)
      if frameDiffOverlayActive && syncOn && compareOverlayCanMove, let region = canvas.region {
        shownCompareFrame?.show(region: region, keepSessionZoom: false)
        applyCompareOverlay()
      }
    }

    private func zoomOverlay(toFrameZoom targetZoom: Double, about anchor: (x: Double, y: Double)) {
      guard let current = shownFrame?.placement?.zoom, current > 0, targetZoom > 0 else { return }
      zoomOverlayBy(factor: targetZoom / current, about: anchor)
    }

    private func pinchOverlay(
      toFrameZoom targetZoom: Double, content: (x: Double, y: Double), clientPoint: (x: Double, y: Double)
    ) {
      guard !overlayFlipActive, overlayCanMove, let canvas = shownFrame, targetZoom > 0 else { return }
      canvas.pinchInOverlay(
        to: targetZoom, contentX: content.x, contentY: content.y,
        clientX: clientPoint.x, clientY: clientPoint.y)
      overlayZoomed = !(canvas.isAtFit)
      overlayMoved = true
      applyZoom(about: nil)
      if frameDiffOverlayActive && syncOn && compareOverlayCanMove, let region = canvas.region {
        shownCompareFrame?.show(region: region, keepSessionZoom: false)
        applyCompareOverlay()
      }
    }

    private func fitOverlay() {
      guard !overlayFlipActive, overlayCanMove, let canvas = shownFrame else { return }
      canvas.fitInOverlay()
      overlayZoomed = false
      overlayMoved = true
      applyZoom(about: nil)
      if frameDiffOverlayActive && syncOn && compareOverlayCanMove, let region = canvas.region {
        shownCompareFrame?.show(region: region, keepSessionZoom: false)
        applyCompareOverlay()
      }
    }

    /// The overlay moved by `dx`, `dy` (the pane's pixels): the image's
    /// pan, the edition following, and the compare pane synced when linked
    /// and registered or blank.
    private func panOverlay(by dx: Double, _ dy: Double) {
      guard !overlayFlipActive, overlayCanMove, let canvas = shownFrame else { return }
      canvas.panInOverlay(by: dx, dy)
      overlayMoved = true
      if let state = overlayPanState, abs(canvas.currentZoom - state.frameZoom) < 1e-9,
        applyOverlayPanTransform(state, currentPan: canvas.panPosition, compare: false)
      {
      } else {
        applyZoom(about: nil)
      }
      if frameDiffOverlayActive && syncOn && compareOverlayCanMove, let region = canvas.region,
        let compareCanvas = shownCompareFrame
      {
        compareCanvas.show(region: region, keepSessionZoom: false)
        if let compareState = compareOverlayPanState,
          abs(compareCanvas.currentZoom - compareState.frameZoom) < 1e-9,
          applyOverlayPanTransform(compareState, currentPan: compareCanvas.panPosition, compare: true)
        {
        } else {
          applyCompareOverlay()
        }
      }
    }

    private func zoomCompareOverlay(by factor: Double, about anchor: (x: Double, y: Double)) {
      guard !overlayFlipActive, compareOverlayCanMove, let canvas = shownCompareFrame,
        let paneBox = compareParsePane?.getBoundingClientRect(), factor > 0
      else { return }
      canvas.zoomInOverlay(by: factor, clientX: paneBox.x + anchor.x, clientY: paneBox.y + anchor.y, keepSessionZoom: syncOn)
      applyCompareOverlay()
      if frameDiffOverlayActive && syncOn && overlayCanMove, let region = canvas.region {
        shownFrame?.show(region: region)
        overlayZoomed = !(shownFrame?.isAtFit ?? true)
        overlayMoved = true
        applyZoom(about: nil)
      }
    }

    private func zoomCompareOverlay(toFrameZoom targetZoom: Double, about anchor: (x: Double, y: Double)) {
      guard let current = shownCompareFrame?.placement?.zoom, current > 0, targetZoom > 0 else { return }
      zoomCompareOverlay(by: targetZoom / current, about: anchor)
    }

    private func pinchCompareOverlay(
      toFrameZoom targetZoom: Double, content: (x: Double, y: Double), clientPoint: (x: Double, y: Double)
    ) {
      guard !overlayFlipActive, compareOverlayCanMove, let canvas = shownCompareFrame, targetZoom > 0 else { return }
      canvas.pinchInOverlay(
        to: targetZoom, contentX: content.x, contentY: content.y,
        clientX: clientPoint.x, clientY: clientPoint.y, keepSessionZoom: syncOn)
      applyCompareOverlay()
      if frameDiffOverlayActive && syncOn && overlayCanMove, let region = canvas.region {
        shownFrame?.show(region: region)
        overlayZoomed = !(shownFrame?.isAtFit ?? true)
        overlayMoved = true
        applyZoom(about: nil)
      }
    }

    private func fitCompareOverlay() {
      guard !overlayFlipActive, compareOverlayCanMove, let canvas = shownCompareFrame else { return }
      canvas.fitInOverlay(keepSessionZoom: syncOn)
      applyCompareOverlay()
      if frameDiffOverlayActive && syncOn && overlayCanMove, let region = canvas.region {
        shownFrame?.show(region: region)
        overlayZoomed = !(shownFrame?.isAtFit ?? true)
        overlayMoved = true
        applyZoom(about: nil)
      }
    }

    private func panCompareOverlay(by dx: Double, _ dy: Double) {
      guard !overlayFlipActive, compareOverlayCanMove, let canvas = shownCompareFrame else { return }
      canvas.panInOverlay(by: dx, dy)
      if let state = compareOverlayPanState, abs(canvas.currentZoom - state.frameZoom) < 1e-9,
        applyOverlayPanTransform(state, currentPan: canvas.panPosition, compare: true)
      {
      } else {
        applyCompareOverlay()
      }
      if frameDiffOverlayActive && syncOn && overlayCanMove, let region = canvas.region,
        let primaryCanvas = shownFrame
      {
        primaryCanvas.show(region: region)
        overlayMoved = true
        if let primaryState = overlayPanState,
          abs(primaryCanvas.currentZoom - primaryState.frameZoom) < 1e-9,
          applyOverlayPanTransform(primaryState, currentPan: primaryCanvas.panPosition, compare: false)
        {
        } else {
          applyZoom(about: nil)
        }
      }
    }

    private func scheduleCompareOverlay() {
      guard frameDiffOverlayActive, !overlayFlipActive else { return }
      if compareOverlayQueued { return }
      compareOverlayQueued = true
      _ = window.requestAnimationFrame { [self] in
        self.compareOverlayQueued = false
        self.applyCompareOverlay()
      }
    }

    /// Registers Previous Parse over the left pane's 0.25-opacity Scan in
    /// `Before (Frame+Parse) | After (Frame+Parse)` diff overlay. When Previous
    /// Parse is empty (brand-new page), clears stale overlays so the 0.25 scan
    /// shows cleanly alone.
    private func applyCompareOverlay() {
      guard !overlayFlipActive else { return }
      applyCompareOverlayLayout()
    }

    private func applyCompareOverlayLayout() {
      compareOverlayPanState = nil
      guard frameDiffOverlayActive else {
        compareOverlayWarp = nil
        drawCompareStructure()
        return
      }
      guard let pane = compareParsePane, let layer = shownCompareLayer(), compareHasParse, hasParseContent(layer) else {
        compareOverlayWarp = nil
        drawCompareStructure()
        return
      }
      guard let page = layer.closest(".tei-page"), let paneBox = pane.getBoundingClientRect(),
        let parent = layer.parentElement
      else { return }
      let screen = screenScale(of: pane, box: paneBox)
      let style = window.getComputedStyle(pane)
      let borderLeft = pixels(style.getPropertyValue("border-left-width"))
      let borderRight = pixels(style.getPropertyValue("border-right-width"))
      let borderTop = pixels(style.getPropertyValue("border-top-width"))
      let borderBottom = pixels(style.getPropertyValue("border-bottom-width"))
      let paddingLeft = pixels(style.getPropertyValue("padding-left"))
      let paddingRight = pixels(style.getPropertyValue("padding-right"))
      let paddingTop = pixels(style.getPropertyValue("padding-top"))
      let paddingBottom = pixels(style.getPropertyValue("padding-bottom"))
      let insetX = borderLeft + paddingLeft
      let insetY = borderTop + paddingTop
      let paneWidth = ViewerZoom.layoutFloor(paneBox.width / screen.x - borderLeft - borderRight - paddingLeft - paddingRight)
      let paneHeight = ViewerZoom.layoutFloor(paneBox.height / screen.y - borderTop - borderBottom - paddingTop - paddingBottom)
      guard paneWidth > 0, paneHeight > 0 else { return }

      let scaleBox: DOM.Element
      if stringEquals(parent.getAttribute(data("page-scale")) ?? "", "true") {
        scaleBox = parent
        scaleBox.style.display(.block)
      } else {
        scaleBox = document.createElement(.div)
        scaleBox.setAttribute(data("page-scale"), "true")
        scaleBox.style.setProperty("position", "relative")
        scaleBox.style.setProperty("flex-shrink", "0")
        scaleBox.style.setProperty("overflow", "visible")
        parent.insertBefore(scaleBox, layer)
        scaleBox.appendChild(layer)
      }
      _ = scaleBox.style.removeProperty("transform")
      _ = scaleBox.style.removeProperty("transform-origin")
      compareOverlayWarp = nil

      let ratio = frameIndex < frameWidths.count && frameIndex < frameHeights.count
        && frameWidths[frameIndex] > 0 && frameHeights[frameIndex] > 0
        ? Double(frameWidths[frameIndex]) / Double(frameHeights[frameIndex]) : 0.75
      let natural: (width: Double, height: Double)
      if compareFittedLeaf.layerID == layer.id && compareFittedLeaf.width > 0 && compareFittedLeaf.height > 0
        && abs(layer.offsetWidth - compareFittedLeaf.width) <= 1 && abs(layer.offsetHeight - compareFittedLeaf.height) <= 1
        && stringEquals(layer.style.getPropertyValue("position"), "absolute")
        && stringEquals(layer.style.getPropertyValue("zoom"), "1")
      {
        natural = (compareFittedLeaf.width, compareFittedLeaf.height)
      } else {
        layer.style.setProperty("zoom", "1")
        layer.style.setProperty("position", "absolute")
        layer.style.setProperty("inset", "0 auto auto 0")
        layer.style.setProperty("margin-inline-start", "0")
        if stringEquals(layer.getAttribute(data("type-area")) ?? "", "true") {
          _ = layer.style.removeProperty("min-width")
          _ = layer.style.removeProperty("min-height")
        } else {
          layer.style.setProperty("min-width", "640px")
          layer.style.setProperty("min-height", stringJoin([doubleToString(640 / ratio), "px"], separator: ""))
        }
        layer.style.setProperty("transform-origin", "top left")
        layer.style.setProperty("transform", "none")
        guard let shown = layer.getBoundingClientRect(), shown.width > 0, shown.height > 0 else { return }
        natural = (width: shown.width / screen.x, height: shown.height / screen.y)
        compareFittedLeaf = (layer.id, natural.width, natural.height)
        compareFittedLeafLeftOverhang = measuredLeftOverhang(of: layer, box: shown, screenX: screen.x)
      }
      watchCompareLeaf(layer)
      let fit = containFit(width: natural.width, height: natural.height, paneWidth: paneWidth, paneHeight: paneHeight)
      lastCompareFit = fit

      let key = pageCacheKey(page: page, layer: layer)
      if shownCompareFrame != nil, overlayZone(in: page) != nil, !stringEquals(compareRegistrationShift.key, key) {
        _ = currentStructure(compare: true)
      }

      let origin = (x: paneBox.x + insetX, y: paneBox.y + insetY)
      let fitted = (
        zoom: fit,
        x: max(0.0, (paneWidth - natural.width * fit) / 2),
        y: max(0.0, (paneHeight - natural.height * fit) / 2)
      )
      let onFrame = editionOnFrame(layer, compare: true).map { (zoom: $0.zoom, x: $0.x - origin.x, y: $0.y - origin.y) }
      let view = onFrame ?? fitted

      scaleBox.style.setProperty("width", stringJoin([doubleToString(natural.width * view.zoom), "px"], separator: ""))
      scaleBox.style.setProperty("height", stringJoin([doubleToString(natural.height * view.zoom), "px"], separator: ""))
      scaleBox.style.setProperty("margin-inline-start", "0")
      scaleBox.style.setProperty("margin-block-start", "0")
      layer.style.setProperty("transform", stringJoin(["scale(", doubleToString(view.zoom), ")"], separator: ""))
      layer.setAttribute(data("zoom"), doubleToString(view.zoom))
      pane.scrollLeft = 0
      pane.scrollTop = 0
      if let base = layer.getBoundingClientRect(), let unmoved = scaleBox.getBoundingClientRect() {
        let shift = (x: origin.x + view.x - base.x, y: origin.y + view.y - base.y)
        let plain = stringJoin(["translate3d(", doubleToString(shift.x), "px, ", doubleToString(shift.y), "px, 0)"], separator: "")
        scaleBox.style.setProperty("transform", plain)
        var turnedMatrix: [Double]? = nil
        if onFrame != nil, let quads = frameZoneQuads(compare: true) {
          var from: [Double] = []
          var to: [Double] = []
          for corner in 0..<4 {
            let leveled = (x: quads.leveled[2 * corner], y: quads.leveled[2 * corner + 1])
            from.append(leveled.x - unmoved.x - shift.x)
            from.append(leveled.y - unmoved.y - shift.y)
            to.append(quads.photographed[2 * corner] - unmoved.x)
            to.append(quads.photographed[2 * corner + 1] - unmoved.y)
          }
          if let turned = Homography(from: from, to: to) {
            let cssM = turned.cssMatrix3D
            var entries: [String] = []
            for value in cssM { entries.append(doubleToString(value)) }
            let matrix = stringJoin(["matrix3d(", stringJoin(entries, separator: ", "), ")"], separator: "")
            scaleBox.style.setProperty("transform-origin", "0 0")
            scaleBox.style.setProperty("transform", matrix)
            compareOverlayWarp = (scaleBox, plain)
            turnedMatrix = cssM
          }
        }
        if onFrame != nil && !overlayLeaving, let canvas = shownCompareFrame {
          compareOverlayPanState = OverlayPanState(
            scaleBox: scaleBox, panOrigin: canvas.panPosition, frameZoom: canvas.currentZoom,
            shift: shift, matrix: turnedMatrix)
        }
      }
      matchedCompareScroll = (0, 0)
      drawCompareStructure()
    }

    /// Whether the overlay holds the panes to its own motion: from overlay
    /// on until overlay off has run, no gesture moves either pane on its
    /// own; in Frame overlay at rest, registered, the reader's zoom and pan
    /// move both as one (`overlayRests`); in Parse-over-Parse overlay at
    /// rest, `parsePane` zooms and pans natively and locks Previous Parse
    /// directly underneath it (`syncCompareParseOverlay`).
    private var overlayLocked: Bool {
      if overlayFlipActive { return true }
      if parseDiffOverlayActive { return overlayProgress < 1 }
      return overlayOn || overlayLeaving
    }

    /// Which zoom the shown layer keeps: the code's (Raw) or the page's.
    private var zoomKind: String { rawVisible ? "markup" : "rendering" }
    private var zoomStorageKey: String { stringJoin([Self.zoomKey, zoomKind], separator: "") }

    /// The shown layer's relative scale over fit: as set, else as the session
    /// left it, and whether it is at its fit.
    private func capturedZoomBeforeOverlay() -> (scale: Double?, atFit: Bool) {
      let stored = storedScale()
      return (stored.scale, stored.atFit || zoomUnset())
    }

    private func storedScale() -> (scale: Double?, atFit: Bool) {
      let scale = rawVisible ? parseScale : renderingScale
      let atFit = rawVisible ? parseAtFit : renderingAtFit
      if let atFit { return (scale, atFit) }
      let kept = sessionStorage.getItem(zoomStorageKey) ?? ""
      if stringEquals(kept, "fit") { return (nil, true) }
      if let parsed = parseDouble(kept), parsed.isFinite, parsed > 0 {
        return parsed <= 1.0 + 1e-9 ? (nil, true) : (parsed, false)
      }
      return (nil, false)
    }

    /// Resolves the stored relative scale over fit into an absolute zoom target
    /// for `fit`, returning `(nil, true)` at fit and `(nil, false)` when unset
    /// or explicitly reset to actual size (`0`).
    private func storedZoom(forFit fit: Double) -> (zoom: Double?, atFit: Bool) {
      let stored = storedScale()
      if stored.atFit { return (nil, true) }
      if let scale = stored.scale, fit > 0 { return (fit * scale, false) }
      return (nil, false)
    }

    /// Whether no zoom was set for the shown layer, by the reader or the
    /// session (`storedScale` then its actual size).
    private func zoomUnset() -> Bool {
      if case .some = rawVisible ? parseAtFit : renderingAtFit { return false }
      return stringIsEmpty(sessionStorage.getItem(zoomStorageKey) ?? "")
    }

    /// The shown layer's zoom as drawn now.
    private func currentZoom() -> Double {
      parseDouble(shownLayer()?.getAttribute(data("zoom")) ?? "") ?? ViewerZoom.actualSize
    }

    private func setRenderingScale(_ value: Double?, atFit: Bool) {
      renderingScale = value
      renderingAtFit = atFit
    }

    private func setZoomScale(_ value: Double?, atFit: Bool) {
      if rawVisible {
        parseScale = value
        parseAtFit = atFit
      } else {
        setRenderingScale(value, atFit: atFit)
      }
    }

    /// The page on screen's shown layer.
    private func shownLayer() -> DOM.Element? {
      root.querySelector(
        stringJoin([".artifact-markup .tei-page[data-active='true'] [data-layer='", shownLayerName, "']"], separator: ""))
    }

    private var lastPaneSize = (width: 0.0, height: 0.0)
    private var lastFitPaneSize = (width: 0.0, height: 0.0)

    /// The shown leaf watched for its size (`watchLeaf`), and the size it
    /// was fitted at, in its own CSS pixels.
    private var leafWatch: (leaf: DOM.Element, handle: Int32)?
    private var compareLeafWatch: (leaf: DOM.Element, handle: Int32)?
    private var fittedLeaf = (width: 0.0, height: 0.0)
    private var fittedLeafLeftOverhang = 0.0
    private var compareFittedLeaf: (layerID: Int32, width: Double, height: Double) = (-1, 0, 0)
    private var compareFittedLeafLeftOverhang = 0.0

    /// Unscaled CSS pixels by which any rendered child of `layer` protrudes
    /// left of `layer`'s border box (e.g. negative `margin-inline-start` or an
    /// oversized centered line), 0 when all descendants stay inside `box.x`.
    private func measuredLeftOverhang(of layer: DOM.Element, box: DOM.Rect, screenX: Double) -> Double {
      guard screenX > 0 else { return 0 }
      var minLeft = box.x
      for element in layer.querySelectorAll(
        ".tei-block, .tei-line, .tei-line > :first-child, .tei-box, .tei-figure, .tei-rule, .tei-margin"
      ) {
        guard let rect = element.getBoundingClientRect(), rect.width > 0, rect.height > 0 else { continue }
        if rect.x < minLeft { minLeft = rect.x }
      }
      let overhang = (box.x - minLeft) / screenX
      return overhang > 0.25 ? overhang : 0
    }

    /// A leaf at its fit is fitted again when its size changes after it was
    /// fitted, with nothing added to the pane to say so: its fonts settling,
    /// a figure's drawing decoded, its page drawn again (user, 2026-10-31).
    /// One refit a frame (`scheduleZoom`); a zoom the reader chose by hand
    /// is never moved by it. Its text block is measured again either way.
    private func watchLeaf(_ layer: DOM.Element, natural: (width: Double, height: Double)) {
      fittedLeaf = natural
      if let watch = leafWatch, watch.leaf.id == layer.id { return }
      if let watch = leafWatch { watch.leaf.unobserveResize(watch.handle) }
      let observed = layer.id
      let handle = layer.observeResize { [self] _, _ in
        // Its border box, as it was fitted (the observer's is its content
        // box); a whole pixel's rounding allowed.
        guard let leaf = self.leafWatch?.leaf,
          ViewerZoom.leafNeedsRefit(observed: observed, current: leaf.id,
            measured: (leaf.offsetWidth, leaf.offsetHeight), fitted: self.fittedLeaf)
        else { return }
        // Its text block, measured once a page (`textBlock`), measured
        // again: the one kept was the leaf's before.
        self.fittedLeaf = (0, 0)
        self.fittedLeafLeftOverhang = 0
        self.overlayTarget = OverlayTarget()
        self.invalidateStructure()
        if self.syncs, self.panStart == nil, !self.pendingFrameMatch, let region = self.shownFrame?.region {
          self.matchText(to: region)
        } else {
          self.scheduleZoom()
        }
      }
      leafWatch = (layer, handle)
    }

    // The comparison leaf can change height independently as its
    // fonts and figures finish loading, without a resize of either pane.
    private func watchCompareLeaf(_ layer: DOM.Element) {
      if let watch = compareLeafWatch {
        if watch.leaf.id == layer.id { return }
        watch.leaf.unobserveResize(watch.handle)
      }
      let observed = layer.id
      let handle = layer.observeResize { [self] _, _ in
        guard self.compareActive, !self.reflowOn, !self.codeShown, !self.overlayFlipActive,
          let leaf = self.compareLeafWatch?.leaf, self.compareFittedLeaf.layerID == leaf.id,
          ViewerZoom.leafNeedsRefit(observed: observed, current: leaf.id,
            measured: (leaf.offsetWidth, leaf.offsetHeight),
            fitted: (self.compareFittedLeaf.width, self.compareFittedLeaf.height)) else { return }
        self.compareFittedLeaf = (-1, 0, 0)
        self.compareFittedLeafLeftOverhang = 0
        self.invalidateCompareStructure()
        if self.frameDiffOverlayActive { self.scheduleCompareOverlay() }
        else { self.scheduleZoom() }
      }
      compareLeafWatch = (layer, handle)
    }

    private func setupZoom() {
      guard let pane = parsePane else { return }
      // The fit follows the pane's size and the page's content: a page
      // fetched in, a page turned, the pane resized.
      paneResizeHandle = pane.observeResize { [self] _, _ in
        guard !self.overlayFlipActive else { return }
        if let box = self.parsePane?.getBoundingClientRect() {
          if abs(box.width - self.lastPaneSize.width) < 0.1 && abs(box.height - self.lastPaneSize.height) < 0.1 {
            return
          }
          self.lastPaneSize = (box.width, box.height)
        }
        if self.overlayOn { self.shownFrame?.syncViewport() }
        self.scheduleZoom()
      }
      paneMutationHandle = pane.observeMutations(childList: true, subtree: true) { [self] in
        guard !self.overlayFlipActive else { return }
        self.fittedLeaf = (0, 0)
        self.fittedLeafLeftOverhang = 0
        self.scheduleZoom()
      }
      _ = pane.addEventListener("wheel", { [self] e in self.wheel(e) }, capture: false, passive: false)
      // A drag from the text selects it, as text is selected; a drag from
      // anywhere else (between lines, the margins, the ground) pans it, as
      // the image is panned. The current rule (user, 2026-10-12), which may
      // be revisited: on a dense page the scrollbars and the wheel's zoom
      // pan it too. A double or triple click and Shift+click stay the
      // browser's own.
      _ = pane.addEventListener("mousedown", { [self] e in self.beginPan(e) }, capture: false, passive: false)
      // The cursor says which a drag would do: the I-beam over the text,
      // the hand elsewhere. Coalesced to one frame so high-rate trackpad/mouse
      // movement does not trigger layout/caret probing multiple times per frame.
      _ = pane.addEventListener(
        "mousemove",
        { [self] e in
          guard self.panStart == nil, !self.reflowOn, !self.rawVisible else { return }
          self.pendingHoverPoint = (e.clientX, e.clientY)
          if self.hoverCheckQueued { return }
          self.hoverCheckQueued = true
          _ = window.requestAnimationFrame { [self] in
            self.hoverCheckQueued = false
            guard self.panStart == nil, !self.reflowOn, !self.rawVisible,
              let pane = self.parsePane, let pt = self.pendingHoverPoint
            else { return }
            let over = self.isOnText(x: pt.x, y: pt.y) ? "true" : "false"
            if !stringEquals(pane.getAttribute(data("over-text")) ?? "", over) {
              pane.setAttribute(data("over-text"), over)
            }
          }
        }, capture: false, passive: true)
      // A press that moved was a pan, not a click: no gloss, no link.
      _ = pane.addEventListener(
        "click",
        { [self] e in
          if self.panMoved {
            self.panMoved = false
            e.preventDefault()
            e.stopPropagation()
          }
        }, capture: true, passive: false)
      // Focused, the keys move it as the image's do: the arrows pan, + and
      // − zoom, 0 sets its actual size.
      pane.setAttribute("tabindex", "0")
      _ = pane.addEventListener("keydown", { [self] e in self.zoomKey(e) }, capture: false, passive: false)
      _ = pane.addEventListener("scroll", { [self] _ in self.scrolled() }, capture: false, passive: true)
      _ = pane.addEventListener("touchstart", { [self] e in self.pinch(e, isStart: true) }, capture: false, passive: false)
      _ = pane.addEventListener("touchmove", { [self] e in self.pinch(e, isStart: false) }, capture: false, passive: false)
      _ = pane.addEventListener(
        "touchcancel",
        { [self] _ in
          self.pinchStart = nil
          self.touchStart = nil
        }, capture: false, passive: true)
      _ = pane.addEventListener(
        "touchend",
        { [self] e in
          if e.touchCount != 2 { self.pinchStart = nil }
          if e.touchCount != 1 { self.touchStart = nil }
        }, capture: false, passive: true)
      // Safari's trackpad pinch: WebKit's gesture events, not ctrl+wheel.
      // Zoomed about the gesture's point from the zoom it began at, by its
      // scale; the page itself never zoomed. Other browsers never send them.
      _ = pane.addEventListener(
        "gesturestart",
        { [self] e in
          self.parseGesture.cancel()
          guard !self.rawVisible else { return }
          e.preventDefault()
          guard !self.overlayFlipActive else { return }
          if self.overlayRests {
            self.parseGesture.begin(zoom: self.shownFrame?.placement?.zoom ?? 0, overlay: true)
            return
          }
          guard !self.overlayLocked else { return }
          self.parseGesture.begin(zoom: self.currentZoom())
        }, capture: false, passive: false)
      _ = pane.addEventListener(
        "gesturechange",
        { [self] e in
          guard !self.rawVisible else { return }
          e.preventDefault()
          guard !self.overlayFlipActive else { return }
          guard let pane = self.parsePane, let box = pane.getBoundingClientRect() else { return }
          // A gesture with no pointer (a touch screen's) pinches about the pane's middle.
          let x = e.clientX == e.clientX ? e.clientX - box.x : box.width / 2
          let y = e.clientY == e.clientY ? e.clientY - box.y : box.height / 2
          guard let zoom = self.parseGesture.zoom(scale: e.webKitGestureScale, overlay: self.overlayRests) else { return }
          if self.overlayRests {
            self.zoomOverlay(toFrameZoom: zoom, about: (x, y))
            return
          }
          guard !self.overlayLocked else { return }
          self.zoom(to: zoom, about: (x, y))
        }, capture: false, passive: false)
      _ = pane.addEventListener("gestureend", { [self] e in
        self.parseGesture.cancel()
        if !self.rawVisible { e.preventDefault() }
      }, capture: false, passive: false)
      applyZoom(about: nil)
      scheduleZoom()
    }

    /// The wheel—a plain one, a trackpad's two fingers or pinch (the
    /// browser's ctrl+wheel), ctrl/cmd+wheel—zooms about the pointer, as
    /// the image's does, and never scrolls the page (user, 2026-10-12).
    private func wheel(_ event: Event) {
      // Raw is an ordinary code scrollport; it does not synchronize zoom.
      if rawVisible { return }
      // Reflowed, the pane is a text pane (user, 2026-10-14): the wheel
      // scrolls it natively; a pinch (the browser's ctrl+wheel) or
      // ctrl/cmd+wheel still zooms its text. So is text typed in (a quote's,
      // `typedLayerShown`): it opens at its one size, the plain wheel
      // scrolling it, and a pinch zooms it as any text pane's.
      if (reflowOn || typedLayerShown) && !event.ctrlKey && !event.metaKey { return }
      guard let pane = parsePane, let box = pane.getBoundingClientRect() else { return }
      guard let factor = ViewerZoom.wheelZoomFactor(
        deltaY: event.deltaY, deltaMode: event.deltaMode, viewportHeight: box.height)
      else { return }
      event.preventDefault()
      if overlayRests {
        zoomOverlayBy(
          factor: factor, about: (event.clientX - box.x, event.clientY - box.y))
        return
      }
      guard !overlayLocked else { return }
      zoom(
        to: currentZoom() * factor,
        about: (event.clientX - box.x, event.clientY - box.y))
    }

    /// Two fingers scale by separation and track centroid movement so the
    /// content beneath the initial midpoint stays pinned under the fingers.
    private func pinch(_ event: Event, isStart: Bool) {
      // The overlay at rest: one finger pans it, two zoom and pan it, the text
      // and its structure as one; in its motion no finger moves it.
      if overlayLocked {
        event.preventDefault()
        guard overlayRests, let pane = parsePane, let box = pane.getBoundingClientRect() else { return }
        if event.touchCount == 1 {
          pinchStart = nil
          let x = event.touchClientX(0), y = event.touchClientY(0)
          if !isStart, let last = touchStart { panOverlay(by: x - last.x, y - last.y) }
          touchStart = (x, y)
        } else if event.touchCount == 2 {
          touchStart = nil
          let x0 = event.touchClientX(0), y0 = event.touchClientY(0)
          let x1 = event.touchClientX(1), y1 = event.touchClientY(1)
          let distance = ((x1 - x0) * (x1 - x0) + (y1 - y0) * (y1 - y0)).squareRoot()
          guard distance > 0 else { return }
          let clientMidX = (x0 + x1) / 2
          let clientMidY = (y0 + y1) / 2
          let existingPinch = pinchStart
          if isStart || existingPinch?.overlay != true {
            guard let p = shownFrame?.placement, p.zoom > 0 else {
              pinchStart = nil
              return
            }
            pinchStart = ViewerZoom.TouchPinch(
              distance: distance, zoom: p.zoom,
              contentX: (clientMidX - p.x - p.panX) / p.zoom,
              contentY: (clientMidY - p.y - p.panY) / p.zoom,
              centerX: clientMidX - box.x, centerY: clientMidY - box.y,
              overlay: true)
            return
          }
          guard let start = pinchStart, let targetZoom = start.zoom(forDistance: distance) else { return }
          pinchOverlay(
            toFrameZoom: targetZoom,
            content: (start.contentX, start.contentY),
            clientPoint: (clientMidX, clientMidY))
        } else {
          pinchStart = nil
          touchStart = nil
        }
        return
      }
      guard !rawVisible, let pane = parsePane, let box = pane.getBoundingClientRect() else { return }
      guard event.touchCount == 2 else {
        if isStart { pinchStart = nil }
        return
      }
      let x0 = event.touchClientX(0), y0 = event.touchClientY(0)
      let x1 = event.touchClientX(1), y1 = event.touchClientY(1)
      let distance = ((x1 - x0) * (x1 - x0) + (y1 - y0) * (y1 - y0)).squareRoot()
      guard distance > 0 else { return }
      event.preventDefault()
      let cx = (x0 + x1) / 2 - box.x
      let cy = (y0 + y1) / 2 - box.y
      let existingPinch = pinchStart
      if isStart || existingPinch?.overlay != false {
        let startZoom = currentZoom()
        var contentX = Double.nan
        var contentY = Double.nan
        if let layer = shownLayer(), let layerBox = layer.getBoundingClientRect(), startZoom > 0 {
          let screen = screenScale(of: pane, box: box)
          if let pt = ViewerZoom.pagePoint(
            offset: (layerBox.x - box.x, layerBox.y - box.y), screen: screen,
            anchor: (cx, cy), zoom: startZoom)
          {
            contentX = pt.0
            contentY = pt.1
          }
        }
        pinchStart = ViewerZoom.TouchPinch(
          distance: distance, zoom: startZoom,
          contentX: contentX, contentY: contentY,
          centerX: cx, centerY: cy,
          overlay: false)
        return
      }
      guard var start = pinchStart, let targetZoom = start.zoom(forDistance: distance) else { return }
      let fixedPoint: (Double, Double)? =
        (!reflowOn && start.contentX.isFinite && start.contentY.isFinite)
        ? (start.contentX, start.contentY) : nil
      let anchor = ViewerZoom.ScrollAnchor(
        from: (start.lastCenterX, start.lastCenterY), to: (cx, cy), contentPoint: fixedPoint)
      start.lastCenterX = cx
      start.lastCenterY = cy
      pinchStart = start
      zoom(to: targetZoom, about: anchor)
    }

    /// One finger on the overlay at rest: where it was last.
    private var touchStart: (x: Double, y: Double)?
    /// A drag under way: where it began, and the scroll it began at.
    private var panStart: (x: Double, y: Double, left: Double, top: Double)?
    private var pendingOverlayDrag: (dx: Double, dy: Double) = (0, 0)
    private var overlayDragQueued = false
    private var pendingScrollDrag: (x: Double, y: Double)? = nil
    private var scrollDragQueued = false
    private var pendingCompareOverlayDrag: (dx: Double, dy: Double) = (0, 0)
    private var compareOverlayDragQueued = false
    private var pendingCompareScrollDrag: (x: Double, y: Double)? = nil
    private var compareScrollDragQueued = false
    private var panMoveListener: Int32 = -1
    private var panUpListener: Int32 = -1
    private var panBlurListener: Int32 = -1
    /// Whether the press under way, or just ended, moved: a pan, not a
    /// click. Any movement counts, as the browser exposes no drag threshold.
    private var panMoved = false

    /// Whether a point of the viewport is on text: the character the caret
    /// would stand by there (`caretPositionFromPoint`) has the point in its
    /// box, either side of the caret.
    private func isOnText(x: Double, y: Double) -> Bool {
      if let hit = document.elementFromPoint(x, y), let _ = hit.closest(".tei-word, .tei-run, .tei-noted") {
        return true
      }
      guard let caret = document.caretPositionFromPoint(x, y), let text = caret.offsetNode as? DOM.Text else {
        return false
      }
      for (start, end) in [(caret.offset - 1, caret.offset), (caret.offset, caret.offset + 1)]
      where start >= 0 && end <= text.length {
        let range = document.createRange()
        range.setStart(text, start)
        range.setEnd(text, end)
        if let box = range.getBoundingClientRect(),
          x >= box.left - 6, x <= box.right + 6, y >= box.top - 3, y <= box.bottom + 3
        {
          return true
        }
      }
      return false
    }

    /// A press of the main button off the text starts a pan; on the text,
    /// a double or triple click (a word, a line) and Shift (extend) are left
    /// to the browser's own selection.
    private func beginPan(_ event: Event) {
      if overlayLocked {
        guard overlayRests, event.button == 0, event.clickCount <= 1, !event.shiftKey,
          event.target?.closest(".tei-word, .tei-run, .tei-noted") == nil,
          !isOnText(x: event.clientX, y: event.clientY), let pane = parsePane
        else { return }
        // The overlay at rest: a drag pans the text and its structure as one.
        event.preventDefault()
        pane.focus(DOM.FocusOptions(preventScroll: true))
        panMoved = false
        panStart = (event.clientX, event.clientY, 0, 0)
        pendingOverlayDrag = (0, 0)
        pointParse(at: nil)
        endPan()
        panMoveListener = window.addEventListener(.mousemove) { [self] e in
          guard let start = self.panStart else { return }
          let dx = e.clientX - start.x
          let dy = e.clientY - start.y
          if dx != 0 || dy != 0 {
            self.panMoved = true
            self.parsePane?.setAttribute(data("dragging"), "true")
          }
          self.panStart = (e.clientX, e.clientY, 0, 0)
          self.pendingOverlayDrag = (self.pendingOverlayDrag.dx + dx, self.pendingOverlayDrag.dy + dy)
          if self.overlayDragQueued { return }
          self.overlayDragQueued = true
          _ = window.requestAnimationFrame { [self] in
            self.overlayDragQueued = false
            self.flushOverlayDrag()
          }
        }
        panUpListener = window.addEventListener(.mouseup) { [self] _ in
          self.flushOverlayDrag()
          let wasClick = !self.panMoved
          self.panStart = nil
          self.endPan()
          if wasClick { self.clearParseSelection() }
        }
        panBlurListener = window.addEventListener("blur") { [self] _ in
          self.panStart = nil
          self.endPan()
        }
        return
      }
      // Reflowed, a press selects text as in any text pane: nothing pans.
      guard !reflowOn, !rawVisible, let pane = parsePane, event.button == 0, event.clickCount <= 1, !event.shiftKey,
        event.target?.closest(".tei-word, .tei-run, .tei-noted") == nil,
        !isOnText(x: event.clientX, y: event.clientY)
      else { return }
      // Code being edited takes its own presses: its caret, its selection.
      if let _ = event.target?.closest("input, textarea, select, [contenteditable='true'], [contenteditable='plaintext-only']") {
        return
      }
      // No selection begun, and the focus the press would have given, the
      // page left where it is.
      event.preventDefault()
      pane.focus(DOM.FocusOptions(preventScroll: true))
      textMatchAnimation += 1
      parseGestureGeneration += 1
      matchFrame()
      panMoved = false
      panStart = (event.clientX, event.clientY, pane.scrollLeft, pane.scrollTop)
      pendingScrollDrag = nil
      pointParse(at: nil)
      endPan()
      panMoveListener = window.addEventListener(.mousemove) { [self] e in
        guard let start = self.panStart, let pane = self.parsePane else { return }
        if e.clientX != start.x || e.clientY != start.y {
          self.panMoved = true
          pane.setAttribute(data("dragging"), "true")
        }
        self.pendingScrollDrag = (e.clientX, e.clientY)
        if self.scrollDragQueued { return }
        self.scrollDragQueued = true
        _ = window.requestAnimationFrame { [self] in
          self.scrollDragQueued = false
          self.flushScrollDrag()
        }
      }
      panUpListener = window.addEventListener(.mouseup) { [self] _ in
        self.flushScrollDrag()
        let wasClick = !self.panMoved
        self.panStart = nil
        self.endPan()
        if wasClick { self.clearParseSelection() }
      }
      panBlurListener = window.addEventListener("blur") { [self] _ in
        self.panStart = nil
        self.endPan()
      }
    }

    private func flushOverlayDrag() {
      let delta = pendingOverlayDrag
      pendingOverlayDrag = (0, 0)
      guard delta.dx != 0 || delta.dy != 0 else { return }
      panOverlay(by: delta.dx, delta.dy)
    }

    private func flushScrollDrag() {
      guard let pt = pendingScrollDrag, let start = panStart, let pane = parsePane else {
        pendingScrollDrag = nil
        return
      }
      pendingScrollDrag = nil
      pane.scrollLeft = start.left - (pt.x - start.x)
      pane.scrollTop = start.top - (pt.y - start.y)
      if parseDiffOverlayActive {
        syncCompareParseOverlay(scrollOnly: true)
      } else {
        matchFrame()
      }
    }

    /// Clears a non-collapsed browser text selection touching `parsePane`
    /// when the user clicks empty whitespace inside the Parse pane (since
    /// `beginPan` prevents default on `mousedown`).
    private func clearParseSelection() {
      guard let pane = parsePane, let selection = window.getSelection(), !selection.isCollapsed else { return }
      if selection.containsNode(pane, allowPartialContainment: true) {
        selection.removeAllRanges()
      }
    }

    private func cancelPaneGestures() {
      panStart = nil
      endPan()
      comparePanStart = nil
      endComparePan()
      pinchStart = nil
      touchStart = nil
      comparePinchStart = nil
      compareTouchStart = nil
      parseGesture.cancel()
      compareGesture.cancel()
    }

    private func endPan() {
      pendingOverlayDrag = (0, 0)
      pendingScrollDrag = nil
      if panMoveListener >= 0 { window.removeEventListener(.mousemove, panMoveListener) }
      if panUpListener >= 0 { window.removeEventListener(.mouseup, panUpListener) }
      if panBlurListener >= 0 { window.removeEventListener("blur", panBlurListener) }
      panMoveListener = -1
      panUpListener = -1
      panBlurListener = -1
      parsePane?.removeAttribute(data("dragging"))
    }

    /// The keys of the focused pane: the arrows pan by a wheel's travel
    /// (`ViewerZoom.wheelTravel`), + and − zoom by a wheel's step about the
    /// pane's middle, 0 sets its actual size.
    private func zoomKey(_ event: Event) {
      // Never hijack browser shortcuts (Cmd/Ctrl/Alt + zoom or navigation).
      guard !event.metaKey && !event.ctrlKey && !event.altKey else { return }
      // The pane's own keys, when it has the focus: a word's arrows move
      // between words, a field's its caret.
      guard !rawVisible, let pane = parsePane, let target = event.target, target.id == pane.id,
        let box = pane.getBoundingClientRect()
      else { return }
      let key = event.key
      if event.shiftKey && stringStartsWith(key, "Arrow") { return }
      let middle = (box.width / 2, box.height / 2)
      if overlayLocked {
        // The overlay at rest: its keys move the text and its structure as one.
        guard overlayRests else { return }
        if stringEquals(key, "+") || stringEquals(key, "=") {
          zoomOverlayBy(factor: ViewerZoom.wheelFactor(-ViewerZoom.wheelTravel), about: middle)
        } else if stringEquals(key, "-") {
          zoomOverlayBy(factor: ViewerZoom.wheelFactor(ViewerZoom.wheelTravel), about: middle)
        } else if stringEquals(key, "0") {
          // The image back to its fit, the edition on it; the fit kept for
          // the pages turned to next (user, 2026-10-30).
          fitOverlay()
        } else if stringEquals(key, "ArrowLeft") {
          panOverlay(by: ViewerZoom.wheelTravel, 0)
        } else if stringEquals(key, "ArrowRight") {
          panOverlay(by: -ViewerZoom.wheelTravel, 0)
        } else if stringEquals(key, "ArrowUp") {
          panOverlay(by: 0, ViewerZoom.wheelTravel)
        } else if stringEquals(key, "ArrowDown") {
          panOverlay(by: 0, -ViewerZoom.wheelTravel)
        } else {
          return
        }
        event.preventDefault()
        event.stopPropagation()
        return
      }
      // Reflowed or as code, the arrows scroll the text pane as the
      // browser's own.
      if (reflowOn || rawVisible) && stringStartsWith(key, "Arrow") { return }
      if stringEquals(key, "+") || stringEquals(key, "=") {
        textMatchAnimation += 1
        zoom(to: currentZoom() * ViewerZoom.wheelFactor(-ViewerZoom.wheelTravel), about: middle)
      } else if stringEquals(key, "-") {
        textMatchAnimation += 1
        zoom(to: currentZoom() * ViewerZoom.wheelFactor(ViewerZoom.wheelTravel), about: middle)
      } else if stringEquals(key, "0") {
        // Its actual size (100%), as the image's 0 sets its own.
        textMatchAnimation += 1
        parseGestureGeneration += 1
        typedZoom = nil
        setZoomScale(nil, atFit: false)
        sessionStorage.removeItem(zoomStorageKey)
        applyZoom(about: nil)
        matchFrame()
      } else if stringEquals(key, "ArrowLeft") {
        textMatchAnimation += 1
        parseGestureGeneration += 1
        pane.scrollLeft -= ViewerZoom.wheelTravel
        if parseDiffOverlayActive { syncCompareParseOverlay(scrollOnly: true) }
      } else if stringEquals(key, "ArrowRight") {
        textMatchAnimation += 1
        parseGestureGeneration += 1
        pane.scrollLeft += ViewerZoom.wheelTravel
        if parseDiffOverlayActive { syncCompareParseOverlay(scrollOnly: true) }
      } else if stringEquals(key, "ArrowUp") {
        textMatchAnimation += 1
        parseGestureGeneration += 1
        pane.scrollTop -= ViewerZoom.wheelTravel
        if parseDiffOverlayActive { syncCompareParseOverlay(scrollOnly: true) }
      } else if stringEquals(key, "ArrowDown") {
        textMatchAnimation += 1
        parseGestureGeneration += 1
        pane.scrollTop += ViewerZoom.wheelTravel
        if parseDiffOverlayActive { syncCompareParseOverlay(scrollOnly: true) }
      } else {
        return
      }
      event.preventDefault()
      event.stopPropagation()
    }

    private func zoom(to value: Double, about anchor: (x: Double, y: Double)) {
      zoom(to: value, about: ViewerZoom.ScrollAnchor(at: anchor))
    }

    private func zoom(to value: Double, about anchor: ViewerZoom.ScrollAnchor) {
      parseGestureGeneration += 1
      // Text typed in zooms alone (`typedZoom`): the image never follows it.
      if typedLayerShown {
        typedZoom = value
        applyZoom(about: anchor)
        return
      }
      textMatchAnimation += 1
      setZoomScale(lastFit > 0 ? value / lastFit : nil, atFit: false)
      applyZoom(about: anchor, requestedZoom: value)
      // Even at a zoom limit, cancelling a reattach must bring the image
      // to the text's current view, including the newest input.
      matchFrame()
    }

    // MARK: - Pane sync

    /// The image and the rendered text, Reflow off, show the same part of
    /// their page (a dev experiment, user 2026-10-12; on, no switch): each
    /// a fraction of its own page and a zoom over its own fit
    /// (`ViewerZoom.Region`), so a move in one is matched in the other. The
    /// code is not: its lines are not the page's. A move made to match is
    /// never matched back: the image's is told to no one, and the text's
    /// scroll is known by where it was put (`matchedScroll`).
    private var lastFit = ViewerZoom.actualSize
    private var matchedScroll: (x: Double, y: Double)?
    /// The text zooms as far over its fit as its page's image can over its
    /// own (`ViewerZoom.Region.maxScale`), synced or not, so the two sizes
    /// match and stay matched; with no image, to `maxOverFit` times its fit.
    private func matchedMaxScale(fit: Double) -> Double? {
      guard tracesFrame && frameShown && !rawVisible && !reflowOn else { return nil }
      guard let region = shownFrame?.region else { return nil }
      return textTerms(region, fit: fit).maxScale
    }

    private typealias SyncBlocks = (
      transform: OverlayRegistration.SyncTransform, layer: (width: Double, height: Double),
      figureY: (text: Double, scan: Double)?
    )

    /// Map the rendered ink to the scan. Without a measured or figure
    /// zone or rendered ink, each pane is matched by its whole.
    private func syncBlocks() -> SyncBlocks? {
      // The layer's own size, its layout's: its box over the zoom its
      // attribute states read a page turned to, not yet scaled, at the
      // page before's zoom (Hamlet Q1's cover from p. 3, a zoom set by
      // hand, opened 5.7 times its fit; user 2026-10-31).
      let measured = overlayZone()
      guard let sizing = shownFrame?.sizing, let zone = measured ?? figureUnionZone(), let layer = shownLayer(),
        layer.offsetWidth > 0, layer.offsetHeight > 0
      else { return nil }
      guard let ink = textBlock(in: layer, drawnAt: currentZoom()),
        let transform = OverlayRegistration.SyncTransform(
          textBlock: ink, scanZone: zone, scanSize: (sizing.width, sizing.height))
      else { return nil }
      if case .some = measured { return (transform, (layer.offsetWidth, layer.offsetHeight), nil) }
      // Rounding a short leaf to offsetHeight magnifies the error when
      // the viewport center lies far outside the ink.
      let height = leafWatch?.leaf.id == layer.id && fittedLeaf.height > 0 ? fittedLeaf.height : layer.offsetHeight
      let scanY = (zone[1] + zone[5]) / 2 * sizing.height / Self.zoneExtent
      return (transform, (layer.offsetWidth, height), ((ink[1] + ink[3]) / 2, scanY))
    }

    /// Scrollbar-free content width of `pane` in CSS pixels (`paneBox - borders - padding`),
    /// falling back to `pane.clientWidth` when geometry is unavailable.
    private func scrollbarFreePaneWidth(_ pane: DOM.Element) -> Double {
      guard let paneBox = pane.getBoundingClientRect(), paneBox.width > 0 else { return Double(pane.clientWidth) }
      let screen = screenScale(of: pane, box: paneBox)
      let style = window.getComputedStyle(pane)
      let borderX = pixels(style.getPropertyValue("border-left-width")) + pixels(style.getPropertyValue("border-right-width"))
      let paddingX = pixels(style.getPropertyValue("padding-left")) + pixels(style.getPropertyValue("padding-right"))
      let width = ViewerZoom.layoutFloor(paneBox.width / screen.x - borderX - paddingX)
      return width > 0 ? width : Double(pane.clientWidth)
    }

    private func setPaneAtFit(_ pane: DOM.Element, _ atFit: Bool) {
      if atFit {
        if !stringEquals(pane.getAttribute(data("at-fit")) ?? "", "true") {
          pane.setAttribute(data("at-fit"), "true")
        }
      } else if pane.hasAttribute(data("at-fit")) {
        pane.removeAttribute(data("at-fit"))
      }
    }

    /// A region of the text (fractions of its layer, its zoom over its fit)
    /// as the image's: mapped through the registered projective homography
    /// (`syncBlocks`) with local Jacobian zoom scale at the anchor.
    private func frameTerms(_ text: ViewerZoom.Region, synced: SyncBlocks?) -> ViewerZoom.Region {
      guard let synced, let sizing = shownFrame?.sizing, let pane = parsePane, lastFit > 0,
        text.scale > 0
      else { return text }
      let paneW = scrollbarFreePaneWidth(pane)
      guard paneW > 0 else { return text }
      let (transform, layer, figureY) = synced
      guard let mapped = transform.mapTextToScan(
        x: text.centerX * layer.width, y: text.centerY * layer.height)
      else { return text }
      let factor = (sizing.viewportWidth / paneW) * (lastFit / sizing.fit) / mapped.scale
      guard factor.isFinite, factor > 0 else { return text }
      // The text at its fit is the image at its fit, as `textTerms` has it
      // the other way: a mode, never a number. The leaf fills its pane and
      // the photograph holds more than the leaf (user, 2026-10-31), so the
      // text block's share mapped as a number zoomed Hamlet Q1's cover
      // past its fit, its edge cut off, and the text, mapped back, past
      // its own, a scrollbar across.
      let textSpan = max(layer.width, layer.height)
      let atFit = text.scale <= Self.wholeScale || (text.scale - 1) * lastFit * textSpan < 1
      let mappedScale = atFit ? 1 : max(1, text.scale * factor)
      let mappedMax = max(1, max(1, text.maxScale) * factor)
      var centerY = mapped.y / sizing.height
      let zoom = text.scale * lastFit
      if let figureY, !atFit, layer.height * zoom <= pane.clientHeight {
        // Preserve the ink center's offset in displayed pixels. The zoom
        // follows the horizontal scale, which can differ from the vertical.
        let offset = (text.centerY * layer.height - figureY.text) * zoom
        centerY = (figureY.scan + offset / (mappedScale * sizing.fit)) / sizing.height
      }
      return .init(
        centerX: mapped.x / sizing.width,
        centerY: centerY,
        scale: mappedScale, maxScale: mappedMax)
    }

    /// A region of the image as the text's (`frameTerms` the other way via the
    /// exact inverse homography and local Jacobian at the mapped anchor).
    private func textTerms(_ frame: ViewerZoom.Region, fit: Double? = nil) -> ViewerZoom.Region {
      // During layout lastFit still belongs to the previous leaf or pane size.
      let textFit = fit ?? lastFit
      guard let synced = syncBlocks(), let sizing = shownFrame?.sizing, let pane = parsePane, textFit > 0,
        frame.scale > 0
      else { return frame }
      let paneW = scrollbarFreePaneWidth(pane)
      guard paneW > 0 else { return frame }
      let (transform, layer, figureY) = synced
      guard let mapped = transform.mapScanToText(
        x: frame.centerX * sizing.width, y: frame.centerY * sizing.height)
      else { return frame }
      let factor = ViewerZoom.textScaleFactor(
        paneWidth: paneW, frameWidth: sizing.viewportWidth,
        frameFit: sizing.fit, textFit: textFit, scanPerText: mapped.scale)
      guard factor.isFinite, factor > 0 else { return frame }
      // The image at its fit is the text at its fit, each its whole in
      // its pane: a mode, never a number. Mapped as a number, it was
      // the fit of the page turned from (`lastFit`) over a layer not yet
      // laid out, and the page turned to (Hamlet Q1's cover from p. 3,
      // user 2026-10-31) opened at that zoom, its leaf cut off.
      let frameSpan = max(sizing.width, sizing.height)
      let atFit = frame.scale <= Self.wholeScale || (frame.scale - 1) * sizing.fit * frameSpan < 1
      let mappedScale = atFit ? 1 : max(1, frame.scale * factor)
      let mappedMax = max(1, max(1, frame.maxScale) * factor)
      var centerY = mapped.y / layer.height
      let zoom = mappedScale * textFit
      if let figureY, !atFit, layer.height * zoom <= pane.clientHeight {
        // Frame's center already reflects its clamped pan, including when
        // the scan is taller than its viewport. Invert frameTerms in pixels.
        let offset = (frame.centerY * sizing.height - figureY.scan) * frame.scale * sizing.fit
        centerY = (figureY.text + offset / zoom) / layer.height
      }
      return .init(
        centerX: mapped.x / layer.width,
        centerY: centerY,
        scale: mappedScale, maxScale: mappedMax)
    }

    /// How far over its fit the text zooms with no image beside it.
    private static let maxOverFit = 8.0

    /// A region's scale at which it is at its fit, its rounding allowed.
    private static let wholeScale = 1.0001

    /// The most the text zooms in, its fit being `fit`.
    private func maxZoom(fit: Double) -> Double {
      // With no image, as far as `maxOverFit` times its fit (user,
      // 2026-10-31: Hamlet Q1's cover, the image off, stopped at 100%,
      // 1.6 times its fit; the scan beside it zooms to its pixels).
      guard let scale = matchedMaxScale(fit: fit) else { return max(fit * Self.maxOverFit, ViewerZoom.actualSize) }
      return max(fit, fit * scale)
    }

    /// Whether the text pane traces the canvas shown (`ArtifactView.traced`):
    /// text that follows whichever canvas is on screen, or a quote as typed,
    /// traces none and is never matched to the image (user, 2026-11-05: a
    /// typed quote opened scrolled to the image's middle, mid-word).
    private var tracesFrame: Bool { !parseFollowsFrame && !typedParse }

    /// Whether the two are matched now.
    private var syncs: Bool {
      tracesFrame && !overlayOn && !overlayLeaving && syncOn && !reflowOn && !codeShown && frameShown
        && shownFrame != nil
    }

    /// What the text shows now, nil until it has a size.
    private func textRegion() -> ViewerZoom.Region? {
      guard let pane = parsePane, let layer = shownLayer(), let box = layer.getBoundingClientRect(),
        let paneBox = pane.getBoundingClientRect(), box.width > 0, box.height > 0
      else { return nil }
      let zoom = parseDouble(layer.getAttribute(data("zoom")) ?? "") ?? ViewerZoom.actualSize
      let axes = pageAxes(in: pane, paneBox: paneBox, box: box)
      return .init(
        centerX: axes.x.projectedCenter, centerY: axes.y.projectedCenter,
        scale: zoom / lastFit, maxScale: maxZoom(fit: lastFit) / lastFit)
    }

    /// The image's latest raw Frame region, for the text to take at the next
    /// frame: a burst of wheel events moves the text once a frame, and keeping
    /// it in Frame space until applied ensures `textTerms` always uses the
    /// pane's current `lastFit` (never double-scaling on resize).
    private var frameMatch = ViewerZoom.PendingMatch()
    private var matchQueued = false
    private var pendingFrameMatch: Bool { frameMatch.fromParse }
    /// Incremented on any user-initiated Parse gesture (scroll, pan, wheel/key
    /// zoom, Parse-to-Frame match) so deferred Frame-to-Parse callbacks (e.g.
    /// the 1-frame overlay-exit verification rAF) never overwrite it.
    private var parseGestureGeneration = 0

    private var textMatchAnimation = 0

    /// Reattaching is a reader action, so visibly move into the image's view.
    /// A newer gesture or mode change cancels the interpolation.
    private func animateTextMatch(to rawTarget: ViewerZoom.Region) {
      textMatchAnimation += 1
      _ = frameMatch.take()
      guard syncs, let start = textRegion(), !window.matchMedia("(prefers-reduced-motion: reduce)") else {
        matchText(to: rawTarget)
        return
      }
      let target = textTerms(rawTarget)
      let ticket = textMatchAnimation
      let began = window.performance.now()
      @Sendable func step() {
        guard ticket == self.textMatchAnimation, self.syncs, self.isInDocument else { return }
        let progress = min(1, max(0, (window.performance.now() - began) / 400))
        if progress >= 1 {
          self.applyMatchText(frameRegion: rawTarget)
          return
        }
        let eased = progress * progress * (3 - 2 * progress)
        func between(_ a: Double, _ b: Double) -> Double { a + (b - a) * eased }
        self.applyMatchTextRegion(.init(
          centerX: between(start.centerX, target.centerX),
          centerY: between(start.centerY, target.centerY),
          scale: between(start.scale, target.scale), maxScale: target.maxScale))
        _ = window.requestAnimationFrame { step() }
      }
      _ = window.requestAnimationFrame { step() }
    }

    /// The text at the image's region, at the next frame.
    private func matchText(to frameRegion: ViewerZoom.Region) {
      textMatchAnimation += 1
      frameMatch.enqueue(.peer(frameRegion))
      scheduleMatch()
    }

    /// Both directions share a frame: the latest reader move wins, and
    /// an older move from the other pane cannot overwrite it afterwards.
    private func scheduleMatch() {
      if matchQueued { return }
      matchQueued = true
      _ = window.requestAnimationFrame { [self] in
        self.matchQueued = false
        self.applyPendingMatch()
      }
    }

    private func applyPendingMatch() {
      guard let source = frameMatch.take(), syncs else { return }
      switch source {
      case .peer(let frameRegion):
        if let frameRegion { applyMatchText(frameRegion: frameRegion) }
      case .parse:
        guard let canvas = shownFrame, let region = textRegion() else { return }
        let synced = self.syncBlocks()
        let target = self.frameTerms(region, synced: synced)
        canvas.show(region: target)
        // Frame centers a short image and clamps a tall one at its edges.
        // Move only the short leaf's margin by the pan Frame could not take.
        if target.scale > Self.wholeScale, let synced, let figureY = synced.figureY,
          let actual = canvas.region, abs(actual.centerY - target.centerY) > 1e-6,
          let pane = self.parsePane, let scaleBox = self.shownLayer()?.parentElement,
          stringEquals(scaleBox.getAttribute(data("page-scale")) ?? "", "true")
        {
          let zoom = region.scale * self.lastFit
          let height = ViewerZoom.layoutFloor(synced.layer.height * zoom)
          if height <= pane.clientHeight, let sizing = canvas.sizing {
            let scanY = canvas.panPosition.y + figureY.scan * canvas.currentZoom
            let top = (pane.clientHeight - sizing.viewportHeight) / 2 + scanY - figureY.text * zoom
            self.setShortLeafTop(scaleBox, top: top, room: pane.clientHeight - height)
          }
        }
      }
    }

    /// The text's zoom, then its scroll, in one frame: converts the raw Frame
    /// region through `textTerms` against a fresh `lastFit` (recomputing from
    /// the original `frameRegion` if `applyZoom` updated `lastFit`), so a
    /// resize never double-scales, and sets scroll from the region's own point
    /// so no rounding adds up.
    private func applyMatchText(frameRegion: ViewerZoom.Region) {
      guard syncs else { return }
      guard let pane = parsePane, let layer = shownLayer() else {
        if frameRegion.scale <= Self.wholeScale { setZoomScale(nil, atFit: true) }
        return
      }
      let fitBefore = lastFit
      let hasContent = hasParseContent(layer)
      let needsScaleBox = !stringEquals(layer.parentElement?.getAttribute(data("page-scale")) ?? "", "true")
      var region = textTerms(frameRegion)
      // Pan-only fast path: when scaling is already in place, the pane size
      // has not changed since `lastFit` was measured, and zoom did not change,
      // skip `applyZoom` / `applyPageScale` (which would otherwise run full
      // layout + style recalc on every single synced Frame pan frame).
      let paneUnchanged: Bool
      if let paneBox = pane.getBoundingClientRect(),
        lastFitPaneSize.width > 0, lastFitPaneSize.height > 0
      {
        paneUnchanged = abs(paneBox.width - lastFitPaneSize.width) < 0.5
          && abs(paneBox.height - lastFitPaneSize.height) < 0.5
      } else {
        paneUnchanged = false
      }
      if hasContent && paneUnchanged && !needsScaleBox && leafWatch?.leaf.id == layer.id && fittedLeaf.width > 0
        && fittedLeaf.height > 0 && !overlayOn && !overlayLeaving && !reflowOn
        && !codeLayerShown && !typedLayerShown && lastFit > 0 && layer.hasAttribute(data("zoom"))
      {
        let targetAtFit = region.scale <= Self.wholeScale
        let targetZoom = targetAtFit ? lastFit : max(lastFit, min(maxZoom(fit: lastFit), lastFit * region.scale))
        if abs(targetZoom - currentZoom()) < 1e-4 {
          setZoomScale(targetAtFit ? nil : region.scale, atFit: targetAtFit)
          scrollParse(to: region, in: pane, layer: layer)
          return
        }
      }
      if !hasContent {
        // Shown at its fit, the reader's zoom kept (`applyPageScale`).
      } else if region.scale <= Self.wholeScale {
        // At its fit, the page's own fit, measured as it is laid out.
        setZoomScale(nil, atFit: true)
      } else {
        setZoomScale(region.scale, atFit: false)
      }
      applyZoom(about: nil, matching: true)
      if hasContent, abs(lastFit - fitBefore) > 1e-4 || needsScaleBox {
        region = textTerms(frameRegion)
        if frameRegion.scale > Self.wholeScale {
          if region.scale <= Self.wholeScale {
            setZoomScale(nil, atFit: true)
          } else {
            setZoomScale(region.scale, atFit: false)
          }
          applyZoom(about: nil, matching: true)
        }
      }
      scrollParse(to: region, in: pane, layer: layer)
    }

    /// Applies an already-converted text-space `region` (used by
    /// `animateTextMatch` while interpolating in text-region space).
    private func applyMatchTextRegion(_ textRegion: ViewerZoom.Region) {
      guard syncs else { return }
      guard let pane = parsePane, let layer = shownLayer() else {
        if textRegion.scale <= Self.wholeScale { setZoomScale(nil, atFit: true) }
        return
      }
      let fitBefore = lastFit
      let hasContent = hasParseContent(layer)
      if !hasContent {
        // Shown at its fit, the reader's zoom kept (`applyPageScale`).
      } else if textRegion.scale <= Self.wholeScale {
        // At its fit, the page's own fit, measured as it is laid out.
        setZoomScale(nil, atFit: true)
      } else {
        setZoomScale(textRegion.scale, atFit: false)
      }
      applyZoom(about: nil, matching: true)
      if hasContent, textRegion.scale > Self.wholeScale, abs(lastFit - fitBefore) > 1e-4 {
        setZoomScale(textRegion.scale, atFit: false)
        applyZoom(about: nil, matching: true)
      }
      scrollParse(to: textRegion, in: pane, layer: layer)
    }

    private func setScaleBoxMargin(_ scaleBox: DOM.Element, property: String, value: Double) {
      let raw = scaleBox.style.getPropertyValue(property)
      if stringIsEmpty(raw) || abs(pixels(raw) - value) > 1e-4 {
        scaleBox.style.setProperty(property, stringJoin([doubleToString(value), "px"], separator: ""))
      }
    }

    private func setShortLeafTop(_ scaleBox: DOM.Element, top: Double, room: Double) {
      setScaleBoxMargin(scaleBox, property: "margin-block-start", value: ViewerZoom.layoutFloor(max(0, min(room, top))))
    }

    private func scrollParse(to region: ViewerZoom.Region, in pane: DOM.Element, layer: DOM.Element) {
      let scaleBox: DOM.Element?
      if let parent = layer.parentElement, stringEquals(parent.getAttribute(data("page-scale")) ?? "", "true") {
        scaleBox = parent
      } else {
        scaleBox = nil
      }
      let leftOverhang = leafWatch?.leaf.id == layer.id ? fittedLeafLeftOverhang : 0
      let minMarginX = ViewerZoom.scaleBoxMinMarginX(leftOverhang: leftOverhang, zoom: currentZoom())
      if region.scale <= Self.wholeScale {
        if let scaleBox, let paneBox = pane.getBoundingClientRect(), let box = layer.getBoundingClientRect() {
          let screen = screenScale(of: pane, box: paneBox)
          let style = window.getComputedStyle(pane)
          let borderX = pixels(style.getPropertyValue("border-left-width")) + pixels(style.getPropertyValue("border-right-width"))
          let borderY = pixels(style.getPropertyValue("border-top-width")) + pixels(style.getPropertyValue("border-bottom-width"))
          let paddingX = pixels(style.getPropertyValue("padding-left")) + pixels(style.getPropertyValue("padding-right"))
          let paddingY = pixels(style.getPropertyValue("padding-top")) + pixels(style.getPropertyValue("padding-bottom"))
          let paneWidth = ViewerZoom.layoutFloor(paneBox.width / screen.x - borderX - paddingX)
          let paneHeight = ViewerZoom.layoutFloor(paneBox.height / screen.y - borderY - paddingY)
          if paneWidth > 0, paneHeight > 0 {
            let scaleBoxWidth = ViewerZoom.layoutFloor(box.width / screen.x)
            let scaleBoxHeight = ViewerZoom.layoutFloor(box.height / screen.y)
            setPaneAtFit(pane, scaleBoxWidth + minMarginX <= paneWidth && scaleBoxHeight <= paneHeight)
            setScaleBoxMargin(
              scaleBox, property: "margin-inline-start",
              value: ViewerZoom.scaleBoxHorizontalMargin(
                scaleBoxWidth: scaleBoxWidth, centerWidth: paneWidth, minMarginX: minMarginX))
            setScaleBoxMargin(
              scaleBox, property: "margin-block-start",
              value: ViewerZoom.layoutFloor(max(0, (paneHeight - scaleBoxHeight) / 2)))
          }
        } else {
          setPaneAtFit(pane, true)
        }
        pane.scrollLeft = 0
        pane.scrollTop = 0
        matchedScroll = (0, 0)
        detachedParseCenter = nil
        return
      }
      guard var box = layer.getBoundingClientRect(), let paneBox = pane.getBoundingClientRect() else { return }
      let screen = screenScale(of: pane, box: paneBox)
      let boxWidth = box.width / screen.x
      let boxHeight = box.height / screen.y
      let style = window.getComputedStyle(pane)
      let borderLeft = pixels(style.getPropertyValue("border-left-width"))
      let borderRight = pixels(style.getPropertyValue("border-right-width"))
      let borderTop = pixels(style.getPropertyValue("border-top-width"))
      let borderBottom = pixels(style.getPropertyValue("border-bottom-width"))
      let paddingLeft = pixels(style.getPropertyValue("padding-left"))
      let paddingRight = pixels(style.getPropertyValue("padding-right"))
      let paddingTop = pixels(style.getPropertyValue("padding-top"))
      let paddingBottom = pixels(style.getPropertyValue("padding-bottom"))
      let insetX = borderLeft + paddingLeft
      let insetY = borderTop + paddingTop
      let paneWidth = ViewerZoom.layoutFloor(
        paneBox.width / screen.x - borderLeft - borderRight - paddingLeft - paddingRight)
      let paneHeight = ViewerZoom.layoutFloor(
        paneBox.height / screen.y - borderTop - borderBottom - paddingTop - paddingBottom)
      guard paneWidth > 0, paneHeight > 0 else { return }
      let scaleBoxWidth = ViewerZoom.layoutFloor(boxWidth)
      let scaleBoxHeight = ViewerZoom.layoutFloor(boxHeight)
      let fitsPane = scaleBoxWidth + minMarginX <= paneWidth && scaleBoxHeight <= paneHeight
      setPaneAtFit(pane, fitsPane)
      let roomWidth: Double
      let roomHeight: Double
      if fitsPane {
        roomWidth = paneWidth
        roomHeight = paneHeight
      } else {
        roomWidth = pane.clientWidth > 0 ? min(paneWidth, pane.clientWidth - paddingLeft - paddingRight) : paneWidth
        roomHeight = pane.clientHeight > 0 ? min(paneHeight, pane.clientHeight - paddingTop - paddingBottom) : paneHeight
      }
      var marginChanged = false
      let scrollX: Bool
      let scrollY: Bool
      if let scaleBox, scaleBoxWidth + minMarginX <= roomWidth {
        let desiredLeft = roomWidth / 2 - region.centerX * boxWidth
        let clampedLeft = ViewerZoom.scaleBoxHorizontalMargin(
          scaleBoxWidth: scaleBoxWidth, centerWidth: roomWidth, minMarginX: minMarginX, desired: desiredLeft)
        setScaleBoxMargin(scaleBox, property: "margin-inline-start", value: clampedLeft)
        pane.scrollLeft = 0
        scrollX = false
      } else {
        if let scaleBox {
          let raw = scaleBox.style.getPropertyValue("margin-inline-start")
          if stringIsEmpty(raw) || abs(pixels(raw) - minMarginX) > 1e-4 {
            scaleBox.style.setProperty("margin-inline-start", stringJoin([doubleToString(minMarginX), "px"], separator: ""))
            marginChanged = true
          }
        }
        scrollX = true
      }
      if let scaleBox, scaleBoxHeight <= roomHeight {
        let desiredTop = roomHeight / 2 - region.centerY * boxHeight
        setShortLeafTop(scaleBox, top: desiredTop, room: roomHeight - scaleBoxHeight)
        pane.scrollTop = 0
        scrollY = false
      } else {
        if let scaleBox {
          let raw = scaleBox.style.getPropertyValue("margin-block-start")
          if stringIsEmpty(raw) || abs(pixels(raw)) > 1e-4 {
            scaleBox.style.setProperty("margin-block-start", "0px")
            marginChanged = true
          }
        }
        scrollY = true
      }
      if marginChanged, let refreshed = layer.getBoundingClientRect() { box = refreshed }
      // The layer's place in what the pane scrolls, and the point to center.
      if scrollX {
        let left = (box.x - paneBox.x) / screen.x - insetX + pane.scrollLeft
        pane.scrollLeft = left + region.centerX * boxWidth - roomWidth / 2
      }
      if scrollY {
        let top = (box.y - paneBox.y) / screen.y - insetY + pane.scrollTop
        pane.scrollTop = top + region.centerY * boxHeight - roomHeight / 2
      }
      matchedScroll = (pane.scrollLeft, pane.scrollTop)
      detachedParseCenter = ViewerZoom.DetachedPageCenter(
        layerID: layer.id, centerX: region.centerX, centerY: region.centerY)
    }

    /// Captures the normalized viewport center of `layer` inside `pane` for
    /// passive resize restoration when detached.
    private func capturePageCenter(
      layer: DOM.Element, in pane: DOM.Element
    ) -> ViewerZoom.DetachedPageCenter? {
      guard let box = layer.getBoundingClientRect(), let paneBox = pane.getBoundingClientRect(),
        box.width > 0, box.height > 0, pane.clientWidth > 0, pane.clientHeight > 0
      else { return nil }
      let screen = screenScale(of: pane, box: paneBox)
      return ViewerZoom.DetachedPageCenter.capture(
        layerID: layer.id,
        offset: (box.x - paneBox.x, box.y - paneBox.y),
        extent: (box.width, box.height),
        screen: screen,
        inset: (pane.clientLeft, pane.clientTop),
        viewport: (pane.clientWidth, pane.clientHeight))
    }

    /// The image at the text's region, when the reader moved the text: at
    /// the next frame, once however many moves it saw.
    private func matchFrame() {
      parseGestureGeneration += 1
      if compareSyncs { scheduleCompareMatch() }
      guard syncs else { return }
      frameMatch.enqueue(.parse)
      scheduleMatch()
    }

    /// The pane scrolled: by the reader, matched; to match, let be.
    private func scrolled() {
      guard let pane = parsePane else { return }
      if restoreFitScroll(pane) {
        matchedScroll = (0, 0)
        return
      }
      // Where it was put to match, within a pixel's rounding: no echo.
      if let matched = matchedScroll, abs(pane.scrollLeft - matched.x) <= 1, abs(pane.scrollTop - matched.y) <= 1 {
        return
      }
      // Ignore browser-emitted scroll clamps occurring while a pane resize is
      // pending remeasurement so detached centers stay intact and passive
      // resize never enqueues gesture sync.
      if !reflowOn, !codeLayerShown, !typedLayerShown, !overlayOn, !overlayLeaving,
        lastFitPaneSize.width > 0, lastFitPaneSize.height > 0,
        let paneBox = pane.getBoundingClientRect(),
        abs(paneBox.width - lastFitPaneSize.width) > 0.5 || abs(paneBox.height - lastFitPaneSize.height) > 0.5
      {
        return
      }
      matchedScroll = nil
      textMatchAnimation += 1
      parseGestureGeneration += 1
      if !reflowOn && !codeLayerShown && !typedLayerShown && !overlayOn && !overlayLeaving,
        let layer = shownLayer()
      {
        detachedParseCenter = capturePageCenter(layer: layer, in: pane)
      }
      if parseDiffOverlayActive {
        syncCompareParseOverlay(scrollOnly: true)
      } else {
        matchFrame()
      }
    }

    /// "12.5px" as 12.5; anything else as 0.
    private func pixels(_ value: String) -> Double {
      parseDouble(stringRemoveSuffix(value, "px")) ?? 0
    }

    private func scheduleZoom() {
      if zoomQueued { return }
      zoomQueued = true
      _ = window.requestAnimationFrame { [self] in
        self.zoomQueued = false
        guard self.isInDocument else { return }
        self.applyZoom(about: nil)
        if self.compareActive && !self.codeShown && !self.overlayOn && !self.overlayLeaving && !self.overlayFlipActive {
          self.applyCompareZoom(about: nil)
          if self.compareSyncs {
            self.compareMatch.refreshComparison()
            self.applyPendingCompareMatch()
          }
        }
      }
    }

    /// Whether a page has nothing set on it (a blank, a gap): no line but
    /// gaps.
    private func isBlank(_ layer: DOM.Element) -> Bool {
      layer.querySelector(".tei-line:not(.tei-line-gap)") == nil
    }

    /// The contain fit, never above the text's actual size: a page smaller
    /// than the pane is read at its size, its box filling the pane, never
    /// enlarged or shown small in it.
    private func containFit(width: Double, height: Double, paneWidth: Double, paneHeight: Double) -> Double {
      min(paneWidth / max(paneWidth, width), paneHeight / max(paneHeight, height))
    }

    /// The fit of the rendered text of the page `codeLayer` is on: measured
    /// from it as it would be shown—at its actual size, Reflow off; its
    /// height as it wraps, Reflow on—out of sight, then put back as it was.
    private func renderedFit(of codeLayer: DOM.Element, paneWidth: Double, paneHeight: Double) -> Double? {
      let name = stringEquals(codeLayer.getAttribute(data("layer")) ?? "", "translated-markup")
        ? "translated-rendering" : "rendering"
      guard let page = codeLayer.closest(".tei-page"),
        let rendered = page.querySelector(stringJoin(["[data-layer='", name, "']"], separator: ""))
      else { return nil }
      restoreFlow(of: rendered)
      let zoom = rendered.style.getPropertyValue("zoom")
      let transform = rendered.style.getPropertyValue("transform")
      rendered.style.setProperty("transform", "none")
      rendered.style.setProperty("visibility", "hidden")
      rendered.style.setProperty("position", "absolute")
      showLayer(rendered)
      // Reflowed, it wraps to the pane's width, as when shown: its width
      // set in its own pixels, and its type area's room read from that same
      // width at every zoom (`--tei-reflow-width`, `setReflowedZoom`).
      let reflowWidth = rendered.style.getPropertyValue("--tei-reflow-width")
      let reflowHeight = rendered.style.getPropertyValue("--tei-reflow-height")
      let renderedVertical = writingAxis(of: rendered).isVertical
      if reflowOn {
        if renderedVertical {
          rendered.style.setProperty("--tei-reflow-height", stringJoin([doubleToString(paneHeight), "px"], separator: ""))
        } else {
          rendered.style.setProperty("width", stringJoin([doubleToString(paneWidth), "px"], separator: ""))
          rendered.style.setProperty("--tei-reflow-width", stringJoin([doubleToString(paneWidth), "px"], separator: ""))
        }
      }
      var fit: Double?
      if reflowOn {
        fit = reflowedFit(rendered, paneHeight: paneHeight, width: nil)
      } else if let box = measure(rendered, at: ViewerZoom.actualSize), box.width > 0, box.height > 0 {
        fit = containFit(width: box.width, height: box.height, paneWidth: paneWidth, paneHeight: paneHeight)
      }
      rendered.style.display(.none)
      if stringIsEmpty(transform) {
        _ = rendered.style.removeProperty("transform")
      } else {
        rendered.style.setProperty("transform", transform)
      }
      _ = rendered.style.removeProperty("visibility")
      _ = rendered.style.removeProperty("position")
      _ = rendered.style.removeProperty("width")
      if stringIsEmpty(reflowWidth) {
        _ = rendered.style.removeProperty("--tei-reflow-width")
      } else {
        rendered.style.setProperty("--tei-reflow-width", reflowWidth)
      }
      if stringIsEmpty(reflowHeight) {
        _ = rendered.style.removeProperty("--tei-reflow-height")
      } else {
        rendered.style.setProperty("--tei-reflow-height", reflowHeight)
      }
      if stringIsEmpty(zoom) {
        _ = rendered.style.removeProperty("zoom")
      } else {
        rendered.style.setProperty("zoom", zoom)
      }
      return fit
    }

    /// `layer` at `zoom`: its rendered box. Reflowed (`width`, its width on
    /// screen), its own width with it (`setReflowedZoom`).
    private func measure(
      _ layer: DOM.Element, at zoom: Double, width: Double? = nil, height: Double? = nil
    ) -> DOM.Rect? {
      if let width {
        setReflowedZoom(layer, zoom, width: width, height: height)
      } else {
        layer.style.setProperty("zoom", doubleToString(zoom))
        if let height, height > 0 {
          layer.style.setProperty("--tei-reflow-height", stringJoin([doubleToString(height / zoom), "px"], separator: ""))
        }
      }
      return layer.getBoundingClientRect()
    }

    /// Reflowed `layer` at `zoom`, and its own width at that zoom, its
    /// type area's room either side (`--tei-reflow-width`, TEIView): `width`,
    /// its width on screen in CSS pixels, over its zoom. For vertical pages,
    /// `height` binds `--tei-reflow-height` to the pane height in the layer's
    /// own units so columns wrap along Y while expanding freely across X.
    private func setReflowedZoom(_ layer: DOM.Element, _ zoom: Double, width: Double, height: Double? = nil) {
      layer.style.setProperty("zoom", doubleToString(zoom))
      layer.style.setProperty("--tei-reflow-width", stringJoin([doubleToString(width / zoom), "px"], separator: ""))
      if let height, height > 0 {
        layer.style.setProperty("--tei-reflow-height", stringJoin([doubleToString(height / zoom), "px"], separator: ""))
      } else {
        _ = layer.style.removeProperty("--tei-reflow-height")
      }
    }

    /// The zoom at which reflowed text's whole height fits `paneHeight`,
    /// never above its actual size, found by halving: zoomed out, it wraps
    /// wider and shorter, so its height is measured, never estimated. On
    /// vertical pages `--tei-reflow-height` binds each column's inline height
    /// to `paneHeight / zoom` so multi-column pages fit column height without
    /// crushing horizontal column progression.
    private func reflowedFit(_ layer: DOM.Element, paneHeight: Double, width: Double?) -> Double? {
      let vertical = writingAxis(of: layer).isVertical
      let measureHeight: Double? = vertical ? paneHeight : nil
      guard let whole = measure(layer, at: ViewerZoom.actualSize, width: width, height: measureHeight),
        whole.height > 0
      else { return nil }
      // Shorter than the pane at its actual size, it is read there.
      if whole.height <= paneHeight { return ViewerZoom.actualSize }
      var fits = paneHeight / whole.height
      var overflows = ViewerZoom.actualSize
      // Half a pixel past that first: text that cannot wrap (a cover's
      // figures, its lines placed on its leaf) is the same height in its own
      // pixels at every zoom, so it overflows there and its fit is found in
      // one probe, not the halving's ten, each of which lays the page out at
      // another zoom.
      let past = fits + 0.5 / whole.height
      if past < overflows, let box = measure(layer, at: past, width: width, height: measureHeight) {
        if box.height <= paneHeight { fits = past } else { overflows = past }
      }
      while (overflows - fits) * whole.height > 1 {
        let middle = (fits + overflows) / 2
        guard let box = measure(layer, at: middle, width: width, height: measureHeight) else { return nil }
        if box.height <= paneHeight { fits = middle } else { overflows = middle }
      }
      return fits
    }

    /// The largest zoom, `zoom` at most, at which reflowed `layer`'s widest
    /// content that cannot wrap fits its inline room (`applyZoom`), and fits its
    /// type area's box where it has one (`.tei-text-block`, TEIView). On
    /// vertical pages, horizontal `scrollWidth` is the scrollable multi-column
    /// block axis and is never crushed; only unbreakable vertical inline
    /// overflow beyond `screenHeight` constrains zoom.
    private func reflowedWidthFit(
      _ layer: DOM.Element, at zoom: Double, screenWidth: Double, screenHeight: Double? = nil
    ) -> Double {
      let textBlockElement = layer.querySelector(":scope > .tei-text-block")
      if writingAxis(of: layer).isVertical {
        guard let screenHeight, screenHeight > 0 else { return zoom }
        var fitted = zoom
        for _ in 0..<6 {
          setReflowedZoom(layer, fitted, width: screenWidth, height: screenHeight)
          var room = screenHeight / fitted
          var content = layer.scrollHeight
          if let textBlockElement, textBlockElement.clientHeight > 0,
            textBlockElement.scrollHeight * room > content * textBlockElement.clientHeight
          {
            room = textBlockElement.clientHeight
            content = textBlockElement.scrollHeight
          }
          guard room > 0, content > room + 1 else { break }
          fitted *= room / content
        }
        return fitted
      }
      var fitted = zoom
      for _ in 0..<6 {
        setReflowedZoom(layer, fitted, width: screenWidth)
        var width = layer.clientWidth
        var content = layer.scrollWidth
        if let textBlockElement, textBlockElement.clientWidth > 0,
          textBlockElement.scrollWidth * width > content * textBlockElement.clientWidth
        {
          width = textBlockElement.clientWidth
          content = textBlockElement.scrollWidth
        }
        guard width > 0, content > width else { break }
        fitted *= width / content
      }
      return fitted
    }

    /// The window's pixels per CSS pixel of `element` across and down (its
    /// on-screen `box` over its layout size): 1 at rest, less while a
    /// transform on an ancestor scales it. Within a pixel of its layout
    /// size it is 1: the layout size is rounded to a whole pixel.
    private func screenScale(of element: DOM.Element, box: DOM.Rect) -> (x: Double, y: Double) {
      let width = element.offsetWidth, height = element.offsetHeight
      let x = width > 0 && box.width > 0 && abs(box.width - width) > 1 ? box.width / width : 1
      let y = height > 0 && box.height > 0 && abs(box.height - height) > 1 ? box.height / height : 1
      return (x, y)
    }

    /// Scale a stable printed layout. CSS zoom recalculates font metrics and
    /// intrinsic widths, changing the page height and paired fit mid-gesture.
    private func applyPageScale(
      _ layer: DOM.Element, in pane: DOM.Element,
      about anchor: ViewerZoom.ScrollAnchor?, matching: Bool,
      requestedZoom: Double? = nil
    ) {
      // Measured where its own layout puts it: the overlay's translation
      // (`placeOverlay`) is set again below.
      overlayPanState = nil
      if let parent = layer.parentElement, stringEquals(parent.getAttribute(data("page-scale")) ?? "", "true") {
        if !stringIsEmpty(parent.style.getPropertyValue("transform")) {
          _ = parent.style.removeProperty("transform")
          _ = parent.style.removeProperty("transform-origin")
        }
      }
      overlayWarp = nil
      reflowedPass = nil
      guard let oldBox = layer.getBoundingClientRect(), let paneBox = pane.getBoundingClientRect(),
        let parent = layer.parentElement else { return }
      let previous = currentZoom()
      let oldScroll = (x: pane.scrollLeft, y: pane.scrollTop)
      let existing = stringEquals(parent.getAttribute(data("page-scale")) ?? "", "true")
      // The page is sized in CSS pixels (its type area, its scale), and a box
      // read on screen is in the window's: under a transform on the reader
      // (the window-filling reader's grow, user 2026-10-31) the two differ,
      // and a leaf measured mid-motion was fitted to a page smaller than
      // its own, the pane then cutting off its margins at its fit. Each
      // screen measure here is put back into CSS pixels.
      let screen = screenScale(of: pane, box: paneBox)
      let point = anchor?.contentPoint ?? ViewerZoom.pagePoint(
        offset: (oldBox.x - paneBox.x, oldBox.y - paneBox.y), screen: screen, anchor: anchor?.from, zoom: previous)
      let style = window.getComputedStyle(pane)
      let borderLeft = pixels(style.getPropertyValue("border-left-width"))
      let borderRight = pixels(style.getPropertyValue("border-right-width"))
      let borderTop = pixels(style.getPropertyValue("border-top-width"))
      let borderBottom = pixels(style.getPropertyValue("border-bottom-width"))
      let paddingLeft = pixels(style.getPropertyValue("padding-left"))
      let paddingRight = pixels(style.getPropertyValue("padding-right"))
      let paddingTop = pixels(style.getPropertyValue("padding-top"))
      let paddingBottom = pixels(style.getPropertyValue("padding-bottom"))
      let insetX = borderLeft + paddingLeft
      let insetY = borderTop + paddingTop
      // Always fit against the scrollbar-free content box (`paneBox - borders - padding`),
      // never `pane.clientWidth`/`clientHeight` while transient classic scrollbars are
      // showing (on freshly inserted unscaled pages like Title page p. 1, or while
      // zoomed in right before zooming out to fit): subtracting transient scrollbars
      // shrinks `fit` and shifts `margin-inline-start` left until the next layout pass
      // sees them gone and jumps horizontally and in scale.
      let paneWidth = ViewerZoom.layoutFloor(
        paneBox.width / screen.x - borderLeft - borderRight - paddingLeft - paddingRight)
      let paneHeight = ViewerZoom.layoutFloor(
        paneBox.height / screen.y - borderTop - borderBottom - paddingTop - paddingBottom)
      guard paneWidth > 0, paneHeight > 0 else { return }
      let restoreCenter: (x: Double, y: Double)?
      if anchor == nil && !matching {
        if let saved = detachedParseCenter, saved.layerID == layer.id {
          restoreCenter = (saved.centerX, saved.centerY)
        } else if existing, lastFitPaneSize.width > 0, lastFitPaneSize.height > 0,
          let captured = ViewerZoom.DetachedPageCenter.capture(
            layerID: layer.id,
            offset: (oldBox.x - paneBox.x, oldBox.y - paneBox.y),
            extent: (oldBox.width, oldBox.height),
            screen: screen,
            inset: (pane.clientLeft, pane.clientTop),
            viewport: (
              max(0, lastFitPaneSize.width / screen.x - borderLeft - borderRight),
              max(0, lastFitPaneSize.height / screen.y - borderTop - borderBottom)
            ))
        {
          restoreCenter = (captured.centerX, captured.centerY)
        } else {
          restoreCenter = nil
        }
      } else {
        restoreCenter = nil
      }
      let scaleBox: DOM.Element
      if existing {
        // A box again where flow had set it aside (`restoreFlow`).
        scaleBox = parent
        scaleBox.style.display(.block)
      } else {
        guard let preShown = layer.getBoundingClientRect(), preShown.width > 0, preShown.height > 0 else { return }
        scaleBox = document.createElement(.div)
        scaleBox.setAttribute(data("page-scale"), "true")
        scaleBox.style.setProperty("position", "relative")
        scaleBox.style.setProperty("flex-shrink", "0")
        // Keep overflow visible so unfitted lines overhanging a tight right
        // margin (e.g. Title page p. 1) paint into the pane's whitespace
        // rather than getting sliced mid-word at `scaleBoxWidth`.
        scaleBox.style.setProperty("overflow", "visible")
        parent.insertBefore(scaleBox, layer)
        scaleBox.appendChild(layer)
        root.dispatchEvent(CustomEvent(type: "artifact-layer-reparented", detail: "", bubbles: true))
      }
      let ratio = frameIndex < frameWidths.count && frameIndex < frameHeights.count
        && frameWidths[frameIndex] > 0 && frameHeights[frameIndex] > 0
        ? Double(frameWidths[frameIndex]) / Double(frameHeights[frameIndex]) : 0.75
      let natural: (width: Double, height: Double)
      let leftOverhang: Double
      if existing && leafWatch?.leaf.id == layer.id && fittedLeaf.width > 0 && fittedLeaf.height > 0
        && abs(layer.offsetWidth - fittedLeaf.width) <= 1 && abs(layer.offsetHeight - fittedLeaf.height) <= 1
        && stringEquals(layer.style.getPropertyValue("position"), "absolute")
        && stringEquals(layer.style.getPropertyValue("zoom"), "1")
      {
        natural = fittedLeaf
        leftOverhang = fittedLeafLeftOverhang
      } else {
        setPaneAtFit(pane, true)
        layer.style.setProperty("zoom", "1")
        layer.style.setProperty("position", "absolute")
        layer.style.setProperty("inset", "0 auto auto 0")
        layer.style.setProperty("margin-inline-start", "0")
        // A page set in its work's type area is its own size (TEIView: its type area,
        // its marginalia, its margins), and the zoom fits that page (user,
        // 2026-10-14); one with no type area takes its canvas's proportions.
        if stringEquals(layer.getAttribute(data("type-area")) ?? "", "true") {
          _ = layer.style.removeProperty("min-width")
          _ = layer.style.removeProperty("min-height")
        } else {
          layer.style.setProperty("min-width", "640px")
          layer.style.setProperty("min-height", stringJoin([doubleToString(640 / ratio), "px"], separator: ""))
        }
        layer.style.setProperty("transform-origin", "top left")
        layer.style.setProperty("transform", "none")
        guard let shown = layer.getBoundingClientRect(), shown.width > 0, shown.height > 0 else { return }
        natural = (width: shown.width / screen.x, height: shown.height / screen.y)
        leftOverhang = measuredLeftOverhang(of: layer, box: shown, screenX: screen.x)
        fittedLeafLeftOverhang = leftOverhang
        watchLeaf(layer, natural: natural)
      }
      // Its fit: the whole leaf in the pane, no room past it (user,
      // 2026-10-31: the pane shows the leaf alone—the rest of the
      // photograph is not in the TEI—so fully zoomed out is the leaf
      // fitting the pane, the image beside it or not). When paired with a
      // shown, synced Frame, match `ViewerZoom.Surface.fit` without the 1.0
      // cap so narrow/short leaves fill the pane alongside the scan.
      let hasContent = hasParseContent(layer)
      let fitWidth = natural.width + leftOverhang
      let fit = frameShown && !rawVisible && !reflowOn && tracesFrame && syncOn && shownFrame != nil && hasContent
        ? ViewerZoom.Surface.fit(
          frameWidth: fitWidth, frameHeight: natural.height,
          viewportWidth: paneWidth, viewportHeight: paneHeight)
        : containFit(width: fitWidth, height: natural.height, paneWidth: paneWidth, paneHeight: paneHeight)
      let overlaid = overlayRegistered && (overlayOn || overlayLeaving)
      let stored = storedZoom(forFit: fit)
      let requested = requestedZoom ?? stored.zoom
      // A leaf no zoom was set for, by the reader or the session, opens at
      // its fit, the image shown or not (user, 2026-10-31: Hamlet Q1's
      // cover, the image off, opened at its actual size, its corners cut
      // off, and read as the reader's widest).
      // Blank pages leave the choice for the next page with content.
      let blank = anchor == nil && !hasContent
      let span = max(natural.width, natural.height)
      let resting = blank ? fit : ViewerZoom.pageZoom(
        requested: requested, atFit: anchor == nil ? (stored.atFit || zoomUnset()) : false, inherited: stored,
        fit: fit, maximum: maxZoom(fit: fit), previous: previous, span: span, anchored: anchor != nil)
      fadeOverlay()
      if overlaid {
        placeOverlay(
          layer, scaleBox: scaleBox, in: pane, natural: natural, room: (insetX, insetY, paneWidth, paneHeight), fit: fit,
          resting: resting)
        return
      }
      let parseOverlayResting = parseDiffOverlayActive && overlayProgress >= 1
      let animatingOverlay = (overlayOn && !parseOverlayResting) || overlayLeaving
      var zoom = (overlayOn && !parseOverlayResting) ? overlayZoomStart + (fit - overlayZoomStart) * overlayProgress
        : overlayLeaving ? overlayZoomStart + (resting - overlayZoomStart) * overlayProgress : resting
      // Settled: a zoom a pixel or more over the fit, moved less than a
      // pixel, kept as it is; one within a pixel of the fit never is.
      let settled = anchor == nil && !overlayOn && !overlayLeaving && (previous - fit) * span >= 1 && abs(zoom - previous) * span < 1
      if settled { zoom = previous }
      // Only explicit user zoom gestures (`anchor != nil`) persist scale over
      // fit or `"fit"` into `sessionStorage`. Passive layout, page-turn, and
      // resize clamps (`anchor == nil`) never overwrite the reader's stored scale.
      let isUserZoom = anchor != nil && !animatingOverlay && !blank
      let clampedAtFit = zoom <= fit || (fit > 0 && abs(zoom - fit) <= fit * 1e-9)
      let userZoomedOutToFit = isUserZoom && clampedAtFit
        && (requested == nil || requested! <= fit + 1e-9 || (requested! - fit) * span < 1)
      // The scale box's size in layout's own units, never rounded up past the
      // room, and centered in the room as measured (`paneWidth`, not the
      // whole pixels `clientHeight` rounds to): at its fit Hamlet Q1's
      // title page, its pane 472.7 high and rounded to 473, stood a
      // fraction of a pixel past its pane, and the pane showed a
      // scrollbar for it (user, 2026-10-31).
      let scaleBoxWidth = ViewerZoom.layoutFloor(natural.width * zoom)
      let scaleBoxHeight = ViewerZoom.layoutFloor(natural.height * zoom)
      let minMarginX = ViewerZoom.scaleBoxMinMarginX(leftOverhang: leftOverhang, zoom: zoom)
      scaleBox.style.setProperty("width", stringJoin([doubleToString(scaleBoxWidth), "px"], separator: ""))
      scaleBox.style.setProperty("height", stringJoin([doubleToString(scaleBoxHeight), "px"], separator: ""))
      layer.style.setProperty("transform", stringJoin(["scale(", doubleToString(zoom), ")"], separator: ""))
      let fitsPane = !animatingOverlay && scaleBoxWidth + minMarginX <= paneWidth && scaleBoxHeight <= paneHeight
      setPaneAtFit(pane, fitsPane)
      // At or below fit, no scrollbars remain, so center within the scrollbar-free
      // pane room directly. Only when one axis still overflows after resizing
      // `scaleBox` read the live post-resize client box so a persistent classic
      // scrollbar on that axis does not push the non-overflowing axis off-center.
      let centerWidth: Double
      let centerHeight: Double
      if fitsPane {
        centerWidth = paneWidth
        centerHeight = paneHeight
      } else {
        centerWidth = pane.clientWidth > 0
          ? min(paneWidth, pane.clientWidth - paddingLeft - paddingRight) : paneWidth
        centerHeight = pane.clientHeight > 0
          ? min(paneHeight, pane.clientHeight - paddingTop - paddingBottom) : paneHeight
      }
      let rawMarginX = scaleBox.style.getPropertyValue("margin-inline-start")
      let rawMarginY = scaleBox.style.getPropertyValue("margin-block-start")
      let desiredMarginX: Double?
      if !animatingOverlay && zoom > fit && !stringIsEmpty(rawMarginX) && (matching || syncs) {
        if !matching, !settled, let anchor, let point {
          let anchorContentX = anchor.to.x / screen.x - insetX
          desiredMarginX = anchorContentX - point.0 * zoom
        } else {
          desiredMarginX = pixels(rawMarginX)
        }
      } else {
        desiredMarginX = nil
      }
      let marginX = ViewerZoom.scaleBoxHorizontalMargin(
        scaleBoxWidth: scaleBoxWidth, centerWidth: centerWidth, minMarginX: minMarginX, desired: desiredMarginX)
      // Down too, as the image is in its pane (user, 2026-10-28): a page
      // shorter than its pane stands in its middle. When zoomed and synced,
      // preserve or anchor its margin so `scrollParse` and zooms stay aligned
      // with Frame even when the leaf is shorter than its pane.
      let marginY: Double
      if scaleBoxHeight <= centerHeight {
        if !animatingOverlay && zoom > fit && !stringIsEmpty(rawMarginY) && (matching || syncs) {
          if !matching, !settled, let anchor, let point {
            let anchorContentY = anchor.to.y / screen.y - insetY
            marginY = ViewerZoom.layoutFloor(max(0, min(centerHeight - scaleBoxHeight, anchorContentY - point.1 * zoom)))
          } else {
            marginY = ViewerZoom.layoutFloor(max(0, min(centerHeight - scaleBoxHeight, pixels(rawMarginY))))
          }
        } else {
          marginY = ViewerZoom.layoutFloor(max(0, (centerHeight - scaleBoxHeight) / 2))
        }
      } else {
        marginY = 0
      }
      setScaleBoxMargin(scaleBox, property: "margin-inline-start", value: marginX)
      setScaleBoxMargin(scaleBox, property: "margin-block-start", value: marginY)
      layer.setAttribute(data("zoom"), doubleToString(zoom))
      lastFit = fit
      lastFitPaneSize = (paneBox.width, paneBox.height)
      if isUserZoom {
        let scale = fit > 0 ? zoom / fit : 1.0
        if userZoomedOutToFit {
          setZoomScale(nil, atFit: true)
          if !overlayOn && !overlayPutAway {
            sessionStorage.setItem(zoomStorageKey, "fit")
          }
        } else if !clampedAtFit {
          setZoomScale(scale, atFit: false)
          if !overlayOn && !overlayPutAway {
            sessionStorage.setItem(zoomStorageKey, doubleToString(scale))
          }
        }
      }
      if overlayOn && !parseOverlayResting {
        pane.scrollLeft = overlayScrollStart.x * (1 - overlayProgress)
        pane.scrollTop = overlayScrollStart.y * (1 - overlayProgress)
      } else if overlayLeaving {
        pane.scrollLeft = overlayExitScrollStart.x + (overlayScrollStart.x - overlayExitScrollStart.x) * overlayProgress
        pane.scrollTop = overlayExitScrollStart.y + (overlayScrollStart.y - overlayExitScrollStart.y) * overlayProgress
      } else {
        positionPage(in: pane, layer: layer, paneBox: paneBox, screen: screen,
          anchor: anchor?.to, point: point, zoom: zoom, fits: fitsPane, oldScroll: oldScroll,
          restoreCenter: (!animatingOverlay && !matching) ? restoreCenter : nil)
      }
      if isUserZoom {
        if userZoomedOutToFit {
          detachedParseCenter = nil
        } else {
          detachedParseCenter = capturePageCenter(layer: layer, in: pane)
        }
      } else if anchor == nil && !matching && !animatingOverlay && !fitsPane {
        if detachedParseCenter?.layerID != layer.id, let restoreCenter {
          detachedParseCenter = ViewerZoom.DetachedPageCenter(
            layerID: layer.id, centerX: restoreCenter.x, centerY: restoreCenter.y)
        }
      }
      matchedScroll = (pane.scrollLeft, pane.scrollTop)
      if parseDiffOverlayActive || parseDiffOverlayLeaving {
        syncCompareParseOverlay(scrollOnly: false)
      }
      drawStructure()
    }

    /// Reflow returns to ordinary layout, with its own wrapping and CSS zoom.
    /// Its scale box (`applyPageScale`) stays where it is, no box of its own
    /// (`display: contents`) until the page is scaled again: the layer is
    /// never moved out of it and back. A move rebuilt each figure's `<use>`
    /// on every Reflow toggle (user, 2026-11-05: Hamlet Q1's front cover
    /// toggled slowly, its border a 590 KB path cloned, parsed and drawn
    /// again each time), and its mutation set off one more zoom pass.
    private func restoreFlow(of layer: DOM.Element) {
      if leafWatch?.leaf.id == layer.id {
        fittedLeaf = (0, 0)
        fittedLeafLeftOverhang = 0
      }
      if compareFittedLeaf.layerID == layer.id {
        compareFittedLeaf = (-1, 0, 0)
        compareFittedLeafLeftOverhang = 0
      }
      overlayPanState = nil
      compareOverlayPanState = nil
      guard let scaleBox = layer.parentElement,
        stringEquals(scaleBox.getAttribute(data("page-scale")) ?? "", "true") else { return }
      scaleBox.style.display(.contents)
      for property in ["position", "inset", "transform", "transform-origin"] {
        _ = layer.style.removeProperty(property)
      }
      layer.style.setProperty("zoom", layer.getAttribute(data("zoom")) ?? "1")
    }

    /// The shown layer at its zoom, clamped to its fit and its actual size,
    /// centered where smaller than the pane; `anchor` (a point of the pane)
    /// keeps the text under it in place. Nothing is clamped before the
    /// layer has a size: a page not yet drawn is left as it is.
    private func applyZoom(
      about anchor: ViewerZoom.ScrollAnchor?, matching: Bool = false, requestedZoom: Double? = nil
    ) {
      guard !overlayFlipActive else { return }
      applyZoomLayout(about: anchor, matching: matching, requestedZoom: requestedZoom)
    }

    private func applyZoomLayout(
      about anchor: ViewerZoom.ScrollAnchor?, matching: Bool = false, requestedZoom: Double? = nil
    ) {
      guard let pane = parsePane, let layer = shownLayer() else { return }
      if codeLayerShown {
        setPaneAtFit(pane, false)
        // Source code has one readable size on every page, independent of
        // scan proportions, rendered fit, and old session zoom settings.
        let left = pane.scrollLeft, top = pane.scrollTop
        layer.style.setProperty("zoom", "1")
        layer.setAttribute(data("zoom"), "1")
        if let code = layer.querySelector(".code-view") {
          code.style.setProperty("min-width", stringJoin([doubleToString(pane.clientWidth), "px"], separator: ""))
          code.style.setProperty("min-height", stringJoin([doubleToString(pane.clientHeight), "px"], separator: ""))
        }
        pane.scrollLeft = left
        pane.scrollTop = top
        matchedScroll = (pane.scrollLeft, pane.scrollTop)
        return
      }
      // Text typed in opens at one readable size too (user, 2026-11-05: a
      // quote typed into a text-only reader stood one tiny line, fitted to
      // the pane): the body's own, never fitted to a page or the pane, its
      // line running on past the pane, which scrolls sideways under it. A
      // pinch zooms it from there as any text pane's (`wheel`), about the
      // point under it, in as far as a page with no image zooms (`maxZoom`)
      // and never out past its own size. That zoom is this reader's pinch
      // alone (`typedZoom`), never the session's, which pages' fits set,
      // nor the image's: typed text is no page laid out to match it by.
      if typedLayerShown {
        setPaneAtFit(pane, false)
        let left = pane.scrollLeft, top = pane.scrollTop
        let previous = parseDouble(layer.getAttribute(data("zoom")) ?? "") ?? ViewerZoom.actualSize
        let oldBox = layer.getBoundingClientRect(), paneBox = pane.getBoundingClientRect()
        restoreFlow(of: layer)
        for property in ["min-width", "min-height", "margin-inline-start"] {
          _ = layer.style.removeProperty(property)
        }
        let zoom = max(
          ViewerZoom.actualSize, min(maxZoom(fit: ViewerZoom.actualSize), typedZoom ?? ViewerZoom.actualSize))
        layer.style.setProperty("zoom", doubleToString(zoom))
        layer.setAttribute(data("zoom"), doubleToString(zoom))
        lastFit = ViewerZoom.actualSize
        if let anchor, previous > 0, (abs(zoom - previous) > 1e-6 || anchor.moved), let oldBox, let paneBox,
          let newBox = layer.getBoundingClientRect()
        {
          let screen = screenScale(of: pane, box: paneBox)
          let point = anchor.contentPoint ?? ViewerZoom.pagePoint(
            offset: (oldBox.x - paneBox.x, oldBox.y - paneBox.y), screen: screen,
            anchor: anchor.from, zoom: previous)
          let scroll = ViewerZoom.pageScroll(
            fits: false, previous: (left, top), current: (pane.scrollLeft, pane.scrollTop),
            offset: (newBox.x - paneBox.x, newBox.y - paneBox.y), screen: screen,
            anchor: anchor.to, point: point, zoom: zoom)
          pane.scrollLeft = scroll.x
          pane.scrollTop = scroll.y
        } else {
          pane.scrollLeft = left
          pane.scrollTop = top
        }
        matchedScroll = (pane.scrollLeft, pane.scrollTop)
        if parseDiffOverlayActive || (compareActive && !codeShown && overlayLeaving && !overlayRegistered) {
          fadeOverlay()
          syncCompareParseOverlay(scrollOnly: false)
          drawStructure()
        }
        return
      }
      if layer.querySelector(".code-view") == nil && !reflowOn {
        applyPageScale(layer, in: pane, about: anchor, matching: matching, requestedZoom: requestedZoom)
        return
      }
      setPaneAtFit(pane, false)
      restoreFlow(of: layer)
      // Capture the point before measuring changes layout or clamps scroll.
      // It belongs to the layer, whose centering margin changes with zoom.
      guard let oldBox = layer.getBoundingClientRect(), let paneBox = pane.getBoundingClientRect() else { return }
      let previous = parseDouble(layer.getAttribute(data("zoom")) ?? "") ?? ViewerZoom.actualSize
      let oldScroll = (x: pane.scrollLeft, y: pane.scrollTop)
      // The text's own box: without the code view's pane-filling minimum or
      // the page's centering margin.
      let codeView = layer.querySelector(".code-view")
      // Reflowed, and nothing changed since the pass that set it (the pane's
      // size, the layer's place and size in it, its zoom, the zoom asked of
      // it): left as that pass left it. Its fit is not probed again, so the
      // page is neither laid out at other zooms nor drawn again for nothing,
      // as it was on each of the passes a toggle sets off (`showLayers`'s
      // two, the leaf's resize).
      if reflowOn, codeView == nil, anchor == nil, let kept = reflowedPass, kept.layer.id == layer.id,
        abs(previous - kept.zoom) < 1e-6, kept.stands(pane: paneBox, layer: oldBox, scroll: oldScroll)
      {
        let stored = storedZoom(forFit: kept.fit)
        let asked = stored.atFit
          ? kept.fit : max(kept.fit, min(maxZoom(fit: kept.fit), stored.zoom ?? ViewerZoom.actualSize))
        if abs(asked - kept.asked) < 1e-6 {
          lastFit = min(kept.fit, kept.across)
          matchedScroll = (pane.scrollLeft, pane.scrollTop)
          return
        }
      }
      _ = codeView?.style.removeProperty("min-width")
      _ = codeView?.style.removeProperty("min-height")
      if codeView == nil && !reflowOn && stringEquals(layer.getAttribute(data("type-area")) ?? "", "true") {
        // A page set in its work's type area is its own size.
        _ = layer.style.removeProperty("min-width")
        _ = layer.style.removeProperty("min-height")
      } else if codeView == nil && !reflowOn {
        // Center a stable page box, not the width of its shortest text.
        // Canvas proportions describe the page only; no text coordinates.
        let ratio = frameIndex < frameWidths.count && frameIndex < frameHeights.count
          && frameWidths[frameIndex] > 0 && frameHeights[frameIndex] > 0
          ? Double(frameWidths[frameIndex]) / Double(frameHeights[frameIndex]) : 0.75
        let pageWidth = 640.0
        layer.style.setProperty("min-width", stringJoin([doubleToString(pageWidth), "px"], separator: ""))
        layer.style.setProperty("min-height", stringJoin([doubleToString(pageWidth / ratio), "px"], separator: ""))
      } else if codeView == nil {
        _ = layer.style.removeProperty("min-width")
        _ = layer.style.removeProperty("min-height")
        _ = layer.style.removeProperty("margin-inline-start")
        if let page = layer.closest(".tei-page") {
          _ = page.style.removeProperty("min-width")
          _ = page.style.removeProperty("min-height")
        }
      }
      if reflowOn {
        pane.style.setProperty("overflow", "hidden")
      }
      guard let box = layer.getBoundingClientRect(), box.width > 0, box.height > 0
      else {
        if reflowOn { _ = pane.style.removeProperty("overflow") }
        return
      }
      // The pane's size as if it had no scrollbars: the fit is the zoom at
      // which it needs none, and a size that changed as they came and went
      // would move the fit, the zoom with it, and the bars again.
      let screen = screenScale(of: pane, box: paneBox)
      let point = anchor?.contentPoint ?? ViewerZoom.pagePoint(
        offset: (oldBox.x - paneBox.x, oldBox.y - paneBox.y), screen: screen, anchor: anchor?.from, zoom: previous)
      let screenWidth = box.width / screen.x
      let style = window.getComputedStyle(pane)
      let borderX = pixels(style.getPropertyValue("border-left-width")) + pixels(style.getPropertyValue("border-right-width"))
      let borderY = pixels(style.getPropertyValue("border-top-width")) + pixels(style.getPropertyValue("border-bottom-width"))
      let paddingX = pixels(style.getPropertyValue("padding-left")) + pixels(style.getPropertyValue("padding-right"))
      let paddingY = pixels(style.getPropertyValue("padding-top")) + pixels(style.getPropertyValue("padding-bottom"))
      let paneWidth = ViewerZoom.layoutFloor(paneBox.width / screen.x - borderX - paddingX)
      let paneHeight = ViewerZoom.layoutFloor(paneBox.height / screen.y - borderY - paddingY)
      guard paneWidth > 0, paneHeight > 0 else {
        if reflowOn { _ = pane.style.removeProperty("overflow") }
        return
      }
      // The whole page's fit, never above its actual size: its lines as
      // drawn, or, reflowed, its height as it wraps.
      var fit: Double
      if codeView != nil {
        // The code zooms out no further than its page's rendered text can
        // (user, 2026-10-12), for the two to keep one scale: past that its
        // long lines scroll sideways.
        guard let rendered = renderedFit(of: layer, paneWidth: paneWidth, paneHeight: paneHeight) else {
          if reflowOn { _ = pane.style.removeProperty("overflow") }
          return
        }
        fit = rendered
      } else if reflowOn {
        guard let reflowed = reflowedFit(layer, paneHeight: paneHeight, width: screenWidth) else {
          _ = pane.style.removeProperty("overflow")
          return
        }
        fit = reflowed
      } else {
        fit = containFit(
          width: box.width / screen.x / previous, height: box.height / screen.y / previous, paneWidth: paneWidth,
          paneHeight: paneHeight)
      }
      let stored = storedZoom(forFit: fit)
      let requested = requestedZoom ?? stored.zoom
      // The reader's zoom, or at the fit, or, until the reader zooms, the
      // text's actual size.
      var zoom: Double
      if anchor == nil && stored.atFit {
        zoom = fit
      } else {
        zoom = max(fit, min(maxZoom(fit: fit), requested ?? ViewerZoom.actualSize))
      }
      // What this pass found and was asked, kept for the next (`reflowedPass`).
      let heightFit = fit
      let asked = zoom
      // Reflowed, never wider than its pane (user, 2026-11-03): what cannot
      // wrap (a figure, a line placed by its zone on its leaf: Hamlet Q1's
      // front cover, 38 em, on a phone) is zoomed down to the pane's width,
      // its fit with it, so the pane never scrolls sideways. On vertical pages
      // inline height is constrained while horizontal columns scroll freely.
      let verticalLayer = codeView == nil && writingAxis(of: layer).isVertical
      var across = Double.infinity
      if reflowOn && codeView == nil {
        across = reflowedWidthFit(
          layer, at: zoom, screenWidth: screenWidth, screenHeight: verticalLayer ? paneHeight : nil)
        zoom = min(zoom, across)
        fit = min(fit, across)
      }
      // Settled: a change that would move the page by less than a pixel is
      // a measure's rounding (its fit, so its maximum, read again at a new
      // zoom), not a zoom; left as it is, so nothing redraws, frame after
      // frame, for nothing.
      // Zooming on against a limit is the same: the zoom does not move, and
      // neither does the text under the pointer.
      let settled = anchor == nil && zoom > fit && previous >= fit && abs(zoom - previous) * max(box.width, box.height) / previous < 1
      if settled { zoom = min(previous, across) }
      let held = settled ? nil : anchor
      // Only explicit user zoom gestures (`anchor != nil`) persist relative
      // scale over fit or `"fit"`; passive layout and half-screen resize clamps
      // never overwrite `sessionStorage`.
      let isUserZoom = anchor != nil
      let clampedAtFit = zoom <= fit || (fit > 0 && abs(zoom - fit) <= fit * 1e-9)
      let userZoomedOutToFit = isUserZoom && clampedAtFit && (requested == nil || requested! <= fit + 1e-9)
      if reflowOn && codeView == nil {
        setReflowedZoom(layer, zoom, width: screenWidth, height: verticalLayer ? paneHeight : nil)
      } else {
        layer.style.setProperty("zoom", doubleToString(zoom))
        _ = layer.style.removeProperty("--tei-reflow-height")
      }
      layer.setAttribute(data("zoom"), doubleToString(zoom))
      if reflowOn { _ = pane.style.removeProperty("overflow") }
      // The page at least the pane's size, top-aligned: never a gap above
      // it to center.
      // The pane's room as it is, its scrollbars taken out, so the page
      // never makes one of its own.
      // Its measured room where that is less than the whole pixels
      // `clientWidth` rounds to (`applyPageScale`'s fractional pane).
      let roomWidth = pane.clientWidth > 0 ? min(pane.clientWidth - paddingX, paneWidth) : paneWidth
      let roomHeight = pane.clientHeight > 0 ? min(pane.clientHeight - paddingY, paneHeight) : paneHeight
      if let page = layer.closest(".tei-page") {
        page.style.setProperty("min-width", stringJoin([doubleToString(roomWidth), "px"], separator: ""))
        page.style.setProperty("min-height", stringJoin([doubleToString(roomHeight), "px"], separator: ""))
      }
      // Reflowed, its own width/height read again as it now stands, the pane's
      // scrollbars back: one the page's height or horizontal columns brought
      // cost it that much room along the perpendicular axis.
      if reflowOn && codeView == nil {
        if verticalLayer {
          if abs(roomHeight - paneHeight) > 0.25 {
            setReflowedZoom(layer, zoom, width: screenWidth, height: roomHeight)
          }
        } else if let standing = layer.getBoundingClientRect(),
          abs(standing.width / screen.x - screenWidth) > 0.25
        {
          setReflowedZoom(layer, zoom, width: standing.width / screen.x)
        }
      }
      if let codeView {
        // The code fills the pane at every zoom, its gutter and ground with
        // it, as an editor's do, its text at its start (user, 2026-10-12):
        // the pane's size in the code's own, zoomed, units.
        codeView.style.setProperty("min-width", stringJoin([doubleToString(roomWidth / zoom), "px"], separator: ""))
        codeView.style.setProperty("min-height", stringJoin([doubleToString(roomHeight / zoom), "px"], separator: ""))
      } else if !reflowOn {
        // The rendered page centered across the pane where narrower, as the
        // image is, for the two to be laid side by side; its lines keep
        // their own alignment, and wider, it scrolls with no gap. A zoomed
        // element's margin is zoomed too: set unzoomed.
        let width = box.width / previous * zoom
        layer.style.setProperty(
          "margin-inline-start", stringJoin([doubleToString(max(0, (roomWidth - width) / 2) / zoom), "px"], separator: ""))
      }
      lastFit = fit
      if isUserZoom {
        let scale = fit > 0 ? zoom / fit : 1.0
        if userZoomedOutToFit {
          setZoomScale(nil, atFit: true)
          if !overlayOn && !overlayPutAway {
            sessionStorage.setItem(zoomStorageKey, "fit")
          }
        } else if !clampedAtFit {
          setZoomScale(scale, atFit: false)
          if !overlayOn && !overlayPutAway {
            sessionStorage.setItem(zoomStorageKey, doubleToString(scale))
          }
        }
      }
      positionPage(in: pane, layer: layer, paneBox: paneBox, screen: screen,
        anchor: held?.to, point: point, zoom: zoom, fits: reflowOn && zoom <= fit, oldScroll: oldScroll)
      if reflowOn && codeView == nil {
        keepReflowedPass(layer, in: pane, zoom: zoom, fit: heightFit, asked: asked, across: across)
      }
      // Measurement and zoom can generate deferred scroll events too.
      // Only a subsequent reader scroll should start another sync.
      matchedScroll = (pane.scrollLeft, pane.scrollTop)
    }

    /// A reflowed pass's fit and the page as it left it (`applyZoomLayout`):
    /// the layer; the pane's size; the layer's place in the pane's content
    /// (its scroll added back) and its size; the zoom set; the height fit
    /// found (`reflowedFit`), the zoom asked of it then, and the most its
    /// width allowed of that (`reflowedWidthFit`).
    private struct ReflowedPass {
      let layer: DOM.Element
      let pane: (width: Double, height: Double)
      let place: (x: Double, y: Double, width: Double, height: Double)
      let zoom: Double
      let fit: Double
      let asked: Double
      let across: Double

      /// Whether the pane and the layer stand as the pass left them, within
      /// half a pixel.
      func stands(pane paneBox: DOM.Rect, layer box: DOM.Rect, scroll: (x: Double, y: Double)) -> Bool {
        abs(paneBox.width - pane.width) < 0.5 && abs(paneBox.height - pane.height) < 0.5
          && abs(box.x - paneBox.x + scroll.x - place.x) < 0.5 && abs(box.y - paneBox.y + scroll.y - place.y) < 0.5
          && abs(box.width - place.width) < 0.5 && abs(box.height - place.height) < 0.5
      }
    }

    /// The last reflowed pass, nil until one has run, and once the page is
    /// scaled or Reflow switched.
    private var reflowedPass: ReflowedPass?

    /// The reflowed page as this pass left it, read once its zoom, its page's
    /// room and its scroll are set (the layout the frame would make anyway).
    private func keepReflowedPass(
      _ layer: DOM.Element, in pane: DOM.Element, zoom: Double, fit: Double, asked: Double, across: Double
    ) {
      guard let box = layer.getBoundingClientRect(), let paneBox = pane.getBoundingClientRect() else {
        reflowedPass = nil
        return
      }
      reflowedPass = ReflowedPass(
        layer: layer, pane: (paneBox.width, paneBox.height),
        place: (box.x - paneBox.x + pane.scrollLeft, box.y - paneBox.y + pane.scrollTop, box.width, box.height),
        // As the next pass reads it back (`data-zoom`).
        zoom: parseDouble(doubleToString(zoom)) ?? zoom, fit: fit, asked: asked, across: across)
    }

    /// A manifest that cannot be read pages as none is there: by the
    /// markup's own pages.
    ///
    /// Read or not, the viewer says so: an `artifact-manifest-load` event on
    /// it, its detail the number of canvases read ("0" for a manifest that
    /// could not be read), so a host can show the viewer or say why not.
    /// When the answer says why there are none, an `artifact-manifest-error`
    /// event, its detail the reason, comes first. A manifest not read this
    /// time is no error: an `artifact-manifest-pending` event comes first
    /// instead, and the error or the canvases when a later read settles it.
    ///
    /// A manifest not read this time (no answer; the server's `"unread"`: a
    /// timeout, too many reads) pages the markup meanwhile, its switch
    /// hidden, and is asked for again, each wait twice the one before
    /// (`ArtifactManifest.retryDelay`). An answer that
    /// names images then pages by them, on the page on screen, and offers
    /// the switch; one that names none keeps it hidden.
    private func invalidateFrameLabels() {
      cachedFrameLabels = nil
    }

    private func resetPages() {
      pages = ArtifactPageIndex()
      frameWidths = []
      frameHeights = []
      frameLabels = []
      plainImages = []
      liveImages = []
      blankPages = []
      invalidateFrameLabels()
    }

    private func retryManifestNow(url: String) {
      if manifestRetryTimer >= 0 {
        window.clearTimeout(manifestRetryTimer)
        manifestRetryTimer = -1
      }
      ManifestReads.forget(url)
      manifestRetries = 0
      clearObjectError()
      loadManifest(url: url)
    }

    private func loadManifest(url: String) {
      if manifestRetryTimer >= 0 {
        window.clearTimeout(manifestRetryTimer)
        manifestRetryTimer = -1
      }
      manifestGeneration &+= 1
      manifestPending = true
      let generation = manifestGeneration
      // Read once a page, whichever reader asks first (`ManifestReads`).
      ManifestReads.read(
        url,
        isAlive: { [self] in self.isInDocument && self.manifestGeneration == generation }
      ) { [self] jsonStr in
        guard self.isInDocument, self.manifestGeneration == generation else { return }
        self.manifestPending = false
        let manifest = ArtifactManifest.parse(jsonStr)
        let firstAttempt = manifestRetries == 0
        var confirmed = false
        if manifest.schemaError || manifest.pages.count > ArtifactManifest.maxCanvasCount {
          // Permanent malformed JSON / schema or oversized manifest errors halt
          // automatic retries while keeping `frameToggle` suspended so manual
          // Retry can still recover the switch.
          self.manifestLoaded = false
          self.manifestPending = false
          suspendFrameSwitch()
          let reason = manifest.error ?? "The manifest could not be read."
          showObjectError(reason) { [self] in
            self.retryManifestNow(url: url)
          }
          root.dispatchEvent(CustomEvent(type: "artifact-manifest-error", detail: reason))
          root.dispatchEvent(CustomEvent(type: "artifact-manifest-load", detail: "0"))
          if !pagesInitialized {
            pageParse(manifestSettled: true)
          } else if case .some = navigation.pendingRequest {
            open(authoritative: false, manifestSettled: true)
          }
          return
        }
        switch manifest.canvasSwitch {
        case .pending:
          self.manifestLoaded = false
          self.manifestPending = true
          suspendFrameSwitch()
          if firstAttempt {
            if let reason = manifest.error {
              showObjectError(reason) { [self] in
                self.retryManifestNow(url: url)
              }
            }
            // Not read yet is no failure: a host holds what it says of the
            // address until an answer settles it.
            root.dispatchEvent(CustomEvent(type: "artifact-manifest-pending", detail: manifest.error ?? ""))
            root.dispatchEvent(CustomEvent(type: "artifact-manifest-load", detail: "0"))
            // For `markupFollowsCanvas`, the single markup pane is not a canvas
            // list; leave the initial target/pane intact until the manifest retries.
            if !pagesInitialized && !parseFollowsFrame {
              pageParse(manifestSettled: false)
            }
          } else if errorEl == nil, let reason = manifest.error {
            showObjectError(reason) { [self] in
              self.retryManifestNow(url: url)
            }
          }
          retryManifest(url: url)
          return
        case .none:
          self.manifestLoaded = true
          if let reason = manifest.error, !stringIsEmpty(reason) {
            suspendFrameSwitch()
          } else {
            dropFrameSwitch()
          }
        case .confirmed:
          self.manifestLoaded = true
          confirmed = true
        }
        if manifest.pages.isEmpty {
          if let reason = manifest.error {
            showObjectError(reason) { [self] in
              self.retryManifestNow(url: url)
            }
            root.dispatchEvent(CustomEvent(type: "artifact-manifest-error", detail: reason))
          } else {
            clearObjectError()
          }
          root.dispatchEvent(CustomEvent(type: "artifact-manifest-load", detail: "0"))
          if !pagesInitialized {
            pageParse(manifestSettled: true)
          } else if case .some = navigation.pendingRequest {
            open(authoritative: false, manifestSettled: true)
          }
          return
        }
        clearObjectError()
        manifestFailed = false
        navigation.prepareForAuthoritativeReload(
          currentFrameIndex: frameIndex, pages: pages, pagesInitialized: pagesInitialized)
        for (_, canvas) in frameViews { canvas.detach() }
        frameViews = []
        shownFrame = nil
        for (_, canvas) in compareFrameViews { canvas.detach() }
        compareFrameViews = []
        shownCompareFrame = nil
        resetPages()
        let count = manifest.pages.count
        var denseServices: [String] = []
        denseServices.reserveCapacity(count)
        plainImages.reserveCapacity(count)
        liveImages.reserveCapacity(count)
        blankPages.reserveCapacity(count)
        frameWidths.reserveCapacity(count)
        frameHeights.reserveCapacity(count)
        frameLabels.reserveCapacity(count)
        for page in manifest.pages {
          denseServices.append(page.serviceID)
          plainImages.append(page.images)
          liveImages.append(page.live)
          blankPages.append(page.blank)
          frameWidths.append(page.width)
          frameHeights.append(page.height)
          frameLabels.append(page.label)
        }
        pages = ArtifactPageIndex(dense: denseServices)
        invalidateFrameLabels()
        pagesInitialized = true
        if confirmed {
          confirmFrameSwitch()
        }
        root.dispatchEvent(CustomEvent(type: "artifact-manifest-load", detail: intToString(pages.count)))
        open(authoritative: true, manifestSettled: true)
      }
    }

    /// A temporary failure never settles "no images": keep retrying with
    /// doubling waits while the viewer remains in the document.
    private func retryManifest(url: String) {
      guard isInDocument else { return }
      if manifestRetryTimer >= 0 {
        window.clearTimeout(manifestRetryTimer)
        manifestRetryTimer = -1
      }
      let delay = ArtifactManifest.retryDelay(after: manifestRetries)
      manifestRetries += 1
      manifestRetryTimer = window.setTimeout(delay) { [self] in
        self.manifestRetryTimer = -1
        guard self.isInDocument else { return }
        self.loadManifest(url: url)
      }
    }

    /// Whether the pages are the markup's own: no manifest, or one that
    /// named none.
    private var manifestFailed = false

    /// No manifest: the pages are the markup's own, in its order. A
    /// windowed markup stores only its declared count and a sparse index map
    /// of materialized panes so large declared counts never allocate dense arrays.
    private func pageParse(manifestSettled: Bool = true) {
      manifestFailed = true
      resetPages()
      if windowed {
        let count = ArtifactPageInput.parsePageCount(root.dataset["page-count"] ?? "")
        var sparse: [Int: String] = [:]
        for pane in parsePanes {
          if let index = ArtifactPageInput.parseNonNegativeIndex(pane.dataset["page-index"] ?? ""),
            index < count
          {
            let sid = drawnServiceID(of: pane)
            if !stringIsEmpty(sid) {
              sparse[index] = sid
            }
          }
        }
        pages = ArtifactPageIndex(sparseCount: count, services: sparse)
      } else {
        let panes = parsePanes
        var dense: [String] = []
        dense.reserveCapacity(panes.count)
        for pane in panes {
          dense.append(drawnServiceID(of: pane))
        }
        pages = ArtifactPageIndex(dense: dense)
      }
      invalidateFrameLabels()
      pagesInitialized = !pages.isEmpty
      let noManifest = stringIsEmpty(manifestURL)
      open(authoritative: noManifest, manifestSettled: noManifest || manifestSettled)
    }

    /// Resolves and opens the target page once `pages` is populated.
    private func open(authoritative: Bool, manifestSettled: Bool) {
      guard let resolved = navigation.resolveOpen(
        in: pages,
        authoritative: authoritative,
        manifestSettled: manifestSettled,
        parseFollowsFrame: parseFollowsFrame)
      else { return }
      loadFrame(resolved.index, persist: resolved.persist)
    }

    /// Unified navigation entry point for all manual pager actions and
    /// programmatic host navigation events.
    private func requestNavigation(
      _ target: ArtifactNavigationTarget,
      source: ArtifactNavigationState.Source,
      mismatch: ArtifactNavigationState.MismatchBehavior
    ) {
      let action = navigation.request(
        target,
        source: source,
        mismatch: mismatch,
        pages: pages,
        pagesInitialized: pagesInitialized,
        manifestPending: manifestPending,
        parseFollowsFrame: parseFollowsFrame)
      switch action {
      case .load(let index, let persist):
        loadFrame(index, persist: persist)
      case .loadProvisional(let index):
        loadFrame(index, persist: false)
      case .deferUntilReady(let displayIndex):
        if let displayIndex {
          reflectDeferredPageInput(index: displayIndex)
        }
      case .ignore:
        break
      }
    }

    private func syncPendingPageTurns(displayIndex: Int) {
      if navigation.authority == .provisional, !parseFollowsFrame, !pages.isEmpty {
        setPageTurn(prevBtn, disabled: frameIndex <= 0)
        setPageTurn(nextBtn, disabled: frameIndex >= pages.count - 1)
        return
      }
      let safeIndex = max(0, displayIndex)
      let knownTotal: Int?
      let declaredCount = ArtifactPageInput.parsePageCount(root.dataset["page-count"] ?? "")
      if declaredCount > 0 {
        knownTotal = declaredCount
      } else if stringIsEmpty(manifestURL) {
        knownTotal = max(1, parsePanes.count)
      } else {
        knownTotal = nil
      }
      setPageTurn(prevBtn, disabled: safeIndex <= 0)
      setPageTurn(nextBtn, disabled: knownTotal.map { safeIndex >= $0 - 1 } ?? false)
    }

    private func reflectDeferredPageInput(index: Int) {
      let page = min(max(0, index), Int.max - 1) + 1
      let pageStr = intToString(page)
      pageNav?.setAttribute(data("index"), pageStr)
      if let input = pageInput as? HTML.HTMLInputElement {
        input.value = pageStr
      }
      if let input = pageInput {
        let digits = PaginationView.decimalDigits(of: max(pages.count, page))
        PaginationView.updateBoxWidth(of: input, digitCount: digits, size: .medium)
      }
      syncPendingPageTurns(displayIndex: index)
    }

    private func loadFrame(_ idx: Int, persist: Bool = true) {
      guard idx >= 0, idx < pages.count else { return }
      // Complete the last gesture against the outgoing leaf. The new
      // canvas reads the saved zoom synchronously in fitToViewport().
      applyPendingMatch()
      applyPendingCompareMatch()
      compareMatch = ViewerZoom.PendingMatch()
      detachedParseCenter = nil
      detachedCompareCenter = nil
      textMatchAnimation += 1
      parseGestureGeneration += 1
      fullscreenSettlementGeneration &+= 1
      _ = fullscreenTransition.takeRegions()
      shownFrame?.clearStableRegion()
      shownCompareFrame?.clearStableRegion()
      cancelPaneGestures()
      pruneFigureLoadListeners()
      // Another page's code names other regions.
      overlayPanState = nil
      compareOverlayPanState = nil
      caretRegion = nil
      hoverRegion = nil
      shownFrame?.clearRegion()
      clearCorrespondence()
      // Detach the outgoing page's `shownFrame` when turning to a different
      // index so nothing in `updateUI()` / `showParse()` can read Page N-1's
      // frame metrics before `showFrame(idx)` activates Page N.
      if let currentFrame = shownFrame,
        frameViews.first(where: { $0.index == idx })?.view !== currentFrame
      {
        hidePrimaryFrame()
      }
      frameIndex = idx
      root.setAttribute(data("current-frame-index"), intToString(frameIndex))
      if persist {
        saveFrameIndex()
      }
      let frameLabel = updateUI(deferZoom: true)
      showFrame(idx, accessibleLabel: frameLabel)
      finishParseZoomAfterFrame()
    }

    private func ensureErrorHost() -> DOM.Element {
      if let existing = root.querySelector(":scope > .artifact-error-host") {
        return existing
      }
      let host = document.createElement(.div)
      host.className = "artifact-error-host"
      if let footer = root.querySelector(":scope > .artifact-footer") {
        root.insertBefore(host, footer)
      } else {
        root.appendChild(host)
      }
      return host
    }

    private func isControlFocusable(_ el: DOM.Element) -> Bool {
      guard el.isConnected else { return false }
      guard FrameInteractivity.canTab(
        disabled: el.hasAttribute("disabled"), hidden: el.closest("[hidden], [inert], [aria-hidden='true']") != nil,
        tabIndex: el.getAttribute("tabindex"),
        visibility: window.getComputedStyle(el).getPropertyValue("visibility")) else { return false }
      if let rect = el.getBoundingClientRect(), rect.width == 0 && rect.height == 0 { return false }
      return true
    }

    private func restoreFocusFromObjectError(_ errorContainer: DOM.Element) {
      guard isInDocument,
        let active = document.activeElement,
        errorContainer.contains(active)
      else { return }
      if let vp = shownFrame?.focusableViewport {
        vp.focus(DOM.FocusOptions(preventScroll: true))
        return
      }
      if let button = fullscreenButton, isControlFocusable(button) {
        button.focus(DOM.FocusOptions(preventScroll: true))
        return
      }
      for control in focusableControlsInRoot() where !errorContainer.contains(control) {
        control.focus(DOM.FocusOptions(preventScroll: true))
        return
      }
    }

    /// The canvas of the page on screen, read; the one before it put away;
    /// the four either side fetched ahead. The rest fetch nothing until they
    /// are paged to.
    private func clearObjectError(restoreFocus: Bool = true) {
      showingFrameError = false
      if let btn = errorRetryEl, errorRetryListener >= 0 {
        btn.removeEventListener(.click, errorRetryListener)
      }
      errorRetryListener = -1
      errorRetryEl = nil
      errorAction = nil
      if let el = errorEl {
        if restoreFocus {
          restoreFocusFromObjectError(el)
        }
        el.parentElement?.removeChild(el)
        el.forgetIfDetached()
      }
      errorEl = nil
    }

    private func reflectFrameLoadFailure() {
      if frameLoadState.hasFailure {
        if !showingFrameError {
          showObjectError("The image failed to load.") { [self] in
            self.retryFrames()
          }
          showingFrameError = errorEl != nil
        }
      } else if showingFrameError {
        clearObjectError()
      }
    }

    private func retryFrames() {
      let plan = frameLoadState.consumeRetry()
      clearObjectError()
      if plan.primary {
        shownFrame?.retry()
        if overlayOn && !overlayFlipActive {
          applyZoom(about: nil)
        }
      }
      if plan.comparison {
        shownCompareFrame?.retry()
        if frameDiffOverlayActive && !overlayFlipActive {
          applyCompareOverlay()
        }
      }
    }

    private func showObjectError(_ message: String, onRetry: @escaping () -> Void) {
      guard !stringIsEmpty(message) else { return }
      let hadFocus: Bool
      if let existing = errorEl, let active = document.activeElement {
        hadFocus = existing.contains(active)
      } else {
        hadFocus = false
      }
      clearObjectError(restoreFocus: false)
      let host = ensureErrorHost()
      let alert = document.createElement(.div)
      alert.className = "artifact-error-alert"
      alert.setAttribute("role", "alert")
      alert.setAttribute("aria-live", "assertive")
      let icon = document.createElement(.span)
      icon.className = "artifact-error-icon"
      icon.setAttribute(.ariaHidden, true)
      icon.innerHTML = StatusIconView(.error, size: lineHeightSmall22).render()
      alert.appendChild(icon)
      let content = document.createElement(.div)
      content.className = "artifact-error-content"
      let text = document.createElement(.span)
      text.className = "artifact-error-message"
      text.textContent = message
      content.appendChild(text)
      let retry = document.createElement(.button)
      retry.className = "artifact-error-retry"
      retry.setAttribute("type", "button")
      retry.innerHTML = RefreshClockwiseIconView(size: fontSizeMedium16).render()
      let label = document.createElement(.span)
      label.textContent = "Retry"
      retry.appendChild(label)
      errorAction = onRetry
      errorRetryListener = retry.addEventListener(.click) { [self] _ in
        let action = self.errorAction
        action?()
      }
      content.appendChild(retry)
      alert.appendChild(content)
      host.appendChild(alert)
      errorEl = alert
      errorRetryEl = retry
      if hadFocus {
        retry.focus(DOM.FocusOptions(preventScroll: true))
      }
    }

    private func hidePrimaryFrame() {
      for element in object?.querySelectorAll("[data-service-id]") ?? [] {
        element.setAttribute(data("active"), "false")
      }
      shownFrame?.hide()
      shownFrame = nil
    }

    private func showFrame(
      _ idx: Int, matchingParse: ViewerZoom.Region? = nil, accessibleLabel: String? = nil
    ) {
      frameLoadState.primaryFailed = false
      reflectFrameLoadFailure()
      // A page with images off, invalid/unavailable dimensions, explicitly
      // blank, or non-live without archived copies (`ArtifactManifest.isDrawablePage`):
      // deactivate and clear both primary and comparison frames so the previous
      // page's scan never lingers under the new label.
      guard frameShown, object != nil, isDrawableFrame(idx) else {
        hidePrimaryFrame()
        hideCompareFrame()
        return
      }
      let images = idx < plainImages.count ? plainImages[idx] : []
      let live = idx >= liveImages.count || liveImages[idx]
      let service = pages.service(at: idx)
      let canvas = frameView(atIndex: idx, ofService: service)
      for element in object?.querySelectorAll("[data-service-id]") ?? [] {
        let active: Bool
        if let rawIdx = element.getAttribute(data("canvas-index")),
          let elIdx = ArtifactPageInput.parseNonNegativeIndex(rawIdx)
        {
          active = elIdx == idx
        } else {
          active = element.id == canvas.root.id
        }
        element.setAttribute(data("active"), active ? "true" : "false")
      }
      if let shown = shownFrame, shown !== canvas { shown.hide() }
      shownFrame = canvas
      let resolvedLabel = accessibleLabel ?? label(of: idx)
      canvas.setAccessibleLabel(resolvedLabel)
      canvas.show(width: frameWidths[idx], height: frameHeights[idx], images: images, live: live)
      if let parseRegion = matchingParse, syncs {
        // Opening Frame from Parse diff or Parse alone: bring the scan to where
        // the reader is already inspecting Parse instead of pulling Parse back
        // to the scan's stale previous zoom/pan.
        canvas.show(region: frameTerms(parseRegion, synced: syncBlocks()))
        applyMatchTextRegion(parseRegion)
        frameMatch.enqueue(.parse)
        scheduleMatch()
      } else if syncs, let region = canvas.region {
        // Synced, the text opens on the image's part of the page, at its
        // size, rather than at 100%.
        matchText(to: region)
      }
      drawRegion()
      showQuote()
      showFind()
      if frameDiffOverlayActive {
        showCompareLayers()
        showCompareFrame(idx, accessibleLabel: resolvedLabel)
        applyZoom(about: nil)
        applyCompareOverlay()
      } else {
        hideCompareFrame()
      }
      // The four either side, nearest first: images are what a turn waits
      // for (user, 2026-10-11). Once this page has what it shows, so they
      // never queue before it; in one batch, since a batch stops the last
      // one's loads (a call each kept only the last neighbor's).
      canvas.whenSettled { [self] in
        guard let shown = shownFrame, shown === canvas else { return }
        var urls: [String] = []
        for distance in 1...4 {
          for neighbor in [idx + distance, idx - distance]
          where neighbor >= 0 && neighbor < pages.count && readsService(neighbor) {
            urls.append(
              contentsOf: canvas.openingURLs(
                serviceID: pages.service(at: neighbor), width: frameWidths[neighbor], height: frameHeights[neighbor]))
          }
        }
        // Waiting no longer than the host's own answers say a whole image
        // takes (none of this page's before it has answered enough).
        preloadImages(urls: urls, timeout: canvas.preloadTimeout(serviceID: service) ?? 0)
      }
    }

    /// Whether the canvas at `idx` is shown with no image (`blankPages`).
    private func isBlank(_ idx: Int) -> Bool { idx >= 0 && idx < blankPages.count && blankPages[idx] }

    /// Whether the canvas at `idx` reads its image service: drawable, no plain
    /// image in its place, and its service allowed (`liveImages`)—never a page
    /// changed at its source, whose image now is not what was sent.
    private func readsService(_ idx: Int) -> Bool {
      isDrawableFrame(idx)
        && (idx >= plainImages.count || plainImages[idx].isEmpty)
        && (idx >= liveImages.count || liveImages[idx])
    }

    /// Handles `onNoImage` without ever mutating `blankPages`: a drawable page
    /// (for instance, a non-live canvas whose archived copies transiently failed)
    /// converts to a retryable failure on only the affected slot; an inherently
    /// non-drawable page hides only the affected slot without disturbing a
    /// working primary frame.
    private func showNoImage(atIndex idx: Int, ofService service: String, isComparison: Bool) {
      guard idx >= 0, idx < pages.count, stringEquals(pages.service(at: idx), service) else { return }
      guard idx == frameIndex else { return }
      switch frameLoadState.handleNoImage(drawable: isDrawableFrame(idx), isComparison: isComparison) {
      case .recordFailure:
        reflectFrameLoadFailure()
      case .hideFrame(let comparison):
        if comparison {
          hideCompareFrame()
          reflectFrameLoadFailure()
        } else {
          root.dispatchEvent(CustomEvent(type: "artifact-canvas-no-image", detail: service))
          hidePrimaryFrame()
          reflectFrameLoadFailure()
          reflectPageParse()
        }
      }
    }

    /// Silently pushes the committed crop state for `service` to every
    /// materialized frame sharing that service ID (excluding `excludedIndex`).
    private func syncCropFrames(for service: String, excluding excludedIndex: Int? = nil) {
      let allowed = cropStore.isAllowed(service)
      let box = allowed ? cropStore.crop(for: service) : nil
      let previousSuppress = suppressingCropChange
      suppressingCropChange = true
      for entry in frameViews where stringEquals(entry.view.serviceID, service) {
        if let excludedIndex, entry.index == excludedIndex { continue }
        entry.view.setCropping(allowed)
        if let box {
          entry.view.setCrop(x: box.x, y: box.y, width: box.w, height: box.h)
        } else {
          entry.view.clearCrop(notify: false)
        }
      }
      suppressingCropChange = previousSuppress
    }

    /// The reader of a canvas, keyed strictly by canvas index `idx` so two
    /// canvases sharing a service ID never alias.
    private func frameView(atIndex idx: Int, ofService service: String) -> FrameView {
      for entry in frameViews where entry.index == idx && stringEquals(entry.view.serviceID, service) {
        return entry.view
      }
      var element: DOM.Element?
      for candidate in object?.querySelectorAll(".frame-view") ?? []
      where stringEquals(candidate.dataset["service-id"] ?? "", service) {
        if let rawIdx = candidate.getAttribute(data("canvas-index")),
          let elIdx = ArtifactPageInput.parseNonNegativeIndex(rawIdx)
        {
          if elIdx == idx {
            element = candidate
            break
          }
          continue
        }
        element = candidate
        break
      }
      if element == nil {
        let drawn = FrameView.make(serviceID: service)
        object?.appendChild(drawn)
        element = drawn
      }
      let canvasElement = element ?? FrameView.make(serviceID: service)
      canvasElement.setAttribute(data("canvas-index"), intToString(idx))
      let canvas = FrameView(root: canvasElement)
      let viewer = root
      canvas.onCrop = { [self] box in
        guard !self.suppressingCropChange else { return }
        let detail = self.cropStore.applyUserCrop(service: service, box: box)
        self.syncCropFrames(for: service, excluding: idx)
        viewer.dispatchEvent(CustomEvent(type: "artifact-crop-change", detail: detail))
      }
      canvas.onRegionEdit = { [self] x, y, width, height, done in
        self.regionEdited(x: x, y: y, width: width, height: height, done: done)
      }
      canvas.onVertexEdit = { [self] index, x, y, done in
        self.vertexEdited(index, x: x, y: y, done: done)
      }
      canvas.onEditCancel = { [self] in
        self.cancelDrag()
      }
      canvas.onNoImage = { [self] in
        guard let shown = self.shownFrame, shown === canvas else { return }
        self.showNoImage(atIndex: idx, ofService: service, isComparison: false)
      }
      canvas.onLoadFailure = { [self] failed in
        guard let shown = self.shownFrame, shown === canvas else { return }
        let recovered = self.frameLoadState.setFailed(failed, isComparison: false)
        self.reflectFrameLoadFailure()
        if recovered && self.overlayOn && !self.overlayFlipActive {
          self.scheduleZoom()
        }
      }
      let allowed = cropStore.isAllowed(service)
      canvas.setCropping(allowed)
      if allowed, let box = cropStore.crop(for: service) {
        canvas.setCrop(x: box.x, y: box.y, width: box.w, height: box.h)
      }
      canvas.onRegion = { [self] region in
        guard self.shownFrame?.root.id == canvas.root.id else { return }
        self.matchText(to: region)
      }
      canvas.onResize = { [self] in
        if self.overlayOn && !self.overlayFlipActive {
          self.scheduleZoom()
        } else if !self.overlayOn && !self.overlayLeaving && self.syncs,
          self.panStart == nil && !self.pendingFrameMatch,
          let shown = self.shownFrame, shown === canvas, let region = canvas.region
        {
          self.matchText(to: region)
        }
      }
      frameViews.append((index: idx, view: canvas))
      return canvas
    }

    /// Secondary `FrameView` inside `.artifact-compare-frame` for the Left
    /// `Before (Frame+Parse)` pane, keyed strictly by canvas index `idx`.
    private func compareFrameView(atIndex idx: Int, ofService service: String) -> FrameView? {
      guard let slot = compareFrameSlot else { return nil }
      for entry in compareFrameViews where entry.index == idx && stringEquals(entry.view.serviceID, service) {
        return entry.view
      }
      let drawn = FrameView.make(serviceID: service)
      drawn.setAttribute(data("canvas-index"), intToString(idx))
      slot.appendChild(drawn)
      let canvas = FrameView(root: drawn, passive: true)
      canvas.onNoImage = { [self] in
        guard let shown = self.shownCompareFrame, shown === canvas else { return }
        self.showNoImage(atIndex: idx, ofService: service, isComparison: true)
      }
      canvas.onLoadFailure = { [self] failed in
        guard let shown = self.shownCompareFrame, shown === canvas else { return }
        let recovered = self.frameLoadState.setFailed(failed, isComparison: true)
        self.reflectFrameLoadFailure()
        if recovered && self.frameDiffOverlayActive && !self.overlayFlipActive {
          self.scheduleCompareOverlay()
        }
      }
      canvas.onResize = { [self] in
        if self.frameDiffOverlayActive && !self.overlayFlipActive { self.scheduleCompareOverlay() }
      }
      compareFrameViews.append((index: idx, view: canvas))
      return canvas
    }

    private func showCompareFrame(_ idx: Int, accessibleLabel: String? = nil) {
      guard frameDiffOverlayActive, let slot = compareFrameSlot, isDrawableFrame(idx) else {
        hideCompareFrame()
        return
      }
      let images = idx < plainImages.count ? plainImages[idx] : []
      let live = idx >= liveImages.count || liveImages[idx]
      let service = pages.service(at: idx)
      guard let canvas = compareFrameView(atIndex: idx, ofService: service) else { return }
      for element in slot.querySelectorAll("[data-service-id]") {
        let active: Bool
        if let rawIdx = element.getAttribute(data("canvas-index")),
          let elIdx = ArtifactPageInput.parseNonNegativeIndex(rawIdx)
        {
          active = elIdx == idx
        } else {
          active = element.id == canvas.root.id
        }
        element.setAttribute(data("active"), active ? "true" : "false")
      }
      let alreadyShown = shownCompareFrame === canvas
      let needsRetry = alreadyShown && frameLoadState.comparisonFailed
      if let shown = shownCompareFrame, shown !== canvas {
        shown.hide()
        frameLoadState.comparisonFailed = false
      }
      shownCompareFrame = canvas
      canvas.setAccessibleLabel(accessibleLabel ?? label(of: idx))
      if needsRetry {
        frameLoadState.comparisonFailed = false
        reflectFrameLoadFailure()
        canvas.retry()
      } else if !alreadyShown {
        frameLoadState.comparisonFailed = false
        reflectFrameLoadFailure()
        canvas.show(width: frameWidths[idx], height: frameHeights[idx], images: images, live: live)
      }
      canvas.syncViewport()
      if (!alreadyShown || needsRetry), syncOn, compareOverlayCanMove, let region = shownFrame?.region {
        canvas.show(region: region, keepSessionZoom: false)
      }
    }

    private func hideCompareFrame() {
      compareOverlayPanState = nil
      for element in compareFrameSlot?.querySelectorAll("[data-service-id]") ?? [] {
        element.setAttribute(data("active"), "false")
      }
      shownCompareFrame?.showWord([], scrollIntoView: false)
      shownCompareFrame?.hide()
      shownCompareFrame = nil
      if frameLoadState.comparisonFailed {
        frameLoadState.comparisonFailed = false
        reflectFrameLoadFailure()
      }
    }

    private var hoverCheckQueued = false
    private var pendingHoverPoint: (x: Double, y: Double)? = nil
    private var compareHoverCheckQueued = false
    private var pendingCompareHoverPoint: (x: Double, y: Double)? = nil
    private var compareOverlayShift = (x: 0.0, y: 0.0)
    private var compareOverlayShiftOrigin: (x: Double, y: Double)? = nil
    private var compareOverlayScrollOrigin: (x: Double, y: Double)? = nil
    private var compareOverlayShiftTarget: DOM.Element? = nil
    private var compareOverlayShiftZoom = 1.0

    private func clearCompareOverlayTransform() {
      compareOverlayPanState = nil
      compareOverlayShift = (0, 0)
      compareOverlayShiftOrigin = nil
      compareOverlayScrollOrigin = nil
      compareOverlayShiftTarget = nil
      compareOverlayShiftZoom = 1.0
      for scaleBox in root.querySelectorAll(".artifact-compare-parse [data-page-scale='true']") {
        _ = scaleBox.style.removeProperty("transform")
        _ = scaleBox.style.removeProperty("transform-origin")
      }
      if let layer = shownCompareLayer(), typedLayerShown {
        _ = layer.style.removeProperty("transform")
        _ = layer.style.removeProperty("transform-origin")
      }
    }

    private struct LeafMetrics {
      let x: Double
      let y: Double
      let width: Double
      let height: Double
      let hasExplicitWidth: Bool
    }

    private func hasParseContent(_ layer: DOM.Element) -> Bool {
      !isBlank(layer) || layer.querySelector(".tei-figure, .tei-rule, .tei-drop-initial, .tei-box") != nil
    }

    /// Physical leaf origin and size in unzoomed layer CSS pixels, isolating
    /// leaf geometry from marginalia overhang even on ordinary pages whose
    /// `--tei-page-width` is 0, so Parse-over-Parse overlay aligns both parses
    /// on the same leaf coordinate space.
    private func leafMetrics(of layer: DOM.Element, scaleX: Double, scaleY: Double) -> LeafMetrics? {
      guard scaleX > 0, scaleY > 0, let box = layer.getBoundingClientRect(), box.width > 0, box.height > 0 else { return nil }
      if stringEquals(layer.getAttribute(data("type-area")) ?? "", "true") {
        let style = window.getComputedStyle(layer)
        let em = pixels(style.getPropertyValue("font-size"))
        let pageW = parseDouble(style.getPropertyValue("--tei-page-width")) ?? 0
        let pageH = parseDouble(style.getPropertyValue("--tei-page-height")) ?? 0
        let leftEm = parseDouble(style.getPropertyValue("--tei-type-area-left")) ?? 0
        let rightEm = parseDouble(style.getPropertyValue("--tei-type-area-right")) ?? 0
        let headEm = parseDouble(style.getPropertyValue("--tei-type-area-head")) ?? 0
        let footEm = parseDouble(style.getPropertyValue("--tei-type-area-foot")) ?? 0
        let measureEm = parseDouble(style.getPropertyValue("--tei-type-area-measure")) ?? 0
        let heightEm = parseDouble(style.getPropertyValue("--tei-type-area-height")) ?? 0
        if em > 0, let tb = layer.querySelector(".tei-text-block")?.getBoundingClientRect() {
          let leafX = (tb.left - box.x) / scaleX - leftEm * em
          let leafY = (tb.top - box.y) / scaleY - headEm * em
          let fallbackW = measureEm > 0 ? (measureEm + leftEm + rightEm) * em : (tb.width / scaleX + (leftEm + rightEm) * em)
          let fallbackH = heightEm > 0 ? (heightEm + headEm + footEm) * em : (tb.height / scaleY + (headEm + footEm) * em)
          return LeafMetrics(
            x: leafX, y: leafY,
            width: pageW > 0 ? pageW * em : fallbackW,
            height: pageH > 0 ? pageH * em : fallbackH,
            hasExplicitWidth: pageW > 0)
        }
      }
      return LeafMetrics(x: 0, y: 0, width: box.width / scaleX, height: box.height / scaleY, hasExplicitWidth: false)
    }

    /// Locks Previous Parse directly beneath Proposed Parse in single-pane
    /// Parse-over-Parse overlay, interpolating smoothly on enter/exit and
    /// tracking pan/scroll with a zero-reflow `translate` fast path.
    private func syncCompareParseOverlay(scrollOnly: Bool) {
      let active = parseDiffOverlayActive || parseDiffOverlayLeaving
      guard active, let pane = parsePane else { return }
      // Scroll-only fast path: zero layout reads (`getBoundingClientRect` /
      // `getComputedStyle`), pure delta arithmetic from the cached alignment
      // origin with GPU-composited `translate3d` so scrolling stays locked
      // even under Safari compositor scrolling and thermal throttling.
      if scrollOnly && overlayOn && overlayProgress >= 1 && !overlayLeaving,
        let shiftOrigin = compareOverlayShiftOrigin,
        let scrollOrigin = compareOverlayScrollOrigin,
        let target = compareOverlayShiftTarget, target.isConnected
      {
        let next = ArtifactComparison.overlayScrollTranslate(
          originX: shiftOrigin.x, originY: shiftOrigin.y,
          scrollDeltaX: pane.scrollLeft - scrollOrigin.x,
          scrollDeltaY: pane.scrollTop - scrollOrigin.y,
          elementZoom: compareOverlayShiftZoom)
        compareOverlayShift = next
        target.style.setProperty(
          "transform",
          stringJoin(["translate3d(", doubleToString(next.x), "px, ", doubleToString(next.y), "px, 0)"], separator: ""))
        return
      }
      guard let comparePane = compareParsePane,
        let layer = shownLayer(), let compareLayer = shownCompareLayer()
      else { return }
      guard let propBox = layer.getBoundingClientRect(), propBox.width > 0, propBox.height > 0,
        let paneBox = pane.getBoundingClientRect(), let comparePaneBox = comparePane.getBoundingClientRect()
      else { return }
      let screen = screenScale(of: pane, box: paneBox)
      let propZoom = currentZoom()
      guard propZoom > 0 else { return }
      let propScaleX = propZoom * screen.x
      let propScaleY = propZoom * screen.y
      guard let propLeaf = leafMetrics(of: layer, scaleX: propScaleX, scaleY: propScaleY) else { return }
      let propHas = hasParseContent(layer)
      let prevHas = hasParseContent(compareLayer)

      if typedLayerShown {
        restoreFlow(of: compareLayer)
        for property in ["min-width", "min-height", "margin-inline-start"] {
          _ = compareLayer.style.removeProperty(property)
        }
        compareLayer.style.setProperty("zoom", doubleToString(propZoom))
        compareLayer.setAttribute(data("zoom"), doubleToString(propZoom))
        comparePane.scrollLeft = 0
        comparePane.scrollTop = 0
        if scrollOnly, let prevBox = compareLayer.getBoundingClientRect() {
          let delta = ArtifactComparison.overlayTranslateOffset(
            deltaScreenX: propBox.x - prevBox.x, deltaScreenY: propBox.y - prevBox.y,
            screenScaleX: screen.x, screenScaleY: screen.y, elementZoom: propZoom)
          let dx = compareOverlayShift.x + delta.x
          let dy = compareOverlayShift.y + delta.y
          compareOverlayShift = (dx, dy)
          compareLayer.style.setProperty(
            "transform",
            stringJoin(["translate3d(", doubleToString(dx), "px, ", doubleToString(dy), "px, 0)"], separator: ""))
          return
        }
        _ = compareLayer.style.removeProperty("transform")
        guard let base = compareLayer.getBoundingClientRect() else { return }
        let progress = overlayProgress
        var targetX = propBox.x
        var targetY = propBox.y
        if overlayOn && progress < 1, let from = compareOverlayFrom {
          targetX = from.x + (propBox.x - from.x) * progress
          targetY = from.y + (propBox.y - from.y) * progress
        } else if overlayLeaving, let from = compareOverlayFrom {
          let backX = compareOverlayBefore.map { comparePaneBox.x + $0.x } ?? base.x
          let backY = compareOverlayBefore.map { comparePaneBox.y + $0.y } ?? base.y
          targetX = from.x + (backX - from.x) * progress
          targetY = from.y + (backY - from.y) * progress
        }
        let offset = ArtifactComparison.overlayTranslateOffset(
          deltaScreenX: targetX - base.x, deltaScreenY: targetY - base.y,
          screenScaleX: screen.x, screenScaleY: screen.y, elementZoom: propZoom)
        let dx = offset.x
        let dy = offset.y
        compareOverlayShift = (dx, dy)
        if overlayOn && progress >= 1 && !overlayLeaving {
          compareOverlayShiftOrigin = (dx, dy)
          compareOverlayScrollOrigin = (pane.scrollLeft, pane.scrollTop)
          compareOverlayShiftTarget = compareLayer
          compareOverlayShiftZoom = propZoom
        } else {
          compareOverlayShiftOrigin = nil
          compareOverlayScrollOrigin = nil
          compareOverlayShiftTarget = nil
          compareOverlayShiftZoom = 1.0
        }
        compareLayer.style.setProperty(
          "transform",
          stringJoin(["translate3d(", doubleToString(dx), "px, ", doubleToString(dy), "px, 0)"], separator: ""))
        matchedCompareScroll = (0, 0)
        return
      }

      guard let parent = compareLayer.parentElement else { return }
      let scaleBox: DOM.Element
      if stringEquals(parent.getAttribute(data("page-scale")) ?? "", "true") {
        scaleBox = parent
        scaleBox.style.display(.block)
      } else {
        scaleBox = document.createElement(.div)
        scaleBox.setAttribute(data("page-scale"), "true")
        scaleBox.style.setProperty("position", "relative")
        scaleBox.style.setProperty("flex-shrink", "0")
        scaleBox.style.setProperty("overflow", "visible")
        parent.insertBefore(scaleBox, compareLayer)
        scaleBox.appendChild(compareLayer)
      }

      if scrollOnly && overlayOn && overlayProgress >= 1,
        let prevBox = compareLayer.getBoundingClientRect(), prevBox.width > 0
      {
        let prevZoom = currentCompareZoom()
        guard prevZoom > 0,
          let prevLeaf = leafMetrics(of: compareLayer, scaleX: prevZoom * screen.x, scaleY: prevZoom * screen.y)
        else { return }
        let targetX: Double
        let targetY: Double
        if !propHas && prevHas {
          targetX = propBox.x + (propBox.width - prevBox.width) / 2
          targetY = propBox.y + (propBox.height - prevBox.height) / 2
        } else {
          let propLeafScreenX = propBox.x + propLeaf.x * propScaleX
          let propLeafScreenY = propBox.y + propLeaf.y * propScaleY
          targetX = propLeafScreenX - prevLeaf.x * prevZoom * screen.x
          targetY = propLeafScreenY - prevLeaf.y * prevZoom * screen.y
        }
        let dx = compareOverlayShift.x + (targetX - prevBox.x) / screen.x
        let dy = compareOverlayShift.y + (targetY - prevBox.y) / screen.y
        compareOverlayShift = (dx, dy)
        scaleBox.style.setProperty("transform", stringJoin(["translate(", doubleToString(dx), "px, ", doubleToString(dy), "px)"], separator: ""))
        return
      }

      _ = scaleBox.style.removeProperty("transform")
      _ = scaleBox.style.removeProperty("transform-origin")
      compareLayer.style.setProperty("zoom", "1")
      compareLayer.style.setProperty("position", "absolute")
      compareLayer.style.setProperty("inset", "0 auto auto 0")
      compareLayer.style.setProperty("margin-inline-start", "0")
      if stringEquals(compareLayer.getAttribute(data("type-area")) ?? "", "true") {
        _ = compareLayer.style.removeProperty("min-width")
        _ = compareLayer.style.removeProperty("min-height")
      } else {
        let ratio = frameIndex < frameWidths.count && frameIndex < frameHeights.count
          && frameWidths[frameIndex] > 0 && frameHeights[frameIndex] > 0
          ? Double(frameWidths[frameIndex]) / Double(frameHeights[frameIndex]) : 0.75
        compareLayer.style.setProperty("min-width", "640px")
        compareLayer.style.setProperty("min-height", stringJoin([doubleToString(640 / ratio), "px"], separator: ""))
      }
      compareLayer.style.setProperty("transform-origin", "top left")
      compareLayer.style.setProperty("transform", "none")
      guard let shown = compareLayer.getBoundingClientRect(), shown.width > 0, shown.height > 0,
        let prevLeaf = leafMetrics(of: compareLayer, scaleX: screen.x, scaleY: screen.y)
      else { return }
      let prevNatural = (width: shown.width / screen.x, height: shown.height / screen.y)

      let alignedZoom: Double
      let alignedX: Double
      let alignedY: Double
      if !propHas && prevHas {
        alignedZoom = min(propBox.width / (prevNatural.width * screen.x), propBox.height / (prevNatural.height * screen.y))
        alignedX = propBox.x + (propBox.width - prevNatural.width * alignedZoom * screen.x) / 2
        alignedY = propBox.y + (propBox.height - prevNatural.height * alignedZoom * screen.y) / 2
      } else {
        let scaleRatio = (propLeaf.hasExplicitWidth && prevLeaf.hasExplicitWidth && prevLeaf.width > 0 && propLeaf.width > 0)
          ? (propLeaf.width / prevLeaf.width) : 1.0
        alignedZoom = propZoom * scaleRatio
        let propLeafScreenX = propBox.x + propLeaf.x * propScaleX
        let propLeafScreenY = propBox.y + propLeaf.y * propScaleY
        alignedX = propLeafScreenX - prevLeaf.x * alignedZoom * screen.x
        alignedY = propLeafScreenY - prevLeaf.y * alignedZoom * screen.y
      }

      let progress = overlayProgress
      let viewZoom: Double
      let viewX: Double
      let viewY: Double
      if overlayOn && progress < 1, let from = compareOverlayFrom {
        viewZoom = from.zoom + (alignedZoom - from.zoom) * progress
        viewX = from.x + (alignedX - from.x) * progress
        viewY = from.y + (alignedY - from.y) * progress
      } else if overlayLeaving, let from = compareOverlayFrom {
        let backFit = containFit(
          width: prevNatural.width, height: prevNatural.height,
          paneWidth: comparePaneBox.width / screen.x, paneHeight: comparePaneBox.height / screen.y)
        let backZoom = compareOverlayBefore?.zoom ?? backFit
        let backX = compareOverlayBefore.map { comparePaneBox.x + $0.x }
          ?? (comparePaneBox.x + max(0, (comparePaneBox.width - prevNatural.width * backZoom * screen.x) / 2))
        let backY = compareOverlayBefore.map { comparePaneBox.y + $0.y }
          ?? (comparePaneBox.y + max(0, (comparePaneBox.height - prevNatural.height * backZoom * screen.y) / 2))
        viewZoom = from.zoom + (backZoom - from.zoom) * progress
        viewX = from.x + (backX - from.x) * progress
        viewY = from.y + (backY - from.y) * progress
      } else {
        viewZoom = alignedZoom
        viewX = alignedX
        viewY = alignedY
      }

      scaleBox.style.setProperty("width", stringJoin([doubleToString(prevNatural.width * viewZoom), "px"], separator: ""))
      scaleBox.style.setProperty("height", stringJoin([doubleToString(prevNatural.height * viewZoom), "px"], separator: ""))
      scaleBox.style.setProperty("margin-inline-start", "0")
      scaleBox.style.setProperty("margin-block-start", "0")
      compareLayer.style.setProperty("transform", stringJoin(["scale(", doubleToString(viewZoom), ")"], separator: ""))
      compareLayer.setAttribute(data("zoom"), doubleToString(viewZoom))
      comparePane.scrollLeft = 0
      comparePane.scrollTop = 0
      if let base = compareLayer.getBoundingClientRect() {
        let dx = (viewX - base.x) / screen.x
        let dy = (viewY - base.y) / screen.y
        compareOverlayShift = (dx, dy)
        if overlayOn && progress >= 1 && !overlayLeaving {
          compareOverlayShiftOrigin = (dx, dy)
          compareOverlayScrollOrigin = (pane.scrollLeft, pane.scrollTop)
          compareOverlayShiftTarget = scaleBox
          compareOverlayShiftZoom = 1.0
        } else {
          compareOverlayShiftOrigin = nil
          compareOverlayScrollOrigin = nil
          compareOverlayShiftTarget = nil
          compareOverlayShiftZoom = 1.0
        }
        scaleBox.style.setProperty(
          "transform",
          stringJoin(["translate3d(", doubleToString(dx), "px, ", doubleToString(dy), "px, 0)"], separator: ""))
      }
      matchedCompareScroll = (0, 0)
    }

    @discardableResult
    private func updateUI(deferZoom: Bool = false) -> String {
      let page = min(max(0, frameIndex), Int.max - 1) + 1
      let total = pages.count
      let pageStr = intToString(page)
      let totalStr = intToString(total)
      pageNav?.setAttribute(data("index"), pageStr)
      if total > 0 {
        pageNav?.setAttribute(data("count"), totalStr)
      }
      if let input = pageInput as? HTML.HTMLInputElement {
        input.value = pageStr
      }
      pageInput?.setAttribute(.max, totalStr)
      pageTotal?.textContent = totalStr
      root.setAttribute(data("pages-known"), total > 0 ? "true" : "false")
      let digits = PaginationView.decimalDigits(of: max(total, page))
      if let input = pageInput {
        PaginationView.updateBoxWidth(of: input, digitCount: digits, size: .medium)
      }
      let frameLabel = label(of: frameIndex)
      frameLabelEl?.textContent = frameLabel
      let currentService = pages.service(at: frameIndex)
      if let shown = shownFrame, frameIndex < pages.count,
        !stringIsEmpty(currentService),
        stringEquals(shown.serviceID, currentService)
      {
        shown.setAccessibleLabel(frameLabel)
      }
      showParse(for: frameIndex, deferZoom: deferZoom)
      // The property AND the class. The pager greys itself with
      // `pagination-disabled`, so setting only the property left a working
      // button that looked dead—which is worse than a dead one.
      setPageTurn(prevBtn, disabled: frameIndex <= 0)
      setPageTurn(nextBtn, disabled: frameIndex >= total - 1)
      return frameLabel
    }

    private func paneLabelEntries() -> [ArtifactPaneMatcher.PaneLabelEntry] {
      let panes = parsePanes
      var entries: [ArtifactPaneMatcher.PaneLabelEntry] = []
      entries.reserveCapacity(panes.count)
      for (position, pane) in panes.enumerated() {
        let identity = ArtifactPaneMatcher.PaneIdentity(
          position: position,
          serviceID: drawnServiceID(of: pane),
          pageIndex: ArtifactPageInput.parseNonNegativeIndex(pane.dataset["page-index"] ?? ""),
          occurrence: ArtifactPageInput.parseNonNegativeIndex(pane.getAttribute(data("service-occurrence")) ?? ""))
        entries.append(
          ArtifactPaneMatcher.PaneLabelEntry(
            identity: identity,
            label: pane.dataset["label"] ?? ""))
      }
      return entries
    }

    /// What the header names a page (user, 2026-11-02), one kind for every
    /// page so the kinds never interleave: the manifest's canvas labels
    /// where every image has one; else the labels printed on the pages
    /// (each page's `pb n`, or for text alone the host's printed page,
    /// `data-printed-page`) where every page has one; else each image's
    /// place in the provider's sequence (1, 2, 3); text alone, nothing.
    private func resolvedFrameLabels() -> [String] {
      if let cached = cachedFrameLabels, cached.count == pages.count {
        return cached
      }
      let resolved = ArtifactPaneMatcher.resolveFrameLabels(
        serviceIDs: pages.denseServices,
        frameLabels: frameLabels,
        manifestURL: manifestURL,
        hostPrintedPage: root.dataset["printed-page"] ?? "",
        windowed: windowed
      ) {
        paneLabelEntries()
      }
      cachedFrameLabels = resolved
      return resolved
    }

    private func label(of index: Int) -> String {
      guard index >= 0, index < pages.count else { return "" }
      if pages.isSparse {
        return pages.resolveSparseLabel(
          at: index,
          manifestURL: manifestURL,
          hostPrintedPage: root.dataset["printed-page"] ?? "",
          windowed: windowed
        ) {
          paneLabelEntries()
        }
      }
      let resolved = resolvedFrameLabels()
      guard index < resolved.count else { return "" }
      return resolved[index]
    }

    /// A page turn's enabled state, on the property and in the class.
    ///
    /// The pager greys itself with `pagination-disabled`, so setting only the
    /// property left a working button that looked dead—worse than a dead one,
    /// because nobody presses it.
    private func setPageTurn(_ button: DOM.Element?, disabled: Bool) {
      guard let button else { return }
      button.setDisabled(disabled)
      // The class alone, never the attribute whole: a pager's chevron is a
      // button (`ButtonView`), whose own classes draw it.
      if disabled {
        _ = button.classList.add("pagination-disabled")
      } else {
        _ = button.classList.remove("pagination-disabled")
      }
    }

    private func commitPageInput(explicit: Bool = true) {
      guard let input = pageInput else { return }
      let authoritativeTotal =
        (navigation.authority == .authoritative || (!manifestPending && pagesInitialized && !pages.isEmpty))
        ? pages.count : Int.max
      let currentDisplay = navigation.displayIndex(currentFrameIndex: frameIndex)
      guard let page = ArtifactPageInput.parse(input.inputValue, total: authoritativeTotal) else {
        // Invalid (empty, 0, non-numeric, decimal, signed, scientific): snap back to current/requested page (1-based).
        (input as? HTML.HTMLInputElement)?.value = intToString(min(max(0, currentDisplay), Int.max - 1) + 1)
        return
      }
      let idx = page - 1
      if !navigation.shouldCommitPageInput(
        targetIndex: idx, currentFrameIndex: frameIndex, explicit: explicit)
      {
        // Already on this page with no differing pending request to supersede—still
        // normalize display (e.g. leading zeros, overshoot clamp).
        (input as? HTML.HTMLInputElement)?.value = intToString(page)
        return
      }
      requestNavigation(
        ArtifactNavigationTarget(serviceID: "", canvasIndex: idx, requestedAtGeneration: manifestGeneration),
        source: .manual,
        mismatch: .clampCanvasIndex)
    }

    /// Marks the starting SSR `.tei-page` active before `loadManifest` finishes
    /// so `setupLayers()` → `applyZoom()` fits and centers the initial sheet
    /// synchronously during hydration rather than leaving it unscaled while the
    /// manifest request is in flight.
    private func activateInitialParse() {
      let panes = parsePanes
      let asked = min(max(0, navigation.initialTarget?.canvasIndex ?? navigation.savedIndex), Int.max - 1)
      let initialService = navigation.initialTarget?.serviceID ?? ""
      guard !panes.isEmpty else {
        frameIndex = asked
        root.setAttribute(data("current-frame-index"), intToString(frameIndex))
        return
      }
      if parseFollowsFrame {
        frameIndex = asked
        root.setAttribute(data("current-frame-index"), intToString(frameIndex))
        let frames = parseFrames
        let shown = frames.isEmpty || frames.contains(asked + 1)
        for pane in panes {
          pane.setAttribute(data("active"), shown ? "true" : "false")
        }
        return
      }
      var matched = false
      var activeIndex = asked
      if let matchedPosition = ArtifactPaneMatcher.matchPane(
        targetIndex: asked,
        targetService: initialService,
        pages: pages,
        panes: paneIdentities(of: panes),
        windowed: windowed)
      {
        matched = true
        let pane = panes[matchedPosition]
        let place = windowed
          ? (ArtifactPageInput.parseNonNegativeIndex(pane.dataset["page-index"] ?? "") ?? matchedPosition)
          : matchedPosition
        activeIndex = min(max(0, place), Int.max - 1)
        for (position, candidate) in panes.enumerated() {
          candidate.setAttribute(data("active"), position == matchedPosition ? "true" : "false")
        }
      } else {
        for candidate in panes { candidate.setAttribute(data("active"), "false") }
      }
      if !matched, let first = panes.first {
        first.setAttribute(data("active"), "true")
        let place = windowed ? (ArtifactPageInput.parseNonNegativeIndex(first.dataset["page-index"] ?? "") ?? 0) : 0
        activeIndex = min(max(0, place), Int.max - 1)
      }
      frameIndex = activeIndex
      root.setAttribute(data("current-frame-index"), intToString(frameIndex))
      activateInitialCompareParse()
    }

    private func setupControls() {
      prevBtn?.addEventListener(.click) { [self] _ in navigate(-1) }
      nextBtn?.addEventListener(.click) { [self] _ in navigate(1) }

      fullscreenButton?.addEventListener(.click) { [self] e in toggleFullscreen(fromKeyboard: e.clickCount == 0) }

      fullscreenListener = document.addEventListener(.fullscreenchange) { [self] _ in
        // A request taken as refused and granted after all: full screen
        // replaces the window-filling mode.
        let entered = isRootFullscreen
        let livePrimary = self.shownFrame?.captureRegion()
        let liveCompare = self.shownCompareFrame?.captureRegion()
        let keptRegion = self.fullscreenTransition.validPrimary(for: livePrimary)
          ?? self.shownFrame?.takeStableRegion()
          ?? livePrimary
        let keptCompareRegion = self.fullscreenTransition.validComparison(for: liveCompare)
          ?? self.shownCompareFrame?.takeStableRegion()
          ?? liveCompare
        if entered {
          self.fullscreenTransition.invalidateRequest()
          if let previousOwner = Self.fullscreenCoordinator.didEnterNativeFullscreen(for: self.root.id) {
            if previousOwner == self.root.id {
              if fillsWindow || leavesWindow { clearFillsWindow(restoreFocus: false, refit: false) }
            } else {
              ArtifactHydration.evictFillsWindowOwner(previousOwner)
            }
          } else if fillsWindow || leavesWindow {
            clearFillsWindow(restoreFocus: false, refit: false)
          }
        }
        if entered != wasFullscreen {
          wasFullscreen = entered
          labelFullscreenButton(entered: entered)
          _ = self.fullscreenTransition.takeRegions()
          self.settleFullscreen(primary: keptRegion, comparison: keptCompareRegion)
        }
      }

      // The reader's move into or out of the window ends with its
      // transform's transition (`setFillsWindow`); a cancelled one is a
      // newer move's, whose own end settles it (as `SlidingPillView`).
      let settle: @Sendable (Event) -> Void = { [self] event in
        guard stringEquals(event.propertyName, "transform"), let target = event.target, target.id == root.id,
          root.hasAttribute(data("fills-window-moving")), !isMovingInWindow
        else { return }
        settleFillsWindow()
      }
      _ = root.addEventListener(.transitionend, settle)
      _ = root.addEventListener(.transitioncancel, settle)

      pageInput?.addEventListener(.keydown) { [self] e in
        if e.metaKey || e.ctrlKey { return }
        let key = e.key
        if stringEquals(key, "Escape") {
          let currentPage = intToString(navigation.displayIndex(currentFrameIndex: frameIndex) + 1)
          if let input = pageInput as? HTML.HTMLInputElement, !stringEquals(input.value, currentPage) {
            input.value = currentPage
            e.preventDefault()
            e.stopPropagation()
          }
          return
        }
        let isDigit = key.utf8.count == 1 && (key.utf8.first.map { $0 >= 48 && $0 <= 57 } ?? false)
        let allowed = isDigit || stringEquals(key, "Enter") || stringEquals(key, "Backspace")
          || stringEquals(key, "Delete") || stringEquals(key, "Tab")
          || stringEquals(key, "Home") || stringEquals(key, "End")
          || stringEquals(key, "ArrowLeft") || stringEquals(key, "ArrowRight")
          || stringEquals(key, "ArrowUp") || stringEquals(key, "ArrowDown")
        if !allowed { e.preventDefault(); return }
        if stringEquals(key, "ArrowLeft") || stringEquals(key, "ArrowRight") {
          e.stopPropagation()
        }
        if stringEquals(key, "Enter") {
          e.preventDefault()
          commitPageInput(explicit: true)
          pageInput?.blur()
        }
      }
      pageInput?.addEventListener(.change) { [self] _ in commitPageInput(explicit: true) }
      pageInput?.addEventListener(.blur) { [self] _ in
        // Always re-validate on blur (0, empty, or out-of-range → current page, min 1)
        commitPageInput(explicit: false)
      }

      keyDownListener = window.addEventListener(.keydown) { [self] e in
        guard self.isInDocument else {
          ArtifactHydration.prune()
          return
        }
        if e.defaultPrevented { return }
        if hasExternalOpenModal() { return }
        let otherViewerFillsWindow: Bool = {
          guard !fillsWindow && !isRootFullscreen,
            let activeFills = document.querySelector(".artifact-view[data-fills-window='true']")
          else { return false }
          return activeFills.id != root.id
        }()
        let inEditableControl =
          e.target?.closest("input, textarea, select, [contenteditable='true'], [contenteditable='plaintext-only']") != nil
        let targetPane = e.target?.closest(".artifact-markup, .artifact-compare-parse, .frame-viewport")
        let targetIsPane = if let target = e.target, let pane = targetPane { pane.id == target.id } else { false }
        let targetInsidePane = targetPane != nil
        let targetIsInteractiveInPane: Bool = {
          guard let target = e.target, let pane = targetPane,
            let interactive = target.closest(
              "a[href], button, summary, [role='button'], [role='link'], [tabindex], .code-code, .tei-word, [data-gloss-element]")
          else { return false }
          return interactive.id != pane.id
        }()
        let hasExpandedSelectionInPane: Bool = {
          guard let selection = window.getSelection(), !selection.isCollapsed else { return false }
          for pane in [parsePane, compareParsePane].compactMap({ $0 }) {
            if let anchor = selection.anchorNode, pane.contains(anchor) { return true }
            if let focus = selection.focusNode, pane.contains(focus) { return true }
          }
          return false
        }()
        let action = ArtifactPageInput.readerKeyAction(
          key: e.key,
          metaKey: e.metaKey,
          ctrlKey: e.ctrlKey,
          altKey: e.altKey,
          shiftKey: e.shiftKey,
          fillsWindow: fillsWindow,
          isRootFullscreen: isRootFullscreen,
          hasExternalModal: false,
          documentHasOtherFullscreen: document.fullscreenElement != nil,
          otherViewerFillsWindow: otherViewerFillsWindow,
          inEditableControl: inEditableControl,
          targetIsPane: targetIsPane,
          targetInsidePane: targetInsidePane,
          targetIsInteractiveInPane: targetIsInteractiveInPane,
          hasExpandedSelectionInPane: hasExpandedSelectionInPane)
        switch action {
        case .none:
          return
        case .exitFillsWindow:
          e.preventDefault()
          e.stopPropagation()
          setFillsWindow(false, fromKeyboard: true)
          return
        case .trapFillsWindowTab:
          trapFillsWindowTab(e)
          return
        case .turnPage(let delta):
          // Scope page-turn arrows to the active viewer: never react to arrow
          // keys originating from unrelated controls elsewhere on the page, even
          // when only one viewer exists.
          if !fillsWindow && !isRootFullscreen {
            let targetInside = e.target.map { root.contains($0) } ?? false
            let focusInside = document.activeElement.map { root.contains($0) } ?? false
            if !targetInside && !focusInside {
              guard ArtifactHydration.activeCount == 1 else { return }
              let bodyID = document.body.id
              let docElID = document.documentElement.id
              let targetIsNeutral = e.target.map { $0.id == bodyID || $0.id == docElID } ?? true
              let focusIsNeutral = document.activeElement.map { $0.id == bodyID || $0.id == docElID } ?? true
              if !targetIsNeutral || !focusIsNeutral { return }
            }
          }
          navigate(delta)
        }
      }
    }

    private func hasExternalOpenModal() -> Bool {
      for dialog in document.querySelectorAll("dialog:modal")
      where !dialog.contains(root) {
        return true
      }
      for sheet in SheetMotion.openDialogSheets()
      where !sheet.contains(root) {
        return true
      }
      if let searchMenu = document.querySelector("[data-search-menu='true']"),
        SheetMotion.isOpen(searchMenu),
        !searchMenu.contains(root)
      {
        return true
      }
      return false
    }

    private func focusableControlsInRoot() -> [DOM.Element] {
      ArtifactTabFocus.stops(in: root).filter { el in
        if el.closest("[data-sheet-covered='true']") != nil && el.closest(".dialog-sheet") == nil { return false }
        return el.closest("[aria-hidden='true']") == nil
      }
    }

    private func trapFillsWindowTab(_ e: Event) {
      let focusable = focusableControlsInRoot()
      guard !focusable.isEmpty else { return }
      let first = focusable[0]
      let last = focusable[focusable.count - 1]
      guard let active = document.activeElement, root.contains(active) else {
        e.preventDefault()
        (e.shiftKey ? last : first).focus(DOM.FocusOptions(preventScroll: true, focusVisible: true))
        return
      }
      if e.shiftKey {
        if active.id == first.id {
          e.preventDefault()
          last.focus(DOM.FocusOptions(preventScroll: true, focusVisible: true))
        }
      } else if active.id == last.id {
        e.preventDefault()
        first.focus(DOM.FocusOptions(preventScroll: true, focusVisible: true))
      }
    }

    private var isRootFullscreen: Bool {
      guard let element = document.fullscreenElement else { return false }
      return element.id == root.id || root.contains(element)
    }

    private var fullscreenButton: DOM.Element? { root.querySelector(".artifact-fullscreen-button") }

    /// Whether the viewer fills the window in place of full screen.
    private var fillsWindow: Bool { stringEquals(root.dataset["fills-window"] ?? "", "true") }

    /// Whether the viewer is on its way out of the window: still fixed
    /// over the page, shrinking back to its place.
    private var leavesWindow: Bool { stringEquals(root.dataset["fills-window"] ?? "", "leaving") }

    /// Whether a transform transition of the viewer's own is running: its
    /// move into or out of the window.
    private var isMovingInWindow: Bool {
      for animation in root.getAnimations()
      where stringEquals(animation.transitionProperty, "transform") && stringEquals(animation.playState, "running") {
        return true
      }
      return false
    }

    /// The viewer's place on the page while it fills the window: a box of
    /// its measured size, in its slot, so that the page behind it keeps
    /// its layout and the viewer has a place to shrink back to.
    private var fillsWindowPlaceholder: DOM.Element?
    private var fillsWindowPreviousFocus: DOM.Element?
    private var fillsWindowExitFromKeyboard = false
    private var fillsWindowAddedRole = false
    private var fillsWindowAddedModal = false
    private var fillsWindowAddedLabel = false
    /// Document-wide fullscreen request generation and active fallback owner.
    private nonisolated(unsafe) static var fullscreenCoordinator = ArtifactFullscreenCoordinator()
    /// Ref-counted ownership tracker for fills-window viewers holding `inert` on
    /// background siblings (including temporarily suspended wrappers hosted
    /// inside an active fills-window viewer).
    private nonisolated(unsafe) static var fillsWindowInertTracker = FillsWindowInertTracker()
    /// Whether this instance currently holds fills-window background `inert` locks.
    private var fillsWindowInertActive = false
    /// The exact background sibling elements this instance registered with `fillsWindowInertTracker`.
    private var fillsWindowAcquiredInert: [Int32: DOM.Element] = [:]

    private static func shouldSkipInert(_ el: DOM.Element) -> Bool {
      let tag = el.tagName
      return stringEquals(tag, "SCRIPT")
        || stringEquals(tag, "STYLE")
        || stringEquals(tag, "TEMPLATE")
    }

    private static func activeFillsWindowViewerIDs(enclosing context: DOM.Element?) -> [Int32] {
      var ids: [Int32] = []
      var current = context
      while let node = current {
        if node.classList.contains("artifact-view"),
          stringEquals(node.dataset["fills-window"] ?? "", "true")
        {
          if !ids.contains(node.id) { ids.append(node.id) }
        }
        current = node.parentElement
      }
      return ids
    }

    static func reconcileFillsWindowInert(for element: DOM.Element, activeContext: DOM.Element?) {
      let activeViewerIDs = activeFillsWindowViewerIDs(enclosing: activeContext)
      let action = fillsWindowInertTracker.reconcile(
        elementID: element.id,
        activeViewerIDs: activeViewerIDs,
        hasInert: element.hasAttribute("inert"),
        hasFillsWindowMarker: element.hasAttribute(data("fills-window-inert")))
      switch action {
      case .removeInert:
        element.removeAttribute("inert")
        element.removeAttribute(data("fills-window-inert"))
      case .applyInert:
        element.setAttribute("inert", "")
        element.setAttribute(data("fills-window-inert"), "true")
      case .noop:
        break
      }
    }

    private func acquireFillsWindowBackgroundInert() {
      guard !fillsWindowInertActive else { return }
      fillsWindowInertActive = true
      let viewerID = root.id
      var current: DOM.Element? = root
      while let node = current, let parent = node.parentElement {
        if node.id == document.body.id || parent.id == document.documentElement.id { break }
        for sibling in parent.querySelectorAll(":scope > *") {
          if sibling.id == node.id || Self.shouldSkipInert(sibling) { continue }
          if let placeholder = fillsWindowPlaceholder, sibling.id == placeholder.id { continue }
          let action = Self.fillsWindowInertTracker.acquire(
            elementID: sibling.id,
            viewerID: viewerID,
            alreadyInert: sibling.hasAttribute("inert"),
            hasFillsWindowMarker: sibling.hasAttribute(data("fills-window-inert")))
          switch action {
          case .applyInert:
            sibling.setAttribute("inert", "")
            sibling.setAttribute(data("fills-window-inert"), "true")
            fillsWindowAcquiredInert[sibling.id] = sibling
          case .incrementExisting, .recordSuspended:
            fillsWindowAcquiredInert[sibling.id] = sibling
          case .skipExternal:
            break
          }
        }
        current = parent
      }
    }

    private func releaseFillsWindowBackgroundInert() {
      guard fillsWindowInertActive || !fillsWindowAcquiredInert.isEmpty else { return }
      fillsWindowInertActive = false
      let tracked = fillsWindowAcquiredInert
      fillsWindowAcquiredInert = [:]
      let unmarkIDs = Self.fillsWindowInertTracker.releaseViewer(root.id)
      for id in unmarkIDs {
        if let el = tracked[id], el.hasAttribute(data("fills-window-inert")) {
          el.removeAttribute("inert")
          el.removeAttribute(data("fills-window-inert"))
        }
      }
    }

    private func applyFillsWindowAccessibility() {
      if !root.hasAttribute("role") {
        root.setAttribute("role", "dialog")
        fillsWindowAddedRole = true
      }
      if !root.hasAttribute("aria-modal") {
        root.setAttribute("aria-modal", "true")
        fillsWindowAddedModal = true
      }
      if !root.hasAttribute("aria-label") && !root.hasAttribute("aria-labelledby") {
        root.setAttribute("aria-label", "Full screen viewer")
        fillsWindowAddedLabel = true
      }
      acquireFillsWindowBackgroundInert()
    }

    private func clearFillsWindowAccessibility() {
      releaseFillsWindowBackgroundInert()
      if fillsWindowAddedRole {
        root.removeAttribute("role")
        fillsWindowAddedRole = false
      }
      if fillsWindowAddedModal {
        root.removeAttribute("aria-modal")
        fillsWindowAddedModal = false
      }
      if fillsWindowAddedLabel {
        root.removeAttribute("aria-label")
        fillsWindowAddedLabel = false
      }
    }

    private func ensureFocusInFillsWindow(fromKeyboard: Bool) {
      if let active = document.activeElement, root.contains(active), isControlFocusable(active) { return }
      if let button = fullscreenButton, isControlFocusable(button) {
        button.focus(DOM.FocusOptions(preventScroll: true, focusVisible: fromKeyboard))
        return
      }
      if let first = focusableControlsInRoot().first {
        first.focus(DOM.FocusOptions(preventScroll: true, focusVisible: fromKeyboard))
      }
    }

    /// Synchronously releases fallback fills-window ownership and background
    /// `inert` locks when another viewer takes over fullscreen ownership.
    func evictFillsWindowForSibling() {
      fullscreenTransition.invalidateRequest()
      labelFullscreenButton(entered: false)
      if fillsWindow || leavesWindow {
        clearFillsWindow(restoreFocus: false, refit: true)
      } else {
        releaseFillsWindowBackgroundInert()
      }
    }

    /// Full screen, or out of it. Where the browser has no full screen to
    /// give or refuses it (a webview, an iPhone, a permission check), the
    /// viewer fills the window instead: fixed over the page, left by
    /// Escape or the same button; pressed on its way out, the button
    /// turns it back.
    private func toggleFullscreen(fromKeyboard: Bool = false) {
      fullscreenTransition.primary = shownFrame?.captureRegion()
      fullscreenTransition.comparison = shownCompareFrame?.captureRegion()
      shownFrame?.clearStableRegion()
      shownCompareFrame?.clearStableRegion()
      if fillsWindow {
        setFillsWindow(false, fromKeyboard: fromKeyboard)
      } else if leavesWindow {
        setFillsWindow(true, fromKeyboard: fromKeyboard)
      } else if isRootFullscreen {
        document.exitFullscreen()
      } else if !document.fullscreenEnabled {
        setFillsWindow(true, fromKeyboard: fromKeyboard)
      } else {
        let ticket = Self.fullscreenCoordinator.beginRequest(for: root.id)
        root.requestFullscreen { [self] granted in
          guard self.isInDocument,
            Self.fullscreenCoordinator.takeFallback(
              ticket, for: self.root.id, granted: granted,
              fullscreen: self.isRootFullscreen || document.fullscreenElement != nil)
          else { return }
          setFillsWindow(true, fromKeyboard: fromKeyboard)
        }
      }
    }

    /// Into the window, or back to its place, by a FLIP move (user,
    /// 2026-10-30): the viewer's place and the window are measured, the
    /// end state applied, and the transform from the start set at once,
    /// then released on the stylesheet's transition
    /// (`data-fills-window-moving`), which `settleFillsWindow` ends. A
    /// move called back mid-way is the same transition, retargeted. With
    /// reduced motion asked for, the mode just switches.
    private func setFillsWindow(_ fills: Bool, fromKeyboard: Bool = false) {
      fullscreenTransition.refreshStale(
        primary: shownFrame?.captureRegion(),
        comparison: shownCompareFrame?.captureRegion())
      fullscreenTransition.invalidateRequest()
      if fills {
        if let previousOwner = Self.fullscreenCoordinator.admitFallback(for: root.id) {
          ArtifactHydration.evictFillsWindowOwner(previousOwner)
        }
      } else {
        Self.fullscreenCoordinator.invalidateRequest(for: root.id)
      }
      labelFullscreenButton(entered: fills)
      let still = window.matchMedia("(prefers-reduced-motion: reduce)")
      if fills {
        fillsWindowExitFromKeyboard = false
        if !fillsWindow && !leavesWindow {
          fillsWindowPreviousFocus = document.activeElement
        }
        if leavesWindow {
          // Back in from part-way out: to the window from wherever it is.
          root.setAttribute(data("fills-window"), "true")
          _ = root.style.removeProperty("transform")
          applyFillsWindowAccessibility()
          ensureFocusInFillsWindow(fromKeyboard: fromKeyboard)
          if still || !isMovingInWindow { settleFillsWindow() }
          return
        }
        guard let first = root.getBoundingClientRect(), let parent = root.parentElement else {
          raiseToTopLayer()
          root.setAttribute(data("fills-window"), "true")
          applyFillsWindowAccessibility()
          ensureFocusInFillsWindow(fromKeyboard: fromKeyboard)
          settleFillsWindow()
          return
        }
        let placeholder = document.createElement("div")
        placeholder.setAttribute("class", "artifact-fills-window-placeholder")
        placeholder.style.setProperty("width", "\(doubleToString(first.width))px")
        placeholder.style.setProperty("height", "\(doubleToString(first.height))px")
        placeholder.style.setProperty("flex-shrink", "0")
        parent.insertBefore(placeholder, root)
        fillsWindowPlaceholder = placeholder
        // Into the top layer first, laid out there, so that its backdrop
        // has the unseen ground to fade in from.
        raiseToTopLayer()
        _ = root.getBoundingClientRect()
        root.setAttribute(data("fills-window"), "true")
        applyFillsWindowAccessibility()
        ensureFocusInFillsWindow(fromKeyboard: fromKeyboard)
        guard !still, let last = root.getBoundingClientRect(), last.width > 0, last.height > 0 else {
          settleFillsWindow()
          return
        }
        // The inverse first, laid out, so that the release transitions from it.
        root.style.transform(flipTransform(from: first, to: last))
        _ = root.getBoundingClientRect()
        root.setAttribute(data("fills-window-moving"), "true")
        _ = root.style.removeProperty("transform")
        if !isMovingInWindow { settleFillsWindow() }
      } else {
        fillsWindowExitFromKeyboard = fromKeyboard
        guard !still, let placeholder = fillsWindowPlaceholder, let place = placeholder.getBoundingClientRect(),
          place.width > 0, place.height > 0
        else {
          clearFillsWindow(restoreFocus: true)
          return
        }
        // Still fixed over the page while it shrinks: the whole window is
        // the viewport, whatever transform it is mid-way through.
        let viewport = document.documentElement
        let whole = DOM.Rect(
          x: 0, y: 0, width: viewport.clientWidth, height: viewport.clientHeight,
          top: 0, right: viewport.clientWidth, bottom: viewport.clientHeight, left: 0)
        guard whole.width > 0, whole.height > 0 else {
          clearFillsWindow(restoreFocus: true)
          return
        }
        root.setAttribute(data("fills-window"), "leaving")
        root.setAttribute(data("fills-window-moving"), "true")
        root.style.transform(flipTransform(from: place, to: whole))
        if !isMovingInWindow { settleFillsWindow() }
      }
    }

    /// The transform that shows a box laid out at `last` where `first`
    /// is, about its top-left corner (`transform-origin: 0 0`).
    private func flipTransform(from first: DOM.Rect, to last: DOM.Rect) -> String {
      let dx = doubleToString(first.left - last.left)
      let dy = doubleToString(first.top - last.top)
      let sx = doubleToString(first.width / last.width)
      let sy = doubleToString(first.height / last.height)
      return "translate(\(dx)px, \(dy)px) scale(\(sx), \(sy))"
    }

    /// Centralized fullscreen settlement shared by native fullscreen entry,
    /// native fullscreen exit, and fills-window entry/exit (animated and
    /// reduced-motion synchronous). Refits Frame first, then remeasures Parse's
    /// fit and synchronizes Parse to the actual post-clamp Frame region while
    /// preserving any outstanding user-driven Parse gesture.
    private func settleFullscreen(
      primary keptPrimary: ViewerZoom.CapturedRegion?,
      comparison keptComparison: ViewerZoom.CapturedRegion?
    ) {
      fullscreenSettlementGeneration &+= 1
      let settlement = fullscreenSettlementGeneration
      shownFrame?.refit(preserving: keptPrimary)
      if frameDiffOverlayActive {
        shownCompareFrame?.refit(preserving: keptComparison)
        if syncOn && compareOverlayCanMove, let region = shownFrame?.region {
          shownCompareFrame?.show(region: region, keepSessionZoom: false)
        }
        scheduleZoom()
        scheduleCompareOverlay()
        return
      }
      if overlayOn {
        scheduleZoom()
        return
      }
      switch ArtifactFullscreenTransition.settlementSync(
        syncs: syncs,
        parsePanning: panStart != nil,
        pendingParseMatch: pendingFrameMatch,
        frameRegion: shownFrame?.region
      ) {
      case .preserveParseGesture:
        return
      case .syncParseToFrame(let region):
        textMatchAnimation += 1
        _ = frameMatch.take()
        applyZoom(about: nil)
        applyMatchText(frameRegion: region)
        let settledPaneSize: (width: Double, height: Double)
        if let box = parsePane?.getBoundingClientRect() {
          settledPaneSize = (box.width, box.height)
          lastPaneSize = settledPaneSize
        } else {
          settledPaneSize = (0, 0)
        }
        let settleGesture = parseGestureGeneration
        _ = window.requestAnimationFrame { [self] in
          guard self.fullscreenSettlementGeneration == settlement,
            self.isInDocument,
            self.syncs,
            self.parseGestureGeneration == settleGesture,
            self.panStart == nil,
            !self.pendingFrameMatch
          else { return }
          self.shownFrame?.syncViewport()
          guard let liveRegion = self.shownFrame?.region else { return }
          if let pane = self.parsePane, let box = pane.getBoundingClientRect() {
            let paneChanged = abs(box.width - settledPaneSize.width) > 0.5
              || abs(box.height - settledPaneSize.height) > 0.5
            if paneChanged {
              self.lastPaneSize = (box.width, box.height)
              self.applyZoom(about: nil)
              self.applyMatchText(frameRegion: liveRegion)
            } else if abs(liveRegion.scale - region.scale) > 1e-4
              || abs(liveRegion.centerX - region.centerX) > 1e-4
              || abs(liveRegion.centerY - region.centerY) > 1e-4
            {
              self.applyMatchText(frameRegion: liveRegion)
            }
          }
        }
      case .none:
        scheduleZoom()
      }
    }

    /// The move's end: in the window, the canvas refits to it (once, here,
    /// not through the move); on the way out, the viewer is back in its
    /// place.
    private func settleFillsWindow() {
      root.removeAttribute(data("fills-window-moving"))
      if leavesWindow {
        clearFillsWindow(restoreFocus: true)
      } else {
        let regions = fullscreenTransition.takeRegions()
        settleFullscreen(primary: regions.primary, comparison: regions.comparison)
      }
    }

    /// The viewer into the top layer, as a manual popover: over everything
    /// on the page whatever stacking context its host stands it in (an
    /// accordion raised on focus-within, 2026-10-30), its backdrop right
    /// under it. Where the browser has no Popover API, or refuses, the
    /// attribute goes again (it would hide the viewer once the API is
    /// there) and the viewer stays in its own layer, fixed over the page.
    private func raiseToTopLayer() {
      root.setAttribute("popover", "manual")
      if !root.showPopover() { root.removeAttribute("popover") }
    }

    /// The viewer out of the top layer, back to where it stands: hidden as
    /// a popover, then no popover at all (the attribute alone would hide
    /// it).
    private func lowerFromTopLayer() {
      root.hidePopover()
      root.removeAttribute("popover")
    }

    /// The viewer back in its place on the page, nothing of the
    /// window-filling mode left: attributes, transform, placeholder and
    /// the top layer.
    private func clearFillsWindow(restoreFocus: Bool = true, refit: Bool = true) {
      let fromKeyboard = fillsWindowExitFromKeyboard
      let previousFocus = fillsWindowPreviousFocus
      fillsWindowExitFromKeyboard = false
      fillsWindowPreviousFocus = nil
      Self.fullscreenCoordinator.releaseFallback(for: root.id)
      clearFillsWindowAccessibility()
      root.removeAttribute(data("fills-window"))
      root.removeAttribute(data("fills-window-moving"))
      _ = root.style.removeProperty("transform")
      if let placeholder = fillsWindowPlaceholder {
        placeholder.parentElement?.removeChild(placeholder)
        placeholder.forgetIfDetached()
      }
      fillsWindowPlaceholder = nil
      lowerFromTopLayer()
      if refit { settleFillsWindow() }
      if restoreFocus {
        if let button = fullscreenButton, isControlFocusable(button) {
          button.focus(DOM.FocusOptions(preventScroll: true, focusVisible: fromKeyboard))
        } else if let previousFocus, isControlFocusable(previousFocus) {
          previousFocus.focus(DOM.FocusOptions(preventScroll: true, focusVisible: fromKeyboard))
        }
      }
    }

    private func labelFullscreenButton(entered: Bool) {
      fullscreenButton?.setAttribute("aria-label", entered ? "Exit full screen" : "Enter full screen")
    }

    private func drawnServiceID(of pane: DOM.Element) -> String {
      ArtifactPaneMatcher.drawnServiceID(
        drawnAttribute: pane.getAttribute(data("drawn-service-id")),
        serviceAttribute: pane.getAttribute(data("service-id")))
    }

    /// Where an image service sits among the pages, honoring occurrence order
    /// when a service repeats across canvases.
    private func frameIndex(ofService service: String, occurrence: Int? = nil) -> Int? {
      guard !stringIsEmpty(service) else { return nil }
      if let found = pages.frameIndex(ofService: service, occurrence: occurrence) {
        return found
      }
      // Only consult `parsePanes` once `pages` is empty and no manifest is pending.
      guard pages.isEmpty else { return nil }
      let wanted = occurrence ?? 0
      var seen = 0
      for (position, pane) in parsePanes.enumerated() where stringEquals(drawnServiceID(of: pane), service) {
        if seen == wanted {
          return windowed ? (ArtifactPageInput.parseNonNegativeIndex(pane.dataset["page-index"] ?? "") ?? position) : position
        }
        seen += 1
      }
      return nil
    }

    private func paneIdentities(of panes: [DOM.Element]) -> [ArtifactPaneMatcher.PaneIdentity] {
      panes.enumerated().map { position, pane in
        ArtifactPaneMatcher.PaneIdentity(
          position: position,
          serviceID: drawnServiceID(of: pane),
          pageIndex: ArtifactPageInput.parseNonNegativeIndex(pane.dataset["page-index"] ?? ""),
          occurrence: ArtifactPageInput.parseNonNegativeIndex(pane.getAttribute(data("service-occurrence")) ?? ""))
      }
    }

    /// The markup of the canvas on screen, and only that one.
    ///
    /// Matches strictly by explicit `data-page-index` or `(serviceID, occurrence)`
    /// (`ArtifactPaneMatcher`). Positional fallback applies only
    /// when pane identity is absent; an unmatched canvas stays unpopulated and
    /// signals its missing association rather than displaying another canvas's text.
    private func showParse(for index: Int, deferZoom: Bool = false) {
      let safeIndex = min(max(0, index), Int.max - 1)
      root.setAttribute(data("current-frame-index"), intToString(safeIndex))
      let service = pages.service(at: safeIndex)
      if !stringIsEmpty(service) {
        let occurrence = pages.occurrenceOf(service: service, atIndex: safeIndex)
        root.setAttribute(data("current-service-occurrence"), intToString(occurrence))
      } else {
        root.removeAttribute(data("current-service-occurrence"))
      }
      // The page turned whether or not markup reads it: a host that
      // follows the pager (a roster of the canvases, a prompt preview)
      // hears of it either way.
      showCompareParse(for: safeIndex)
      let panes = parsePanes
      guard !panes.isEmpty else {
        parsePane?.removeAttribute(data("missing-parse"))
        root.removeAttribute(data("unmatched-canvas"))
        root.dispatchEvent(CustomEvent(type: "artifact-canvas-change", detail: service))
        if frameToggle != nil { reflectFrameShown() }
        return
      }
      self.wordLinks = nil
      self.compareWordLinks = nil
      if parseFollowsFrame {
        let frames = parseFrames
        let shown = frames.isEmpty || frames.contains(safeIndex + 1)
        for pane in panes {
          if case .none = pane.getAttribute(data("drawn-service-id")) {
            pane.setAttribute(data("drawn-service-id"), pane.getAttribute(data("service-id")) ?? "")
          }
          if !stringIsEmpty(service) {
            pane.setAttribute(data("service-id"), service)
          }
          pane.setAttribute(data("active"), shown ? "true" : "false")
        }
        parsePane?.removeAttribute(data("missing-parse"))
        root.removeAttribute(data("unmatched-canvas"))
        root.setAttribute(data("markup-shown"), shown ? "true" : "false")
      } else {
        let matchedPosition = ArtifactPaneMatcher.matchPane(
          targetIndex: safeIndex,
          targetService: service,
          pages: pages,
          panes: paneIdentities(of: panes),
          windowed: windowed)
        for (position, pane) in panes.enumerated() {
          pane.setAttribute(data("active"), matchedPosition == position ? "true" : "false")
        }
        if matchedPosition == nil {
          parsePane?.setAttribute(data("missing-parse"), "true")
          root.setAttribute(data("unmatched-canvas"), "true")
          root.dispatchEvent(CustomEvent(type: "artifact-parse-unmatched", detail: service))
        } else {
          parsePane?.removeAttribute(data("missing-parse"))
          root.removeAttribute(data("unmatched-canvas"))
        }
      }
      // Whoever drew the markup may have work to do when it changes—syntax
      // coloring a page of markup, say, which is worth doing for the page on
      // screen and wasteful for the nine hundred behind it.
      root.dispatchEvent(CustomEvent(type: "artifact-canvas-change", detail: service))
      reflectPageParse(deferDraw: deferZoom)
      userDismissedCompareInCode = false
      lastCompareAvailable = compareAvailable
      if editableCode && splitOn { splitOn = false }
      reflectSplitDiff()
      guard !deferZoom else { return }
      applyZoom(about: nil)
      if parseDiffOverlayActive {
        syncCompareParseOverlay(scrollOnly: false)
        drawStructure()
      } else if frameDiffOverlayActive {
        scheduleCompareOverlay()
      } else if compareActive && !codeShown {
        applyCompareZoom(about: nil)
        if compareSyncs { matchCompareToParse() }
      }
      scheduleZoom()
    }

    /// Runs Parse zoom/overlay layout once after `showFrame(idx)` replaces
    /// `shownFrame` during `loadFrame`, ensuring Page N never lays out or
    /// measures against Page N−1's outgoing frame.
    private func finishParseZoomAfterFrame() {
      guard !parsePanes.isEmpty else { return }
      if parseDiffOverlayActive {
        drawCompareStructure()
        applyZoom(about: nil)
        syncCompareParseOverlay(scrollOnly: false)
        drawStructure()
        scheduleZoom()
        return
      }
      if frameDiffOverlayActive {
        if shownFrame == nil {
          applyZoom(about: nil)
          scheduleCompareOverlay()
          scheduleZoom()
        }
        return
      }
      if syncs, let region = shownFrame?.region {
        _ = frameMatch.take()
        applyMatchText(frameRegion: region)
        return
      }
      applyZoom(about: nil)
      if overlayOn { drawCompareStructure() }
      if compareActive && !codeShown {
        applyCompareZoom(about: nil)
        if compareSyncs { matchCompareToParse() }
      }
      scheduleZoom()
    }

    // MARK: - The scan's structure

    private typealias ScanRow = OverlayRegistration.ScanRow

    /// The edition's structure and the scan's, laid in the shown layer's
    /// own pixels (unzoomed), paired (`StructurePairing`): what the
    /// structure overlay draws and the word correspondence reads. Measured
    /// once a page and layer (`key`).
    private struct Structure {
      let key: String
      let leading: Double
      let editionRows: [StructureRow]
      let editionBlocks: [StructureRow]
      let scanRows: [ScanRow]
      let scanBlocks: [[Double]]
      /// Each edition row's state and each scan row's: "within", "off",
      /// "extra" (an edition row the scan lacks), "missing" (a scan row the
      /// edition lacks).
      let editionStates: [String]
      let scanStates: [String]
    }

    private var structure: Structure?
    private var compareStructure: Structure?

    /// The page's scan layout (`data-scan-layout`,
    /// `OverlayRegistration.scanLayout`): its zones in reading order, a
    /// line's main-ness its block's.
    private func scanLayout(of page: DOM.Element) -> [ScanZone] {
      OverlayRegistration.scanLayout(page.getAttribute(data("scan-layout")) ?? "")
    }

    /// The scale the shown layer is drawn at now: its box over its own
    /// layout width, whatever its transform.
    private func drawnScale(of layer: DOM.Element) -> Double? {
      // Over its layout width to the fraction (`clientWidth` is rounded to a
      // pixel: a page's rows a fifth of a pixel off at its foot).
      let style = window.getComputedStyle(layer)
      var width = pixels(style.getPropertyValue("width"))
      if !stringEquals(style.getPropertyValue("box-sizing"), "border-box") {
        for side in ["padding-left", "padding-right", "border-left-width", "border-right-width"] {
          width += pixels(style.getPropertyValue(side))
        }
      }
      guard let box = layer.getBoundingClientRect(), width > 0, box.width > 0 else { return nil }
      return box.width / width
    }

    /// The overlay's registration as a map from the scan's 0–1000 space
    /// into the shown layer's own pixels (`registerOverlay`'s homography:
    /// the text block's corners onto the rendered main text's laid box);
    /// nil where the page's text block was not measured or its image's
    /// size is not known.
    private func scanToLayer(_ layer: DOM.Element, drawnAt scale: Double, compare: Bool = false) -> Homography? {
      let page = compare
        ? root.querySelector(".artifact-compare-parse .tei-page[data-active='true']")
        : root.querySelector(".artifact-markup .tei-page[data-active='true']")
      guard let zone = overlayZone(in: page), let size = shownFrameSize,
        let measured = textBlock(in: layer, drawnAt: scale, compare: compare)
      else { return nil }
      let box = laid(measured, zone: zone, size: size, compare: compare)
      let target = [box[0], box[1], box[2], box[1], box[2], box[3], box[0], box[3]]
      let corners = (0..<8).map { zone[$0] / Self.zoneExtent * ($0 % 2 == 0 ? size.width : size.height) }
      return Homography(from: corners, to: target)
    }

    private func currentStructure(compare: Bool = false) -> Structure? {
      guard !rawVisible, !reflowOn,
        let layer = compare ? shownCompareLayer() : shownLayer(),
        let page = layer.closest(".tei-page"),
        !stringEquals(page.dataset["zones-lazy"] ?? "false", "true")
      else { return nil }
      let key = pageCacheKey(page: page, layer: layer)
      let cached = compare ? compareStructure : structure
      if let cached, stringEquals(cached.key, key) { return cached }
      let unavailableKey = compare ? compareUnavailableStructureKey : unavailableStructureKey
      if stringEquals(unavailableKey, key) { return nil }
      // Measured unturned (`overlayWarp` / `compareOverlayWarp`): the layout's own rows.
      if let warp = compare ? compareOverlayWarp : overlayWarp {
        let turned = warp.scaleBox.style.getPropertyValue("transform")
        warp.scaleBox.style.setProperty("transform", warp.plain)
        defer { warp.scaleBox.style.setProperty("transform", turned) }
        return measuredStructure(layer, page: page, key: key, compare: compare)
      }
      return measuredStructure(layer, page: page, key: key, compare: compare)
    }

    /// Scans `.tei-spread-page`, `.tei-columns`, and `.tei-column` elements in
    /// `root` to build composite `(spreadPageIndex, columnGroup, localColumnOrdinal)`
    /// descriptors reading `data-tei-column-group` with DOM-order group fallback.
    private static func describeColumns(in root: DOM.Element?) -> (
      elements: [DOM.Element],
      descriptors: [ArtifactComparison.ColumnDescriptor],
      keysByElementID: [Int32: String]
    ) {
      guard let root else { return (elements: [], descriptors: [], keysByElementID: [:]) }
      let columns = root.querySelectorAll(".tei-column")
      guard !columns.isEmpty else { return (elements: [], descriptors: [], keysByElementID: [:]) }
      var spreadIndexByID: [Int32: Int] = [:]
      for (spreadIdx, spreadPage) in root.querySelectorAll(".tei-spread-page").enumerated() {
        spreadIndexByID[spreadPage.id] = spreadIdx
      }
      var groupOrdinalByContainerID: [Int32: Int] = [:]
      var nextGroupInSpread: [Int: Int] = [:]
      for container in root.querySelectorAll(".tei-columns") {
        let spreadIdx = container.closest(".tei-spread-page").flatMap { spreadIndexByID[$0.id] } ?? 0
        let ord = nextGroupInSpread[spreadIdx] ?? 0
        groupOrdinalByContainerID[container.id] = ord
        nextGroupInSpread[spreadIdx] = ord + 1
      }
      var localOrdinalByContainerID: [Int32: Int] = [:]
      var unwrappedOrdinalBySpread: [Int: Int] = [:]
      var descriptors: [ArtifactComparison.ColumnDescriptor] = []
      descriptors.reserveCapacity(columns.count)
      var keysByElementID: [Int32: String] = [:]
      for col in columns {
        let spreadIdx = col.closest(".tei-spread-page").flatMap { spreadIndexByID[$0.id] } ?? 0
        let container = col.closest(".tei-columns")
        let fallbackGroup: Int
        let fallbackCol: Int
        if let container {
          fallbackGroup = groupOrdinalByContainerID[container.id] ?? 0
          let nextLocal = localOrdinalByContainerID[container.id] ?? 0
          localOrdinalByContainerID[container.id] = nextLocal + 1
          fallbackCol = nextLocal
        } else {
          let ord = unwrappedOrdinalBySpread[spreadIdx] ?? 0
          unwrappedOrdinalBySpread[spreadIdx] = ord + 1
          fallbackGroup = -1 - ord
          fallbackCol = 0
        }
        let colGroup = col.getAttribute("data-tei-column-group").map(stringTrim)
        let containerGroup = container?.getAttribute("data-tei-column-group").map(stringTrim)
        let groupAttr: String?
        if let colGroup, !stringIsEmpty(colGroup) {
          groupAttr = colGroup
        } else if let containerGroup, !stringIsEmpty(containerGroup) {
          groupAttr = containerGroup
        } else {
          groupAttr = nil
        }
        let descriptor = ArtifactComparison.ColumnDescriptor(
          spreadPageIndex: spreadIdx,
          columnGroupAttribute: groupAttr,
          fallbackGroupIndex: fallbackGroup,
          columnAttribute: col.getAttribute("data-tei-column"),
          fallbackColumnIndex: fallbackCol)
        descriptors.append(descriptor)
        keysByElementID[col.id] = ArtifactComparison.scopedColumnKey(for: descriptor)
      }
      return (columns, descriptors, keysByElementID)
    }

    private func measuredStructure(_ layer: DOM.Element, page: DOM.Element, key: String, compare: Bool = false) -> Structure? {
      setComparisonUnavailable(false, compare: compare)
      let zones = scanLayout(of: page)
      guard !zones.isEmpty, let leadingRem = parseDouble(page.getAttribute(data("body-leading")) ?? ""),
        let scale = drawnScale(of: layer), let size = shownFrameSize,
        let map = scanToLayer(layer, drawnAt: scale, compare: compare),
        let box = layer.getBoundingClientRect(), let context = measurementContext()
      else { return nil }
      // The body's leading in the layer's pixels: the body type's (the
      // type area's em) times the scale's leading in rem.
      let textBlockElement = layer.querySelector(".tei-text-block")
      let mainRoot = textBlockElement ?? layer
      let pageAxis = writingAxis(of: mainRoot)
      let rem = pixels(window.getComputedStyle(mainRoot).getPropertyValue("font-size"))
      let leading = leadingRem * rem
      guard leading > 0 else { return nil }

      // The scan's: each zone's corners laid in the layer.
      func laidPoints(_ points: [Double]) -> [Double] {
        var out: [Double] = []
        for corner in 0..<4 {
          let point = map.apply(
            x: points[2 * corner] / Self.zoneExtent * size.width, y: points[2 * corner + 1] / Self.zoneExtent * size.height)
          out.append(point.x)
          out.append(point.y)
        }
        return out
      }
      func bounds(_ points: [Double]) -> StructureRow {
        StructureRow(
          left: min(points[0], points[2], points[4], points[6]), top: min(points[1], points[3], points[5], points[7]),
          right: max(points[0], points[2], points[4], points[6]), bottom: max(points[1], points[3], points[5], points[7]))
      }
      var mainLines: [LaidScanLine] = []
      // The scan's marginalia block by block (each a block zone, its lines
      // after it): a note pairs with blocks, never with lines alone.
      var marginBlocks: [(box: StructureRow, lines: [LaidScanLine])] = []
      var scanBlocks: [[Double]] = []
      var lastLineIsMain: Bool? = nil
      for zone in zones {
        let points = laidPoints(zone.points)
        if zone.kind == 0 {
          scanBlocks.append(points)
          if !zone.main { marginBlocks.append((bounds(points), [])) }
          lastLineIsMain = nil
          continue
        }
        if zone.kind == 2 {
          let word = bounds(points)
          if lastLineIsMain == true, !mainLines.isEmpty {
            mainLines[mainLines.count - 1].row.words.append(word)
          } else if lastLineIsMain == false, !marginBlocks.isEmpty, !marginBlocks[marginBlocks.count - 1].lines.isEmpty {
            let b = marginBlocks.count - 1
            let l = marginBlocks[b].lines.count - 1
            marginBlocks[b].lines[l].row.words.append(word)
          }
          continue
        }
        var rowBox = bounds(points)
        rowBox.scanBlock = zone.block
        // Retain transformed baseline endpoints `(x1, y1, x2, y2)` until the
        // row's owning group and writing axis are known so mixed-direction
        // marginal notes project onto their own block axis.
        var baselineSegment: (x1: Double, y1: Double, x2: Double, y2: Double)? = nil
        if zone.baseline.count == 4 {
          let start = map.apply(
            x: zone.baseline[0] / Self.zoneExtent * size.width, y: zone.baseline[1] / Self.zoneExtent * size.height)
          let end = map.apply(
            x: zone.baseline[2] / Self.zoneExtent * size.width, y: zone.baseline[3] / Self.zoneExtent * size.height)
          if start.x.isFinite && start.y.isFinite && end.x.isFinite && end.y.isFinite {
            baselineSegment = (start.x, start.y, end.x, end.y)
          }
        }
        let line = LaidScanLine(row: ScanRow(box: rowBox, lines: [points]), baselineSegment: baselineSegment)
        if zone.main {
          mainLines.append(line)
          lastLineIsMain = true
        } else if !marginBlocks.isEmpty {
          marginBlocks[marginBlocks.count - 1].lines.append(line)
          lastLineIsMain = false
        } else {
          lastLineIsMain = nil
        }
      }
      // Gap-only lines (`<lb facs="#…"/><gap/>` with no transcribed ink, e.g. Hamlet Q1 p. 4, 18, 56
      // trimmed running heads) render zero ink in the edition: suppress matching scan rows before
      // registration and pairing (mirroring Python's `structure_check._gap_only_zones`).
      var gapZones: [StructureRow] = []
      for gap in layer.querySelectorAll(".tei-line-gap[data-zone]") {
        let corners = stringSplit(gap.getAttribute(data("zone")) ?? "", separator: " ").compactMap { parseDouble($0) }
        guard corners.count == 4 else { continue }
        let points = laidPoints([
          corners[0], corners[1], corners[2], corners[1], corners[2], corners[3], corners[0], corners[3],
        ])
        gapZones.append(bounds(points))
      }
      func isGapOnly(_ row: StructureRow) -> Bool {
        guard !gapZones.isEmpty else { return false }
        let area = max(0, row.right - row.left) * max(0, row.bottom - row.top)
        guard area > 0 else { return false }
        for zone in gapZones {
          let overlapW = max(0, min(row.right, zone.right) - max(row.left, zone.left))
          let overlapH = max(0, min(row.bottom, zone.bottom) - max(row.top, zone.top))
          if overlapW * overlapH >= 0.5 * area { return true }
        }
        return false
      }
      if !gapZones.isEmpty {
        mainLines = mainLines.filter { !isGapOnly($0.row.box) }
      }
      var scanMain = OverlayRegistration.scanRows(LaidScanLine.project(mainLines, for: pageAxis), axis: pageAxis)

      // The edition's: each line's ink in the layer's own pixels, side by
      // side one row (partitioned by scoped `.tei-column` identity across
      // spread pages and column groups so columns never bridge gutters); each
      // block indexed in O(1).
      let range = document.createRange()
      var blocks: [(id: Int32, box: StructureRow)] = []
      var blockIndices: [Int32: Int] = [:]
      func editionRows(of roots: [DOM.Element]) -> [StructureRow] {
        let axis = roots.first.map { writingAxis(of: $0) } ?? .horizontalLTR
        let isRTL = roots.first.map { isRightToLeft(of: $0) } ?? false
        var scopedColumnKeyByID: [Int32: String] = [:]
        for root in roots {
          let described = Self.describeColumns(in: root)
          for (id, key) in described.keysByElementID {
            scopedColumnKeyByID[id] = key
          }
        }
        let hasColumns = !scopedColumnKeyByID.isEmpty
        var activeColumnID: Int32 = -1
        var currentPartition = -1
        var columnPartitionsByID: [Int32: Int] = [:]
        var columnPartitionsByKey = MarkupRegion.ByteMap<Int>()
        func columnPartition(for parent: DOM.Element) -> Int {
          guard hasColumns else { return -1 }
          if let col = parent.closest(".tei-column") {
            let colID = col.id
            activeColumnID = colID
            if let existing = columnPartitionsByID[colID] { return existing }
            if let scopedKey = scopedColumnKeyByID[colID], !stringIsEmpty(scopedKey) {
              let keyBytes = Array(scopedKey.utf8)
              if let existing = columnPartitionsByKey.value(for: keyBytes) {
                columnPartitionsByID[colID] = existing
                return existing
              }
              currentPartition += 1
              columnPartitionsByKey.insertIfAbsent(keyBytes, value: currentPartition)
              columnPartitionsByID[colID] = currentPartition
              return currentPartition
            }
            currentPartition += 1
            columnPartitionsByID[colID] = currentPartition
            return currentPartition
          }
          if activeColumnID != -1 || currentPartition < 0 {
            currentPartition += 1
            activeColumnID = -1
          }
          return currentPartition
        }
        var lines: [StructureRow] = []
        for root in roots {
          let walker = document.createTreeWalker(root, DOM.NodeFilter.SHOW_TEXT)
          while let next = walker.nextNode() {
            guard let node = next as? DOM.Text, let parent = node.parentElement else { continue }
            // A dropped initial (web-components `TEIView`, `.tei-drop-initial`)
            // stands beside the rows it drops through and is none of them: its
            // line on the scan is its row's type alone, as the measuring reads it.
            if case .some = parent.closest(".tei-drop-initial") { continue }
            let block: Int32 = parent.closest(".tei-block").map { $0.id } ?? -1
            let scanBlock = columnPartition(for: parent)
            // How its line is set: the edges the print aligns, and its
            // type's em (CSS pixels, the layer's own).
            let style = window.getComputedStyle(parent)
            let alignment = Self.alignment(of: style)
            let em = pixels(style.getPropertyValue("font-size"))
            let nodeAxis = InkExtent.WritingAxis.from(
              cssWritingMode: style.getPropertyValue("writing-mode"),
              direction: style.getPropertyValue("direction"))
            for line in inkLines(of: node, in: parent, context: context, range: range) {
              let row = StructureRow(
                left: (line.left - box.x) / scale, top: (line.top - box.y) / scale, right: (line.right - box.x) / scale,
                bottom: (line.bottom - box.y) / scale, alignment: alignment, em: em, block: block,
                baseline: line.baseline.map { (nodeAxis.isVertical ? ($0 - box.x) : ($0 - box.y)) / scale },
                baselineEm: em, scanBlock: scanBlock)
              lines.append(row)
              if block >= 0 {
                if let index = blockIndices[block] {
                  blocks[index].box = blocks[index].box.joined(row)
                } else {
                  blockIndices[block] = blocks.count
                  blocks.append((block, row))
                }
              }
            }
          }
        }
        let grouped = axis.isVertical
          ? StructurePairing.columns(lines, rightToLeft: axis.isRightToLeftColumns)
          : StructurePairing.rows(lines)
        return StructurePairing.lastLinesStart(grouped, rightToLeft: isRTL, vertical: axis.isVertical)
      }
      let editionMain = editionRows(of: [mainRoot])
      // The edition's notes (each child of a margin area: a note's section
      // or its printed box), each its rows, its box and its place's sides
      // (`TEIRenderer.marginalAreas`: "top-left" is top and margin-left).
      var notes: [(box: StructureRow, rows: [StructureRow], sides: [String], axis: InkExtent.WritingAxis)] = []
      for margin in layer.querySelectorAll(".tei-margin") {
        let place = margin.getAttribute(data("place")) ?? ""
        var sides: [String] = []
        if stringStartsWith(place, "top") { sides.append("top") }
        if stringStartsWith(place, "bottom") { sides.append("bottom") }
        if stringEndsWith(place, "left") { sides.append("margin-left") }
        if stringEndsWith(place, "right") { sides.append("margin-right") }
        for note in margin.querySelectorAll(":scope > *") {
          let rows = editionRows(of: [note])
          guard var box = rows.first else { continue }
          for row in rows { box = box.joined(row) }
          notes.append((box, rows, sides, writingAxis(of: note)))
        }
      }
      // A page whose only rendered text sits in `.tei-text-block` (no `.tei-margin` notes, e.g. a
      // binding/spine `<note type="binding">` filed before `base_tei` marked non-owner set-apart
      // blocks as `subtype="main"`) pairs against its measured block(s) rather than reporting
      // simultaneous green extra + red missing boxes.
      if scanMain.isEmpty, !editionMain.isEmpty, notes.isEmpty, !marginBlocks.isEmpty {
        var promoted: [LaidScanLine] = []
        for block in marginBlocks { promoted += block.lines }
        scanMain = OverlayRegistration.scanRows(
          LaidScanLine.project(promoted.filter { !isGapOnly($0.row.box) }, for: pageAxis), axis: pageAxis)
        marginBlocks = []
      }
      // Each scan block of marginalia goes to the edition's note nearest it
      // on its side of the type area (gnorium-python `layout_measure.side`: the
      // side it lies wholly beyond, both at a corner, else the nearest
      // edge), the type area the edition's, the scan laid in it: a note may
      // gather several (a bookplate the measurement cuts in blocks).
      let typeAreaBox: StructureRow = {
        guard let edges = mainRoot.getBoundingClientRect() else { return StructureRow(left: 0, top: 0, right: 0, bottom: 0) }
        return StructureRow(
          left: (edges.left - box.x) / scale, top: (edges.top - box.y) / scale, right: (edges.right - box.x) / scale,
          bottom: (edges.bottom - box.y) / scale)
      }()
      func sides(of block: StructureRow) -> [String] {
        let beyond = [
          ("top", typeAreaBox.top - block.bottom), ("bottom", block.top - typeAreaBox.bottom),
          ("margin-left", typeAreaBox.left - block.right), ("margin-right", block.left - typeAreaBox.right),
        ]
        let clear = beyond.filter { $0.1 >= 0 }.map { $0.0 }
        if !clear.isEmpty { return clear }
        let middle = (block.top + block.bottom) / 2
        let center = (block.left + block.right) / 2
        let near = [
          ("top", middle - typeAreaBox.top), ("bottom", typeAreaBox.bottom - middle), ("margin-left", center - typeAreaBox.left),
          ("margin-right", typeAreaBox.right - center),
        ]
        var nearest = near[0]
        for side in near where side.1 < nearest.1 { nearest = side }
        return [nearest.0]
      }
      func distance(_ a: StructureRow, _ b: StructureRow) -> Double {
        abs(a.top - b.top) + abs(a.bottom - b.bottom) + abs(a.left - b.left) + abs(a.right - b.right)
      }
      var gathered = [[LaidScanLine]](repeating: [], count: notes.count)
      var alone: [LaidScanLine] = []
      for block in marginBlocks {
        let blockSides = sides(of: block.box)
        var nearest: (index: Int, distance: Double)?
        for (index, note) in notes.enumerated()
        where note.sides.contains(where: { side in blockSides.contains { stringEquals($0, side) } }) {
          let far = distance(note.box, block.box)
          if nearest.map({ far < $0.distance }) ?? true { nearest = (index, far) }
        }
        if let nearest { gathered[nearest.index] += block.lines } else { alone += block.lines }
      }

      // Paired, main text and marginalia apart; their states.
      var editionStates: [String] = []
      var scanStates: [String] = []
      func pitch(_ rows: [StructureRow], axis: InkExtent.WritingAxis) -> Double? {
        guard rows.count > 1 else { return nil }
        let logical = rows.map { OverlayRegistration.logicalRow($0, axis: axis) }
        var steps: [Double] = []
        for index in 1..<logical.count { steps.append(abs(logical[index].top - logical[index - 1].top)) }
        steps.sort()
        return steps[steps.count / 2]
      }
      var groups:
        [(edition: [StructureRow], scan: [ScanRow], from: (x: Double, y: Double), to: (x: Double, y: Double), leading: Double, axis: InkExtent.WritingAxis)] = [
          (editionMain, scanMain, (0, 0), (0, 0), leading, pageAxis)
        ]
      for (index, note) in notes.enumerated() {
        let rows = OverlayRegistration.scanRows(
          LaidScanLine.project(gathered[index], for: note.axis), axis: note.axis)
        var reach = rows.first?.box ?? note.box
        for row in rows { reach = reach.joined(row.box) }
        let own = pitch(rows.map { $0.box }, axis: note.axis) ?? pitch(note.rows, axis: note.axis) ?? leading
        groups.append((note.rows, rows, (note.box.left, note.box.top), (reach.left, reach.top), own, note.axis))
      }
      groups.append(
        ([], OverlayRegistration.scanRows(LaidScanLine.project(alone, for: pageAxis), axis: pageAxis), (0, 0), (0, 0), leading, pageAxis))
      var editionRowsAll: [StructureRow] = []
      var scanRowsAll: [ScanRow] = []
      func moved(_ row: StructureRow, by shift: (x: Double, y: Double), vertical: Bool) -> StructureRow {
        StructureRow(
          left: row.left - shift.x, top: row.top - shift.y, right: row.right - shift.x, bottom: row.bottom - shift.y,
          alignment: row.alignment, em: row.em, block: row.block,
          baseline: row.baseline.map { $0 - (vertical ? shift.x : shift.y) },
          baselineEm: row.baselineEm, scanBlock: row.scanBlock)
      }
      // Laid along the page's block and inline axes by the main text's lines
      // (`registrationShift` / `compareRegistrationShift`): read on the text
      // block's registration once, then the structure measured again with it.
      let scannedMain = scanMain.map { $0.box }
      let currentShiftKey = compare ? compareRegistrationShift.key : registrationShift.key
      if !stringEquals(currentShiftKey, key) {
        guard let laid = OverlayRegistration.registrationLogical(
          edition: editionMain, scan: scannedMain, leading: leading, axis: pageAxis)
        else {
          setComparisonUnavailable(true, compare: compare, key: key)
          return nil
        }
        let computed = (key, laid.dx, laid.dy)
        if compare {
          compareRegistrationShift = computed
        } else {
          registrationShift = computed
        }
        if computed.1 != 0 || computed.2 != 0 {
          return currentStructure(compare: compare)
        }
      }
      // The page's ratio of the edition's inline extents to the print's, by
      // its main text in logical coordinates: what each line's size is judged by.
      let logicalEditionMain = editionMain.map { OverlayRegistration.logicalRow($0, axis: pageAxis) }
      let logicalScanMain = scannedMain.map { OverlayRegistration.logicalRow($0, axis: pageAxis) }
      guard let mainMatches = StructurePairing.pair(edition: logicalEditionMain, scan: logicalScanMain, leading: leading) else {
        setComparisonUnavailable(true, compare: compare, key: key)
        return nil
      }
      let ratio = StructurePairing.widthRatio(mainMatches, edition: logicalEditionMain, scan: logicalScanMain)
      for (groupIndex, (edition, scan, from, to, leading, groupAxis)) in groups.enumerated() {
        editionRowsAll += edition
        scanRowsAll += scan
        var editionState = [String](repeating: "within", count: edition.count)
        var scanState = [String](repeating: "within", count: scan.count)
        let logicalEdition = groupIndex == 0
          ? logicalEditionMain
          : edition.map { OverlayRegistration.logicalRow($0, axis: groupAxis) }
        let logicalScan = groupIndex == 0
          ? logicalScanMain
          : scan.map { OverlayRegistration.logicalRow($0.box, axis: groupAxis) }
        let groupMatches: [StructurePairing.Match]
        if groupIndex == 0 {
          groupMatches = mainMatches
        } else {
          let shiftedEdition = edition.map {
            OverlayRegistration.logicalRow(moved($0, by: from, vertical: groupAxis.isVertical), axis: groupAxis)
          }
          let shiftedScan = scan.map {
            OverlayRegistration.logicalRow(moved($0.box, by: to, vertical: groupAxis.isVertical), axis: groupAxis)
          }
          guard let paired = StructurePairing.pair(
            edition: shiftedEdition, scan: shiftedScan, leading: leading)
          else {
            setComparisonUnavailable(true, compare: compare, key: key)
            return nil
          }
          groupMatches = paired
        }
        for match in groupMatches {
          switch match {
          case .pair(let e, let s, _):
            // Paired from their own boxes, judged where each stands: a
            // note regularized to its canonical place (a bookplate
            // centered) is orange where its measured place differs past
            // its own tolerance (user, 2026-10-14).
            let within =
              StructurePairing.within(logicalEdition[e], logicalScan[s], leading: leading)
              && StructurePairing.sized(logicalEdition[e], logicalScan[s], ratio: ratio)
            editionState[e] = within ? "within" : "off"
            scanState[s] = within ? "within" : "off"
          case .extra(let e):
            editionState[e] = "extra"
          case .missing(let s):
            scanState[s] = "missing"
          }
        }
        editionStates += editionState
        scanStates += scanState
      }
      // Dropped-initial continuation spacing parity (`structure_check.initial_spaces`):
      // a dropped initial parted from its word by a space that the scan does
      // not set beside the same initial block (Hamlet Q1 p. 3: `1. S Tand:`
      // over `2. Tis I.`) marks the initial's row off.
      let drops = mainRoot.querySelectorAll(".tei-drop-initial")
      if !pageAxis.isVertical, !drops.isEmpty, !editionMain.isEmpty, !scanMain.isEmpty {
        var mainPaired = [Int](repeating: -1, count: editionMain.count)
        for match in mainMatches {
          if case .pair(let e, let s, _) = match { mainPaired[e] = s }
        }
        var surfaceZones: [StructureRow] = []
        for entry in stringSplit(page.getAttribute(data("zones")) ?? "", separator: ";") {
          let parts = stringSplit(entry, separator: " ")
          guard parts.count == 5, let zx = parseDouble(parts[1]), let zy = parseDouble(parts[2]),
            let zw = parseDouble(parts[3]), let zh = parseDouble(parts[4]), zw > 0, zh > 0
          else { continue }
          surfaceZones.append(bounds(laidPoints([zx, zy, zx + zw, zy, zx + zw, zy + zh, zx, zy + zh])))
        }
        func covers(_ initial: StructureRow, _ line: StructureRow) -> Bool {
          let h = line.bottom - line.top
          guard h > 0 else { return false }
          return (min(initial.bottom, line.bottom) - max(initial.top, line.top)) / h >= 0.5
        }
        let faceSpace = 0.26 * rem
        for drop in drops {
          guard let lineEl = drop.closest(".tei-line") else { continue }
          let walker = document.createTreeWalker(lineEl, DOM.NodeFilter.SHOW_TEXT)
          var seenDrop = false
          var sawSpace = false
          var foundLetter = false
          var rowMidY: Double? = nil
          while let next = walker.nextNode() {
            guard let node = next as? DOM.Text, let parent = node.parentElement else { continue }
            if parent.closest(".tei-drop-initial")?.id == drop.id {
              seenDrop = true
              continue
            }
            guard seenDrop else { continue }
            for b in node.data.utf8 {
              if b == 0x20 || b == 0x09 || b == 0x0A || b == 0x0D {
                if !foundLetter { sawSpace = true }
              } else if (b >= 0x41 && b <= 0x5A) || (b >= 0x61 && b <= 0x7A) || b >= 0x80 {
                foundLetter = true
                break
              } else if !foundLetter {
                break
              }
            }
            if foundLetter, rowMidY == nil, let firstInk = inkLines(of: node, in: parent, context: context, range: range).first {
              rowMidY = ((firstInk.top + firstInk.bottom) / 2 - box.y) / scale
            }
            if foundLetter { break }
          }
          guard foundLetter, let midY = rowMidY,
            let e0 = editionMain.firstIndex(where: { $0.top <= midY && midY <= $0.bottom }),
            e0 + 1 < editionMain.count
          else { continue }
          let s0 = mainPaired[e0]
          let s1 = mainPaired[e0 + 1]
          guard s0 >= 0, s1 >= 0,
            let z = surfaceZones.first(where: { covers($0, scanMain[s0].box) && covers($0, scanMain[s1].box) })
          else { continue }
          let minLeft = z.right - 0.15 * max(z.right - z.left, 0)
          guard
            let afterA = scanMain[s0].words.first(where: { $0.left >= minLeft && ($0.left + $0.right) / 2 > z.right })?.left,
            let afterB = scanMain[s1].words.first(where: { $0.left >= minLeft && ($0.left + $0.right) / 2 > z.right })?.left
          else { continue }
          let scanShift = (afterA - afterB) * ratio
          if (sawSpace && scanShift < faceSpace / 2) || (!sawSpace && scanShift > faceSpace) {
            editionStates[e0] = "off"
            scanStates[s0] = "off"
          }
        }
      }
      let made = Structure(
        key: key, leading: leading, editionRows: editionRowsAll, editionBlocks: blocks.map { $0.box },
        scanRows: scanRowsAll, scanBlocks: scanBlocks, editionStates: editionStates, scanStates: scanStates)
      if compare {
        compareStructure = made
      } else {
        structure = made
      }
      return made
    }

    private var structureDrawn = false
    private var compareStructureDrawn = false

    private func drawStructure() {
      let showParseDiff = (parseDiffOverlayActive || parseDiffOverlayLeaving) && !reflowOn
      let showFrame = overlayRegistered && (overlayOn || overlayLeaving) && !reflowOn && !showParseDiff
      let shown = showFrame || showParseDiff
      if !shown {
        setComparisonUnavailable(false, compare: false)
        guard structureDrawn else { return }
        structureDrawn = false
        for drawn in root.querySelectorAll(".artifact-markup .artifact-structure") {
          drawn.remove()
          drawn.forgetIfDetached()
        }
        return
      }
      guard let layer = shownLayer(), let page = layer.closest(".tei-page") else { return }
      structureDrawn = true
      if showParseDiff {
        drawParseDiffStructure(layer: layer, page: page)
        return
      }
      drawFrameStructure(in: layer, page: page, compare: false)
    }

    private func drawCompareStructure() {
      let shown = frameDiffOverlayActive && !reflowOn && compareHasParse && shownCompareFrame != nil
      if !shown {
        setComparisonUnavailable(false, compare: true)
        guard compareStructureDrawn else { return }
        compareStructureDrawn = false
        for drawn in root.querySelectorAll(".artifact-compare-parse .artifact-structure") {
          drawn.remove()
          drawn.forgetIfDetached()
        }
        return
      }
      guard let layer = shownCompareLayer(), hasParseContent(layer),
        let page = layer.closest(".tei-page"), overlayZone(in: page) != nil
      else {
        setComparisonUnavailable(false, compare: true)
        guard compareStructureDrawn else { return }
        compareStructureDrawn = false
        for drawn in root.querySelectorAll(".artifact-compare-parse .artifact-structure") {
          drawn.remove()
          drawn.forgetIfDetached()
        }
        return
      }
      compareStructureDrawn = true
      drawFrameStructure(in: layer, page: page, compare: true)
    }

    private func drawFrameStructure(in layer: DOM.Element, page: DOM.Element, compare: Bool) {
      // The lines first: their registration (`registrationShift`) lays the figures too.
      let structure = currentStructure(compare: compare)
      let unavailable = compare ? compareComparisonUnavailable : comparisonUnavailable
      if unavailable {
        if let stale = layer.querySelector(":scope > .artifact-structure") {
          stale.remove()
          stale.forgetIfDetached()
        }
        return
      }
      let figures = figurePairs(layer, page: page, compare: compare)
      guard structure != nil || !figures.isEmpty else {
        if let stale = layer.querySelector(":scope > .artifact-structure") {
          stale.remove()
          stale.forgetIfDetached()
        }
        return
      }
      let generation = compare ? compareStructureGeneration : structureGeneration
      let key = stringJoin(
        [
          pageCacheKey(page: page, layer: layer),
          intToString(figures.count),
          intToString(generation),
        ],
        separator: " ")
      if let drawn = layer.querySelector(":scope > .artifact-structure"),
        stringEquals(drawn.getAttribute(data("key")) ?? "", key)
      {
        return
      }
      if let stale = layer.querySelector(":scope > .artifact-structure") {
        stale.remove()
        stale.forgetIfDetached()
      }
      func number(_ value: Double) -> String { doubleToString((value * 100).rounded() / 100) }
      func rectangle(_ row: StructureRow, side: String, kind: String, state: String, index: Int = -1) -> String {
        stringJoin(
          [
            "<rect data-side=\"", side, "\" data-kind=\"", kind, "\" data-row=\"", intToString(index), "\" data-state=\"",
            state, "\" x=\"", number(row.left),
            "\" y=\"", number(row.top), "\" width=\"", number(row.right - row.left), "\" height=\"",
            number(row.bottom - row.top), "\"/>",
          ], separator: "")
      }
      func polygon(_ points: [Double], kind: String, state: String, index: Int = -1) -> String {
        var corners: [String] = []
        for corner in 0..<4 {
          corners.append(stringJoin([number(points[2 * corner]), ",", number(points[2 * corner + 1])], separator: ""))
        }
        return stringJoin(
          [
            "<polygon data-side=\"scan\" data-kind=\"", kind, "\" data-row=\"", intToString(index), "\" data-state=\"",
            state, "\" points=\"",
            stringJoin(corners, separator: " "), "\"/>",
          ], separator: "")
      }
      var parts: [String] = []
      if let structure {
        for block in structure.editionBlocks { parts.append(rectangle(block, side: "edition", kind: "block", state: "within")) }
        for block in structure.scanBlocks { parts.append(polygon(block, kind: "block", state: "within")) }
      }
      // The quiet first, the marked over them.
      for quiet in [true, false] {
        if let structure {
          for (index, row) in structure.editionRows.enumerated()
          where stringEquals(structure.editionStates[index], "within") == quiet {
            parts.append(rectangle(row, side: "edition", kind: "line", state: structure.editionStates[index], index: index))
          }
          for (index, row) in structure.scanRows.enumerated()
          where stringEquals(structure.scanStates[index], "within") == quiet {
            // Each of a row's lines, the row's state: lines side by side are
            // one row (`StructurePairing.rows`).
            for line in row.lines {
              parts.append(polygon(line, kind: "line", state: structure.scanStates[index], index: index))
            }
          }
        }
        // Each figure's drawing and its zone, as a line and its scan line.
        for (index, figure) in figures.enumerated() where stringEquals(figure.state, "within") == quiet {
          parts.append(rectangle(figure.edition, side: "edition", kind: "figure", state: figure.state, index: index))
          parts.append(polygon(figure.scan, kind: "figure", state: figure.state, index: index))
        }
      }
      let scene = document.createElement(.div)
      scene.setAttribute("class", "artifact-structure")
      scene.setAttribute(data("key"), key)
      scene.setAttribute("aria-hidden", "true")
      scene.innerHTML = stringJoin(
        ["<svg xmlns=\"http://www.w3.org/2000/svg\">", stringJoin(parts, separator: ""), "</svg>"], separator: "")
      layer.appendChild(scene)
    }

    /// Parse-over-Parse diff overlay structure boxes (`[±]` + `[Overlay]`):
    /// compares Previous Parse (dashed) vs Proposed Parse (solid) per visual
    /// line and visual box (figures, drop initials, rules) in Proposed's
    /// unzoomed layer coordinates. Identical lines stay quiet gray (`within`);
    /// lines shifted >= 1.5px OR differing in characters/spacing/inline style
    /// light up orange (`off`); added lines green (`extra`); removed red (`missing`).
    private func drawnScaleXY(of layer: DOM.Element) -> (x: Double, y: Double)? {
      let style = window.getComputedStyle(layer)
      var width = pixels(style.getPropertyValue("width"))
      var height = pixels(style.getPropertyValue("height"))
      if !stringEquals(style.getPropertyValue("box-sizing"), "border-box") {
        for side in ["padding-left", "padding-right", "border-left-width", "border-right-width"] {
          width += pixels(style.getPropertyValue(side))
        }
        for side in ["padding-top", "padding-bottom", "border-top-width", "border-bottom-width"] {
          height += pixels(style.getPropertyValue(side))
        }
      }
      guard let box = layer.getBoundingClientRect(), width > 0, height > 0, box.width > 0, box.height > 0 else { return nil }
      return (box.width / width, box.height / height)
    }

    private func drawParseDiffStructure(layer: DOM.Element, page: DOM.Element) {
      let compareLayer = shownCompareLayer()
      let comparePage = compareLayer?.closest(".tei-page")
      let key = stringJoin(
        [
          "parse-diff",
          pageCacheKey(page: page, layer: layer),
          comparePage?.getAttribute(data("service-id")) ?? "",
          comparePage?.getAttribute(data("page-snapshot")) ?? "",
          comparePage?.getAttribute(data("pane-gen")) ?? "",
          compareLayer != nil ? "1" : "0",
          intToString(structureGeneration),
        ],
        separator: " ")
      if let drawn = layer.querySelector(":scope > .artifact-structure"),
        stringEquals(drawn.getAttribute(data("key")) ?? "", key)
      {
        return
      }
      // Watch lazy figure images in both Proposed and Previous so late loads rebuild the diff boxes.
      for container in [layer, compareLayer].compactMap({ $0 }) {
        for image in container.querySelectorAll(".tei-figure-image:not([data-parse-diff-load])") {
          image.setAttribute(data("parse-diff-load"), "true")
          watchFigureLoadOnce(image) { [self] in
            self.invalidateStructure()
            self.drawStructure()
          }
        }
      }
      guard let propBox = layer.getBoundingClientRect(), propBox.width > 0, propBox.height > 0,
        let propXY = drawnScaleXY(of: layer), propXY.x > 0, propXY.y > 0,
        abs(propXY.x - propXY.y) <= 0.01 * max(propXY.x, propXY.y),
        let context = measurementContext()
      else { return }
      let propScale = propXY.x
      let propHas = hasParseContent(layer)
      let prevHas = compareLayer.map { hasParseContent($0) } ?? false
      guard propHas || prevHas else {
        setComparisonUnavailable(false, compare: false)
        if let stale = layer.querySelector(":scope > .artifact-structure") {
          stale.remove()
          stale.forgetIfDetached()
        }
        return
      }
      var prevBoxOpt: DOM.Rect? = nil
      var prevScale: Double = 1
      if let compareLayer, prevHas {
        guard let pb = compareLayer.getBoundingClientRect(), pb.width > 0, pb.height > 0,
          let prevXY = drawnScaleXY(of: compareLayer), prevXY.x > 0, prevXY.y > 0,
          abs(prevXY.x - prevXY.y) <= 0.01 * max(prevXY.x, prevXY.y)
        else { return }
        prevBoxOpt = pb
        prevScale = prevXY.x
      }
      guard let propLeaf = leafMetrics(of: layer, scaleX: propScale, scaleY: propScale) else { return }
      let prevLeaf: LeafMetrics? = {
        guard let compareLayer, prevHas else { return nil }
        return leafMetrics(of: compareLayer, scaleX: prevScale, scaleY: prevScale)
      }()
      let propNatW = propBox.width / propScale
      let propNatH = propBox.height / propScale
      func mapPrev(_ row: StructureRow, vertical: Bool = false) -> StructureRow {
        guard let pb = prevBoxOpt, let pl = prevLeaf else { return row }
        if !propHas {
          let prevNatW = pb.width / prevScale
          let prevNatH = pb.height / prevScale
          let fitRatio = min(propNatW / prevNatW, propNatH / prevNatH)
          let offX = (propNatW - prevNatW * fitRatio) / 2
          let offY = (propNatH - prevNatH * fitRatio) / 2
          return StructureRow(
            left: offX + row.left * fitRatio, top: offY + row.top * fitRatio,
            right: offX + row.right * fitRatio, bottom: offY + row.bottom * fitRatio,
            alignment: row.alignment, em: row.em * fitRatio, block: row.block,
            baseline: row.baseline.map { (vertical ? offX : offY) + $0 * fitRatio },
            baselineEm: row.baselineEm * fitRatio)
        }
        let ratio = (propLeaf.hasExplicitWidth && pl.hasExplicitWidth && pl.width > 0 && propLeaf.width > 0)
          ? (propLeaf.width / pl.width) : 1.0
        return StructureRow(
          left: propLeaf.x + (row.left - pl.x) * ratio,
          top: propLeaf.y + (row.top - pl.y) * ratio,
          right: propLeaf.x + (row.right - pl.x) * ratio,
          bottom: propLeaf.y + (row.bottom - pl.y) * ratio,
          alignment: row.alignment, em: row.em * ratio, block: row.block,
          baseline: row.baseline.map {
            vertical ? (propLeaf.x + ($0 - pl.x) * ratio) : (propLeaf.y + ($0 - pl.y) * ratio)
          },
          baselineEm: row.baselineEm * ratio)
      }

      let range = document.createRange()
      var budget = ComparisonBudget()
      var parseDiffUnavailable = false
      func styleFingerprint(of element: DOM.Element) -> String {
        let s = window.getComputedStyle(element)
        return stringJoin(
          [
            s.getPropertyValue("font-style"),
            s.getPropertyValue("font-weight"),
            s.getPropertyValue("font-variant-caps"),
            s.getPropertyValue("font-variant-numeric"),
            s.getPropertyValue("font-stretch"),
            s.getPropertyValue("font-size"),
            s.getPropertyValue("letter-spacing"),
            s.getPropertyValue("word-spacing"),
            s.getPropertyValue("color"),
            s.getPropertyValue("text-decoration-line"),
          ], separator: "|")
      }
      func normalizeRunText(_ text: String, preserveSpaces: Bool) -> String {
        if preserveSpaces { return text }
        var out: [UInt8] = []
        var prevSpace = false
        for b in text.utf8 {
          if b == 0x20 || b == 0x09 || b == 0x0A || b == 0x0D {
            if !prevSpace {
              out.append(0x20)
              prevSpace = true
            }
          } else {
            out.append(b)
            prevSpace = false
          }
        }
        return String(decoding: out, as: UTF8.self)
      }
      func extractGroup(
        in rootEl: DOM.Element, box: DOM.Rect, scale: Double, excludeColumns: Bool = false
      ) -> (rows: [StructureRow], sigs: [String], axis: InkExtent.WritingAxis) {
        let axis = writingAxis(of: rootEl)
        struct Piece {
          let inlinePos: Double
          let text: String
          let style: String
        }
        struct VisualItem {
          let row: StructureRow
          let piece: Piece
          let sourceIndex: Int
        }
        var items: [VisualItem] = []
        var spaces: [(x: Double, midY: Double, token: String, style: String)] = []
        // O(1) node-handle-keyed style cache charged to the comparison budget.
        var styleCache: [Int32: (sig: String, preserve: Bool)] = [:]
        func cachedStyle(_ el: DOM.Element) -> (sig: String, preserve: Bool) {
          if let entry = styleCache[el.id] { return entry }
          let sig = styleFingerprint(of: el)
          let ws = window.getComputedStyle(el).getPropertyValue("white-space")
          let preserve = stringEquals(ws, "pre") || stringEquals(ws, "pre-wrap") || stringEquals(ws, "break-spaces")
          let made = (sig, preserve)
          styleCache[el.id] = made
          return made
        }
        let rootIsColumn = rootEl.classList.contains("tei-column")
        let rootColumnID = rootEl.id
        for spacer in rootEl.querySelectorAll(".tei-run-space") {
          guard budget.charge(1) else {
            parseDiffUnavailable = true
            return ([], [], axis)
          }
          if excludeColumns {
            if case .some = spacer.closest(".tei-column") { continue }
          } else if rootIsColumn, let nearestCol = spacer.closest(".tei-column"), nearestCol.id != rootColumnID {
            continue
          }
          if case .some = spacer.closest(".tei-drop-initial") { continue }
          if let r = spacer.getBoundingClientRect(), r.width > 0.5, r.height > 0.5 {
            let extent = axis.isVertical ? r.height : r.width
            let wPx = Int(((extent / scale) * 2).rounded())
            let spX = axis.isVertical ? ((r.left + r.right) / 2 - box.x) / scale : (r.left - box.x) / scale
            spaces.append((spX, ((r.top + r.bottom) / 2 - box.y) / scale, stringJoin(["\u{1D}sp:", intToString(wPx)], separator: ""), ""))
          }
        }
        let walker = document.createTreeWalker(rootEl, DOM.NodeFilter.SHOW_TEXT)
        while let next = walker.nextNode() {
          guard budget.charge(1) else {
            parseDiffUnavailable = true
            return ([], [], axis)
          }
          guard let node = next as? DOM.Text, let parent = node.parentElement else { continue }
          if excludeColumns {
            if case .some = parent.closest(".tei-column") { continue }
          } else if rootIsColumn, let nearestCol = parent.closest(".tei-column"), nearestCol.id != rootColumnID {
            continue
          }
          if case .some = parent.closest(".tei-drop-initial") { continue }
          if case .some = parent.closest(".artifact-structure") { continue }
          var hasVisible = false
          var hasSpace = false
          for scalar in node.data.unicodeScalars {
            if scalar == " " || scalar == "\u{00A0}" || scalar == "\u{2009}" || scalar == "\u{200A}" || scalar == "\u{2002}" || scalar == "\u{2003}" {
              hasSpace = true
            } else if !(scalar == "\t" || scalar == "\n" || scalar == "\r") {
              hasVisible = true
              break
            }
          }
          let info = cachedStyle(parent)
          if !hasVisible {
            if hasSpace {
              range.setStart(node, 0)
              range.setEnd(node, node.length)
              if let r = range.getBoundingClientRect(), r.width > 0.5, r.height > 0.5 {
                let token = info.preserve ? node.data : " "
                let spX = axis.isVertical ? ((r.left + r.right) / 2 - box.x) / scale : (r.left - box.x) / scale
                spaces.append((spX, ((r.top + r.bottom) / 2 - box.y) / scale, token, info.sig))
              }
            }
            continue
          }
          let parentStyle = window.getComputedStyle(parent)
          let em = pixels(parentStyle.getPropertyValue("font-size"))
          let nodeAxis = InkExtent.WritingAxis.from(
            cssWritingMode: parentStyle.getPropertyValue("writing-mode"),
            direction: parentStyle.getPropertyValue("direction"))
          let rawData = node.data
          let rawBytes = Array(rawData.utf8)
          let hasLeadSpace: Bool = {
            guard let first = rawBytes.first else { return false }
            return first == 0x20 || first == 0x09 || first == 0x0A || first == 0x0D
          }()
          let hasTrailSpace: Bool = {
            guard let last = rawBytes.last else { return false }
            return last == 0x20 || last == 0x09 || last == 0x0A || last == 0x0D
          }()
          let extracted = inkLinesWithText(of: node, in: parent, context: context, range: range)
          for (idx, pair) in extracted.enumerated() {
            let line = pair.row
            let row = StructureRow(
              left: (line.left - box.x) / scale, top: (line.top - box.y) / scale,
              right: (line.right - box.x) / scale, bottom: (line.bottom - box.y) / scale,
              em: em,
              baseline: line.baseline.map { (nodeAxis.isVertical ? ($0 - box.x) : ($0 - box.y)) / scale },
              baselineEm: em)
            guard row.left.isFinite, row.top.isFinite, row.right.isFinite, row.bottom.isFinite else { continue }
            var slice = pair.text
            if idx == 0 && hasLeadSpace { slice = stringJoin([" ", slice], separator: "") }
            if idx == extracted.count - 1 && hasTrailSpace { slice = stringJoin([slice, " "], separator: "") }
            let cleaned = normalizeRunText(slice, preserveSpaces: info.preserve)
            let inlinePos = axis.isVertical ? row.top : row.left
            items.append(
              VisualItem(
                row: row, piece: Piece(inlinePos: inlinePos, text: cleaned, style: info.sig),
                sourceIndex: items.count))
          }
        }
        guard items.count <= 1 || budget.charge(items.count * max(1, items.count.bitWidth - items.count.leadingZeroBitCount)) else {
          parseDiffUnavailable = true
          return ([], [], axis)
        }
        // Strict transitive total order before tolerance-based grouping.
        if axis.isVertical {
          let rtl = axis.isRightToLeftColumns
          items.sort { a, b in
            ArtifactComparison.strictVerticalLess(
              midXA: (a.row.left + a.row.right) / 2, topA: a.row.top, leftA: a.row.left, indexA: a.sourceIndex,
              midXB: (b.row.left + b.row.right) / 2, topB: b.row.top, leftB: b.row.left, indexB: b.sourceIndex,
              rightToLeft: rtl)
          }
        } else {
          items.sort { a, b in
            ArtifactComparison.strictHorizontalLess(
              topA: a.row.top, leftA: a.row.left, indexA: a.sourceIndex,
              topB: b.row.top, leftB: b.row.left, indexB: b.sourceIndex)
          }
        }
        var grouped: [(box: StructureRow, pieces: [Piece])] = []
        for item in items {
          if let last = grouped.last,
            axis.isVertical
              ? StructurePairing.besideVertical(last.box, item.row)
              : StructurePairing.beside(last.box, item.row)
          {
            grouped[grouped.count - 1].box = last.box.joined(item.row)
            grouped[grouped.count - 1].pieces.append(item.piece)
          } else {
            grouped.append((item.row, [item.piece]))
          }
        }
        // Ordered interval index over grouped rows for O(S log R) space assignment.
        if !spaces.isEmpty && !grouped.isEmpty {
          guard budget.charge(spaces.count) else {
            parseDiffUnavailable = true
            return ([], [], axis)
          }
          if axis.isVertical {
            let rtl = axis.isRightToLeftColumns
            var orderedIndices = Array(grouped.indices)
            orderedIndices.sort { a, b in
              let ba = grouped[a].box
              let bb = grouped[b].box
              if rtl {
                if ba.right != bb.right { return ba.right > bb.right }
              } else {
                if ba.left != bb.left { return ba.left < bb.left }
              }
              return a < b
            }
            var prefixBound: [Double] = []
            prefixBound.reserveCapacity(orderedIndices.count)
            var running = rtl ? Double.infinity : -Double.infinity
            for idx in orderedIndices {
              let b = grouped[idx].box
              running = rtl ? min(running, b.left) : max(running, b.right)
              prefixBound.append(rtl ? -running : running)
            }
            for sp in spaces {
              let key = rtl ? -sp.x : sp.x
              var pos = ArtifactComparison.firstCandidateRow(prefixMaxEnds: prefixBound, position: key)
              while pos < orderedIndices.count {
                guard budget.charge(1) else {
                  parseDiffUnavailable = true
                  return ([], [], axis)
                }
                let rowIndex = orderedIndices[pos]
                let b = grouped[rowIndex].box
                if (rtl && b.right < sp.x) || (!rtl && b.left > sp.x) { break }
                if sp.midY >= b.top && sp.midY <= b.bottom && sp.x >= b.left && sp.x <= b.right {
                  grouped[rowIndex].pieces.append(Piece(inlinePos: sp.midY, text: sp.token, style: sp.style))
                  break
                }
                pos += 1
              }
            }
          } else {
            var prefixMaxBottom: [Double] = []
            prefixMaxBottom.reserveCapacity(grouped.count)
            var runningBottom = -Double.infinity
            for entry in grouped {
              runningBottom = max(runningBottom, entry.box.bottom)
              prefixMaxBottom.append(runningBottom)
            }
            for sp in spaces {
              var i = ArtifactComparison.firstCandidateRow(prefixMaxEnds: prefixMaxBottom, position: sp.midY)
              while i < grouped.count {
                guard budget.charge(1) else {
                  parseDiffUnavailable = true
                  return ([], [], axis)
                }
                let b = grouped[i].box
                if b.top > sp.midY { break }
                if sp.midY >= b.top && sp.midY <= b.bottom && sp.x >= b.left && sp.x <= b.right {
                  grouped[i].pieces.append(Piece(inlinePos: sp.x, text: sp.token, style: sp.style))
                  break
                }
                i += 1
              }
            }
          }
        }
        func trimRowEdges(_ runs: [(text: String, style: String)]) -> [(text: String, style: String)] {
          var out = runs
          while !out.isEmpty {
            let bytes = Array(out[0].text.utf8)
            var start = 0
            while start < bytes.count && bytes[start] == 0x20 { start += 1 }
            if start == bytes.count {
              out.removeFirst()
            } else {
              if start > 0 { out[0].text = String(decoding: bytes[start...], as: UTF8.self) }
              break
            }
          }
          while !out.isEmpty {
            let lastIdx = out.count - 1
            let bytes = Array(out[lastIdx].text.utf8)
            var end = bytes.count
            while end > 0 && bytes[end - 1] == 0x20 { end -= 1 }
            if end == 0 {
              out.removeLast()
            } else {
              if end < bytes.count { out[lastIdx].text = String(decoding: bytes[..<end], as: UTF8.self) }
              break
            }
          }
          return out
        }
        var rows: [StructureRow] = []
        var sigs: [String] = []
        for entry in grouped {
          rows.append(entry.box)
          // Coalesce adjacent pieces with identical computed style so splitting
          // one identically styled word across DOM runs never causes false positives.
          let ordered = entry.pieces.sorted { $0.inlinePos < $1.inlinePos }
          var runs: [(text: String, style: String)] = []
          for p in ordered {
            if let last = runs.last, stringEquals(last.style, p.style) {
              var combined = stringJoin([last.text, p.text], separator: "")
              if stringEndsWith(last.text, " ") && stringStartsWith(p.text, " ") {
                combined = stringJoin([last.text, stringRemovePrefix(p.text, " ")], separator: "")
              }
              runs[runs.count - 1].text = combined
            } else {
              runs.append((p.text, p.style))
            }
          }
          let trimmed = trimRowEdges(runs)
          var parts: [String] = []
          for r in trimmed {
            parts.append(stringJoin([r.text, "\u{1F}", r.style], separator: ""))
          }
          sigs.append(stringJoin(parts, separator: "\u{1E}"))
        }
        return (rows, sigs, axis)
      }

      struct VisualBox {
        let kind: String
        let box: StructureRow
        let sig: String
      }
      func extractVisualBoxes(in rootLayer: DOM.Element, box: DOM.Rect, scale: Double) -> [VisualBox] {
        var out: [VisualBox] = []
        for fig in rootLayer.querySelectorAll(".tei-figure") {
          guard budget.charge(1) else {
            parseDiffUnavailable = true
            return out
          }
          let picture = fig.querySelector(".tei-figure-drawing > svg, .tei-figure-image") ?? fig
          guard let drawn = inkBox(of: picture), drawn[2] > drawn[0], drawn[3] > drawn[1] else { continue }
          let r = StructureRow(
            left: (drawn[0] - box.x) / scale, top: (drawn[1] - box.y) / scale,
            right: (drawn[2] - box.x) / scale, bottom: (drawn[3] - box.y) / scale)
          var refs: [String] = []
          for useEl in picture.querySelectorAll("use") {
            let href = useEl.getAttribute("href") ?? useEl.getAttribute("xlink:href") ?? ""
            if !stringIsEmpty(href) { refs.append(href) }
          }
          // Include computed `color` and resolved SVG `currentColor` fills/strokes.
          let picStyle = window.getComputedStyle(picture)
          let picColor = picStyle.getPropertyValue("color")
          var paintParts: [String] = [picColor, picStyle.getPropertyValue("opacity")]
          for shape in picture.querySelectorAll("path, rect, circle, ellipse, line, polyline, polygon, text, use") {
            guard budget.charge(1) else {
              parseDiffUnavailable = true
              return out
            }
            let cs = window.getComputedStyle(shape)
            let ownColor = cs.getPropertyValue("color")
            let fill = ArtifactRuleComparison.resolvePaint(cs.getPropertyValue("fill"), currentColor: ownColor)
            let stroke = ArtifactRuleComparison.resolvePaint(cs.getPropertyValue("stroke"), currentColor: ownColor)
            paintParts.append(
              stringJoin(
                [fill, stroke, cs.getPropertyValue("stroke-width"), cs.getPropertyValue("opacity")],
                separator: ","))
          }
          let sig = stringJoin(
            [
              picture.getAttribute("src") ?? "",
              picture.getAttribute("viewBox") ?? "",
              fig.getAttribute(data("zone")) ?? "",
              stringJoin(refs, separator: ","),
              intToString(picture.querySelectorAll("*").count),
              stringJoin(paintParts, separator: ";"),
            ], separator: "|")
          out.append(VisualBox(kind: "figure", box: r, sig: sig))
        }
        // Drop initials use a zero-height wrapper (`.tei-drop-initial { block-size: 0 }`);
        // measure their real glyph ink box via `inkLines` on descendant text nodes.
        for drop in rootLayer.querySelectorAll(".tei-drop-initial") {
          guard budget.charge(1) else {
            parseDiffUnavailable = true
            return out
          }
          var ink = InkExtent()
          let walker = document.createTreeWalker(drop, DOM.NodeFilter.SHOW_TEXT)
          var letterEl: DOM.Element = drop
          while let next = walker.nextNode() {
            guard let node = next as? DOM.Text, let parent = node.parentElement else { continue }
            letterEl = parent
            for line in inkLines(of: node, in: parent, context: context, range: range) {
              ink.take(left: line.left, top: line.top, right: line.right, bottom: line.bottom)
            }
          }
          let measured: [Double]?
          if let b = ink.box {
            measured = b
          } else if let rect = drop.getBoundingClientRect(), rect.width > 0, rect.height > 0 {
            measured = [rect.left, rect.top, rect.right, rect.bottom]
          } else {
            measured = nil
          }
          guard let m = measured, m[2] > m[0], m[3] > m[1] else { continue }
          let r = StructureRow(
            left: (m[0] - box.x) / scale, top: (m[1] - box.y) / scale,
            right: (m[2] - box.x) / scale, bottom: (m[3] - box.y) / scale)
          let sig = stringJoin([drop.textContent, styleFingerprint(of: letterEl)], separator: "|")
          out.append(VisualBox(kind: "initial", box: r, sig: sig))
        }
        for rule in rootLayer.querySelectorAll(".tei-rule") {
          guard budget.charge(1) else {
            parseDiffUnavailable = true
            return out
          }
          guard let rect = rule.getBoundingClientRect(), rect.width > 0 || rect.height > 0 else { continue }
          let r = StructureRow(
            left: (rect.left - box.x) / scale, top: (rect.top - box.y) / scale,
            right: (rect.right - box.x) / scale, bottom: (rect.bottom - box.y) / scale)
          let s = window.getComputedStyle(rule)
          let ruleColor = ArtifactRuleComparison.resolvePaint(
            s.getPropertyValue(ArtifactRuleComparison.colorProperty),
            currentColor: s.getPropertyValue("color"))
          let sig = ArtifactRuleComparison.fingerprint(
            style: s.getPropertyValue(ArtifactRuleComparison.styleProperty),
            width: s.getPropertyValue(ArtifactRuleComparison.widthProperty),
            color: ruleColor)
          out.append(VisualBox(kind: "rule", box: r, sig: sig))
        }
        return out
      }

      let bodyEl = layer.querySelector(".tei-text-block") ?? layer
      let em = pixels(window.getComputedStyle(bodyEl).getPropertyValue("font-size"))
      let leadingRem = parseDouble(page.getAttribute(data("body-leading")) ?? "") ?? 1.25
      let leading = max(10.0, leadingRem * (em > 0 ? em : 16.0))
      func geoClose(_ a: StructureRow, _ b: StructureRow) -> Bool {
        ArtifactComparison.isGeometryClose(a, b)
      }

      var drawnBoxes: [(row: StructureRow, side: String, kind: String, state: String, index: Int)] = []
      var rowIdx = 0

      func compareGroup(propRoot: DOM.Element?, prevRoot: DOM.Element?, excludeColumns: Bool = false) {
        guard !parseDiffUnavailable else { return }
        let prop: (rows: [StructureRow], sigs: [String], axis: InkExtent.WritingAxis) = propRoot.map {
          extractGroup(in: $0, box: propBox, scale: propScale, excludeColumns: excludeColumns)
        } ?? ([], [], .horizontalLTR)
        guard !parseDiffUnavailable else { return }
        let prevRaw: (rows: [StructureRow], sigs: [String], axis: InkExtent.WritingAxis) = {
          guard let prevRoot, let pb = prevBoxOpt else { return ([], [], prop.axis) }
          return extractGroup(in: prevRoot, box: pb, scale: prevScale, excludeColumns: excludeColumns)
        }()
        guard !parseDiffUnavailable else { return }
        let prevMapped = prevRaw.rows.map { mapPrev($0, vertical: prevRaw.axis.isVertical) }
        let pairAxis = propRoot != nil ? prop.axis : prevRaw.axis
        guard let cellCost = StructurePairing.requiredCells(
          editionCount: prop.rows.count, scanCount: prevMapped.count),
          budget.charge(cellCost),
          let matches = ArtifactComparison.pairRows(
            edition: prop.rows, scan: prevMapped, leading: leading, axis: pairAxis)
        else {
          parseDiffUnavailable = true
          return
        }
        for match in matches {
          switch match {
          case .pair(let e, let s, _):
            let same = geoClose(prop.rows[e], prevMapped[s]) && stringEquals(prop.sigs[e], prevRaw.sigs[s])
            let state = same ? "within" : "off"
            drawnBoxes.append((prop.rows[e], "edition", "line", state, rowIdx))
            drawnBoxes.append((prevMapped[s], "scan", "line", state, rowIdx))
            rowIdx += 1
          case .extra(let e):
            drawnBoxes.append((prop.rows[e], "edition", "line", "extra", rowIdx))
            rowIdx += 1
          case .missing(let s):
            drawnBoxes.append((prevMapped[s], "scan", "line", "missing", rowIdx))
            rowIdx += 1
          }
        }
      }

      // Main text block partitioned by scoped `.tei-column` identity
      // `(spreadPageIndex, columnGroup, localColumnOrdinal)` so equal-baseline
      // lines across column gutters never merge and subsequent column groups or
      // facing spread pages never collide or get omitted.
      let propMainRoot = propHas ? (layer.querySelector(".tei-text-block") ?? layer) : nil
      let prevMainRoot = prevHas ? (compareLayer.map { $0.querySelector(".tei-text-block") ?? $0 }) : nil
      let propCols = Self.describeColumns(in: propMainRoot)
      let prevCols = Self.describeColumns(in: prevMainRoot)
      if propCols.elements.isEmpty && prevCols.elements.isEmpty {
        compareGroup(propRoot: propMainRoot, prevRoot: prevMainRoot)
      } else {
        compareGroup(propRoot: propMainRoot, prevRoot: prevMainRoot, excludeColumns: true)
        let pairs = ArtifactComparison.pairColumns(
          proposed: propCols.descriptors,
          previous: prevCols.descriptors)
        for pair in pairs {
          compareGroup(
            propRoot: pair.proposedIndex.map { propCols.elements[$0] },
            prevRoot: pair.previousIndex.map { prevCols.elements[$0] })
        }
      }

      // Margin areas paired by `data-place`.
      var places: [String] = []
      var seenPlaces = MarkupRegion.ByteSet()
      for margin in layer.querySelectorAll(".tei-margin[data-place]") {
        let p = margin.getAttribute(data("place")) ?? ""
        if !stringIsEmpty(p), seenPlaces.insert(Array(p.utf8)) { places.append(p) }
      }
      if let compareLayer, prevHas {
        for margin in compareLayer.querySelectorAll(".tei-margin[data-place]") {
          let p = margin.getAttribute(data("place")) ?? ""
          if !stringIsEmpty(p), seenPlaces.insert(Array(p.utf8)) { places.append(p) }
        }
      }
      for place in places {
        let sel = stringJoin([".tei-margin[data-place='", place, "']"], separator: "")
        compareGroup(
          propRoot: propHas ? layer.querySelector(sel) : nil,
          prevRoot: prevHas ? compareLayer?.querySelector(sel) : nil)
      }

      if parseDiffUnavailable {
        setComparisonUnavailable(true, compare: false)
        if let stale = layer.querySelector(":scope > .artifact-structure") {
          stale.remove()
          stale.forgetIfDetached()
        }
        return
      }
      setComparisonUnavailable(false, compare: false)

      // Visual boxes: figures, drop initials, rules matched within their own kind
      // via Y-sorted spatial window search charged to `budget`.
      let propVis = propHas ? extractVisualBoxes(in: layer, box: propBox, scale: propScale) : []
      let prevVis: [VisualBox] = {
        guard !parseDiffUnavailable, let compareLayer, prevHas, let pb = prevBoxOpt else { return [] }
        return extractVisualBoxes(in: compareLayer, box: pb, scale: prevScale).map {
          VisualBox(kind: $0.kind, box: mapPrev($0.box), sig: $0.sig)
        }
      }()
      if parseDiffUnavailable {
        setComparisonUnavailable(true, compare: false)
        if let stale = layer.querySelector(":scope > .artifact-structure") {
          stale.remove()
          stale.forgetIfDetached()
        }
        return
      }
      var prevMatched = [Bool](repeating: false, count: prevVis.count)
      var kindArrays: [[(index: Int, cy: Double)]] = []
      var kindSlots = MarkupRegion.ByteMap<Int>()
      for j in prevVis.indices {
        let kb = Array(prevVis[j].kind.utf8)
        let cy = (prevVis[j].box.top + prevVis[j].box.bottom) / 2
        if let slot = kindSlots.value(for: kb) {
          kindArrays[slot].append((j, cy))
        } else {
          let slot = kindArrays.count
          kindSlots.insertIfAbsent(kb, value: slot)
          kindArrays.append([(j, cy)])
        }
      }
      var kindSortedCY: [[Double]] = []
      kindSortedCY.reserveCapacity(kindArrays.count)
      for s in kindArrays.indices {
        kindArrays[s].sort { a, b in a.cy != b.cy ? a.cy < b.cy : a.index < b.index }
        kindSortedCY.append(kindArrays[s].map { $0.cy })
      }
      let maxPairDist = max(4.0 * leading, 80.0)
      var figIdx = 0
      for pv in propVis {
        let cx = (pv.box.left + pv.box.right) / 2
        let cy = (pv.box.top + pv.box.bottom) / 2
        var bestIdx = -1
        var bestDist = maxPairDist
        if let slot = kindSlots.value(for: Array(pv.kind.utf8)) {
          let bucket = kindArrays[slot]
          let cys = kindSortedCY[slot]
          let lo = ArtifactComparison.lowerBound(cys, target: cy - maxPairDist)
          var k = lo
          while k < bucket.count {
            guard budget.charge(1) else {
              setComparisonUnavailable(true, compare: false)
              if let stale = layer.querySelector(":scope > .artifact-structure") {
                stale.remove()
                stale.forgetIfDetached()
              }
              return
            }
            let entry = bucket[k]
            if entry.cy > cy + maxPairDist { break }
            let j = entry.index
            if !prevMatched[j] {
              let ocx = (prevVis[j].box.left + prevVis[j].box.right) / 2
              let ocy = entry.cy
              let d = ((cx - ocx) * (cx - ocx) + (cy - ocy) * (cy - ocy)).squareRoot()
              if d < bestDist {
                bestDist = d
                bestIdx = j
              }
            }
            k += 1
          }
        }
        if bestIdx >= 0 {
          prevMatched[bestIdx] = true
          let same = geoClose(pv.box, prevVis[bestIdx].box) && stringEquals(pv.sig, prevVis[bestIdx].sig)
          let state = same ? "within" : "off"
          drawnBoxes.append((pv.box, "edition", pv.kind, state, figIdx))
          drawnBoxes.append((prevVis[bestIdx].box, "scan", pv.kind, state, figIdx))
        } else {
          drawnBoxes.append((pv.box, "edition", pv.kind, "extra", figIdx))
        }
        figIdx += 1
      }
      for j in prevVis.indices where !prevMatched[j] {
        drawnBoxes.append((prevVis[j].box, "scan", prevVis[j].kind, "missing", figIdx))
        figIdx += 1
      }

      if let stale = layer.querySelector(":scope > .artifact-structure") {
        stale.remove()
        stale.forgetIfDetached()
      }
      guard !drawnBoxes.isEmpty else { return }
      func number(_ value: Double) -> String { doubleToString((value * 100).rounded() / 100) }
      func rectMarkup(_ item: (row: StructureRow, side: String, kind: String, state: String, index: Int)) -> String {
        let w = max(1.0, item.row.right - item.row.left)
        let h = max(1.0, item.row.bottom - item.row.top)
        return stringJoin(
          [
            "<rect data-side=\"", item.side, "\" data-kind=\"", item.kind, "\" data-row=\"", intToString(item.index),
            "\" data-state=\"", item.state, "\" x=\"", number(item.row.left), "\" y=\"", number(item.row.top),
            "\" width=\"", number(w), "\" height=\"", number(h), "\"/>",
          ], separator: "")
      }
      var parts: [String] = []
      // Quiet unchanged boxes first, orange/green/red changes painted over them.
      for quiet in [true, false] {
        for item in drawnBoxes where stringEquals(item.state, "within") == quiet {
          parts.append(rectMarkup(item))
        }
      }
      let scene = document.createElement(.div)
      scene.setAttribute("class", "artifact-structure")
      scene.setAttribute(data("key"), key)
      scene.setAttribute("aria-hidden", "true")
      scene.innerHTML = stringJoin(
        ["<svg xmlns=\"http://www.w3.org/2000/svg\">", stringJoin(parts, separator: ""), "</svg>"], separator: "")
      layer.appendChild(scene)
    }

    private func figurePairs(_ layer: DOM.Element, page: DOM.Element, compare: Bool = false) -> [(
      edition: StructureRow, scan: [Double], state: String
    )] {
      guard !rawVisible, !reflowOn, let scale = drawnScale(of: layer), let size = shownFrameSize,
        let map = scanToLayer(layer, drawnAt: scale, compare: compare), let box = layer.getBoundingClientRect()
      else { return [] }
      let textBlockElement = layer.querySelector(".tei-text-block")
      let em = pixels(window.getComputedStyle(textBlockElement ?? layer).getPropertyValue("font-size"))
      let leading = (parseDouble(page.getAttribute(data("body-leading")) ?? "") ?? 1) * em
      var out: [(edition: StructureRow, scan: [Double], state: String)] = []
      for figure in layer.querySelectorAll(".tei-figure[data-zone]") {
        let corners = stringSplit(figure.getAttribute(data("zone")) ?? "", separator: " ").compactMap { parseDouble($0) }
        let picture = figure.querySelector(".tei-figure-drawing > svg, .tei-figure-image") ?? figure
        guard corners.count == 4, let drawn = inkBox(of: picture), drawn[2] > drawn[0], drawn[3] > drawn[1] else { continue }
        var points: [Double] = []
        for (x, y) in [(corners[0], corners[1]), (corners[2], corners[1]), (corners[2], corners[3]), (corners[0], corners[3])] {
          let point = map.apply(x: x / Self.zoneExtent * size.width, y: y / Self.zoneExtent * size.height)
          points.append(point.x)
          points.append(point.y)
        }
        let middleX = (points[0] + points[2] + points[4] + points[6]) / 4
        let middleY = (points[1] + points[3] + points[5] + points[7]) / 4
        func side(_ ax: Double, _ ay: Double, _ bx: Double, _ by: Double) -> Double {
          ((bx - ax) * (bx - ax) + (by - ay) * (by - ay)).squareRoot()
        }
        let wide = (side(points[0], points[1], points[2], points[3]) + side(points[6], points[7], points[4], points[5])) / 4
        let tall = (side(points[0], points[1], points[6], points[7]) + side(points[2], points[3], points[4], points[5])) / 4
        let scan = StructureRow(
          left: middleX - wide, top: middleY - tall, right: middleX + wide, bottom: middleY + tall)
        let upright = [scan.left, scan.top, scan.right, scan.top, scan.right, scan.bottom, scan.left, scan.bottom]
        let edition = StructureRow(
          left: (drawn[0] - box.x) / scale, top: (drawn[1] - box.y) / scale, right: (drawn[2] - box.x) / scale,
          bottom: (drawn[3] - box.y) / scale)
        out.append(
          (edition, upright, StructurePairing.figureWithin(edition, scan, em: em, leading: leading) ? "within" : "off"))
      }
      return out
    }

    /// Where a figure's picture draws its ink, in the window's pixels (left,
    /// top, right, bottom): an inlined or referenced drawing's content box
    /// (`getBBox`, in its viewBox's units) as its viewBox is fitted into its
    /// box—stretched both ways where `preserveAspectRatio` is `none`, else
    /// the default `xMidYMid meet` (one scale, centered)—so a drawing whose
    /// viewBox holds more than its ink is judged where its ink lands
    /// (gnorium-python `layout_preview._figure_ink`); an image's or a crop's
    /// own box. Nil where it is not drawn.
    private func inkBox(of picture: DOM.Element) -> [Double]? {
      guard let rect = picture.getBoundingClientRect(), rect.width > 0, rect.height > 0 else { return nil }
      let whole = [rect.left, rect.top, rect.right, rect.bottom]
      // An image's or a crop's box (no SVG graphic: no content box).
      guard let content = picture.getBBox(), content.width > 0, content.height > 0 else { return whole }
      let view = stringSplit(picture.getAttribute("viewBox") ?? "", separator: " ").compactMap { parseDouble($0) }
      guard view.count == 4, view[2] > 0, view[3] > 0 else { return whole }
      if stringEquals(picture.getAttribute("preserveAspectRatio") ?? "", "none") {
        let scaleX = rect.width / view[2]
        let scaleY = rect.height / view[3]
        let left = rect.left + (content.x - view[0]) * scaleX
        let top = rect.top + (content.y - view[1]) * scaleY
        return [left, top, left + content.width * scaleX, top + content.height * scaleY]
      }
      let fit = min(rect.width / view[2], rect.height / view[3])
      let left = rect.left + (rect.width - view[2] * fit) / 2 + (content.x - view[0]) * fit
      let top = rect.top + (rect.height - view[3] * fit) / 2 + (content.y - view[1]) * fit
      return [left, top, left + content.width * fit, top + content.height * fit]
    }

    // MARK: - Word correspondence

    /// The shown page's words and their zones on the scan, as the tools
    /// linked them (user, 2026-10-15): each `<w>`'s `@facs` names its word
    /// zones (`data-word-zones`), whose normalized polygons, physical block,
    /// line, and baseline come from `data-word-geometry`. Read once a page and
    /// layer (`key`); never worked out again in the reader.
    private struct WordLinks {
      let key: String
      let isVertical: Bool
      /// Each linked word: its `"line:word"` place, its parts in the shown layer
      /// (a word broken over lines has one a line), its grouped scan fragments
      /// (retaining physical block, line, baseline, union box, and exact
      /// constituent polygons), and its visual highlight boxes (`fragments.map(\.box)`).
      let words: [(place: String, parts: [DOM.Element], fragments: [OverlayRegistration.WordFragment], boxes: [[Double]])]
      /// Flattened polygon hit candidates shared across click, hover, overlay
      /// hover, and compare-overlay hover.
      let wordCandidates: [OverlayRegistration.WordHitCandidate]
      /// Each encoded zone on the image (copy evidence, notes, figures): its
      /// index in `TEIRenderer.elements(of:)`, any spans it renders in the
      /// parse layer (`[data-gloss-element]`), and its independent per-fragment
      /// polygons and bounding boxes (never unioned across disjoint zones).
      let elements: [(index: Int, parts: [DOM.Element], parsed: OverlayRegistration.ParsedElementZone)]
      let parsedElements: [OverlayRegistration.ParsedElementZone]
      let drawings: [Int: DOM.Element]
      let drawingGeometries: [Int: SVGDrawingHitTest.Drawing]
    }

    private var wordLinks: WordLinks?
    private var compareWordLinks: WordLinks?

    /// The shown page's word links (`WordLinks`); nil where Raw is shown or
    /// no page is. Keyed by `(service, layer, page-snapshot, pane-gen)`.
    private func currentWordLinks(compare: Bool = false) -> WordLinks? {
      guard !rawVisible,
        let layer = compare ? shownCompareLayer() : shownLayer(),
        let page = layer.closest(".tei-page"),
        !stringEquals(page.dataset["zones-lazy"] ?? "false", "true")
      else { return nil }
      let key = pageCacheKey(page: page, layer: layer)
      let cached = compare ? compareWordLinks : wordLinks
      if let cached, stringEquals(cached.key, key) { return cached }
      let isVertical = writingAxis(of: layer).isVertical
      // The authoritative word geometry collection (`data-word-geometry`,
      // covering both measured polygon word zones and normalized rectangular
      // `@facs` word zones with physical block/line identity), indexed once in
      // an O(1) UTF-8 hash table.
      let zones = OverlayRegistration.wordGeometry(page.getAttribute(data("word-geometry")) ?? "")
      var zoneIndex = OverlayRegistration.StringIndexTable(capacity: zones.count)
      for i in zones.indices { zoneIndex.insert(zones[i].id, value: i) }
      // Each word's fragments, by its place ("line:word").
      var named: [(place: String, fragments: [OverlayRegistration.WordFragment])] = []
      var namedIndex = OverlayRegistration.StringIndexTable(capacity: zones.count)
      for entry in stringSplit(page.getAttribute(data("word-zones")) ?? "", separator: ";") {
        let parts = stringSplit(entry, separator: " ")
        guard parts.count > 1 else { continue }
        let fragments = OverlayRegistration.wordFragments(Array(parts[1...]), in: zones, index: zoneIndex, vertical: isVertical)
        if !fragments.isEmpty {
          namedIndex.insert(parts[0], value: named.count)
          named.append((parts[0], fragments))
        }
      }
      // Its parts in the layer, in reading order.
      var words: [(place: String, parts: [DOM.Element], fragments: [OverlayRegistration.WordFragment], boxes: [[Double]])] = []
      var placesIndex = OverlayRegistration.StringIndexTable(capacity: named.count)
      for element in layer.querySelectorAll(".tei-word") {
        let place = stringJoin([element.getAttribute(data("line")) ?? "", element.getAttribute(data("word")) ?? ""], separator: ":")
        if let index = placesIndex.value(for: place) {
          words[index].parts.append(element)
        } else if let namedAt = namedIndex.value(for: place) {
          placesIndex.insert(place, value: words.count)
          let fragments = named[namedAt].fragments
          words.append((place, [element], fragments, fragments.map { $0.box }))
        }
      }
      var wordCandidates: [OverlayRegistration.WordHitCandidate] = []
      for (wordIdx, word) in words.enumerated() {
        for fragment in word.fragments {
          for poly in fragment.polygons {
            wordCandidates.append(
              OverlayRegistration.WordHitCandidate(
                wordIndex: wordIdx,
                fragmentIndex: fragment.fragmentIndex,
                zoneIndex: poly.zoneIndex,
                polygon: poly.polygon,
                box: poly.box,
                lineIndex: fragment.line,
                baseline: fragment.baseline))
          }
        }
      }
      let parsedElements = OverlayRegistration.parseElementZones(page.getAttribute(data("element-zones")) ?? "")
      var elements: [(index: Int, parts: [DOM.Element], parsed: OverlayRegistration.ParsedElementZone)] = []
      var drawings: [Int: DOM.Element] = [:]
      var drawingGeometries: [Int: SVGDrawingHitTest.Drawing] = [:]
      for parsed in parsedElements {
        let parts = layer.querySelectorAll(
          stringJoin(["[data-gloss-element='", intToString(parsed.elementIndex), "']"], separator: ""))
        for part in parts {
          if let drawing = part.querySelector(".tei-figure-drawing > svg") {
            drawings[parsed.elementIndex] = drawing
            if let compiled = SVGDrawingHitTest.compile(svgElement: drawing) {
              drawingGeometries[parsed.elementIndex] = compiled
              for url in compiled.externalURLs {
                SVGDrawingHitTest.ExternalDrawings.prefetch(url)
              }
            }
            break
          }
        }
        elements.append((parsed.elementIndex, parts, parsed))
      }
      let made = WordLinks(
        key: key, isVertical: isVertical, words: words, wordCandidates: wordCandidates,
        elements: elements, parsedElements: parsedElements, drawings: drawings,
        drawingGeometries: drawingGeometries)
      if compare { compareWordLinks = made } else { wordLinks = made }
      return made
    }

    /// The edition's words marked as the scan's under the pointer.
    private var correspondingWords: [DOM.Element] = []
    private var compareCorrespondingWords: [DOM.Element] = []
    /// Suppresses hover highlights while the reader drags a text selection in Parse.
    private var parseSelecting = false
    private var compareSelecting = false
    private var parseUpListener: Int32 = -1
    private var parseBlurListener: Int32 = -1

    /// Whether the word correspondence applies: the scan shown beside the
    /// rendered page, the overlay off.
    private var corresponds: Bool {
      frameShown && !overlayOn && !overlayLeaving && !codeShown && shownFrame != nil && !selectsSentences
    }

    /// Whether Frame+Parse overlay word hover applies on the main pane
    /// (both full-width Frame+Parse overlay and the right pane of
    /// `Before (Frame+Parse) | After (Frame+Parse)`).
    private var frameOverlayHoverActive: Bool {
      overlayOn && !overlayLeaving && !overlayFlipActive && !codeShown && !headerVisible && !reflowOn
        && framesShown && pageHasParse && shownFrame != nil && !selectsSentences
    }

    /// Whether Frame+Parse overlay word hover applies on the left pane of
    /// `Before (Frame+Parse) | After (Frame+Parse)`.
    private var compareFrameOverlayHoverActive: Bool {
      frameDiffOverlayActive && !overlayLeaving && !overlayFlipActive && compareHasParse
        && shownCompareFrame != nil && !selectsSentences
    }

    /// Whether a form's Source box selects a sentence in this reader (user,
    /// 2026-11-01; `data-selects-sentences` on an ancestor, gnorium-web
    /// `QuoteSentenceSelection`): its words and the scan's band nothing
    /// blue, and open no gloss; the sentence selected is the quote shown.
    private var selectsSentences: Bool {
      if case .some = root.closest("[data-selects-sentences='true']") { return true }
      return false
    }

    private func clearCorrespondence() {
      mark([])
      shownFrame?.showWord([], scrollIntoView: false)
      shownFrame?.clearElement()
      shownFrame?.setClickable(false)
      markCompare([])
      shownCompareFrame?.showWord([], scrollIntoView: false)
      shownCompareFrame?.clearElement()
    }

    /// Hovering or tapping a word of the edition bands its zones on the
    /// scan in the image pane, and a word of the scan marks the edition's
    /// (user, 2026-10-14): each word's zones as the tools linked them
    /// (`WordLinks`), never a reading. A word broken over lines is one: either
    /// part bands both its zones, and either zone marks both its parts.
    private func setupCorrespondence() {
      guard let pane = parsePane else { return }
      _ = pane.addEventListener(.mousedown) { [self] _ in
        self.parseSelecting = true
        self.pointParse(at: nil)
      }
      if parseUpListener >= 0 { window.removeEventListener(.mouseup, parseUpListener) }
      parseUpListener = window.addEventListener(.mouseup) { [self] _ in
        self.parseSelecting = false
        self.compareSelecting = false
        if let selection = window.getSelection(), !selection.isCollapsed {
          self.pointParse(at: nil)
          self.pointCompareParse(at: nil)
        }
      }
      if parseBlurListener >= 0 { window.removeEventListener("blur", parseBlurListener) }
      parseBlurListener = window.addEventListener("blur") { [self] _ in
        self.parseSelecting = false
        self.compareSelecting = false
        self.pointParse(at: nil)
        self.pointCompareParse(at: nil)
      }
      _ = pane.addEventListener(.mouseover) { [self] event in
        if self.parseSelecting || self.panStart != nil {
          self.pointParse(at: nil)
          return
        }
        if self.frameOverlayHoverActive {
          self.pointOverlay(target: event.target, clientX: event.clientX, clientY: event.clientY)
          return
        }
        guard let target = event.target else { return }
        self.pointParse(at: target.closest(".tei-word, [data-gloss-element]"))
      }
      _ = pane.addEventListener(
        .mousemove,
        { [self] event in
          guard self.frameOverlayHoverActive else { return }
          if self.parseSelecting || self.panStart != nil {
            self.pointParse(at: nil)
            return
          }
          self.pointOverlay(target: event.target, clientX: event.clientX, clientY: event.clientY)
        }, capture: false, passive: true)
      _ = pane.addEventListener(.mouseleave) { [self] _ in self.pointParse(at: nil) }
      if let comparePane = compareParsePane {
        _ = comparePane.addEventListener(.mousedown) { [self] _ in
          self.compareSelecting = true
          self.pointCompareParse(at: nil)
        }
        _ = comparePane.addEventListener(.mouseover) { [self] event in
          guard self.compareFrameOverlayHoverActive else { return }
          if self.compareSelecting || self.comparePanStart != nil {
            self.pointCompareParse(at: nil)
            return
          }
          self.pointCompareOverlay(target: event.target, clientX: event.clientX, clientY: event.clientY)
        }
        _ = comparePane.addEventListener(
          .mousemove,
          { [self] event in
            guard self.compareFrameOverlayHoverActive else { return }
            if self.compareSelecting || self.comparePanStart != nil {
              self.pointCompareParse(at: nil)
              return
            }
            self.pointCompareOverlay(target: event.target, clientX: event.clientX, clientY: event.clientY)
          }, capture: false, passive: true)
        _ = comparePane.addEventListener(.mouseleave) { [self] _ in self.pointCompareParse(at: nil) }
      }
      guard let object else { return }
      _ = object.addEventListener(.mousemove) { [self] event in
        guard self.panStart == nil, !self.parseSelecting, self.comparePanStart == nil,
          !(self.shownFrame?.isDragging ?? false)
        else { return }
        self.pointFrame(x: event.clientX, y: event.clientY)
      }
      _ = object.addEventListener(.mousedown) { [self] event in
        self.scanPress = (event.clientX, event.clientY)
        self.pointFrame(x: event.clientX, y: event.clientY)
      }
      // A click on a word's band opens the word's gloss (user, 2026-10-18),
      // on the image side, as a click on an encoded zone on the image opens
      // its gloss there (user, 2026-10-30); a click on the word in the text
      // opens it in the text pane.
      _ = object.addEventListener(.click) { [self] event in self.openFrameWord(x: event.clientX, y: event.clientY) }
      _ = object.addEventListener(.mouseleave) { [self] _ in
        self.markParse([])
        self.shownFrame?.clearElement()
        self.shownFrame?.setClickable(false)
      }
    }

    /// Where the press on the scan began: a click that ends elsewhere was a
    /// pan, as the text pane's (`panMoved`).
    private var scanPress: (x: Double, y: Double)?

    /// Resolves the winning word hit at scan `point` (0–1000) via strict
    /// polygon membership (`OverlayRegistration.resolveWordHit`).
    private func wordHitAt(_ point: (x: Double, y: Double), in links: WordLinks) -> OverlayRegistration.WordHit? {
      OverlayRegistration.resolveWordHit(point: point, candidates: links.wordCandidates)
    }

    /// Returns the winning word plus any sibling word sharing the EXACT same
    /// physical word zone (`zoneIndex >= 0`, e.g., closed-space multi-word
    /// zones), never neighboring words whose AABBs merely overlap.
    private func hoveredWords(
      for hit: OverlayRegistration.WordHit, in links: WordLinks
    ) -> (parts: [DOM.Element], boxes: [[Double]], clips: [String?], scrollTarget: DOM.Element?) {
      guard hit.wordIndex >= 0, hit.wordIndex < links.words.count else { return ([], [], [], nil) }
      let primary = links.words[hit.wordIndex]
      let hitPart: DOM.Element? = primary.parts.isEmpty
        ? nil
        : primary.parts[min(max(0, hit.fragmentIndex), primary.parts.count - 1)]
      var matchedIndices: [Int] = [hit.wordIndex]
      if hit.zoneIndex >= 0 {
        for candidate in links.wordCandidates
        where candidate.zoneIndex == hit.zoneIndex && !matchedIndices.contains(candidate.wordIndex) {
          matchedIndices.append(candidate.wordIndex)
        }
      }
      var parts: [DOM.Element] = []
      var boxes: [[Double]] = []
      var clips: [String?] = []
      for idx in matchedIndices {
        parts.append(contentsOf: links.words[idx].parts)
        boxes.append(contentsOf: links.words[idx].boxes)
        clips.append(contentsOf: links.words[idx].fragments.map { $0.bandClip })
      }
      return (parts, boxes, clips, hitPart)
    }

    /// Resolves an encoded element hit at scan `point` (0–1000) by testing each
    /// fragment polygon independently (never unioning disjoint zones). For
    /// linked SVG drawings in side-by-side mode, tests painted fills and strokes
    /// in SVG-local coordinates so correspondence still works when the
    /// transcript pane is detached, offscreen, clipped, or covered.
    private func elementAt(
      _ point: (x: Double, y: Double), in links: WordLinks
    ) -> (index: Int, parts: [DOM.Element], parsed: OverlayRegistration.ParsedElementZone)? {
      let hit = OverlayRegistration.resolveElementHit(point: point, elements: links.parsedElements) { index, x, y in
        guard let drawing = links.drawings[index] else { return true }
        // Direct viewport hit testing on the visible overlay already resolves
        // painted SVG hits via `visiblePainted`; falling through here in overlay
        // mode means the pointer was over a transparent hole.
        guard !self.overlayOn else { return false }
        guard let geometry = links.drawingGeometries[index] else { return false }
        let rect = drawing.getBoundingClientRect()
        let viewportW = rect.map { $0.width > 0 ? $0.width : 0 } ?? 0
        let viewportH = rect.map { $0.height > 0 ? $0.height : 0 } ?? 0
        return geometry.containsPaintedPoint(
          normalizedX: x,
          normalizedY: y,
          viewportWidth: viewportW,
          viewportHeight: viewportH,
          resolveExternal: { url in SVGDrawingHitTest.ExternalDrawings.document(for: url) })
      }
      guard let hit else { return nil }
      return links.elements.first(where: { $0.index == hit.elementIndex })
    }

    /// The edition's word of the scan's word at a point of the window: the
    /// text pane brought to the hit fragment the least it takes, all parts of
    /// the logical word marked, and its gloss opened on the image side from
    /// the hit fragment, or an encoded element zone opened from
    /// an actual fragment polygon. A press that moved panned the image:
    /// nothing opens.
    private func openFrameWord(x: Double, y: Double) {
      guard let press = scanPress, press.x == x, press.y == y else { return }
      scanPress = nil
      guard corresponds, let canvas = shownFrame, let point = canvas.spacePoint(clientX: x, clientY: y),
        let links = currentWordLinks()
      else { return }
      if let hit = wordHitAt(point, in: links), hit.wordIndex < links.words.count {
        let word = links.words[hit.wordIndex]
        guard !word.parts.isEmpty else { return }
        let hitPart = word.parts[min(max(0, hit.fragmentIndex), word.parts.count - 1)]
        markParse(word.parts, scrollTarget: hitPart)
        hitPart.dispatchEvent(CustomEvent(type: "artifact-frame-word", detail: canvas.serviceID, bubbles: true))
        return
      }
      if let element = elementAt(point, in: links), let object {
        object.dispatchEvent(
          CustomEvent(
            type: "artifact-frame-element",
            detail: stringJoin([canvas.serviceID, intToString(element.index)], separator: " "), bubbles: true))
      }
    }

    /// The quote the reader is opened on, on the scan (user, 2026-10-31):
    /// the zones of the words its markup marks as the quote's
    /// (`.tei-highlight`, `TEIView`), and of those it marks as its lemma
    /// (`data-highlight="title"`), a band a line partitioned by physical block,
    /// tinted as the text pane tints them (`FrameView.showQuote`).
    private func showQuote() {
      guard let canvas = shownFrame else { return }
      var quote: [(block: Int, line: Int, box: [Double])] = []
      var runs: [(form: String, selected: Bool, boxes: [(block: Int, line: Int, box: [Double])])] = []
      var open = false
      var isVertical = false
      if let links = currentWordLinks() {
        isVertical = links.isVertical
        for word in links.words {
          let wordItems = word.fragments.map { (block: $0.block, line: $0.line, box: $0.box) }
          if word.parts.contains(where: { Self.isQuoted($0) }) { quote.append(contentsOf: wordItems) }
          guard let part = word.parts.first(where: { Self.isLemma($0) }) else {
            open = false
            continue
          }
          let form = part.closest("[data-quote-form]")?.getAttribute("data-quote-form") ?? ""
          let selected = stringEquals(
            part.closest("[data-quote-form]")?.getAttribute("data-quote-form-selected") ?? "", "true")
          if open, let last = runs.last, stringEquals(last.form, form) {
            runs[runs.count - 1].boxes.append(contentsOf: wordItems)
          } else {
            runs.append((form, selected, wordItems))
          }
          open = true
        }
      }
      var lemma: [[Double]] = []
      var selected: [[Double]] = []
      for run in runs {
        let bands = OverlayRegistration.lineBands(run.boxes, vertical: isVertical)
        lemma += bands
        if run.selected { selected += bands }
      }
      canvas.showQuote(OverlayRegistration.lineBands(quote, vertical: isVertical), lemma: lemma, selected: selected)
    }

    /// Find-in-page match groups pinned to their owning `.tei-page` bridge
    /// node ID and originating rendering layer so repeated-service canvases and
    /// translation switches never project stale highlights across layers.
    private var findHighlightState = ArtifactFindHighlightState()

    private func applyFindHighlights(_ detail: String) {
      findHighlightState.apply(
        detail: detail,
        activeLayerName: activeRenderingLayerName,
        activeLayerNodeID: activeRenderingLayerElement()?.id ?? -1)
      showFind()
    }

    /// Projects active Find-in-page match groups onto the scan frame using the
    /// active `.tei-page`'s linked word zones, partitioned by physical block
    /// and physical line.
    private func showFind() {
      guard let canvas = shownFrame else { return }
      guard !rawVisible, !headerVisible, !overlayOn,
        let activeLayer = shownLayer(),
        let activePageID = activeLayer.closest(".tei-page")?.id,
        findHighlightState.appliesTo(
          activePageNodeID: activePageID,
          activeLayerName: shownLayerName,
          activeLayerNodeID: activeLayer.id),
        let links = currentWordLinks()
      else {
        canvas.showFind([], current: [])
        return
      }
      let activePayload = findHighlightState.payload
      func boxes(for group: [String]) -> [[Double]] {
        var collected: [(block: Int, line: Int, box: [Double])] = []
        for place in group {
          if let linked = links.words.first(where: { stringEquals($0.place, place) }) {
            for fragment in linked.fragments {
              collected.append((block: fragment.block, line: fragment.line, box: fragment.box))
            }
          }
        }
        return OverlayRegistration.lineBands(collected, vertical: links.isVertical)
      }
      var allBoxes: [[Double]] = []
      for group in activePayload.allGroups {
        allBoxes.append(contentsOf: boxes(for: group))
      }
      let currentBoxes = activePayload.currentGroup.isEmpty ? [] : boxes(for: activePayload.currentGroup)
      canvas.showFind(allBoxes, current: currentBoxes)
    }

    /// Whether a word of the edition is in the quote: in (or itself) its
    /// mark (`.tei-highlight`).
    private static func isQuoted(_ word: DOM.Element) -> Bool {
      if case .some = word.closest(".tei-highlight") { return true }
      return false
    }

    /// Whether a word of the edition is the quote's lemma, the word quoted
    /// (`.tei-highlight[data-highlight="title"]`).
    private static func isLemma(_ word: DOM.Element) -> Bool {
      if case .some = word.closest(".tei-highlight[data-highlight='title']") { return true }
      return false
    }

    /// The scan's zones of an edition word or rendered element, banded, and
    /// its other parts marked; none clears them. Supports side-by-side mode,
    /// Parse-alone, Parse-over-Parse onion-skin (`parseDiffOverlayActive`),
    /// and Frame+Parse overlay (`pointOverlay`).
    private func pointParse(at item: DOM.Element?) {
      guard let item, panStart == nil, comparePanStart == nil, !(shownFrame?.isDragging ?? false),
        !parseSelecting, !selectsSentences, !rawVisible, !overlayLeaving,
        (!overlayOn || parseDiffOverlayActive || frameOverlayHoverActive)
      else {
        mark([])
        shownFrame?.showWord([], scrollIntoView: false)
        shownFrame?.clearElement()
        return
      }
      let hoverable = stringEquals(item.getAttribute("role") ?? "", "button")
        || item.hasAttribute(data("gloss-element"))
      if (corresponds || frameOverlayHoverActive), let canvas = shownFrame, let links = currentWordLinks() {
        let panIntoView = !overlayOn && !syncs
        if let linked = links.words.first(where: { $0.parts.contains { $0.id == item.id } }) {
          canvas.clearElement()
          mark(linked.parts)
          canvas.showWord(linked.boxes, scrollIntoView: panIntoView, clips: linked.fragments.map { $0.bandClip })
          return
        }
        if let element = links.elements.first(where: { $0.parts.contains { $0.id == item.id } }) {
          canvas.clearElement()
          mark(element.parts)
          canvas.showLinkedElement(element.parsed, drawing: links.drawings[element.index] != nil, scrollIntoView: panIntoView)
          return
        }
        canvas.showWord([], scrollIntoView: false)
        canvas.clearElement()
      }
      mark(hoverable ? [item] : [])
    }

    /// Overlay hover on the main Frame+Parse overlay (full-width or right pane
    /// of `frameDiffOverlayActive`): uses the shared polygon resolver.
    private func pointOverlay(target: DOM.Element?, clientX: Double, clientY: Double) {
      guard frameOverlayHoverActive, !parseSelecting, panStart == nil else {
        pointParse(at: nil)
        return
      }
      if let item = target?.closest(".tei-word, [data-gloss-element]") {
        pointParse(at: item)
        return
      }
      if let canvas = shownFrame, let point = canvas.spacePoint(clientX: clientX, clientY: clientY),
        let links = currentWordLinks()
      {
        if let hit = wordHitAt(point, in: links) {
          let hovered = hoveredWords(for: hit, in: links)
          canvas.clearElement()
          mark(hovered.parts)
          canvas.showWord(hovered.boxes, scrollIntoView: false, clips: hovered.clips)
          return
        }
        if let element = elementAt(point, in: links), !element.parts.isEmpty {
          canvas.clearElement()
          mark(element.parts)
          canvas.showLinkedElement(element.parsed, drawing: links.drawings[element.index] != nil, scrollIntoView: false)
          return
        }
      }
      mark([])
      shownFrame?.showWord([], scrollIntoView: false)
      shownFrame?.clearElement()
    }

    private func pointCompareParse(at item: DOM.Element?) {
      guard let item, compareFrameOverlayHoverActive, !compareSelecting, comparePanStart == nil else {
        markCompare([])
        shownCompareFrame?.showWord([], scrollIntoView: false)
        shownCompareFrame?.clearElement()
        return
      }
      if let canvas = shownCompareFrame, let links = currentWordLinks(compare: true) {
        if let linked = links.words.first(where: { $0.parts.contains { $0.id == item.id } }) {
          canvas.clearElement()
          markCompare(linked.parts)
          canvas.showWord(linked.boxes, scrollIntoView: false, clips: linked.fragments.map { $0.bandClip })
          return
        }
        if let element = links.elements.first(where: { $0.parts.contains { $0.id == item.id } }) {
          canvas.clearElement()
          markCompare(element.parts)
          canvas.showLinkedElement(element.parsed, drawing: links.drawings[element.index] != nil, scrollIntoView: false)
          return
        }
        canvas.showWord([], scrollIntoView: false)
        canvas.clearElement()
      }
      markCompare([])
    }

    private func pointCompareOverlay(target: DOM.Element?, clientX: Double, clientY: Double) {
      guard compareFrameOverlayHoverActive, !compareSelecting, comparePanStart == nil else {
        pointCompareParse(at: nil)
        return
      }
      if let item = target?.closest(".tei-word, [data-gloss-element]") {
        pointCompareParse(at: item)
        return
      }
      if let canvas = shownCompareFrame, let point = canvas.spacePoint(clientX: clientX, clientY: clientY),
        let links = currentWordLinks(compare: true)
      {
        if let hit = wordHitAt(point, in: links) {
          let hovered = hoveredWords(for: hit, in: links)
          canvas.clearElement()
          markCompare(hovered.parts)
          canvas.showWord(hovered.boxes, scrollIntoView: false, clips: hovered.clips)
          return
        }
        if let element = elementAt(point, in: links), !element.parts.isEmpty {
          canvas.clearElement()
          markCompare(element.parts)
          canvas.showLinkedElement(element.parsed, drawing: links.drawings[element.index] != nil, scrollIntoView: false)
          return
        }
      }
      markCompare([])
      shownCompareFrame?.showWord([], scrollIntoView: false)
      shownCompareFrame?.clearElement()
    }

    /// The edition's word of the scan's word under a point of the window
    /// resolved via strict polygon membership, or an encoded
    /// element zone outlined strictly on its constituent fragments.
    private func pointFrame(x: Double, y: Double) {
      guard panStart == nil, !parseSelecting, comparePanStart == nil, !(shownFrame?.isDragging ?? false) else {
        return
      }
      guard corresponds, let canvas = shownFrame, let point = canvas.spacePoint(clientX: x, clientY: y),
        let links = currentWordLinks()
      else {
        markParse([])
        shownFrame?.clearElement()
        shownFrame?.setClickable(false)
        return
      }
      if let hit = wordHitAt(point, in: links) {
        let hovered = hoveredWords(for: hit, in: links)
        canvas.clearElement()
        canvas.setClickable(true)
        markParse(hovered.parts, scrollTarget: hovered.scrollTarget, scrollIntoView: !syncs)
        canvas.showWord(hovered.boxes, scrollIntoView: false, clips: hovered.clips)
        return
      }
      if let element = elementAt(point, in: links) {
        if !element.parts.isEmpty {
          canvas.clearElement()
          canvas.setClickable(true)
          markParse(element.parts, scrollIntoView: !syncs)
          canvas.showLinkedElement(element.parsed, drawing: links.drawings[element.index] != nil, scrollIntoView: false)
        } else {
          markParse([])
          canvas.setClickable(true)
          canvas.showElementBoxes(element.parsed.boxes)
        }
      } else {
        markParse([])
        canvas.clearElement()
        canvas.setClickable(false)
      }
    }

    /// Edition words marked as corresponding; the others unmarked.
    private func mark(_ words: [DOM.Element]) {
      if words.isEmpty && correspondingWords.isEmpty { return }
      for previous in correspondingWords where !words.contains(where: { $0.id == previous.id }) {
        previous.removeAttribute(data("corresponding"))
      }
      for word in words {
        word.setAttribute(data("corresponding"), "true")
      }
      correspondingWords = words
    }

    private func markCompare(_ words: [DOM.Element]) {
      if words.isEmpty && compareCorrespondingWords.isEmpty { return }
      for previous in compareCorrespondingWords where !words.contains(where: { $0.id == previous.id }) {
        previous.removeAttribute(data("corresponding"))
      }
      for word in words {
        word.setAttribute(data("corresponding"), "true")
      }
      compareCorrespondingWords = words
    }

    /// Edition words marked as corresponding, scrolling the targeted fragment
    /// (`scrollTarget`, defaulting to the first part) into the pane's view the
    /// least it takes; none unmarks them (and the scan's bands).
    private func markParse(_ words: [DOM.Element], scrollTarget: DOM.Element? = nil, scrollIntoView: Bool = true) {
      mark(words)
      guard let word = scrollTarget ?? words.first else {
        shownFrame?.showWord([])
        return
      }
      guard scrollIntoView else { return }
      guard let pane = parsePane, let paneBox = pane.getBoundingClientRect(), let box = word.getBoundingClientRect()
      else { return }
      let top = box.top - paneBox.top - pane.clientTop
      let left = box.left - paneBox.left - pane.clientLeft
      let height = pane.clientHeight
      let width = pane.clientWidth
      var moved = false
      if box.height >= height {
        if top >= height {
          pane.scrollTop += top
          moved = true
        } else if top + box.height <= 0 {
          pane.scrollTop += top + box.height - height
          moved = true
        }
      } else if top < 0 {
        pane.scrollTop += top
        moved = true
      } else if top + box.height > height {
        pane.scrollTop += top + box.height - height
        moved = true
      }
      if box.width >= width {
        if left >= width {
          pane.scrollLeft += left
          moved = true
        } else if left + box.width <= 0 {
          pane.scrollLeft += left + box.width - width
          moved = true
        }
      } else if left < 0 {
        pane.scrollLeft += left
        moved = true
      } else if left + box.width > width {
        pane.scrollLeft += left + box.width - width
        moved = true
      }
      // The pane moved to show the scan's word: no move to match back.
      if moved { matchedScroll = (pane.scrollLeft, pane.scrollTop) }
    }

    // MARK: - Compare pane

    private var compareAvailable: Bool {
      if headerVisible {
        return root.querySelector(".artifact-compare-header .diff-view") != nil
      }
      if stringEquals(root.dataset["page-diff-available"] ?? "", "true") { return true }
      if stringEquals(root.dataset["page-diff-available"] ?? "", "false") { return false }
      return root.querySelector(".artifact-compare-parse .tei-page[data-active='true']") != nil
    }

    private var compareActive: Bool {
      compareToggle != nil && compareShown && compareAvailable
    }

    private var compareLayerName: String {
      translatable && translationVisible ? "translated-rendering" : "rendering"
    }

    private var compareSyncs: Bool {
      compareActive && !codeShown && !reflowOn && !typedParse && !overlayOn && !overlayLeaving && syncOn
    }

    private func setupCompareSwitch() {
      guard let toggle = root.querySelector(".artifact-compare-toggle") else { return }
      compareToggle = toggle
      compareAuto = stringEquals(root.dataset["compare-auto"] ?? "false", "true")
      compareShown = false
      reflectCompareShown()
      _ = toggle.addEventListener("toggle-button-update") { [self] (event: Event) in
        let next = stringEquals(event.detail, "true")
        self.compareAutoOpened = false
        self.frameBeforeAutoCompare = false
        if self.codeShown {
          self.userDismissedCompareInCode = !next
        }
        self.setCompareShown(next)
      }
      _ = root.addEventListener("artifact-compare-refresh") { [self] _ in
        let nowAvailable = self.compareAvailable
        if !self.lastCompareAvailable && nowAvailable {
          self.userDismissedCompareInCode = false
        }
        self.lastCompareAvailable = nowAvailable
        self.compareWordLinks = nil
        self.compareOverlayTarget = OverlayTarget()
        self.invalidateStructure()
        self.invalidateCompareStructure()
        self.reflectCompareShown()
        self.updateAutoCompare()
        if self.overlayOn && !self.overlayApplies {
          self.pressOverlay(false)
          self.setOverlay(false)
        } else if self.frameDiffOverlayActive {
          self.showCompareLayers()
          self.showCompareFrame(self.frameIndex)
          self.scheduleZoom()
        } else if self.compareActive && !self.codeShown {
          self.showCompareLayers()
        } else {
          self.hideCompareFrame()
          self.drawCompareStructure()
        }
      }
    }

    private var flipGeneration = 0

    private func captureElementRect(_ element: DOM.Element?) -> (x: Double, y: Double, width: Double, height: Double)? {
      guard !window.matchMedia("(prefers-reduced-motion: reduce)"),
        let element,
        let rect = element.getBoundingClientRect(),
        rect.width > 0, rect.height > 0
      else { return nil }
      return (rect.x, rect.y, rect.width, rect.height)
    }

    private func cancelHardFlip() {
      flipGeneration += 1
      if compareFlipTimer >= 0 {
        window.clearTimeout(compareFlipTimer)
        compareFlipTimer = -1
      }
      if paneTransitionFrame >= 0 {
        window.cancelAnimationFrame(paneTransitionFrame)
        paneTransitionFrame = -1
      }
      object?.removeAttribute(data("transition-from"))
      for prev in flipTargets {
        _ = prev.style.removeProperty("transition")
        _ = prev.style.removeProperty("transform")
        _ = prev.style.removeProperty("transform-origin")
        _ = prev.style.removeProperty("z-index")
      }
      flipTargets = []
      if let fade = flipFadeTarget {
        _ = fade.style.removeProperty("transition")
        _ = fade.style.removeProperty("opacity")
        flipFadeTarget = nil
      }
      overlayFlipActive = false
    }

    private func animateHardFlip(
      target: DOM.Element, from before: (x: Double, y: Double, width: Double, height: Double)?
    ) {
      animateHardFlip(targets: [target], from: before)
    }

    /// Pure translation FLIP for same-size pane swaps (e.g. Parse moving from
    /// right 50% to left 50% when leaving Compare to Frame). Never applies
    /// non-uniform `scale(sx, sy)` on containers holding scans, typeset pages,
    /// or code, which would stretch or squish content out of proportion.
    private func animateHardFlip(
      targets: [DOM.Element],
      from before: (x: Double, y: Double, width: Double, height: Double)?,
      fadeIn: DOM.Element? = nil,
      isOverlayFlip: Bool = false,
      onDone: (@Sendable () -> Void)? = nil
    ) {
      guard let before, let primary = targets.first, !window.matchMedia("(prefers-reduced-motion: reduce)") else {
        for target in targets { _ = target.style.removeProperty("transition") }
        return
      }
      for target in targets { target.style.setProperty("transition", "none") }
      _ = primary.offsetWidth
      guard let after = primary.getBoundingClientRect(),
        after.width > 0, after.height > 0
      else {
        for target in targets { _ = target.style.removeProperty("transition") }
        return
      }
      // Never distort aspect ratio: skip CSS transform FLIP whenever width or height changes.
      guard abs(before.width - after.width) <= 1, abs(before.height - after.height) <= 1 else {
        for target in targets { _ = target.style.removeProperty("transition") }
        onDone?()
        return
      }
      let changed = abs(before.x - after.x) > 1 || abs(before.y - after.y) > 1
      guard changed else {
        for target in targets { _ = target.style.removeProperty("transition") }
        return
      }
      cancelHardFlip()
      flipGeneration += 1
      let generation = flipGeneration
      let dx = before.x - after.x
      let dy = before.y - after.y
      let transformStr = stringJoin(
        ["translate(", doubleToString(dx), "px, ", doubleToString(dy), "px)"],
        separator: "")
      flipTargets = targets
      overlayFlipActive = isOverlayFlip
      for (index, target) in targets.enumerated() {
        _ = target.style.removeProperty("transition")
        _ = target.style.removeProperty("transform")
        _ = target.style.removeProperty("transform-origin")
        _ = target.style.removeProperty("z-index")
        target.style.setProperty("z-index", intToString(2 + index))
        target.style.setProperty("transform-origin", "0 0")
        target.style.setProperty("transition", "none")
        target.style.setProperty("transform", transformStr)
      }
      if let fadeIn {
        flipFadeTarget = fadeIn
        fadeIn.style.setProperty("transition", "none")
        fadeIn.style.setProperty("opacity", "0")
      }
      _ = primary.offsetWidth
      _ = window.requestAnimationFrame { [self] in
        guard self.isInDocument, self.flipGeneration == generation else { return }
        for target in targets {
          target.style.setProperty("transition", "transform 400ms cubic-bezier(0.42, 0.0, 0.58, 1.0)")
          target.style.setProperty("transform", "none")
        }
        if let fadeIn {
          fadeIn.style.setProperty("transition", "opacity 400ms cubic-bezier(0.42, 0.0, 0.58, 1.0)")
          fadeIn.style.setProperty("opacity", "1")
        }
        self.compareFlipTimer = window.setTimeout(OverlayMotion.milliseconds + 80) { [self] in
          guard self.flipGeneration == generation else { return }
          self.compareFlipTimer = -1
          for target in targets {
            _ = target.style.removeProperty("transition")
            _ = target.style.removeProperty("transform")
            _ = target.style.removeProperty("transform-origin")
            _ = target.style.removeProperty("z-index")
          }
          if let fadeIn {
            _ = fadeIn.style.removeProperty("transition")
            _ = fadeIn.style.removeProperty("opacity")
          }
          self.flipTargets = []
          self.flipFadeTarget = nil
          self.overlayFlipActive = false
          onDone?()
        }
      }
    }

    /// Drives proportional (1:1 aspect ratio) scan and Parse re-layout on every
    /// animation frame while CSS `overlayTransition` glides the overlay panes'
    /// real `inset`/`width`/`height` boxes across `OverlayMotion.milliseconds`.
    private func runPaneTransitionLoop(fadeIn: DOM.Element?) {
      cancelHardFlip()
      flipGeneration += 1
      let generation = flipGeneration
      guard !window.matchMedia("(prefers-reduced-motion: reduce)") else {
        stepPaneTransitionLayout()
        return
      }
      overlayFlipActive = true
      if let fadeIn {
        flipFadeTarget = fadeIn
        fadeIn.style.setProperty("transition", "none")
        fadeIn.style.setProperty("opacity", "0")
        _ = fadeIn.offsetWidth
      }
      let started = window.performance.now()
      stepPaneTransitionLayout()
      if let fadeIn {
        fadeIn.style.setProperty("transition", "opacity 400ms cubic-bezier(0.42, 0.0, 0.58, 1.0)")
        fadeIn.style.setProperty("opacity", "1")
      }
      schedulePaneTransitionFrame(generation: generation, started: started)
    }

    private func stepPaneTransitionLayout() {
      shownFrame?.syncViewport()
      applyZoomLayout(about: nil)
      if frameDiffOverlayActive {
        shownCompareFrame?.syncViewport()
        applyCompareOverlayLayout()
      } else if parseDiffOverlayActive {
        syncCompareParseOverlay(scrollOnly: false)
      }
    }

    private func schedulePaneTransitionFrame(generation: Int, started: Double) {
      paneTransitionFrame = window.requestAnimationFrame { [self] in
        guard self.isInDocument, self.flipGeneration == generation else { return }
        self.paneTransitionFrame = -1
        self.stepPaneTransitionLayout()
        if window.performance.now() - started < OverlayMotion.milliseconds + 48 {
          self.schedulePaneTransitionFrame(generation: generation, started: started)
        } else {
          if let fade = self.flipFadeTarget {
            _ = fade.style.removeProperty("transition")
            _ = fade.style.removeProperty("opacity")
            self.flipFadeTarget = nil
          }
          self.overlayFlipActive = false
          self.shownFrame?.syncViewport()
          self.applyZoom(about: nil)
          if self.frameDiffOverlayActive {
            self.shownCompareFrame?.syncViewport()
            self.applyCompareOverlay()
          } else if self.parseDiffOverlayActive {
            self.syncCompareParseOverlay(scrollOnly: false)
          }
        }
      }
    }

    /// Transitions into `Before (Frame+Parse) | After (Frame+Parse)` diff overlay
    /// (from full-width Frame+Parse overlay via `[±]` ON, from Parse-over-Parse
    /// onion-skin via `[Frame]` ON, or restored by `overlayAside`).
    private func enterFrameDiffOverlay(
      fromParseOverlay: Bool, animate: Bool,
      preservedSnapshot: PutAwayOverlaySnapshot? = nil
    ) {
      cancelHardFlip()
      clearCorrespondence()
      cancelPaneGestures()
      xmlHandoff(false)
      if !overlayOn {
        let current = activePageKey
        if let preserved = preservedSnapshot {
          beforeOverlay = preserved.beforeOverlay ?? capturedZoomBeforeOverlay()
          overlayPage = current
          overlayScrollStart = preserved.scrollStart
          compareOverlayScrollStart = preserved.compareScrollStart
          editionBefore = preserved.editionBefore
          compareOverlayBefore = preserved.compareOverlayBefore
        } else {
          beforeOverlay = capturedZoomBeforeOverlay()
          if stringIsEmpty(overlayPage) || !stringEquals(current, overlayPage) {
            overlayPage = current
            overlayScrollStart = (parsePane?.scrollLeft ?? 0, parsePane?.scrollTop ?? 0)
            compareOverlayScrollStart = (compareParsePane?.scrollLeft ?? 0, compareParsePane?.scrollTop ?? 0)
          }
        }
      }
      overlayMotion += 1
      overlayLeaving = false
      overlayZoomBegan = 0
      overlayOn = true
      frameShown = true
      compareShown = true
      pressOverlay(true)
      clearCompareOverlayTransform()
      compareOverlayWarp = nil
      invalidateStructure()
      invalidateCompareStructure()
      setOverlayRegistered(pageHasParse && overlayZone() != nil)
      let reducedMotion = window.matchMedia("(prefers-reduced-motion: reduce)")
      let shouldAnimate = animate && !reducedMotion
      if shouldAnimate && fromParseOverlay {
        object?.setAttribute(data("transition-from"), "full")
      }
      let markupViewport = root.querySelector(".artifact-markup-viewport")
      var snapTargets: [DOM.Element] = []
      if !shouldAnimate {
        if let object { snapTargets.append(object) }
        if let markupViewport { snapTargets.append(markupViewport) }
        for target in snapTargets { target.style.setProperty("transition", "none") }
      }
      reflectFrameShown()
      reflectCompareShown()
      showFind()
      if shouldAnimate && fromParseOverlay {
        // Resolve `.artifact-object` at full-width once, then release so CSS
        // `overlayTransition` glides it to 50% in lockstep with `.artifact-markup-viewport`.
        _ = object?.offsetWidth
        object?.removeAttribute(data("transition-from"))
      } else if !shouldAnimate {
        _ = markupViewport?.offsetWidth
        for target in snapTargets { _ = target.style.removeProperty("transition") }
      }
      showCompareLayers()
      if frameIndex < pages.count {
        let wantedService = pages.service(at: frameIndex)
        if shownFrame == nil || stringIsEmpty(wantedService) || !stringEquals(shownFrame?.serviceID ?? "", wantedService) {
          showFrame(frameIndex)
        }
      }
      fadeOverlay()
      showCompareFrame(frameIndex)
      if shouldAnimate {
        let fadeIn = fromParseOverlay ? nil : root.querySelector(".artifact-compare-viewport")
        runPaneTransitionLoop(fadeIn: fadeIn)
      } else {
        shownFrame?.syncViewport()
        applyZoom(about: nil)
        shownCompareFrame?.syncViewport()
        applyCompareOverlay()
      }
    }

    /// Transitions from `Before (Frame+Parse) | After (Frame+Parse)` back to
    /// full-width Frame+Parse overlay when `[±]` is toggled OFF, letting CSS
    /// `overlayTransition` glide the right overlay pane smoothly to 100% width
    /// while keeping scan and Parse proportional (1:1) on every frame.
    private func exitFrameDiffOverlayToFullWidth(animate: Bool) {
      cancelHardFlip()
      clearCorrespondence()
      cancelPaneGestures()
      xmlHandoff(false)
      overlayMotion += 1
      overlayLeaving = false
      overlayZoomBegan = 0
      compareShown = false
      compareAutoOpened = false
      hideCompareFrame()
      clearCompareOverlayTransform()
      compareOverlayWarp = nil
      drawCompareStructure()
      if !pageHasParse {
        reflectFrameShown()
        reflectCompareShown()
        pressOverlay(false)
        setOverlay(false)
        return
      }
      let shouldAnimate = animate && !window.matchMedia("(prefers-reduced-motion: reduce)")
      let markupViewport = root.querySelector(".artifact-markup-viewport")
      var snapTargets: [DOM.Element] = []
      if !shouldAnimate {
        if let object { snapTargets.append(object) }
        if let markupViewport { snapTargets.append(markupViewport) }
        for target in snapTargets { target.style.setProperty("transition", "none") }
      }
      reflectFrameShown()
      reflectCompareShown()
      if !shouldAnimate {
        _ = markupViewport?.offsetWidth
        for target in snapTargets { _ = target.style.removeProperty("transition") }
      }
      setOverlayRegistered(overlayZone() != nil)
      fadeOverlay()
      if shouldAnimate {
        runPaneTransitionLoop(fadeIn: nil)
      } else {
        shownFrame?.syncViewport()
        applyZoom(about: nil)
      }
    }

    func setCompareShown(_ shown: Bool, auto: Bool = false, animate: Bool = true) {
      guard compareToggle != nil else { return }
      clearCorrespondence()
      if !auto { frameBeforeOverlayPutAway = false }
      let wasOverlayOn = overlayOn
      // Full-width Frame+Parse Overlay -> Before (Frame+Parse) | After (Frame+Parse):
      // keep `[Frame]` ON and glide right overlay pane proportionally from 100% to 50%.
      if shown && wasOverlayOn && framesShown && !codeShown && !reflowOn {
        guard compareAvailable && (pageHasParse || compareHasParse) else {
          reflectCompareShown()
          return
        }
        compareAutoOpened = auto
        enterFrameDiffOverlay(fromParseOverlay: false, animate: animate)
        return
      }
      // Before (Frame+Parse) | After (Frame+Parse) -> Full-width Frame+Parse Overlay:
      // keep `[Frame]` ON and glide right overlay pane proportionally back to 100%.
      if !shown && wasOverlayOn && framesShown && compareShown && !codeShown && !reflowOn {
        exitFrameDiffOverlayToFullWidth(animate: animate)
        return
      }
      let shouldFlip = animate && !codeShown && !overlayOn
      let beforeRect = shouldFlip ? captureElementRect(root.querySelector(".artifact-markup-viewport")) : nil
      if shown {
        if codeShown && overlayOn {
          pressOverlay(false)
          setOverlay(false)
        }
        if frameShown {
          // Local to this viewer: do not overwrite the session's Frame choice.
          frameShown = false
          shownFrame?.hide()
          shownFrame = nil
          frameLoadState.primaryFailed = false
          reflectFrameLoadFailure()
        }
        compareShown = true
        compareAutoOpened = auto
        if wasOverlayOn && !codeShown {
          // Switching directly from Parse-over-Frame overlay to Parse-over-Parse overlay.
          setOverlayRegistered(false)
          overlayFrom = nil
          compareOverlayFrom = nil
          invalidateStructure()
          setRenderingScale(nil, atFit: true)
        }
      } else {
        compareShown = false
        compareAutoOpened = false
        hideCompareFrame()
        clearCompareOverlayTransform()
        drawCompareStructure()
        if wasOverlayOn && !codeShown {
          // Turning `[±]` off with no Frame leaves a single pane alone: close overlay cleanly.
          pressOverlay(false)
          setOverlay(false)
        }
      }
      reflectFrameShown()
      reflectCompareShown()
      if parseDiffOverlayActive {
        showCompareLayers()
        scheduleZoom()
      } else if compareActive && !codeShown {
        showCompareLayers()
        if compareSyncs { matchCompareToParse() }
        scheduleZoom()
      }
      if shouldFlip, let viewport = root.querySelector(".artifact-markup-viewport") {
        animateHardFlip(target: viewport, from: beforeRect)
      }
    }

    private func reflectCompareShown() {
      guard let toggle = compareToggle else { return }
      let available = compareAvailable
      let active = compareShown && available
      root.setAttribute(data("compare-shown"), active ? "true" : "false")
      toggle.setAttribute("data-pressed", active ? "true" : "false")
      if let button = toggle.querySelector("button") {
        button.setAttribute("aria-pressed", active ? "true" : "false")
        if available {
          button.removeAttribute("disabled")
          button.removeAttribute("aria-disabled")
        } else {
          button.setAttribute("disabled", "")
          button.setAttribute("aria-disabled", "true")
        }
      }
      reflectSyncApplies()
      reflectSplitDiff()
      root.dispatchEvent(CustomEvent(type: "artifact-compare-shown", detail: active ? "true" : "false"))
    }

    // MARK: - Split diff mode

    private var splitApplies: Bool {
      splitToggle != nil && compareActive && codeShown
    }

    private var splitActive: Bool {
      splitOn && splitApplies
    }

    private func setupSplitSwitch() {
      guard let toggle = root.querySelector(".artifact-split-toggle") else { return }
      splitToggle = toggle
      splitOn = editableCode ? false : stringEquals(sessionStorage.getItem(ArtifactHydration.diffSplitKey) ?? "false", "true")
      reflectSplitDiff()
      _ = toggle.addEventListener("toggle-button-update") { [self] (event: Event) in
        let next = stringEquals(event.detail, "true")
        if self.editableCode {
          self.setDiffSplit(next)
        } else {
          ArtifactHydration.splitDiff(next)
        }
      }
    }

    func setDiffSplit(_ on: Bool) {
      let wasActive = splitActive
      let willApply = splitApplies
      let beforeRect: (x: Double, y: Double, width: Double, height: Double)?
      if willApply && on != wasActive {
        beforeRect = captureElementRect(
          root.querySelector(on ? ".artifact-markup-viewport" : ".artifact-compare-viewport"))
      } else {
        beforeRect = nil
      }
      splitOn = on
      reflectSplitDiff()
      if willApply && on != wasActive,
        let target = root.querySelector(on ? ".artifact-compare-viewport" : ".artifact-markup-viewport")
      {
        animateHardFlip(target: target, from: beforeRect)
      }
    }

    private func unbindSplitSync() {
      for (element, handle) in splitScrollListeners {
        element.removeEventListener(.scroll, handle)
      }
      splitScrollListeners = []
      if splitResizeHandle >= 0 {
        splitResizePane?.unobserveResize(splitResizeHandle)
        splitResizeHandle = -1
        splitResizePane = nil
      }
      matchedSplitLeft = nil
      matchedSplitRight = nil
    }

    private func reflectSplitDiff() {
      guard let toggle = splitToggle else { return }
      let applies = splitApplies
      let active = splitOn && applies
      root.setAttribute(data("diff-split"), active ? "true" : "false")
      toggle.setAttribute("data-pressed", active ? "true" : "false")
      if let button = toggle.querySelector("button") {
        button.setAttribute("aria-pressed", active ? "true" : "false")
        if applies {
          button.removeAttribute("disabled")
          button.removeAttribute("aria-disabled")
        } else {
          button.setAttribute("disabled", "")
          button.setAttribute("aria-disabled", "true")
        }
      }
      if let compareBox = root.querySelector(".artifact-compare-box") {
        if active {
          let sourceBox = headerVisible
            ? root.querySelector(".artifact-document-header")
            : root.querySelector(".artifact-markup-box")
          let ring = sourceBox?.getAttribute(data("ring")) ?? ""
          if stringIsEmpty(ring) {
            compareBox.removeAttribute(data("ring"))
          } else {
            compareBox.setAttribute(data("ring"), ring)
          }
        } else {
          compareBox.removeAttribute(data("ring"))
        }
      }
      if active {
        rebuildSplitDiff()
      } else {
        unbindSplitSync()
      }
    }

    private static func splitDigitCount(_ value: Int) -> Int {
      var count = 1
      var current = value
      while current >= 10 {
        current /= 10
        count += 1
      }
      return count
    }

    private func makeSplitRow(kind: String, number: Int?, sign: String, content: DOM.Node?) -> DOM.Element {
      let row = document.createElement(.div)
      row.className = "diff-row"
      row.setAttribute(data("diff-line"), kind)
      let num = document.createElement(.span)
      num.className = "artifact-split-num"
      num.setAttribute("aria-hidden", "true")
      num.textContent = number.map(intToString) ?? ""
      row.appendChild(num)
      let signEl = document.createElement(.span)
      signEl.className = "diff-sign"
      signEl.setAttribute("aria-hidden", "true")
      signEl.textContent = sign
      row.appendChild(signEl)
      if let content {
        row.appendChild(content)
      } else {
        let blank = document.createElement(.span)
        blank.className = "diff-content"
        blank.textContent = "\u{00A0}"
        row.appendChild(blank)
      }
      return row
    }

    private func syncSplitRowHeights(left: DOM.Element, right: DOM.Element) {
      let leftRows = left.querySelectorAll(".diff-row")
      let rightRows = right.querySelectorAll(".diff-row")
      for row in leftRows { _ = row.style.removeProperty("min-height") }
      for row in rightRows { _ = row.style.removeProperty("min-height") }
      guard reflowOn else { return }
      let count = min(leftRows.count, rightRows.count)
      for idx in 0..<count {
        let lRow = leftRows[idx]
        let rRow = rightRows[idx]
        if let lBox = lRow.getBoundingClientRect(), let rBox = rRow.getBoundingClientRect(),
          lBox.height > 0 || rBox.height > 0
        {
          let height = stringJoin([doubleToString(max(lBox.height, rBox.height)), "px"], separator: "")
          lRow.style.setProperty("min-height", height)
          rRow.style.setProperty("min-height", height)
        }
      }
    }

    private func rebuildSplitDiff() {
      unbindSplitSync()
      let sourceLines: DOM.Element?
      let leftTarget: DOM.Element?
      if headerVisible {
        sourceLines = root.querySelector(".artifact-compare-header .diff-box > .diff-lines")
        leftTarget = root.querySelector(".artifact-split-header-previous")
      } else if translatable && translationVisible {
        sourceLines = root.querySelector(".testament-diff[data-active='true'] .testament-translation-diff .diff-box > .diff-lines")
        leftTarget = root.querySelector(".artifact-split-previous")
      } else {
        sourceLines = root.querySelector(".testament-diff[data-active='true'] .frame-diff-view .diff-box > .diff-lines")
        leftTarget = root.querySelector(".artifact-split-previous")
      }
      let rightTarget = root.querySelector(".artifact-split-proposed")
      guard let leftPane = leftTarget, let rightPane = rightTarget else { return }
      guard let sourceLines else {
        leftPane.replaceChildren([])
        rightPane.replaceChildren([])
        return
      }
      let leftLines = document.createElement(.div)
      leftLines.className = "artifact-split-lines"
      let rightLines = document.createElement(.div)
      rightLines.className = "artifact-split-lines"

      let children = sourceLines.querySelectorAll(":scope > *")
      var previousNum = 0
      var proposedNum = 0
      var idx = 0
      while idx < children.count {
        let child = children[idx]
        if child.classList.contains("diff-gap") {
          leftLines.appendChild(child.cloneNode(deep: true))
          rightLines.appendChild(child.cloneNode(deep: true))
          idx += 1
          continue
        }
        if !child.classList.contains("diff-row") {
          idx += 1
          continue
        }
        let kind = child.dataset["diff-line"] ?? "unchanged"
        if stringEquals(kind, "unchanged") {
          previousNum += 1
          proposedNum += 1
          let lContent = child.querySelector(".diff-content")?.cloneNode(deep: true)
          let rContent = child.querySelector(".diff-content")?.cloneNode(deep: true)
          leftLines.appendChild(makeSplitRow(kind: "unchanged", number: previousNum, sign: " ", content: lContent))
          rightLines.appendChild(makeSplitRow(kind: "unchanged", number: proposedNum, sign: " ", content: rContent))
          idx += 1
          continue
        }
        var removed: [DOM.Element] = []
        var inserted: [DOM.Element] = []
        while idx < children.count, children[idx].classList.contains("diff-row") {
          let stepKind = children[idx].dataset["diff-line"] ?? ""
          if stringEquals(stepKind, "removed") {
            removed.append(children[idx])
            idx += 1
          } else if stringEquals(stepKind, "inserted") {
            inserted.append(children[idx])
            idx += 1
          } else {
            break
          }
        }
        let pairCount = max(removed.count, inserted.count)
        for pairIndex in 0..<pairCount {
          if pairIndex < removed.count {
            previousNum += 1
            let content = removed[pairIndex].querySelector(".diff-content")?.cloneNode(deep: true)
            leftLines.appendChild(makeSplitRow(kind: "removed", number: previousNum, sign: "\u{2212}", content: content))
          } else {
            leftLines.appendChild(makeSplitRow(kind: "spacer", number: nil, sign: " ", content: nil))
          }
          if pairIndex < inserted.count {
            proposedNum += 1
            let content = inserted[pairIndex].querySelector(".diff-content")?.cloneNode(deep: true)
            rightLines.appendChild(makeSplitRow(kind: "inserted", number: proposedNum, sign: "+", content: content))
          } else {
            rightLines.appendChild(makeSplitRow(kind: "spacer", number: nil, sign: " ", content: nil))
          }
        }
      }

      let digits = max(2, Self.splitDigitCount(max(proposedNum, previousNum)))
      let numWidth = stringJoin([intToString(digits), "ch"], separator: "")
      leftLines.style.setProperty("--split-num-width", numWidth)
      rightLines.style.setProperty("--split-num-width", numWidth)
      leftPane.replaceChildren([leftLines])
      rightPane.replaceChildren([rightLines])
      syncSplitRowHeights(left: leftLines, right: rightLines)

      let leftHandle = leftPane.addEventListener(.scroll) { [self] _ in
        if let matched = self.matchedSplitLeft {
          self.matchedSplitLeft = nil
          if abs(leftPane.scrollLeft - matched.x) <= 1 && abs(leftPane.scrollTop - matched.y) <= 1 {
            return
          }
        }
        Self.syncSplitScroll(from: leftPane, to: rightPane, targetMatch: &self.matchedSplitRight)
      }
      let rightHandle = rightPane.addEventListener(.scroll) { [self] _ in
        if let matched = self.matchedSplitRight {
          self.matchedSplitRight = nil
          if abs(rightPane.scrollLeft - matched.x) <= 1 && abs(rightPane.scrollTop - matched.y) <= 1 {
            return
          }
        }
        Self.syncSplitScroll(from: rightPane, to: leftPane, targetMatch: &self.matchedSplitLeft)
      }
      splitScrollListeners = [(leftPane, leftHandle), (rightPane, rightHandle)]
      splitResizePane = leftPane
      splitResizeHandle = leftPane.observeResize { [self] _, _ in
        if self.splitActive && self.reflowOn {
          self.syncSplitRowHeights(left: leftLines, right: rightLines)
        }
      }
    }

    private static func syncSplitScroll(
      from source: DOM.Element, to target: DOM.Element, targetMatch: inout (x: Double, y: Double)?
    ) {
      let targetTop = source.scrollTop
      let targetLeft = source.scrollLeft
      let beforeLeft = target.scrollLeft
      let beforeTop = target.scrollTop
      target.scrollTop = targetTop
      target.scrollLeft = targetLeft
      let actualLeft = target.scrollLeft
      let actualTop = target.scrollTop
      if actualLeft != beforeLeft || actualTop != beforeTop {
        targetMatch = (actualLeft, actualTop)
      } else if let pending = targetMatch,
        abs(actualLeft - pending.x) > 1 || abs(actualTop - pending.y) > 1
      {
        targetMatch = nil
      }
    }

    private func updateAutoCompare() {
      guard compareAuto, compareToggle != nil else { return }
      let inCodeMode = rawVisible || headerVisible
      if inCodeMode {
        if !compareShown && compareAvailable && !userDismissedCompareInCode {
          if frameShown { frameBeforeAutoCompare = true }
          setCompareShown(true, auto: true, animate: false)
        }
      } else {
        userDismissedCompareInCode = false
        if compareAutoOpened {
          let restoreFrame = frameBeforeAutoCompare
          frameBeforeAutoCompare = false
          setCompareShown(false, auto: true, animate: false)
          if restoreFrame && frameToggle != nil && frameConfirmed && !frameShown {
            frameShown = true
            reflectFrameShown()
            if frameIndex < pages.count { showFrame(frameIndex) }
          }
        }
      }
    }

    private func activateInitialCompareParse() {
      let panes = comparePanes
      guard !panes.isEmpty else { return }
      let asked = min(max(0, navigation.initialTarget?.canvasIndex ?? navigation.savedIndex), Int.max - 1)
      let initialService = navigation.initialTarget?.serviceID ?? ""
      if parseFollowsFrame {
        let frames = parseFrames
        let shown = frames.isEmpty || frames.contains(asked + 1)
        for pane in panes {
          pane.setAttribute(data("active"), shown ? "true" : "false")
        }
        return
      }
      let matchedPosition = ArtifactPaneMatcher.matchPane(
        targetIndex: asked,
        targetService: initialService,
        pages: pages,
        panes: paneIdentities(of: panes),
        windowed: windowed)
      for (position, pane) in panes.enumerated() {
        pane.setAttribute(data("active"), matchedPosition == position ? "true" : "false")
      }
    }

    private func showCompareParse(for index: Int) {
      let panes = comparePanes
      guard !panes.isEmpty else { return }
      let safeIndex = min(max(0, index), Int.max - 1)
      let service = pages.service(at: safeIndex)
      if parseFollowsFrame {
        let frames = parseFrames
        let shown = frames.isEmpty || frames.contains(safeIndex + 1)
        for pane in panes {
          if case .none = pane.getAttribute(data("drawn-service-id")) {
            pane.setAttribute(data("drawn-service-id"), pane.getAttribute(data("service-id")) ?? "")
          }
          if !stringIsEmpty(service) {
            pane.setAttribute(data("service-id"), service)
          }
          pane.setAttribute(data("active"), shown ? "true" : "false")
        }
        return
      }
      let matchedPosition = ArtifactPaneMatcher.matchPane(
        targetIndex: safeIndex,
        targetService: service,
        pages: pages,
        panes: paneIdentities(of: panes),
        windowed: windowed)
      for (position, pane) in panes.enumerated() {
        pane.setAttribute(data("active"), matchedPosition == position ? "true" : "false")
      }
    }

    private func shownCompareLayer() -> DOM.Element? {
      root.querySelector(
        stringJoin([".artifact-compare-parse .tei-page[data-active='true'] [data-layer='", compareLayerName, "']"], separator: ""))
    }

    private func showCompareLayers() {
      let layer = compareLayerName
      for pane in comparePanes {
        for element in pane.querySelectorAll("[data-layer]") {
          let name = element.getAttribute(data("layer")) ?? ""
          if !stringEquals(name, layer) {
            element.style.display(.none)
            element.closest("[data-page-scale='true']")?.style.display(.none)
          } else {
            showLayer(element)
            if let scaleBox = element.closest("[data-page-scale='true']") {
              if reflowOn { scaleBox.style.display(.contents) } else { scaleBox.style.display(.block) }
            }
          }
        }
      }
      if parseDiffOverlayActive {
        syncCompareParseOverlay(scrollOnly: false)
        drawStructure()
      } else if frameDiffOverlayActive {
        scheduleCompareOverlay()
      } else if compareActive && !codeShown {
        applyCompareZoom(about: nil)
        if compareSyncs { matchCompareToParse() }
      }
    }

    private func setupCompareZoom() {
      guard let pane = compareParsePane else { return }
      compareResizeHandle = pane.observeResize { [self] _, _ in
        guard !self.overlayFlipActive else { return }
        if let box = self.compareParsePane?.getBoundingClientRect() {
          if abs(box.width - self.compareLastPaneSize.width) < 0.5 && abs(box.height - self.compareLastPaneSize.height) < 0.5 {
            return
          }
          self.compareLastPaneSize = (box.width, box.height)
        }
        if self.frameDiffOverlayActive {
          self.shownCompareFrame?.syncViewport()
          self.scheduleCompareOverlay()
        } else if self.parseDiffOverlayActive || self.parseDiffOverlayLeaving {
          self.syncCompareParseOverlay(scrollOnly: false)
        } else if self.compareActive && !self.codeShown {
          self.scheduleZoom()
        }
      }
      _ = pane.addEventListener("wheel", { [self] e in self.compareWheel(e) }, capture: false, passive: false)
      _ = pane.addEventListener("mousedown", { [self] e in self.beginComparePan(e) }, capture: false, passive: false)
      _ = pane.addEventListener(
        "mousemove",
        { [self] e in
          guard self.comparePanStart == nil, !self.reflowOn, !self.rawVisible else { return }
          self.pendingCompareHoverPoint = (e.clientX, e.clientY)
          if self.compareHoverCheckQueued { return }
          self.compareHoverCheckQueued = true
          _ = window.requestAnimationFrame { [self] in
            self.compareHoverCheckQueued = false
            guard self.comparePanStart == nil, !self.reflowOn, !self.rawVisible,
              let pane = self.compareParsePane, let pt = self.pendingCompareHoverPoint
            else { return }
            let over = self.isOnText(x: pt.x, y: pt.y) ? "true" : "false"
            if !stringEquals(pane.getAttribute(data("over-text")) ?? "", over) {
              pane.setAttribute(data("over-text"), over)
            }
          }
        }, capture: false, passive: true)
      _ = pane.addEventListener(
        "click",
        { [self] e in
          if self.comparePanMoved {
            self.comparePanMoved = false
            e.preventDefault()
            e.stopPropagation()
          }
        }, capture: true, passive: false)
      _ = pane.addEventListener("keydown", { [self] e in self.compareZoomKey(e) }, capture: false, passive: false)
      _ = pane.addEventListener("scroll", { [self] _ in self.compareScrolled() }, capture: false, passive: true)
      _ = pane.addEventListener("touchstart", { [self] e in self.comparePinch(e, isStart: true) }, capture: false, passive: false)
      _ = pane.addEventListener("touchmove", { [self] e in self.comparePinch(e, isStart: false) }, capture: false, passive: false)
      _ = pane.addEventListener(
        "touchcancel",
        { [self] _ in
          self.comparePinchStart = nil
          self.compareTouchStart = nil
        }, capture: false, passive: true)
      _ = pane.addEventListener(
        "touchend",
        { [self] e in
          if e.touchCount != 2 { self.comparePinchStart = nil }
          if e.touchCount != 1 { self.compareTouchStart = nil }
        }, capture: false, passive: true)
      _ = pane.addEventListener(
        "gesturestart",
        { [self] e in
          self.compareGesture.cancel()
          guard !self.rawVisible, !self.codeShown, !self.parseDiffOverlayActive, !self.parseDiffOverlayLeaving
          else { return }
          e.preventDefault()
          guard !self.overlayFlipActive else { return }
          if self.frameDiffOverlayActive {
            guard self.compareOverlayRests else { return }
            self.compareGesture.begin(zoom: self.shownCompareFrame?.placement?.zoom ?? 0, overlay: true)
            return
          }
          self.compareGesture.begin(zoom: self.currentCompareZoom())
        }, capture: false, passive: false)
      _ = pane.addEventListener(
        "gesturechange",
        { [self] e in
          guard !self.rawVisible, !self.codeShown, !self.parseDiffOverlayActive, !self.parseDiffOverlayLeaving,
            let pane = self.compareParsePane, let box = pane.getBoundingClientRect()
          else { return }
          e.preventDefault()
          guard !self.overlayFlipActive else { return }
          let x = e.clientX == e.clientX ? e.clientX - box.x : box.width / 2
          let y = e.clientY == e.clientY ? e.clientY - box.y : box.height / 2
          guard let zoom = self.compareGesture.zoom(scale: e.webKitGestureScale, overlay: self.frameDiffOverlayActive)
          else { return }
          if self.frameDiffOverlayActive {
            guard self.compareOverlayRests else { return }
            self.zoomCompareOverlay(toFrameZoom: zoom, about: (x, y))
            return
          }
          self.zoomCompare(to: zoom, about: (x, y))
        }, capture: false, passive: false)
      _ = pane.addEventListener("gestureend", { [self] e in
        self.compareGesture.cancel()
        if !self.rawVisible && !self.codeShown && !self.parseDiffOverlayActive && !self.parseDiffOverlayLeaving {
          e.preventDefault()
        }
      }, capture: false, passive: false)
    }

    private func currentCompareZoom() -> Double {
      parseDouble(shownCompareLayer()?.getAttribute(data("zoom")) ?? "") ?? ViewerZoom.actualSize
    }

    private func zoomCompare(to value: Double, about anchor: (x: Double, y: Double)) {
      zoomCompare(to: value, about: ViewerZoom.ScrollAnchor(at: anchor))
    }

    private func zoomCompare(to value: Double, about anchor: ViewerZoom.ScrollAnchor) {
      if typedParse {
        typedZoom = value
        applyCompareZoom(about: anchor)
        return
      }
      compareZoom = value
      compareAtFit = false
      applyCompareZoom(about: anchor)
      if compareSyncs { scheduleParseMatchFromCompare() }
    }

    private func compareWheel(_ event: Event) {
      if codeShown || parseDiffOverlayActive { return }
      if overlayFlipActive {
        event.preventDefault()
        return
      }
      if frameDiffOverlayActive {
        guard let pane = compareParsePane, let box = pane.getBoundingClientRect() else { return }
        guard let factor = ViewerZoom.wheelZoomFactor(
          deltaY: event.deltaY, deltaMode: event.deltaMode, viewportHeight: box.height)
        else { return }
        event.preventDefault()
        guard compareOverlayRests else { return }
        zoomCompareOverlay(
          by: factor, about: (event.clientX - box.x, event.clientY - box.y))
        return
      }
      if (reflowOn || typedParse) && !event.ctrlKey && !event.metaKey { return }
      guard let pane = compareParsePane, let box = pane.getBoundingClientRect() else { return }
      guard let factor = ViewerZoom.wheelZoomFactor(
        deltaY: event.deltaY, deltaMode: event.deltaMode, viewportHeight: box.height)
      else { return }
      event.preventDefault()
      let anchor = (event.clientX - box.x, event.clientY - box.y)
      zoomCompare(
        to: currentCompareZoom() * factor,
        about: anchor)
    }

    private func comparePinch(_ event: Event, isStart: Bool) {
      if overlayFlipActive {
        event.preventDefault()
        return
      }
      if frameDiffOverlayActive {
        event.preventDefault()
        guard compareOverlayRests, let pane = compareParsePane, let box = pane.getBoundingClientRect() else { return }
        if event.touchCount == 1 {
          comparePinchStart = nil
          let x = event.touchClientX(0), y = event.touchClientY(0)
          if !isStart, let last = compareTouchStart { panCompareOverlay(by: x - last.x, y - last.y) }
          compareTouchStart = (x, y)
        } else if event.touchCount == 2 {
          compareTouchStart = nil
          let x0 = event.touchClientX(0), y0 = event.touchClientY(0)
          let x1 = event.touchClientX(1), y1 = event.touchClientY(1)
          let distance = ((x1 - x0) * (x1 - x0) + (y1 - y0) * (y1 - y0)).squareRoot()
          guard distance > 0 else { return }
          let clientMidX = (x0 + x1) / 2
          let clientMidY = (y0 + y1) / 2
          let existingPinch = comparePinchStart
          if isStart || existingPinch?.overlay != true {
            guard let p = shownCompareFrame?.placement, p.zoom > 0 else {
              comparePinchStart = nil
              return
            }
            comparePinchStart = ViewerZoom.TouchPinch(
              distance: distance, zoom: p.zoom,
              contentX: (clientMidX - p.x - p.panX) / p.zoom,
              contentY: (clientMidY - p.y - p.panY) / p.zoom,
              centerX: clientMidX - box.x, centerY: clientMidY - box.y,
              overlay: true)
            return
          }
          guard let start = comparePinchStart, let targetZoom = start.zoom(forDistance: distance) else { return }
          pinchCompareOverlay(
            toFrameZoom: targetZoom,
            content: (start.contentX, start.contentY),
            clientPoint: (clientMidX, clientMidY))
        } else {
          comparePinchStart = nil
          compareTouchStart = nil
        }
        return
      }
      guard !codeShown, !parseDiffOverlayActive, let pane = compareParsePane, let box = pane.getBoundingClientRect() else { return }
      guard event.touchCount == 2 else {
        if isStart { comparePinchStart = nil }
        return
      }
      let x0 = event.touchClientX(0), y0 = event.touchClientY(0)
      let x1 = event.touchClientX(1), y1 = event.touchClientY(1)
      let distance = ((x1 - x0) * (x1 - x0) + (y1 - y0) * (y1 - y0)).squareRoot()
      guard distance > 0 else { return }
      event.preventDefault()
      let cx = (x0 + x1) / 2 - box.x
      let cy = (y0 + y1) / 2 - box.y
      let existingPinch = comparePinchStart
      if isStart || existingPinch?.overlay != false {
        let startZoom = currentCompareZoom()
        var contentX = Double.nan
        var contentY = Double.nan
        if let layer = shownCompareLayer(), let layerBox = layer.getBoundingClientRect(), startZoom > 0 {
          let screen = screenScale(of: pane, box: box)
          if let pt = ViewerZoom.pagePoint(
            offset: (layerBox.x - box.x, layerBox.y - box.y), screen: screen,
            anchor: (cx, cy), zoom: startZoom)
          {
            contentX = pt.0
            contentY = pt.1
          }
        }
        comparePinchStart = ViewerZoom.TouchPinch(
          distance: distance, zoom: startZoom,
          contentX: contentX, contentY: contentY,
          centerX: cx, centerY: cy,
          overlay: false)
        return
      }
      guard var start = comparePinchStart, let targetZoom = start.zoom(forDistance: distance) else { return }
      let fixedPoint: (Double, Double)? =
        (!reflowOn && start.contentX.isFinite && start.contentY.isFinite)
        ? (start.contentX, start.contentY) : nil
      let anchor = ViewerZoom.ScrollAnchor(
        from: (start.lastCenterX, start.lastCenterY), to: (cx, cy), contentPoint: fixedPoint)
      start.lastCenterX = cx
      start.lastCenterY = cy
      comparePinchStart = start
      zoomCompare(to: targetZoom, about: anchor)
    }

    private func beginComparePan(_ event: Event) {
      if overlayFlipActive { return }
      if frameDiffOverlayActive {
        guard compareOverlayRests, event.button == 0, event.clickCount <= 1, !event.shiftKey,
          event.target?.closest(".tei-word, .tei-run, .tei-noted") == nil,
          !isOnText(x: event.clientX, y: event.clientY), let pane = compareParsePane
        else { return }
        event.preventDefault()
        pane.focus(DOM.FocusOptions(preventScroll: true))
        comparePanMoved = false
        comparePanStart = (event.clientX, event.clientY, 0, 0)
        pendingCompareOverlayDrag = (0, 0)
        pointCompareParse(at: nil)
        endComparePan()
        comparePanMoveListener = window.addEventListener(.mousemove) { [self] e in
          guard let start = self.comparePanStart else { return }
          let dx = e.clientX - start.x
          let dy = e.clientY - start.y
          if dx != 0 || dy != 0 {
            self.comparePanMoved = true
            self.compareParsePane?.setAttribute(data("dragging"), "true")
          }
          self.comparePanStart = (e.clientX, e.clientY, 0, 0)
          self.pendingCompareOverlayDrag = (self.pendingCompareOverlayDrag.dx + dx, self.pendingCompareOverlayDrag.dy + dy)
          if self.compareOverlayDragQueued { return }
          self.compareOverlayDragQueued = true
          _ = window.requestAnimationFrame { [self] in
            self.compareOverlayDragQueued = false
            self.flushCompareOverlayDrag()
          }
        }
        comparePanUpListener = window.addEventListener(.mouseup) { [self] _ in
          self.flushCompareOverlayDrag()
          let wasClick = !self.comparePanMoved
          self.comparePanStart = nil
          self.endComparePan()
          if wasClick { self.clearCompareSelection() }
        }
        comparePanBlurListener = window.addEventListener("blur") { [self] _ in
          self.comparePanStart = nil
          self.endComparePan()
        }
        return
      }
      guard !reflowOn, !codeShown, !parseDiffOverlayActive, let pane = compareParsePane, event.button == 0, event.clickCount <= 1, !event.shiftKey,
        event.target?.closest(".tei-word, .tei-run, .tei-noted") == nil,
        !isOnText(x: event.clientX, y: event.clientY)
      else { return }
      event.preventDefault()
      pane.focus(DOM.FocusOptions(preventScroll: true))
      comparePanMoved = false
      comparePanStart = (event.clientX, event.clientY, pane.scrollLeft, pane.scrollTop)
      pendingCompareScrollDrag = nil
      pointCompareParse(at: nil)
      endComparePan()
      comparePanMoveListener = window.addEventListener(.mousemove) { [self] e in
        guard let start = self.comparePanStart, let pane = self.compareParsePane else { return }
        if e.clientX != start.x || e.clientY != start.y {
          self.comparePanMoved = true
          pane.setAttribute(data("dragging"), "true")
        }
        self.pendingCompareScrollDrag = (e.clientX, e.clientY)
        if self.compareScrollDragQueued { return }
        self.compareScrollDragQueued = true
        _ = window.requestAnimationFrame { [self] in
          self.compareScrollDragQueued = false
          self.flushCompareScrollDrag()
        }
      }
      comparePanUpListener = window.addEventListener(.mouseup) { [self] _ in
        self.flushCompareScrollDrag()
        let wasClick = !self.comparePanMoved
        self.comparePanStart = nil
        self.endComparePan()
        if wasClick { self.clearCompareSelection() }
      }
      comparePanBlurListener = window.addEventListener("blur") { [self] _ in
        self.comparePanStart = nil
        self.endComparePan()
      }
    }

    private func flushCompareOverlayDrag() {
      let delta = pendingCompareOverlayDrag
      pendingCompareOverlayDrag = (0, 0)
      guard delta.dx != 0 || delta.dy != 0 else { return }
      panCompareOverlay(by: delta.dx, delta.dy)
    }

    private func flushCompareScrollDrag() {
      guard let pt = pendingCompareScrollDrag, let start = comparePanStart, let pane = compareParsePane else {
        pendingCompareScrollDrag = nil
        return
      }
      pendingCompareScrollDrag = nil
      pane.scrollLeft = start.left - (pt.x - start.x)
      pane.scrollTop = start.top - (pt.y - start.y)
      if compareSyncs { scheduleParseMatchFromCompare() }
    }

    private func clearCompareSelection() {
      guard let pane = compareParsePane, let selection = window.getSelection(), !selection.isCollapsed else { return }
      if selection.containsNode(pane, allowPartialContainment: true) {
        selection.removeAllRanges()
      }
    }

    private func endComparePan() {
      pendingCompareOverlayDrag = (0, 0)
      pendingCompareScrollDrag = nil
      if comparePanMoveListener >= 0 { window.removeEventListener(.mousemove, comparePanMoveListener) }
      if comparePanUpListener >= 0 { window.removeEventListener(.mouseup, comparePanUpListener) }
      if comparePanBlurListener >= 0 { window.removeEventListener("blur", comparePanBlurListener) }
      comparePanMoveListener = -1
      comparePanUpListener = -1
      comparePanBlurListener = -1
      compareParsePane?.removeAttribute(data("dragging"))
    }

    private func compareZoomKey(_ event: Event) {
      guard !event.metaKey && !event.ctrlKey && !event.altKey else { return }
      guard !overlayFlipActive else { return }
      guard !codeShown, !parseDiffOverlayActive, !parseDiffOverlayLeaving, let pane = compareParsePane,
        let target = event.target, target.id == pane.id,
        let box = pane.getBoundingClientRect()
      else { return }
      let key = event.key
      if event.shiftKey && stringStartsWith(key, "Arrow") { return }
      let middle = (box.width / 2, box.height / 2)
      if frameDiffOverlayActive {
        guard compareOverlayRests else { return }
        if stringEquals(key, "+") || stringEquals(key, "=") {
          zoomCompareOverlay(by: ViewerZoom.wheelFactor(-ViewerZoom.wheelTravel), about: middle)
        } else if stringEquals(key, "-") {
          zoomCompareOverlay(by: ViewerZoom.wheelFactor(ViewerZoom.wheelTravel), about: middle)
        } else if stringEquals(key, "0") {
          fitCompareOverlay()
        } else if stringEquals(key, "ArrowLeft") {
          panCompareOverlay(by: ViewerZoom.wheelTravel, 0)
        } else if stringEquals(key, "ArrowRight") {
          panCompareOverlay(by: -ViewerZoom.wheelTravel, 0)
        } else if stringEquals(key, "ArrowUp") {
          panCompareOverlay(by: 0, ViewerZoom.wheelTravel)
        } else if stringEquals(key, "ArrowDown") {
          panCompareOverlay(by: 0, -ViewerZoom.wheelTravel)
        } else {
          return
        }
        event.preventDefault()
        event.stopPropagation()
        return
      }
      if reflowOn && stringStartsWith(key, "Arrow") { return }
      if stringEquals(key, "+") || stringEquals(key, "=") {
        zoomCompare(to: currentCompareZoom() * ViewerZoom.wheelFactor(-ViewerZoom.wheelTravel), about: middle)
      } else if stringEquals(key, "-") {
        zoomCompare(to: currentCompareZoom() * ViewerZoom.wheelFactor(ViewerZoom.wheelTravel), about: middle)
      } else if stringEquals(key, "0") {
        typedZoom = nil
        compareZoom = nil
        compareAtFit = false
        applyCompareZoom(about: nil)
        if compareSyncs { scheduleParseMatchFromCompare() }
      } else if stringEquals(key, "ArrowLeft") {
        pane.scrollLeft -= ViewerZoom.wheelTravel
      } else if stringEquals(key, "ArrowRight") {
        pane.scrollLeft += ViewerZoom.wheelTravel
      } else if stringEquals(key, "ArrowUp") {
        pane.scrollTop -= ViewerZoom.wheelTravel
      } else if stringEquals(key, "ArrowDown") {
        pane.scrollTop += ViewerZoom.wheelTravel
      } else {
        return
      }
      event.preventDefault()
      event.stopPropagation()
    }

    private func compareScrolled() {
      guard let pane = compareParsePane else { return }
      if restoreFitScroll(pane) {
        matchedCompareScroll = (0, 0)
        return
      }
      if let matched = matchedCompareScroll, abs(pane.scrollLeft - matched.x) <= 1, abs(pane.scrollTop - matched.y) <= 1 {
        return
      }
      if !reflowOn, !codeShown, !typedParse, !overlayOn, !overlayLeaving,
        lastCompareFitPaneSize.width > 0, lastCompareFitPaneSize.height > 0,
        let paneBox = pane.getBoundingClientRect(),
        abs(paneBox.width - lastCompareFitPaneSize.width) > 0.5
          || abs(paneBox.height - lastCompareFitPaneSize.height) > 0.5
      {
        return
      }
      matchedCompareScroll = nil
      if !reflowOn && !codeShown && !typedParse && !overlayOn && !overlayLeaving,
        let layer = shownCompareLayer()
      {
        detachedCompareCenter = capturePageCenter(layer: layer, in: pane)
      }
      if compareSyncs { scheduleParseMatchFromCompare() }
    }

    private func applyCompareZoom(about anchor: ViewerZoom.ScrollAnchor?, matching: Bool = false) {
      guard compareActive, !codeShown, let pane = compareParsePane, let layer = shownCompareLayer() else { return }
      if typedParse {
        setPaneAtFit(pane, false)
        let left = pane.scrollLeft, top = pane.scrollTop
        let previous = currentCompareZoom()
        let oldBox = layer.getBoundingClientRect(), paneBox = pane.getBoundingClientRect()
        restoreFlow(of: layer)
        for property in ["min-width", "min-height", "margin-inline-start"] {
          _ = layer.style.removeProperty(property)
        }
        let zoom = max(ViewerZoom.actualSize, min(maxZoom(fit: ViewerZoom.actualSize), typedZoom ?? ViewerZoom.actualSize))
        layer.style.setProperty("zoom", doubleToString(zoom))
        layer.setAttribute(data("zoom"), doubleToString(zoom))
        lastCompareFit = ViewerZoom.actualSize
        if let anchor, previous > 0, (abs(zoom - previous) > 1e-6 || anchor.moved), let oldBox, let paneBox,
          let newBox = layer.getBoundingClientRect()
        {
          let screen = screenScale(of: pane, box: paneBox)
          let point = anchor.contentPoint ?? ViewerZoom.pagePoint(
            offset: (oldBox.x - paneBox.x, oldBox.y - paneBox.y), screen: screen,
            anchor: anchor.from, zoom: previous)
          let scroll = ViewerZoom.pageScroll(
            fits: false, previous: (left, top), current: (pane.scrollLeft, pane.scrollTop),
            offset: (newBox.x - paneBox.x, newBox.y - paneBox.y), screen: screen,
            anchor: anchor.to, point: point, zoom: zoom)
          pane.scrollLeft = scroll.x
          pane.scrollTop = scroll.y
        } else {
          pane.scrollLeft = left
          pane.scrollTop = top
        }
        matchedCompareScroll = (pane.scrollLeft, pane.scrollTop)
        return
      }
      if !reflowOn {
        applyComparePageScale(layer, in: pane, about: anchor, matching: matching)
        return
      }
      setPaneAtFit(pane, false)
      restoreFlow(of: layer)
      guard let oldBox = layer.getBoundingClientRect(), let paneBox = pane.getBoundingClientRect() else { return }
      let previous = currentCompareZoom()
      let oldScroll = (x: pane.scrollLeft, y: pane.scrollTop)
      let screen = screenScale(of: pane, box: paneBox)
      let point = anchor?.contentPoint ?? ViewerZoom.pagePoint(
        offset: (oldBox.x - paneBox.x, oldBox.y - paneBox.y), screen: screen, anchor: anchor?.from, zoom: previous)
      let style = window.getComputedStyle(pane)
      let borderX = pixels(style.getPropertyValue("border-left-width")) + pixels(style.getPropertyValue("border-right-width"))
      let borderY = pixels(style.getPropertyValue("border-top-width")) + pixels(style.getPropertyValue("border-bottom-width"))
      let paddingX = pixels(style.getPropertyValue("padding-left")) + pixels(style.getPropertyValue("padding-right"))
      let paddingY = pixels(style.getPropertyValue("padding-top")) + pixels(style.getPropertyValue("padding-bottom"))
      let paneWidth = ViewerZoom.layoutFloor(paneBox.width / screen.x - borderX - paddingX)
      let paneHeight = ViewerZoom.layoutFloor(paneBox.height / screen.y - borderY - paddingY)
      guard paneWidth > 0, paneHeight > 0 else { return }
      pane.style.setProperty("overflow", "hidden")
      guard let box = layer.getBoundingClientRect(), box.width > 0, box.height > 0 else {
        _ = pane.style.removeProperty("overflow")
        return
      }
      let screenWidth = box.width / screen.x
      let verticalLayer = writingAxis(of: layer).isVertical
      guard let reflowed = reflowedFit(layer, paneHeight: paneHeight, width: screenWidth) else {
        _ = pane.style.removeProperty("overflow")
        return
      }
      let fit = reflowed
      var zoom = (anchor == nil && (compareAtFit ?? true))
        ? fit : max(fit, min(maxZoom(fit: fit), compareZoom ?? ViewerZoom.actualSize))
      let across = reflowedWidthFit(
        layer, at: zoom, screenWidth: screenWidth, screenHeight: verticalLayer ? paneHeight : nil)
      zoom = min(zoom, across)
      let finalFit = min(fit, across)
      if anchor != nil && compareAtFit != nil {
        compareZoom = zoom
        compareAtFit = zoom <= finalFit
      }
      setReflowedZoom(layer, zoom, width: screenWidth, height: verticalLayer ? paneHeight : nil)
      layer.setAttribute(data("zoom"), doubleToString(zoom))
      _ = pane.style.removeProperty("overflow")
      let roomWidth = pane.clientWidth > 0 ? min(pane.clientWidth - paddingX, paneWidth) : paneWidth
      let roomHeight = pane.clientHeight > 0 ? min(pane.clientHeight - paddingY, paneHeight) : paneHeight
      if let page = layer.closest(".tei-page") {
        page.style.setProperty("min-width", stringJoin([doubleToString(roomWidth), "px"], separator: ""))
        page.style.setProperty("min-height", stringJoin([doubleToString(roomHeight), "px"], separator: ""))
      }
      if verticalLayer && abs(roomHeight - paneHeight) > 0.25 {
        setReflowedZoom(layer, zoom, width: screenWidth, height: roomHeight)
      }
      lastCompareFit = finalFit
      positionPage(in: pane, layer: layer, paneBox: paneBox, screen: screen,
        anchor: anchor?.to, point: point, zoom: zoom, fits: zoom <= finalFit, oldScroll: oldScroll)
      matchedCompareScroll = (pane.scrollLeft, pane.scrollTop)
    }

    private func applyComparePageScale(
      _ layer: DOM.Element, in pane: DOM.Element,
      about anchor: ViewerZoom.ScrollAnchor?, matching: Bool
    ) {
      compareOverlayPanState = nil
      if let parent = layer.parentElement, stringEquals(parent.getAttribute(data("page-scale")) ?? "", "true") {
        if !stringIsEmpty(parent.style.getPropertyValue("transform")) {
          _ = parent.style.removeProperty("transform")
          _ = parent.style.removeProperty("transform-origin")
        }
      }
      guard let oldBox = layer.getBoundingClientRect(), let paneBox = pane.getBoundingClientRect(),
        let parent = layer.parentElement else { return }
      let previous = currentCompareZoom()
      let oldScroll = (x: pane.scrollLeft, y: pane.scrollTop)
      let existing = stringEquals(parent.getAttribute(data("page-scale")) ?? "", "true")
      let screen = screenScale(of: pane, box: paneBox)
      let point = anchor?.contentPoint ?? ViewerZoom.pagePoint(
        offset: (oldBox.x - paneBox.x, oldBox.y - paneBox.y), screen: screen, anchor: anchor?.from, zoom: previous)
      let style = window.getComputedStyle(pane)
      let borderLeft = pixels(style.getPropertyValue("border-left-width"))
      let borderRight = pixels(style.getPropertyValue("border-right-width"))
      let borderTop = pixels(style.getPropertyValue("border-top-width"))
      let borderBottom = pixels(style.getPropertyValue("border-bottom-width"))
      let paddingLeft = pixels(style.getPropertyValue("padding-left"))
      let paddingRight = pixels(style.getPropertyValue("padding-right"))
      let paddingTop = pixels(style.getPropertyValue("padding-top"))
      let paddingBottom = pixels(style.getPropertyValue("padding-bottom"))
      let paneWidth = ViewerZoom.layoutFloor(paneBox.width / screen.x - borderLeft - borderRight - paddingLeft - paddingRight)
      let paneHeight = ViewerZoom.layoutFloor(paneBox.height / screen.y - borderTop - borderBottom - paddingTop - paddingBottom)
      guard paneWidth > 0, paneHeight > 0 else { return }
      let restoreCenter: (x: Double, y: Double)?
      if anchor == nil && !matching {
        if let saved = detachedCompareCenter, saved.layerID == layer.id {
          restoreCenter = (saved.centerX, saved.centerY)
        } else if existing, lastCompareFitPaneSize.width > 0, lastCompareFitPaneSize.height > 0,
          let captured = ViewerZoom.DetachedPageCenter.capture(
            layerID: layer.id,
            offset: (oldBox.x - paneBox.x, oldBox.y - paneBox.y),
            extent: (oldBox.width, oldBox.height),
            screen: screen,
            inset: (pane.clientLeft, pane.clientTop),
            viewport: (
              max(0, lastCompareFitPaneSize.width / screen.x - borderLeft - borderRight),
              max(0, lastCompareFitPaneSize.height / screen.y - borderTop - borderBottom)
            ))
        {
          restoreCenter = (captured.centerX, captured.centerY)
        } else {
          restoreCenter = nil
        }
      } else {
        restoreCenter = nil
      }
      let scaleBox: DOM.Element
      if existing {
        scaleBox = parent
        scaleBox.style.display(.block)
      } else {
        scaleBox = document.createElement(.div)
        scaleBox.setAttribute(data("page-scale"), "true")
        scaleBox.style.setProperty("position", "relative")
        scaleBox.style.setProperty("flex-shrink", "0")
        scaleBox.style.setProperty("overflow", "visible")
        parent.insertBefore(scaleBox, layer)
        scaleBox.appendChild(layer)
      }
      let ratio = frameIndex < frameWidths.count && frameIndex < frameHeights.count
        && frameWidths[frameIndex] > 0 && frameHeights[frameIndex] > 0
        ? Double(frameWidths[frameIndex]) / Double(frameHeights[frameIndex]) : 0.75
      let natural: (width: Double, height: Double)
      let leftOverhang: Double
      if existing && compareFittedLeaf.layerID == layer.id && compareFittedLeaf.width > 0 && compareFittedLeaf.height > 0
        && abs(layer.offsetWidth - compareFittedLeaf.width) <= 1 && abs(layer.offsetHeight - compareFittedLeaf.height) <= 1
        && stringEquals(layer.style.getPropertyValue("position"), "absolute")
        && stringEquals(layer.style.getPropertyValue("zoom"), "1")
      {
        natural = (compareFittedLeaf.width, compareFittedLeaf.height)
        leftOverhang = compareFittedLeafLeftOverhang
      } else {
        setPaneAtFit(pane, true)
        layer.style.setProperty("zoom", "1")
        layer.style.setProperty("position", "absolute")
        layer.style.setProperty("inset", "0 auto auto 0")
        layer.style.setProperty("margin-inline-start", "0")
        if stringEquals(layer.getAttribute(data("type-area")) ?? "", "true") {
          _ = layer.style.removeProperty("min-width")
          _ = layer.style.removeProperty("min-height")
        } else {
          layer.style.setProperty("min-width", "640px")
          layer.style.setProperty("min-height", stringJoin([doubleToString(640 / ratio), "px"], separator: ""))
        }
        layer.style.setProperty("transform-origin", "top left")
        layer.style.setProperty("transform", "none")
        guard let shown = layer.getBoundingClientRect(), shown.width > 0, shown.height > 0 else { return }
        natural = (width: shown.width / screen.x, height: shown.height / screen.y)
        leftOverhang = measuredLeftOverhang(of: layer, box: shown, screenX: screen.x)
        compareFittedLeaf = (layer.id, natural.width, natural.height)
        compareFittedLeafLeftOverhang = leftOverhang
      }
      watchCompareLeaf(layer)
      let fit = containFit(width: natural.width + leftOverhang, height: natural.height, paneWidth: paneWidth, paneHeight: paneHeight)
      let blank = anchor == nil && !hasParseContent(layer)
      let span = max(natural.width, natural.height)
      let inherited = capturedZoomBeforeOverlay()
      let inheritedForFit: (zoom: Double?, atFit: Bool) =
        inherited.atFit ? (nil, true) : (inherited.scale.map { fit * $0 }, false)
      let resting = blank ? fit : ViewerZoom.pageZoom(
        requested: compareZoom, atFit: compareAtFit, inherited: inheritedForFit,
        fit: fit, maximum: maxZoom(fit: fit), previous: previous, span: span, anchored: anchor != nil)
      let settled = anchor == nil && (previous - fit) * span >= 1 && abs(resting - previous) * span < 1
      let zoom = settled ? previous : resting
      let scaleBoxWidth = ViewerZoom.layoutFloor(natural.width * zoom)
      let scaleBoxHeight = ViewerZoom.layoutFloor(natural.height * zoom)
      let minMarginX = ViewerZoom.scaleBoxMinMarginX(leftOverhang: leftOverhang, zoom: zoom)
      scaleBox.style.setProperty("width", stringJoin([doubleToString(scaleBoxWidth), "px"], separator: ""))
      scaleBox.style.setProperty("height", stringJoin([doubleToString(scaleBoxHeight), "px"], separator: ""))
      layer.style.setProperty("transform", stringJoin(["scale(", doubleToString(zoom), ")"], separator: ""))
      let fitsPane = scaleBoxWidth + minMarginX <= paneWidth && scaleBoxHeight <= paneHeight
      setPaneAtFit(pane, fitsPane)
      let centerWidth: Double
      let centerHeight: Double
      if fitsPane {
        centerWidth = paneWidth
        centerHeight = paneHeight
      } else {
        centerWidth = pane.clientWidth > 0 ? min(paneWidth, pane.clientWidth - paddingLeft - paddingRight) : paneWidth
        centerHeight = pane.clientHeight > 0 ? min(paneHeight, pane.clientHeight - paddingTop - paddingBottom) : paneHeight
      }
      let marginX = ViewerZoom.scaleBoxHorizontalMargin(
        scaleBoxWidth: scaleBoxWidth, centerWidth: centerWidth, minMarginX: minMarginX)
      scaleBox.style.setProperty("margin-inline-start", stringJoin([doubleToString(marginX), "px"], separator: ""))
      scaleBox.style.setProperty(
        "margin-block-start",
        stringJoin([doubleToString(ViewerZoom.layoutFloor(max(0, (centerHeight - scaleBoxHeight) / 2))), "px"], separator: ""))
      layer.setAttribute(data("zoom"), doubleToString(zoom))
      lastCompareFit = fit
      lastCompareFitPaneSize = (paneBox.width, paneBox.height)
      if !blank && anchor != nil && compareAtFit != nil {
        compareZoom = zoom
        compareAtFit = zoom <= fit
      }
      positionPage(in: pane, layer: layer, paneBox: paneBox, screen: screen,
        anchor: anchor?.to, point: point, zoom: zoom, fits: fitsPane, oldScroll: oldScroll,
        restoreCenter: !matching ? restoreCenter : nil)
      if anchor != nil && !blank {
        if fitsPane {
          detachedCompareCenter = nil
        } else {
          detachedCompareCenter = capturePageCenter(layer: layer, in: pane)
        }
      } else if anchor == nil && !matching && !fitsPane {
        if detachedCompareCenter?.layerID != layer.id, let restoreCenter {
          detachedCompareCenter = ViewerZoom.DetachedPageCenter(
            layerID: layer.id, centerX: restoreCenter.x, centerY: restoreCenter.y)
        }
      }
      matchedCompareScroll = (pane.scrollLeft, pane.scrollTop)
    }

    // Arrow keys and drag handlers can scroll an overflow:hidden pane
    // after it has already reached fit, into the unscaled layout bounds.
    private func restoreFitScroll(_ pane: DOM.Element) -> Bool {
      guard !reflowOn, !codeShown, !typedParse, !overlayOn, !overlayLeaving,
        stringEquals(pane.getAttribute(data("at-fit")) ?? "", "true") else { return false }
      if pane.scrollLeft != 0 { pane.scrollLeft = 0 }
      if pane.scrollTop != 0 { pane.scrollTop = 0 }
      return true
    }

    private func positionPage(
      in pane: DOM.Element, layer: DOM.Element, paneBox: DOM.Rect, screen: (x: Double, y: Double),
      anchor: (x: Double, y: Double)?, point: (Double, Double)?, zoom: Double, fits: Bool,
      oldScroll: (x: Double, y: Double),
      restoreCenter: (x: Double, y: Double)? = nil
    ) {
      // overflow:hidden still accepts programmatic scrolls into a scaled
      // layer's untransformed bounds. Fit always wins over the old anchor.
      let box = (anchor == nil && restoreCenter == nil) ? nil : layer.getBoundingClientRect()
      let axes: (x: ViewerZoom.PageAxis, y: ViewerZoom.PageAxis)?
      if anchor == nil, !fits, restoreCenter != nil, let box {
        axes = pageAxes(in: pane, paneBox: paneBox, box: box)
      } else {
        axes = nil
      }
      let scroll = ViewerZoom.pageScroll(
        fits: fits, previous: oldScroll, current: (pane.scrollLeft, pane.scrollTop),
        offset: anchor == nil ? nil : box.map { ($0.x - paneBox.x, $0.y - paneBox.y) }, screen: screen,
        anchor: anchor, point: point, zoom: zoom,
        restoreCenter: restoreCenter, axes: axes)
      pane.scrollLeft = scroll.x
      pane.scrollTop = scroll.y
    }

    private func pageAxes(in pane: DOM.Element, paneBox: DOM.Rect, box: DOM.Rect)
      -> (x: ViewerZoom.PageAxis, y: ViewerZoom.PageAxis)
    {
      let screen = screenScale(of: pane, box: paneBox)
      return (
        .init(offset: box.x - paneBox.x, extent: box.width, screenScale: screen.x,
              inset: pane.clientLeft, viewport: pane.clientWidth),
        .init(offset: box.y - paneBox.y, extent: box.height, screenScale: screen.y,
              inset: pane.clientTop, viewport: pane.clientHeight))
    }

    private func parseRegionForCompare() -> ViewerZoom.Region? {
      guard let pane = parsePane, let layer = shownLayer(), let box = layer.getBoundingClientRect(),
        let paneBox = pane.getBoundingClientRect(), box.width > 0, box.height > 0, lastFit > 0
      else { return nil }
      let zoom = parseDouble(layer.getAttribute(data("zoom")) ?? "") ?? ViewerZoom.actualSize
      let axes = pageAxes(in: pane, paneBox: paneBox, box: box)
      return .init(
        centerX: axes.x.center, centerY: axes.y.center,
        scale: zoom / lastFit, maxScale: maxZoom(fit: lastFit) / lastFit)
    }

    private func compareRegion() -> ViewerZoom.Region? {
      guard let pane = compareParsePane, let layer = shownCompareLayer(), let box = layer.getBoundingClientRect(),
        let paneBox = pane.getBoundingClientRect(), box.width > 0, box.height > 0, lastCompareFit > 0
      else { return nil }
      let zoom = parseDouble(layer.getAttribute(data("zoom")) ?? "") ?? ViewerZoom.actualSize
      let axes = pageAxes(in: pane, paneBox: paneBox, box: box)
      return .init(
        centerX: axes.x.center, centerY: axes.y.center,
        scale: zoom / lastCompareFit, maxScale: maxZoom(fit: lastCompareFit) / lastCompareFit)
    }

    private func scheduleCompareMatch() {
      compareMatch.enqueue(.parse)
      queueCompareSync()
    }

    private func scheduleParseMatchFromCompare() {
      compareMatch.enqueue(.peer(nil))
      queueCompareSync()
    }

    private func queueCompareSync() {
      if compareSyncQueued { return }
      compareSyncQueued = true
      _ = window.requestAnimationFrame { [self] in
        self.compareSyncQueued = false
        self.applyPendingCompareMatch()
      }
    }

    private func applyPendingCompareMatch() {
      guard let source = compareMatch.take(), compareSyncs else { return }
      switch source {
      case .parse: matchCompareToParse()
      case .peer: matchParseToCompare()
      }
    }

    private func matchCompareToParse() {
      guard compareSyncs, let region = parseRegionForCompare(),
        let pane = compareParsePane, let layer = shownCompareLayer()
      else { return }
      if !hasParseContent(layer) { return }
      let targetAtFit = region.scale <= Self.wholeScale
      let targetZoom = targetAtFit ? lastCompareFit : max(lastCompareFit, min(maxZoom(fit: lastCompareFit), lastCompareFit * region.scale))
      let hasScaleBox = stringEquals(layer.parentElement?.getAttribute(data("page-scale")) ?? "", "true")
      if targetAtFit {
        compareZoom = nil
        compareAtFit = true
      } else {
        compareZoom = targetZoom
        compareAtFit = targetZoom <= lastCompareFit
      }
      if reflowOn || typedParse || !hasScaleBox || lastCompareFit <= 0 || !layer.hasAttribute(data("zoom"))
        || abs(targetZoom - currentCompareZoom()) >= 1e-4
      {
        applyCompareZoom(about: nil, matching: true)
      }
      guard let box = layer.getBoundingClientRect(), let paneBox = pane.getBoundingClientRect() else { return }
      let axes = pageAxes(in: pane, paneBox: paneBox, box: box)
      pane.scrollLeft = targetAtFit ? 0 : axes.x.scroll(to: region.centerX, current: pane.scrollLeft)
      pane.scrollTop = targetAtFit ? 0 : axes.y.scroll(to: region.centerY, current: pane.scrollTop)
      matchedCompareScroll = (pane.scrollLeft, pane.scrollTop)
      detachedCompareCenter = targetAtFit
        ? nil : ViewerZoom.DetachedPageCenter(layerID: layer.id, centerX: region.centerX, centerY: region.centerY)
    }

    private func matchParseToCompare() {
      guard compareSyncs, let region = compareRegion(),
        let pane = parsePane, let layer = shownLayer()
      else { return }
      if !hasParseContent(layer) { return }
      let targetAtFit = region.scale <= Self.wholeScale
      let targetZoom = targetAtFit ? lastFit : max(lastFit, min(maxZoom(fit: lastFit), lastFit * region.scale))
      let hasScaleBox = stringEquals(layer.parentElement?.getAttribute(data("page-scale")) ?? "", "true")
      if targetAtFit {
        setZoomScale(nil, atFit: true)
      } else {
        setZoomScale(region.scale, atFit: false)
      }
      if reflowOn || typedLayerShown || codeLayerShown || !hasScaleBox || lastFit <= 0 || !layer.hasAttribute(data("zoom"))
        || abs(targetZoom - currentZoom()) >= 1e-4
      {
        applyZoom(about: nil, matching: true)
      }
      guard let box = layer.getBoundingClientRect(), let paneBox = pane.getBoundingClientRect() else { return }
      let axes = pageAxes(in: pane, paneBox: paneBox, box: box)
      pane.scrollLeft = targetAtFit ? 0 : axes.x.scroll(to: region.centerX, current: pane.scrollLeft)
      pane.scrollTop = targetAtFit ? 0 : axes.y.scroll(to: region.centerY, current: pane.scrollTop)
      matchedScroll = (pane.scrollLeft, pane.scrollTop)
      detachedParseCenter = targetAtFit
        ? nil : ViewerZoom.DetachedPageCenter(layerID: layer.id, centerX: region.centerX, centerY: region.centerY)
    }

    private func navigate(_ delta: Int) {
      guard let targetIndex = navigation.relativeTarget(
        currentFrameIndex: frameIndex,
        delta: delta,
        serviceCount: pages.count,
        manifestPending: manifestPending,
        pagesInitialized: pagesInitialized,
        parseFollowsFrame: parseFollowsFrame)
      else { return }
      requestNavigation(
        ArtifactNavigationTarget(serviceID: "", canvasIndex: targetIndex, requestedAtGeneration: manifestGeneration),
        source: .manual,
        mismatch: .clampCanvasIndex)
    }

    }
  }
#endif
