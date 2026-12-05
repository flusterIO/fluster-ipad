//
//  pdf_document_view_controller.swift
//  FlusterSwift
//
//  Created by Andrew on 12/4/26.
//

import FlusterData
import PDFKit
import PaperKit
import PencilKit

#if os(macOS)
  import AppKit
  typealias PdfPlatformViewController = NSViewController
  typealias PdfPlatformView = NSView
#else
  import UIKit
  typealias PdfPlatformViewController = UIViewController
  typealias PdfPlatformView = UIView
#endif

/// A PDF with PaperKit markup on its pages.
///
/// PDFKit shows the document and, through `PDFPageOverlayViewProvider`, asks for a view to lay
/// over each page as it scrolls into view. Each overlay hosts a `PaperMarkupViewController` whose
/// canvas is the page's size, locked to the page's zoom, so markup stays attached to the page.
/// Overlays are only made for pages on screen and are torn down (after saving) when they leave.
///
/// - **Markup mode** (`setMarkingUp`) makes the canvases editable and shows Apple's tools: the
///   PencilKit tool picker with an insert button for `MarkupEditViewController` on iPad, and
///   `MarkupToolbarViewController` on the Mac. The tools follow the page on screen.
/// - **Show markup** (`setShowsMarkup`) hides or shows every overlay. Hidden overlays stay
///   loaded, so turning markup back on is instant.
/// - Markup from a newer PaperKit can't be loaded; its page shows the stored thumbnail instead.
@MainActor
final class PdfDocumentViewController: PdfPlatformViewController {
  #if os(macOS)
    let pdfView = FlusterPDFView()
  #else
    let pdfView = PDFView()
  #endif
  let controller: PdfViewController
  let store: PdfMarkupStore
  /// Reports whether any page on screen has markup from a newer PaperKit.
  var onNewerMarkupChange: ((Bool) -> Void)?

  /// The features every canvas and insertion menu offers. One set for all, as Apple advises.
  private let featureSet: FeatureSet = {
    var features = FeatureSet.latest
    // HDR inks, matched on the tool picker below.
    features.colorMaximumLinearExposure = 4
    return features
  }()
  private var overlays: [Int: PdfPageOverlay] = [:]
  private var pagesWithNewerMarkup: Set<Int> = [] {
    didSet {
      if pagesWithNewerMarkup.isEmpty != oldValue.isEmpty {
        onNewerMarkupChange?(!pagesWithNewerMarkup.isEmpty)
      }
    }
  }
  private(set) var isMarkingUp = false
  private(set) var showsMarkup = true
  /// The canvas the tools act on: the page on screen, or the one last drawn on.
  private weak var activePaper: PaperMarkupViewController?

