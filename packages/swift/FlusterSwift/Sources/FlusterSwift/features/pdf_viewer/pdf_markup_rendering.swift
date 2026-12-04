//
//  pdf_markup_rendering.swift
//  FlusterSwift
//
//  Created by Andrew on 12/4/26.
//

import Foundation
import ImageIO
import PDFKit
import PaperKit
import UniformTypeIdentifiers

/// Draws PaperKit markup outside its view controller: thumbnails for devices that can't read
/// newer markup, and PDFs with the markup flattened in for sharing.
///
/// Markup is laid out like a UIKit view, with the origin at the top left of the page.
/// `drawMarkup` is the one place that converts it to Core Graphics' bottom-left origin.
public enum PdfMarkupRendering {
  /// The longest side of a thumbnail, in pixels.
  static let maxThumbnailPixels: CGFloat = 2048

  /// Draws `markup` over a page of `pageSize` points in a Core Graphics context whose origin is
  /// the page's bottom-left corner (a PDF or bitmap context).
  nonisolated(nonsending) static func drawMarkup(_ markup: PaperMarkup, in context: CGContext, pageSize: CGSize) async {
    context.saveGState()
    // PaperKit draws top-down, like UIKit: flip so its top-left lands at the page's top-left.
    context.translateBy(x: 0, y: pageSize.height)
    context.scaleBy(x: 1, y: -1)
    await markup.draw(in: context, frame: CGRect(origin: .zero, size: pageSize))
    context.restoreGState()
  }

  /// True when the markup draws nothing: the page has no markup worth keeping.
  static func isEmpty(_ markup: PaperMarkup) -> Bool {
    let frame = markup.contentsRenderFrame
    return frame.isNull || frame.isEmpty
  }

  /// A PNG of `markup` alone, on a transparent background, sized to the page (up to 2× and at most
  /// `maxThumbnailPixels` on the long side).
  static func thumbnailPNG(for markup: PaperMarkup, pageSize: CGSize) async -> Data? {
    guard pageSize.width > 0, pageSize.height > 0 else { return nil }
    let scale = min(2, maxThumbnailPixels / max(pageSize.width, pageSize.height))
    let width = Int((pageSize.width * scale).rounded())
    let height = Int((pageSize.height * scale).rounded())
    guard
      let context = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { return nil }
    context.scaleBy(x: scale, y: scale)
    await drawMarkup(markup, in: context, pageSize: pageSize)
    guard let image = context.makeImage() else { return nil }
    return pngData(image)
  }

  static func pngData(_ image: CGImage) -> Data? {
    let data = NSMutableData()
    guard
      let destination = CGImageDestinationCreateWithData(
        data as CFMutableData, UTType.png.identifier as CFString, 1, nil)
    else { return nil }
    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination) else { return nil }
    return data as Data
  }

  static func cgImage(fromPNG data: Data) -> CGImage? {
    guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
    return CGImageSourceCreateImageAtIndex(source, 0, nil)
  }

  /// The size a page is shown at: its crop box, turned for the page's rotation.
  static func displaySize(of page: PDFPage, box: PDFDisplayBox = .cropBox) -> CGSize {
    let size = page.bounds(for: box).size
    let quarterTurns = ((page.rotation % 360) + 360) % 360 / 90
    return quarterTurns % 2 == 1 ? CGSize(width: size.height, height: size.width) : size
  }

  /// What a page's markup is drawn from when flattening.
  enum PageMarkup {
    /// Markup PaperKit can read, drawn as vectors.
    case markup(PaperMarkup)
    /// Markup from a newer PaperKit, drawn from its thumbnail.
    case image(CGImage)
  }

  /// A copy of `document` with each page's markup drawn onto it, for sharing outside Fluster.
  /// Pages are drawn as shown (crop box, rotation applied).
  ///
  /// Runs on the caller's actor: `PDFDocument` isn't `Sendable`, and the caller's viewer keeps
  /// using it.
  nonisolated(nonsending) static func flattenedPDF(document: PDFDocument, markups: [Int: PageMarkup]) async -> Data? {
    let output = NSMutableData()
    guard let consumer = CGDataConsumer(data: output as CFMutableData),
      let context = CGContext(consumer: consumer, mediaBox: nil, nil)
    else { return nil }
    for index in 0..<document.pageCount {
      guard let page = document.page(at: index) else { continue }
      let size = displaySize(of: page)
      var mediaBox = CGRect(origin: .zero, size: size)
      context.beginPage(mediaBox: &mediaBox)
      context.saveGState()
      // Draws the crop box at the origin, with the page's rotation applied.
      page.draw(with: .cropBox, to: context)
      context.restoreGState()
      switch markups[index] {
        case .markup(let markup):
          await drawMarkup(markup, in: context, pageSize: size)
        case .image(let image):
          context.draw(image, in: mediaBox)
        case nil:
          break
      }
      context.endPage()
    }
    context.closePDF()
    return output as Data
  }
}
