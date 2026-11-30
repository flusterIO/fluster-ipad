//
//  fs_note_file_kind.swift
//  Fluster Desktop
//

import FlusterData
import Foundation

/// Mirrors `NoteFileKind` in `conundrum_server_rs/src/rest/fs_sync/note_file_kind.rs`.
nonisolated enum FsNoteFileKind: String, Codable, CaseIterable, Sendable, Hashable {
  // Notes
  case cdrm
  case markdown = "md"
  case mdx
  // Images
  case png, jpeg, gif, webp, svg, avif, heic, heif, tiff, bmp

  /// How a kind of file is synced.
  nonisolated enum Category: Sendable {
    /// Becomes a `NoteModel`.
    case note
    /// Becomes an `ImageModel`.
    case image(ImageFormat)
  }

  var category: Category {
    switch self {
      case .cdrm, .markdown, .mdx: return .note
      case .png: return .image(.png)
      case .jpeg: return .image(.jpeg)
      case .gif: return .image(.gif)
      case .webp: return .image(.webp)
      case .svg: return .image(.svg)
      case .avif: return .image(.avif)
      case .heic: return .image(.heic)
      case .heif: return .image(.heif)
      case .tiff: return .image(.tiff)
      case .bmp: return .image(.bmp)
    }
  }

  var isImage: Bool {
    if case .image = category { return true }
    return false
  }

  var fileExtension: String { rawValue }

  init?(relativePath: String) {
    guard let ext = relativePath.split(separator: ".").last, relativePath.contains(".") else {
      return nil
    }
    switch ext.lowercased() {
      case "jpg", "jpe": self = .jpeg
      case "tif": self = .tiff
      default: self.init(rawValue: ext.lowercased())
    }
  }
}