  #if os(iOS)
    private let toolPicker = PKToolPicker()
    /// The tool picker's + button, which opens the insertion menu.
    private lazy var insertItem = UIBarButtonItem(
      image: UIImage(systemName: "plus"), style: .plain, target: self,
      action: #selector(presentInsertMenu))
  #else
    private var toolbar: MarkupToolbarViewController?
  #endif

  init(controller: PdfViewController, store: PdfMarkupStore) {
    self.controller = controller
    self.store = store
    super.init(nibName: nil, bundle: nil)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  // MARK: Lifecycle

  #if os(macOS)
    override func loadView() {
      view = NSView()
    }
  #endif

  override func viewDidLoad() {
    super.viewDidLoad()
    pdfView.displayMode = .singlePageContinuous
    pdfView.displayDirection = .vertical
    pdfView.autoScales = true
    pdfView.displaysPageBreaks = true
    #if os(iOS)
      pdfView.pageShadowsEnabled = true
      pdfView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
      toolPicker.colorMaximumLinearExposure = featureSet.colorMaximumLinearExposure
      toolPicker.accessoryItem = insertItem
    #else
      pdfView.autoresizingMask = [.width, .height]
    #endif
    pdfView.frame = view.bounds
    view.addSubview(pdfView)
    // Must be set before the document, or PDFKit never asks for overlays.
    pdfView.pageOverlayViewProvider = self
    NotificationCenter.default.addObserver(
      self, selector: #selector(pageChanged(_:)), name: .PDFViewPageChanged, object: pdfView)
    NotificationCenter.default.addObserver(
      self, selector: #selector(selectionChanged(_:)), name: .PDFViewSelectionChanged,
      object: pdfView)
    #if os(macOS)
      pdfView.extraMenuItems = { [weak self] in self?.quoteMenuItems() ?? [] }
    #endif
  }

  /// Shows `document`, opening on `initialPage` the first time.
  func show(document: PDFDocument, initialPage: Int) {
    guard pdfView.document !== document else { return }
    for overlay in overlays.values {
      tearDown(overlay)
    }
    overlays.removeAll()
    pagesWithNewerMarkup.removeAll()
    pdfView.document = document
    pdfView.autoScales = true
    controller.attach(pdfView, host: self)
    if initialPage > 0 {
      // After the first layout, which is when PDFView can scroll to a page.
      Task { @MainActor [weak self] in
        self?.controller.goToPage(initialPage)
      }
    }
  }

  /// Saves every page with unsaved markup. Call when the viewer goes away.
  func finishEditing() {
    let store = store
    Task { await store.saveAll() }
  }

  // MARK: Modes

  func setShowsMarkup(_ shows: Bool) {
    guard shows != showsMarkup else { return }
    showsMarkup = shows
    if !shows && isMarkingUp {
      setMarkingUp(false)
    }
    overlays.values.forEach(applyState)
  }

  func setMarkingUp(_ on: Bool) {
    let on = on && showsMarkup
    guard on != isMarkingUp else { return }
    isMarkingUp = on
    pdfView.isInMarkupMode = on
    if on {
      // Blank pages on screen get a canvas now, so they can be drawn on.
      for overlay in overlays.values where overlay.paper == nil && !overlay.hasNewerMarkup {
        attachPaper(to: overlay, markup: blankMarkup(for: overlay))
      }
    }
    overlays.values.forEach(applyState)
    if on {
      activateCurrentPage(makeFirstResponder: true)
      #if os(macOS)
        showToolbar()
      #endif
    } else {
      deactivateTools()
      finishEditing()
    }
  }

  /// Deletes the markup on every page.
  func clearAllMarkup() {
    store.clearAll()
    for overlay in overlays.values {
      removeThumbnail(from: overlay)
      if let paper = overlay.paper {
        let blank = blankMarkup(for: overlay)
        overlay.appliedMarkup = blank
        paper.markup = blank
      }
    }
    pagesWithNewerMarkup.removeAll()
  }

  /// Shows edits that arrived from another device on the pages on screen.
  func refreshFromStore() {
    for overlay in overlays.values {
      guard let change = store.externalChange(forPage: overlay.pageIndex) else { continue }
      show(change, on: overlay)
    }
  }

  func flattenedPDF() async -> Data? {
    guard let document = pdfView.document else { return nil }
    return await store.flattenedPDF(document: document)
  }

  // MARK: Overlays

  private func show(_ content: PdfMarkupStore.PageContent, on overlay: PdfPageOverlay) {
    switch content {
      case .markup(let markup):
        removeThumbnail(from: overlay)
        if let paper = overlay.paper {
          overlay.appliedMarkup = markup
          paper.markup = markup
        } else {
          attachPaper(to: overlay, markup: markup)
        }
      case .none:
        removeThumbnail(from: overlay)
        if let paper = overlay.paper {
          let blank = blankMarkup(for: overlay)
          overlay.appliedMarkup = blank
          paper.markup = blank
        } else if isMarkingUp {
          attachPaper(to: overlay, markup: blankMarkup(for: overlay))
        }
      case .newer(let thumbnail):
        detachPaper(from: overlay)
        showThumbnail(thumbnail, on: overlay)
    }
    applyState(overlay)
  }

  private func blankMarkup(for overlay: PdfPageOverlay) -> PaperMarkup {
    var markup = PaperMarkup(bounds: CGRect(origin: .zero, size: overlay.pageSize))
    // The PDF page shows through.
    if #available(macOS 27.0, iOS 27.0, *) {
      markup.backgroundColor = CGColor(gray: 0, alpha: 0)
    }
    return markup
  }

  private func attachPaper(to overlay: PdfPageOverlay, markup: PaperMarkup) {
    let paper = PaperMarkupViewController(markup: markup, supportedFeatureSet: featureSet)
    paper.delegate = self
    overlay.appliedMarkup = markup
    addChild(paper)
    paper.view.frame = overlay.container.bounds
    #if os(iOS)
      paper.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
      paper.view.backgroundColor = .clear
      paper.view.isOpaque = false
    #else
      paper.view.autoresizingMask = [.width, .height]
      paper.view.wantsLayer = true
      paper.view.layer?.backgroundColor = .clear
    #endif
    overlay.container.addSubview(paper.view)
    #if os(iOS)
      paper.didMove(toParent: self)
      toolPicker.addObserver(paper)
    #endif
    overlay.paper = paper
    overlay.fittedWidth = nil
    fit(overlay)
  }

  private func detachPaper(from overlay: PdfPageOverlay) {
    guard let paper = overlay.paper else { return }
    if activePaper === paper {
      deactivateTools()
    }
    #if os(iOS)
      toolPicker.removeObserver(paper)
      paper.willMove(toParent: nil)
    #endif
    paper.view.removeFromSuperview()
    paper.removeFromParent()
    overlay.paper = nil
    overlay.appliedMarkup = nil
  }

  private func showThumbnail(_ image: CGImage?, on overlay: PdfPageOverlay) {
    removeThumbnail(from: overlay)
    pagesWithNewerMarkup.insert(overlay.pageIndex)
    guard let image else { return }
    #if os(iOS)
      let imageView = UIImageView(image: UIImage(cgImage: image))
      imageView.contentMode = .scaleToFill
      imageView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    #else
      let imageView = NSImageView(
        image: NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height)))
      imageView.imageScaling = .scaleAxesIndependently
      imageView.autoresizingMask = [.width, .height]
    #endif
    imageView.frame = overlay.container.bounds
    overlay.container.addSubview(imageView)
    overlay.thumbnailView = imageView
  }

