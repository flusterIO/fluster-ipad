//
//  fs_sync_image_snapshot.swift
//  Fluster Desktop
//

import Foundation

/// A value-type view of a synced `ImageModel`, holding only what the image planner needs.
nonisolated struct FsSyncImageSnapshot: Sendable, Equatable {
  let imageId: String
  /// `ImageModel.fsPath`, normalized.
  let fsPath: String
  /// `ImageModel.sourceHash`, comparable to `FsManifestEntry.contentHash`.
  let sourceHash: String
}

/// What an image sync will do. Images are never edited inside Fluster, so the
/// file is always the source of truth: there are no conflicts.
nonisolated struct FsSyncImagePlan: Sendable, Equatable {
  nonisolated struct Update: Sendable, Equatable {
    let entry: FsManifestEntry
    let imageId: String
  }

  var creations: [FsManifestEntry] = []
  var updates: [Update] = []
  /// Synced images whose file wasn't in the manifest.
  var missing: [FsSyncImageSnapshot] = []
  var unchangedCount: Int = 0

  var pathsToFetch: [String] {
    creations.map(\.relativePath) + updates.map(\.entry.relativePath)
  }
}
