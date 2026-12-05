//
//  bib_entry_editing.swift
//  FlusterData
//
//  Created by Andrew on 12/4/26.
//

import FlusterBibliography
import Foundation
import SwiftData

/// Why edited BibTeX couldn't be applied to an entry.
public enum BibEntryEditError: LocalizedError, Equatable {
  case empty
  case multipleEntries(Int)
  case unreadable
  case citationKeyTaken(String)

  public var errorDescription: String? {
    switch self {
      case .empty:
        "The entry is empty. Enter its BibTeX."
      case .multipleEntries(let count):
        "This is \(count) entries. Editing changes one entry; add the others as new entries."
      case .unreadable:
        "Fluster couldn't read this BibTeX. Check for a missing brace or comma."
      case .citationKeyTaken(let key):
        "Another entry already uses the citation key \u{201C}\(key)\u{201D}. Choose a different key."
    }
  }
}

/// What applying an edit did.
public struct BibEntryEditOutcome: Sendable, Equatable {
  /// The citation key the entry has after the edit.
  public let citationKey: String?
  /// The key the edit tried to change it to, when it was put back. `nil` when the key wasn't
  /// changed.
  public let rejectedCitationKey: String?

  /// What to tell the user when the key was put back, or `nil` when it wasn't.
  public var keptKeyMessage: String? {
    guard let rejectedCitationKey, let citationKey else { return nil }
    return
      "Your changes are saved, but the citation key stays \u{201C}\(citationKey)\u{201D} instead of \u{201C}\(rejectedCitationKey)\u{201D}: notes cite this entry by its key, so it can't change. To use a new key, add a new entry."
  }
}

extension BibEntryModel {
  // MARK: Editing

  /// Applies edited BibTeX to this entry. The entry keeps its `id` and, once it has one, its
  /// citation key: notes cite entries by key (`[[cite:key]]`) and link them by id, so changing
  /// either would break them. A changed key in the BibTeX is put back to the current one (see
  /// `BibEntryEditOutcome.rejectedCitationKey`). An entry without a key takes the edit's key, if
  /// no other entry has it.
  @discardableResult
  public func applyEdit(_ bibtex: String, in modelContext: ModelContext) throws -> BibEntryEditOutcome {
    guard !bibtex.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
      throw BibEntryEditError.empty
    }
    let entries = FlusterBibliography.splitBiblatexToRawStrings(fileContent: bibtex)
    guard !entries.isEmpty else { throw BibEntryEditError.unreadable }
    guard entries.count == 1 else { throw BibEntryEditError.multipleEntries(entries.count) }
    var entry = entries[0]
    // A detached model reads the key the way a saved one would.
    guard let editedKey = BibEntryModel(data: entry, notes: []).citationKey else {
      throw BibEntryEditError.unreadable
    }
    var rejectedKey: String?
    if let currentKey = citationKey {
      if editedKey != currentKey {
        guard let restored = Self.replacingCitationKey(in: entry, with: currentKey),
          BibEntryModel(data: restored, notes: []).citationKey == currentKey
        else { throw BibEntryEditError.unreadable }
        entry = restored
        rejectedKey = editedKey
      }
    } else if let other = try Self.fetchFirst(citationKey: editedKey, in: modelContext), other.id != id {
      throw BibEntryEditError.citationKeyTaken(editedKey)
    }
    data = entry
    return BibEntryEditOutcome(citationKey: citationKey, rejectedCitationKey: rejectedKey)
  }

  /// `bibtex` with the key of its first entry (`@article{key,`) replaced by `key`.
  static func replacingCitationKey(in bibtex: String, with key: String) -> String? {
    let header = /(@\s*[A-Za-z]+\s*[{(]\s*)([^,\s{}()]*)(\s*,)/
    guard let match = bibtex.firstMatch(of: header) else { return nil }
    var result = bibtex
    result.replaceSubrange(match.output.2.startIndex..<match.output.2.endIndex, with: key)
    return result
  }

  // MARK: Deleting

  /// The notes that use this entry: those it's linked to, and any whose text cites its key.
  public func referencingNotes(in modelContext: ModelContext) -> [NoteModel] {
    var found: [String: NoteModel] = [:]
    for note in notes { found[note.id] = note }
    if let key = citationKey, !key.isEmpty,
      let all = try? modelContext.fetch(FetchDescriptor<NoteModel>())
    {
      for note in all where found[note.id] == nil && Self.text(note.markdown._body, cites: key) {
        found[note.id] = note
      }
    }
    return found.values.sorted { $0.getPreferedTitle() < $1.getPreferedTitle() }
  }

  /// Deletes the entry if no note uses it. Returns the notes that use it otherwise, and deletes
  /// nothing.
  @discardableResult
  public func deleteIfUnused(in modelContext: ModelContext) -> [NoteModel] {
    let users = referencingNotes(in: modelContext)
    guard users.isEmpty else { return users }
    modelContext.delete(self)
    try? modelContext.save()
    return []
  }

  /// Whether `text` cites `key` (`cite:key`), not just a key that starts with it.
  static func text(_ text: String, cites key: String) -> Bool {
    let needle = "cite:" + key
    var searchStart = text.startIndex
    while let range = text.range(of: needle, range: searchStart..<text.endIndex) {
      let next = range.upperBound < text.endIndex ? text[range.upperBound] : " "
      if !(next.isLetter || next.isNumber || "_-:.".contains(next)) { return true }
      searchStart = range.upperBound
    }
    // Keys in a list after the first: `[[cite:a, key]]`.
    return text.contains(", \(key)]]") || text.contains(",\(key)]]")
  }
}
