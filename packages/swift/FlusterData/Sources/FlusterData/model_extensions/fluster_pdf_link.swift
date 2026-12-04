//
//  fluster_pdf_link.swift
//  FlusterData
//
//  Created by Andrew on 12/4/26.
//

import Foundation

/// Links that open a stored PDF (`PdfModel`) in Fluster's PDF viewer: `fluster-pdf://open?id=<id>`,
/// optionally at a page: `fluster-pdf://open?id=<id>&page=<index from 0>`.
///
/// A bibliography entry with a linked PDF gets one of these as its `EditorCitation.url`, so the
/// webviews' existing "open the citation's link" behavior opens the PDF. The webview containers
/// intercept the scheme before handing links to the browser.
public enum FlusterPdfLink {
  public static let scheme = "fluster-pdf"

  /// The link for a PDF, opening at `page` (from 0) when given. Quotes taken from a PDF link back
  /// to their page this way.
  public static func url(pdfId: String, page: Int? = nil) -> URL? {
    var components = URLComponents()
    components.scheme = scheme
    components.host = "open"
    components.queryItems = [URLQueryItem(name: "id", value: pdfId)]
    if let page {
      components.queryItems?.append(URLQueryItem(name: "page", value: String(page)))
    }
    return components.url
  }

  /// The page a PDF link opens at, from 0, if it names one.
  public static func page(from url: URL) -> Int? {
    guard pdfId(from: url) != nil,
      let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
      let value = components.queryItems?.first(where: { $0.name == "page" })?.value
    else { return nil }
    return Int(value).flatMap { $0 >= 0 ? $0 : nil }
  }

  /// The PDF's id, if `url` is a PDF link.
  public static func pdfId(from url: URL) -> String? {
    guard url.scheme?.lowercased() == scheme,
      let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
    else { return nil }
    return components.queryItems?.first(where: { $0.name == "id" })?.value
  }
}
