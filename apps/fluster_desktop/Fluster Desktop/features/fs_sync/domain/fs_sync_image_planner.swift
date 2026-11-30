//
//  fs_sync_image_planner.swift
//  Fluster Desktop
//

import Foundation

/// Decides what an image sync should do. Images are matched by path only, and
/// a changed hash always means the file wins. Pure, like `FsSyncPlanner`.
nonisolated struct FsSyncImagePlanner {
  let options: FsSyncOptions

  func plan(manifest: [FsManifestEntry], images: [FsSyncImageSnapshot]) -> FsSyncImagePlan {
    var plan = FsSyncImagePlan()
    var imagesByPath: [String: FsSyncImageSnapshot] = [:]
    for image in images where imagesByPath[image.fsPath] == nil {
      imagesByPath[image.fsPath] = image
    }

    var seenPaths = Set<String>()
    for entry in manifest {
      let path = FsSyncPath.normalize(entry.relativePath)
      seenPaths.insert(path)
      guard let image = imagesByPath[path] else {
        plan.creations.append(entry)
        continue
      }
      if image.sourceHash == entry.contentHash {
        plan.unchangedCount += 1
      } else {
        plan.updates.append(.init(entry: entry, imageId: image.imageId))
      }
    }

    for image in images where !seenPaths.contains(image.fsPath) {
      // An image isn't missing just because this sync excluded its kind.
      guard let kind = FsNoteFileKind(relativePath: image.fsPath), options.fileKinds.contains(kind)
      else { continue }
      plan.missing.append(image)
    }
    return plan
  }
}
