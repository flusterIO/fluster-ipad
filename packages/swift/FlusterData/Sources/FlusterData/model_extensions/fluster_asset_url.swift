//
//  fluster_asset_url.swift
//  FlusterData
//
//  Created by Andrew on 12/4/26.
//

import Foundation

/// URLs for assets in the library (images, recordings), served to the note webviews by
/// `FlusterAssetSchemeHandler`: `fluster-asset://image/<name or path>` and
/// `fluster-asset://audio/<name>`.
///
/// Conundrum gets `base` as `UiParams.assetBaseUrl`, so `<Image src="my-diagram" />` loads the
/// library image named `my-diagram`.
public enum FlusterAssetURL {
  public static let scheme = "fluster-asset"
  /// What Conundrum prefixes asset paths with.
  public static let base = "\(scheme)://"

  /// The kinds of asset, as the URL's host.
  public enum Kind: String, Sendable {
    case image, audio
  }

  public static func url(_ kind: Kind, reference: String) -> URL? {
    var components = URLComponents()
    components.scheme = scheme
    components.host = kind.rawValue
    components.path = "/" + reference
    return components.url
  }

  /// The kind and the name or path an asset URL asks for.
  public static func parse(_ url: URL) -> (kind: Kind, reference: String)? {
    guard url.scheme?.lowercased() == scheme,
      let kind = url.host().flatMap({ Kind(rawValue: $0.lowercased()) })
    else { return nil }
    let reference = url.path(percentEncoded: false)
      .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    return reference.isEmpty ? nil : (kind, reference)
  }
}