  private func removeThumbnail(from overlay: PdfPageOverlay) {
    overlay.thumbnailView?.removeFromSuperview()
    overlay.thumbnailView = nil
    pagesWithNewerMarkup.remove(overlay.pageIndex)
  }

  private func tearDown(_ overlay: PdfPageOverlay) {
    detachPaper(from: overlay)
    removeThumbnail(from: overlay)
    overlay.container.onLayout = nil
  }

  /// Locks the canvas to the page: its zoom is fixed at the scale that fits the page's width to
  /// the overlay, so PDFKit alone scrolls and zooms.
  private func fit(_ overlay: PdfPageOverlay) {
    guard let paper = overlay.paper, overlay.pageSize.width > 0 else { return }
    let width = overlay.container.bounds.width
    guard width > 0, width != overlay.fittedWidth else { return }
    overlay.fittedWidth = width
    let scale = width / overlay.pageSize.width
    paper.zoomRange = scale...scale
    paper.setContentVisibleFrame(CGRect(origin: .zero, size: overlay.pageSize), animated: false)
  }

  private func applyState(_ overlay: PdfPageOverlay) {
    overlay.container.isHidden = !showsMarkup
    overlay.container.setInteractive(isMarkingUp && showsMarkup && overlay.paper != nil)
    overlay.paper?.isEditable = isMarkingUp
  }

  private func overlay(for paper: PaperMarkupViewController) -> PdfPageOverlay? {
    overlays.values.first { $0.paper === paper }
  }

  // MARK: Tools

  @objc private func selectionChanged(_ notification: Notification) {
    controller.selectionChanged()
  }

