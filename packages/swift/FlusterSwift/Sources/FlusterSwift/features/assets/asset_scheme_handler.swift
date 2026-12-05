//
//  asset_scheme_handler.swift
//  FlusterSwift
//
//  Created by Andrew on 12/4/26.
//

import FlusterAI
import FlusterData
import Foundation
import SwiftData
import UniformTypeIdentifiers
import WebKit

/// Serves the library's images and recordings to the note webviews at `fluster-asset://` URLs
/// (`FlusterAssetURL`). Conundrum writes them for `<Image src="my-diagram" />`, when Fluster passes
/// `FlusterAssetURL.base` as `UiParams.assetBaseUrl`.
///
/// Register it on every note webview's configuration:
/// `config.setURLSchemeHandler(FlusterAssetSchemeHandler(), forURLScheme: FlusterAssetURL.scheme)`.
public final class FlusterAssetSchemeHandler: NSObject, WKURLSchemeHandler {
  public override init() {
    super.init()
  }

  public func webView(_ webView: WKWebView, start urlSchemeTask: WKURLSchemeTask) {
    guard let url = urlSchemeTask.request.url, let parsed = FlusterAssetURL.parse(url) else {
      urlSchemeTask.didFailWithError(URLError(.badURL))
      return
    }
    let kind = parsed.kind
    let reference = parsed.reference
    // WebKit calls scheme handlers on the main thread, where the library's context lives.
    let asset: (data: Data, mimeType: String)? = MainActor.assumeIsolated {
      guard let context = FlusterIntentRouter.shared.modelContainer?.mainContext else { return nil }
      switch kind {
        case .image:
          guard let image = try? ImageModel.lookup(reference, in: context) else { return nil }
          return (image.data, image.format.mimeType)
        case .audio:
          guard let recording = AudioRecordingModel.lookup(reference, in: context) else { return nil }
          let type = UTType(filenameExtension: recording.fileExtension)?.preferredMIMEType
          return (recording.data, type ?? "audio/mp4")
      }
    }
    guard let asset else {
      urlSchemeTask.didReceive(
        HTTPURLResponse(url: url, statusCode: 404, httpVersion: "HTTP/1.1", headerFields: nil)!)
      urlSchemeTask.didFinish()
      return
    }
    let response = HTTPURLResponse(
      url: url, statusCode: 200, httpVersion: "HTTP/1.1",
      headerFields: [
        "Content-Type": asset.mimeType,
        "Content-Length": String(asset.data.count),
        "Access-Control-Allow-Origin": "*",
      ])!
    urlSchemeTask.didReceive(response)
    urlSchemeTask.didReceive(asset.data)
    urlSchemeTask.didFinish()
  }

  public func webView(_ webView: WKWebView, stop urlSchemeTask: WKURLSchemeTask) {}
}
