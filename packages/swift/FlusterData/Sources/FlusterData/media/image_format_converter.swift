//
//  image_format_converter.swift
//  FlusterData
//

import CryptoKit
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Image bytes ready to be stored in an `ImageModel`.
public struct PreparedImage: Sendable, Equatable {
  public let data: Data
  public let format: ImageFormat
  public let sourceFormat: ImageFormat
  /// SHA-256 of the source bytes, before any conversion.
  public let sourceHash: String
  public let width: Int?
  public let height: Int?
}

public enum ImageConversionError: LocalizedError, Equatable {
  case undecodable(ImageFormat)
  case encodingFailed(ImageFormat)

  public var errorDescription: String? {
    switch self {
      case .undecodable(let format):
        return "The \(format.rawValue) image couldn't be read."
      case .encodingFailed(let format):
        return "The image couldn't be converted to \(format.rawValue)."
    }
  }
}

/// Turns raw image bytes into something the note webview can render.
public enum ImageFormatConverter {
  /// Lowercase hex SHA-256, matching the Conundrum server's `content_hash`.
  public static func sha256Hex(_ data: Data) -> String {
    SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
  }

  public static func prepare(data: Data, sourceFormat: ImageFormat) throws -> PreparedImage {
    let sourceHash = sha256Hex(data)
    switch sourceFormat {
      case .svg:
        // Vector: no raster size to read, and stored as-is.
        return PreparedImage(
          data: data, format: .svg, sourceFormat: .svg, sourceHash: sourceHash, width: nil,
          height: nil)
      case .png, .jpeg, .gif, .webp, .avif:
        let size = pixelSize(of: data)
        return PreparedImage(
          data: data, format: sourceFormat, sourceFormat: sourceFormat, sourceHash: sourceHash,
          width: size?.width, height: size?.height)
      case .heic, .heif, .tiff, .bmp:
        return try convert(data: data, from: sourceFormat, sourceHash: sourceHash)
    }
  }

  /// Re-encodes the first frame: PNG when the image has transparency, JPEG otherwise.
  private static func convert(data: Data, from sourceFormat: ImageFormat, sourceHash: String) throws
    -> PreparedImage
  {
    guard let source = CGImageSourceCreateWithData(data as CFData, nil),
      CGImageSourceGetCount(source) > 0,
      let image = CGImageSourceCreateImageAtIndex(
        source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
    else {
      throw ImageConversionError.undecodable(sourceFormat)
    }
    let target: ImageFormat = hasAlpha(image) ? .png : .jpeg
    let type: UTType = target == .png ? .png : .jpeg
    let output = NSMutableData()
    guard
      let destination = CGImageDestinationCreateWithData(
        output as CFMutableData, type.identifier as CFString, 1, nil)
    else {
      throw ImageConversionError.encodingFailed(target)
    }
    // Carry orientation and color metadata over so photos don't come out rotated.
    var properties =
      (CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]) ?? [:]
    if target == .jpeg {
      properties[kCGImageDestinationLossyCompressionQuality] = 0.9
    }
    CGImageDestinationAddImage(destination, image, properties as CFDictionary)
    guard CGImageDestinationFinalize(destination) else {
      throw ImageConversionError.encodingFailed(target)
    }
    return PreparedImage(
      data: output as Data, format: target, sourceFormat: sourceFormat, sourceHash: sourceHash,
      width: image.width, height: image.height)
  }

  private static func pixelSize(of data: Data) -> (width: Int, height: Int)? {
    guard let source = CGImageSourceCreateWithData(data as CFData, nil),
      let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
      let width = properties[kCGImagePropertyPixelWidth] as? Int,
      let height = properties[kCGImagePropertyPixelHeight] as? Int
    else { return nil }
    return (width, height)
  }

  private static func hasAlpha(_ image: CGImage) -> Bool {
    switch image.alphaInfo {
      case .none, .noneSkipFirst, .noneSkipLast: return false
      default: return true
    }
  }
}
