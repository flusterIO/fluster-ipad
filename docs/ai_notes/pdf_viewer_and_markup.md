# PDF viewer and markup

The PDF viewer shows a bibliography entry's linked PDF (`PdfModel`) beside the editor, and lets
people mark it up with Apple's PaperKit, the markup used by Notes and Preview.

## Opening

- A citation's link is `fluster-pdf://open?id=<pdf id>` when its entry has a PDF
  (`BibEntryModel.toEditorCitation`, `FlusterPdfLink`). The webview containers catch that scheme
  and call `PdfViewerState.shared.open(url:)`.
- `.pdfViewerHost(layouts:canExpand:)` marks where the viewer can appear: the preview beside the
  Ghostty editor (`[.preview]`), the whole editor (`[.fullWidth]`), or the webview editor (both).
  The view underneath stays alive, hidden. `.pdfViewerFallback()` at the root shows it in a sheet
  when no host is on screen.
- Entries get PDFs from Attach PDF… (`bibEntryPdfImporter`, `BibEntryModel.attachPdf(from:in:)`).

## Markup

- **Storage:** one `PdfMarkupModel` per marked-up page, holding
  `PaperMarkup.dataRepresentation()`, a PNG thumbnail, the page size, and PaperKit's recognized
  text. The PDF's own bytes never change. Record ids are `<pdf id>#page<index>`, so two devices
  marking up the same page write the same record. Synced by `PdfMarkupSync`.
- **View:** `PdfDocumentViewController` hosts `PDFView`. As pages scroll into view, PDFKit asks
  its `PDFPageOverlayViewProvider` for an overlay; each overlay hosts a
  `PaperMarkupViewController` sized to the page, with its zoom locked to the page's scale so PDFKit
  alone scrolls and zooms. Pages without markup get a canvas only in markup mode.
- **Tools:** iPad uses the PencilKit tool picker (one, shared by every page) with a + button for
  `MarkupEditViewController`; the Mac shows `MarkupToolbarViewController`. The tools follow the
  page on screen, keeping the selected pen.
- **Modes:** Mark Up (⇧⌘M) sets `PDFView.isInMarkupMode` and makes canvases editable. Show Markup
  (`AppStorageKeys.pdfShowsMarkup`) hides the overlays without unloading them. Outside markup mode
  overlays let touches and clicks through, so text selection and links work.
- **Saving:** `PdfMarkupStore` saves a page 0.8 s after the last change, and immediately when the
  page scrolls away, markup mode ends or the viewer closes. Empty pages delete their record.
- **Newer markup:** if `PaperMarkup(dataRepresentation:)` fails (written by a newer OS), the page
  shows its stored thumbnail, read-only, and the panel says to update.
- **Export with Markup:** `PdfMarkupRendering.flattenedPDF` draws each page and its markup into a
  new PDF, offered through `fileExporter`.

## Assumptions to check on a device

- PaperKit draws top-down (UIKit-style). `PdfMarkupRendering.drawMarkup` is the one place that
  flips for Core Graphics; if exported markup or thumbnails come out upside down, change it there.
- The overlay canvas is transparent (`PaperMarkup.backgroundColor` clear, view background clear).
