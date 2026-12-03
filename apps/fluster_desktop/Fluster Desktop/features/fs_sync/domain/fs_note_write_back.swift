//
//  fs_note_write_back.swift
//  Fluster Desktop
//
//  Writes edits made in Fluster back to the note's file in the notes directory, when the user turns
//  on Settings › Synchronization › "Write edits back to files". Sync itself stays one-way
//  (files → Fluster, through the Conundrum server); this is the other direction, done by the app
//  directly through its bookmark of the notes directory.
//
//  It never overwrites a change made on disk: a file is only written when it still holds what
//  Fluster last knew was there (the text it last wrote or saw), or, the first time, when it hasn't
//  been modified since the last sync. Otherwise it leaves the file alone and asks for a sync, which
//  resolves the difference with the user's conflict policy. Deleted files are not recreated.
//

import CryptoKit
import FlusterData
import Foundation
import SwiftData

@MainActor
final class FsNoteWriteBack {
  /// Whether the setting is on.
  static var isEnabled: Bool {
    UserDefaults.standard.bool(forKey: FsSyncStorageKeys.writeBackEdits.rawValue)
  }

  /// How long after the last save to write, so typing doesn't write on every keystroke.
  static let delay: Duration = .seconds(1.5)

  private let modelContainer: ModelContainer
  /// Whether writing is allowed right now (subscribed, and no sync running).
  private let canWrite: () -> Bool
  /// Asks for a sync when a file changed on disk and couldn't be written.
  private let requestSync: () -> Void
  /// Reports files that were skipped, for the settings panel.
  private let report: (_ skippedPaths: [String]) -> Void

  /// Each note's text as Fluster last knew it to be on disk (SHA-256), by note id.
  private var knownDiskHashes: [String: String]
  private var observer: NSObjectProtocol?
  private var pendingWrite: Task<Void, Never>?

  init(
    modelContainer: ModelContainer, canWrite: @escaping () -> Bool,
    requestSync: @escaping () -> Void, report: @escaping ([String]) -> Void
  ) {
    self.modelContainer = modelContainer
    self.canWrite = canWrite
    self.requestSync = requestSync
    self.report = report
    self.knownDiskHashes = Self.loadHashes()
  }

  /// Starts listening for saves. Safe to call more than once.
  func start() {
    guard observer == nil else { return }
    observer = NotificationCenter.default.addObserver(
      forName: ModelContext.didSave, object: nil, queue: .main
    ) { [weak self] _ in
      MainActor.assumeIsolated { self?.scheduleWrite() }
    }
  }

  func stop() {
    if let observer { NotificationCenter.default.removeObserver(observer) }
    observer = nil
    pendingWrite?.cancel()
    pendingWrite = nil
  }

  /// Writes changed notes shortly after saves stop.
  func scheduleWrite() {
    guard Self.isEnabled else { return }
    pendingWrite?.cancel()
    pendingWrite = Task { [weak self] in
      try? await Task.sleep(for: Self.delay)
      guard !Task.isCancelled else { return }
      self?.writeChangedNotes()
    }
  }

  /// Writes every note whose text differs from its file. Call after a sync, too.
  func writeChangedNotes() {
    guard Self.isEnabled, canWrite() else { return }
    guard let bookmark = NotesDirectoryBookmark.resolve() else {
      report(["Choose your notes directory again in Settings so Fluster can write to it."])
      return
    }
    let directory = bookmark.url
    let didAccess = directory.startAccessingSecurityScopedResource()
    defer { if didAccess { directory.stopAccessingSecurityScopedResource() } }

    let notes: [NoteModel]
    do {
      notes = try modelContainer.mainContext.fetch(
        FetchDescriptor<NoteModel>(
          predicate: #Predicate<NoteModel> { note in note.frontMatter.fsPath != nil }))
    } catch {
      print("Write-back couldn't load notes: \(error.localizedDescription)")
      return
    }

    let lastSyncedAt = UserDefaults.standard.object(
      forKey: FsSyncStorageKeys.lastSyncedAt.rawValue) as? Double
    var skipped: [String] = []
    var changed = false

    for note in notes {
      guard let rawPath = note.frontMatter.fsPath else { continue }
      let relativePath = FsSyncPath.normalize(rawPath)
      guard !relativePath.isEmpty else { continue }
      let body = note.markdown.body
      let bodyHash = FsSyncContentHasher.hash(body)
      if knownDiskHashes[note.id] == bodyHash { continue }

      let fileURL = directory.appending(path: relativePath, directoryHint: .notDirectory)
      // A deleted or moved file is the missing-file policy's business; don't recreate it.
      guard let data = try? Data(contentsOf: fileURL) else { continue }
      let fileHash = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
      if fileHash == bodyHash {
        knownDiskHashes[note.id] = bodyHash
        changed = true
        continue
      }

      // Only overwrite what Fluster knows is on disk.
      let isSafe: Bool
      if let known = knownDiskHashes[note.id] {
        isSafe = fileHash == known
      } else if let lastSyncedAt,
        let modified = (try? fileURL.resourceValues(forKeys: [.contentModificationDateKey]))?
          .contentModificationDate
      {
        isSafe = modified.timeIntervalSince1970 <= lastSyncedAt
      } else {
        isSafe = false
      }
      guard isSafe else {
        skipped.append(relativePath)
        continue
      }

      do {
        try Data(body.utf8).write(to: fileURL, options: .atomic)
        knownDiskHashes[note.id] = bodyHash
        changed = true
      } catch {
        skipped.append("\(relativePath): \(error.localizedDescription)")
      }
    }

    if changed { Self.saveHashes(knownDiskHashes) }
    report(skipped)
    if !skipped.isEmpty { requestSync() }
  }

  /// Forgets what's known about the files, e.g. after the notes directory changes.
  func reset() {
    knownDiskHashes = [:]
    Self.saveHashes([:])
  }

  // MARK: - Persistence

  private static var hashesURL: URL? {
    FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
      .appendingPathComponent("FlusterFsSync/write_back_hashes.json")
  }

  private static func loadHashes() -> [String: String] {
    guard let url = hashesURL, let data = try? Data(contentsOf: url) else { return [:] }
    return (try? JSONDecoder().decode([String: String].self, from: data)) ?? [:]
  }

  private static func saveHashes(_ hashes: [String: String]) {
    guard let url = hashesURL else { return }
    do {
      try FileManager.default.createDirectory(
        at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
      try JSONEncoder().encode(hashes).write(to: url, options: .atomic)
    } catch {
      print("Couldn't save write-back state: \(error.localizedDescription)")
    }
  }
}
