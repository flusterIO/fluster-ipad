//
//  note_spotlight_indexer.swift
//  FlusterAI
//
//  Keeps the app's Core Spotlight index in step with the user's notes. The index is what the
//  assistant searches (through `SpotlightSearchTool`, macOS/iOS 27), and it also makes notes
//  findable from system Spotlight on every supported OS version. Each item is associated with the
//  note's App Intents entity (`NoteEntity`), so Siri, Shortcuts and Apple Intelligence's semantic
//  search see the same notes.
//

import AppIntents
import CoreSpotlight
import FlusterData
import Foundation
import UniformTypeIdentifiers

/// Indexes notes in Core Spotlight, re-indexing only those changed since the last pass.
@MainActor
public final class NoteSpotlightIndexer {
  public static let shared = NoteSpotlightIndexer()

  /// Domain of every note item, so notes can be removed from the index as a group.
  public static let noteDomain = "com.fluster.note"
  /// The longest stretch of a note's text that is indexed.
  private static let maxIndexedTextLength = 50_000

  private let index = CSSearchableIndex.default()
  /// Each indexed note's `utime` (seconds since 1970) when it was last indexed.
  private var indexedVersions: [String: Double]
  private var isSyncing = false

  private init() {
    indexedVersions = Self.loadState()
  }

  /// Brings the index up to date with `notes`: indexes new and edited notes and removes notes
  /// that no longer exist. Cheap when nothing changed.
  public func sync(notes: [NoteModel]) async {
    // One pass at a time. Callers sync again after the next save, which picks up anything skipped.
    if isSyncing { return }
    isSyncing = true
    defer { isSyncing = false }

    var items: [CSSearchableItem] = []
    var versions: [String: Double] = [:]
    for note in notes {
      let version = note.utime.timeIntervalSince1970
      versions[note.id] = version
      if indexedVersions[note.id] != version {
        items.append(Self.searchableItem(for: note))
      }
    }
    let removed = indexedVersions.keys.filter { versions[$0] == nil }

    do {
      if !items.isEmpty {
        try await indexItems(items)
      }
      if !removed.isEmpty {
        try await deleteItems(withIdentifiers: Array(removed))
      }
      indexedVersions = versions
      Self.saveState(versions)
    } catch {
      print("Spotlight indexing failed: \(error.localizedDescription)")
    }
  }

  /// Removes every note from the index, and forgets what was indexed.
  public func removeAll() async {
    do {
      try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
        index.deleteSearchableItems(withDomainIdentifiers: [Self.noteDomain]) { error in
          if let error { continuation.resume(throwing: error) } else { continuation.resume() }
        }
      }
    } catch {
      print("Couldn't clear the Spotlight index: \(error.localizedDescription)")
    }
    indexedVersions = [:]
    Self.saveState([:])
  }

  // The completion-handler forms are called here, on the main actor, so the (non-Sendable) index
  // never crosses an isolation boundary.
  private func indexItems(_ items: [CSSearchableItem]) async throws {
    try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
      index.indexSearchableItems(items) { error in
        if let error { continuation.resume(throwing: error) } else { continuation.resume() }
      }
    }
  }

  private func deleteItems(withIdentifiers identifiers: [String]) async throws {
    try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
      index.deleteSearchableItems(withIdentifiers: identifiers) { error in
        if let error { continuation.resume(throwing: error) } else { continuation.resume() }
      }
    }
  }

  @MainActor
  private static func searchableItem(for note: NoteModel) -> CSSearchableItem {
    let attributes = CSSearchableItemAttributeSet(contentType: .text)
    let title = note.getPreferedTitle()
    attributes.title = title
    attributes.displayName = title
    if let summary = note.frontMatter.summary?.body, !summary.isEmpty {
      attributes.contentDescription = summary
    }
    // The note's source, not `plainText`: that can hold rendered HTML, which would fill the index
    // (and the assistant's search results) with markup.
    let text = note.markdown.body
    attributes.textContent = String(text.prefix(maxIndexedTextLength))
    var keywords: [String] = []
    if let subject = note.subject?.value { keywords.append(subject) }
    if let topic = note.topic?.value { keywords.append(topic) }
    keywords.append(contentsOf: note.tags.map(\.value))
    attributes.keywords = keywords
    attributes.contentCreationDate = note.ctime
    attributes.contentModificationDate = note.utime
    attributes.lastUsedDate = note.lastRead
    let item = CSSearchableItem(
      uniqueIdentifier: note.id, domainIdentifier: noteDomain, attributeSet: attributes)
    item.associateAppEntity(NoteEntity(note: note), priority: note.bookmarked ? 1 : 0)
    return item
  }

  // MARK: - State

  private static var stateURL: URL? {
    guard
      let support = FileManager.default.urls(
        for: .applicationSupportDirectory, in: .userDomainMask
      ).first
    else { return nil }
    return support.appendingPathComponent("FlusterAssistant", isDirectory: true)
      // v2: notes were first indexed with HTML. v3: items gained their App Intents entity. A new
      // state file re-indexes everything once.
      .appendingPathComponent("spotlight_index_state_v3.json")
  }

  private static func loadState() -> [String: Double] {
    guard let url = stateURL, let data = try? Data(contentsOf: url) else { return [:] }
    return (try? JSONDecoder().decode([String: Double].self, from: data)) ?? [:]
  }

  private static func saveState(_ state: [String: Double]) {
    guard let url = stateURL else { return }
    do {
      try FileManager.default.createDirectory(
        at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
      try JSONEncoder().encode(state).write(to: url, options: .atomic)
    } catch {
      print("Couldn't save the Spotlight index state: \(error.localizedDescription)")
    }
  }
}