  #if os(macOS)
    /// Add Quote to Note and Copy as Quote, at the top of the PDF's context menu while text is
    /// selected.
    private func quoteMenuItems() -> [NSMenuItem] {
      controller.selectionChanged()
      guard controller.selectedQuote != nil else { return [] }
      let add = NSMenuItem(
        title: "Add Quote to Note", action: #selector(addQuoteFromMenu(_:)), keyEquivalent: "")
      add.target = self
      add.image = NSImage(systemSymbolName: "text.quote", accessibilityDescription: nil)
      let copy = NSMenuItem(
        title: "Copy as Quote", action: #selector(copyQuoteFromMenu(_:)), keyEquivalent: "")
      copy.target = self
      copy.image = NSImage(systemSymbolName: "doc.on.doc", accessibilityDescription: nil)
      return [add, copy]
    }

    @objc private func addQuoteFromMenu(_ sender: Any?) {
      controller.onQuoteAction?(.addToNote)
    }

    @objc private func copyQuoteFromMenu(_ sender: Any?) {
      controller.onQuoteAction?(.copy)
    }
  #endif

  @objc private func pageChanged(_ notification: Notification) {
    controller.pageChanged()
    if isMarkingUp {
      activateCurrentPage(makeFirstResponder: true)
    }
  }

  /// Points the tools at the canvas of the page on screen.
  private func activateCurrentPage(makeFirstResponder: Bool) {
    guard let page = pdfView.currentPage, let document = pdfView.document else { return }
    let index = document.index(for: page)
    guard let overlay = overlays[index] else { return }
    if overlay.paper == nil && !overlay.hasNewerMarkup {
      attachPaper(to: overlay, markup: blankMarkup(for: overlay))
      applyState(overlay)
    }
    if let paper = overlay.paper {
      activate(paper, makeFirstResponder: makeFirstResponder)
    }
  }

  private func activate(_ paper: PaperMarkupViewController, makeFirstResponder: Bool) {
    let previous = activePaper
    guard previous !== paper else { return }
    if let previous {
      // The tools stay as they were: same pen, same color.
      paper.drawingTool = previous.drawingTool
    }
    activePaper = paper
    #if os(iOS)
      if let previous {
        toolPicker.setVisible(false, forFirstResponder: previous)
      }
      toolPicker.setVisible(true, forFirstResponder: paper)
      if makeFirstResponder {
        paper.becomeFirstResponder()
      }
    #else
      toolbar?.delegate = paper
      if makeFirstResponder {
        view.window?.makeFirstResponder(paper.view)
      }
    #endif
  }

  private func deactivateTools() {
    #if os(iOS)
      if let paper = activePaper {
        toolPicker.setVisible(false, forFirstResponder: paper)
        paper.resignFirstResponder()
      }
      if presentedViewController is MarkupEditViewController {
        dismiss(animated: true)
      }
    #else
      hideToolbar()
    #endif
    activePaper = nil
  }

  #if os(iOS)
    /// The insertion menu (shapes, text, signatures, images, …) for the canvas in use.
    @objc private func presentInsertMenu() {
      guard let paper = activePaper else { return }
      let menu = MarkupEditViewController(supportedFeatureSet: featureSet)
      menu.delegate = paper
      menu.modalPresentationStyle = .popover
      menu.popoverPresentationController?.barButtonItem = insertItem
      present(menu, animated: true)
    }
  #else
    /// Apple's markup toolbar, floating at the top of the document.
    private func showToolbar() {
      guard toolbar == nil else { return }
      let bar = MarkupToolbarViewController(supportedFeatureSet: featureSet)
      bar.delegate = activePaper
      addChild(bar)
      bar.view.translatesAutoresizingMaskIntoConstraints = false
      view.addSubview(bar.view)
      NSLayoutConstraint.activate([
        bar.view.topAnchor.constraint(equalTo: view.topAnchor, constant: 12),
        bar.view.centerXAnchor.constraint(equalTo: view.centerXAnchor),
        bar.view.leadingAnchor.constraint(greaterThanOrEqualTo: view.leadingAnchor, constant: 12),
        bar.view.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: -12)
      ])
      toolbar = bar
    }

    private func hideToolbar() {
      guard let bar = toolbar else { return }
      bar.view.removeFromSuperview()
      bar.removeFromParent()
      toolbar = nil
    }
  #endif
}

// MARK: - PDFKit overlays

extension PdfDocumentViewController: @preconcurrency PDFPageOverlayViewProvider {
  func pdfView(_ view: PDFView, overlayViewFor page: PDFPage) -> PdfPlatformView? {
    guard let document = view.document else { return nil }
    let index = document.index(for: page)
    if let existing = overlays[index] {
      return existing.container
    }
    let overlay = PdfPageOverlay(
      pageIndex: index, pageSize: PdfMarkupRendering.displaySize(of: page, box: view.displayBox))
    overlay.container.onLayout = { [weak self, weak overlay] in
      guard let self, let overlay else { return }
      self.fit(overlay)
    }
    overlays[index] = overlay
    show(store.content(forPage: index), on: overlay)
    if isMarkingUp && activePaper == nil {
      // Markup mode began before any page was on screen: point the tools at the page once
      // PDFKit has placed its overlay.
      Task { @MainActor [weak self] in
        self?.activateCurrentPage(makeFirstResponder: true)
      }
    }
    return overlay.container
  }

  func pdfView(_ pdfView: PDFView, willEndDisplayingOverlayView overlayView: PdfPlatformView, for page: PDFPage) {
    guard let index = pdfView.document?.index(for: page),
      let overlay = overlays.removeValue(forKey: index)
    else { return }
    // Saved before the canvas goes; the store keeps it in memory until then.
    let store = store
    Task { await store.save(pageIndex: index) }
    tearDown(overlay)
    pagesWithNewerMarkup.remove(index)
  }
}

// MARK: - PaperKit

extension PdfDocumentViewController: @preconcurrency PaperMarkupViewController.Delegate {
  func paperMarkupViewControllerDidChangeMarkup(_ paperMarkupViewController: PaperMarkupViewController) {
    guard let overlay = overlay(for: paperMarkupViewController),
      let markup = paperMarkupViewController.markup
    else { return }
    // Markup set from the store (another device's edit, Clear All) isn't a new edit.
    guard markup != overlay.appliedMarkup else { return }
    overlay.appliedMarkup = markup
    store.markupChanged(markup, pageIndex: overlay.pageIndex, pageSize: overlay.pageSize)
  }

  func paperMarkupViewControllerDidBeginDrawing(_ paperMarkupViewController: PaperMarkupViewController) {
    // Drawing on a page makes it the one the tools act on.
    activate(paperMarkupViewController, makeFirstResponder: false)
  }

  func paperMarkupViewControllerDidChangeSelection(_ paperMarkupViewController: PaperMarkupViewController) {
    activate(paperMarkupViewController, makeFirstResponder: false)
  }

  func paperMarkupViewControllerDidChangeContentVisibleFrame(
    _ paperMarkupViewController: PaperMarkupViewController
  ) {}
}

// MARK: - Page overlay

/// One page's overlay: the view PDFKit lays over the page, and the canvas or thumbnail in it.
@MainActor
final class PdfPageOverlay {
  let pageIndex: Int
  /// The page's size in points, as shown (rotation applied). The canvas's coordinate space.
  let pageSize: CGSize
  let container = PdfOverlayContainerView()
  var paper: PaperMarkupViewController?
  var thumbnailView: PdfPlatformView?
  /// The markup last put on the canvas or reported by it, to tell new edits from markup the
  /// viewer set itself.
  var appliedMarkup: PaperMarkup?
  /// The overlay width the canvas was last fitted to.
  var fittedWidth: CGFloat?

  var hasNewerMarkup: Bool { thumbnailView != nil }

  init(pageIndex: Int, pageSize: CGSize) {
    self.pageIndex = pageIndex
    self.pageSize = pageSize
  }
}

#if os(iOS)
  /// The view PDFKit lays over a page. Lets touches through to the PDF unless the page is being
  /// marked up.
  final class PdfOverlayContainerView: UIView {
    var onLayout: (@MainActor () -> Void)?

    override init(frame: CGRect) {
      super.init(frame: frame)
      backgroundColor = .clear
      isOpaque = false
      isUserInteractionEnabled = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
      fatalError("init(coder:) has not been implemented")
    }

    func setInteractive(_ interactive: Bool) {
      isUserInteractionEnabled = interactive
    }

    override func layoutSubviews() {
      super.layoutSubviews()
      onLayout?()
    }
  }
#else
  /// The view PDFKit lays over a page. Lets clicks through to the PDF (text selection, links)
  /// unless the page is being marked up.
  final class PdfOverlayContainerView: NSView {
    var onLayout: (@MainActor () -> Void)?
    private var isInteractive = false

    override var isFlipped: Bool { true }

    func setInteractive(_ interactive: Bool) {
      isInteractive = interactive
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
      isInteractive ? super.hitTest(point) : nil
    }

    override func layout() {
      super.layout()
      onLayout?()
    }
  }
#endif

#if os(macOS)
  /// PDFKit's view, with extra items at the top of its context menu.
  final class FlusterPDFView: PDFView {
    /// Items added above PDFKit's own (Copy, Look Up, …), with a separator.
    var extraMenuItems: (() -> [NSMenuItem])?

    override func menu(for event: NSEvent) -> NSMenu? {
      let menu = super.menu(for: event) ?? NSMenu()
      let items = extraMenuItems?() ?? []
      guard !items.isEmpty else { return menu }
      for (index, item) in items.enumerated() {
        menu.insertItem(item, at: index)
      }
      menu.insertItem(.separator(), at: items.count)
      return menu
    }
  }
#endif
