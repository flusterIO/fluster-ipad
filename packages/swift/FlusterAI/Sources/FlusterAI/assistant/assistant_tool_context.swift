//
//  assistant_tool_context.swift
//  FlusterAI
//
//  The main-actor state the assistant's tools share: the host app, how much note text fits in the
//  current model's context, and what the tools did during the current reply.
//

import ConundrumSwift
import FlusterData
import Foundation
import SwiftData

@MainActor
final class AssistantToolContext {
  /// Held strongly: the context is the host's only owner (callers build one inline and hand it to
  /// `FlusterAssistant`), and hosts don't reference the assistant, so there's no cycle.
  let host: any FlusterAssistantHost
  /// The most characters of one note's text a tool returns. Set per model: the on-device model
  /// has a far smaller context than Private Cloud Compute.
  var noteTextLimit: Int = 2_000
  /// The most notes a list returns.
  var listLimit: Int = 15

  private(set) var sources: [AssistantSource] = []
  private(set) var activity: [String] = []
  /// Called whenever a tool records something, so the UI can show progress while streaming.
  var onActivity: (() -> Void)?

  init(host: any FlusterAssistantHost) {
    self.host = host
  }

  func beginReply() {
    sources = []
    activity = []
  }

  func record(_ line: String, source note: NoteModel? = nil) {
    activity.append(line)
    if let note {
      let source = AssistantSource(id: note.id, title: note.getPreferedTitle())
      if !sources.contains(source) { sources.append(source) }
    }
    onActivity?()
  }

  func addSource(id: String, title: String) {
    let source = AssistantSource(id: id, title: title)
    if !sources.contains(source) { sources.append(source) }
    onActivity?()
  }

  // MARK: - PDFs

  /// What `readPdf` needs from a PDF, as plain values that can leave the main actor.
  struct PdfToRead: Sendable {
    let data: Data
    let title: String
    let headline: String
    /// The most characters to return.
    let limit: Int
  }

  /// Finds a PDF by Spotlight id (`pdf:<id>`), id, citation key, or (partial) title, and records
  /// that it was read.
  func pdfToRead(_ reference: String) -> PdfToRead? {
    let trimmed = reference.trimmingCharacters(in: .whitespacesAndNewlines)
    let id = PdfSpotlightIndexer.pdfId(fromIdentifier: trimmed) ?? trimmed
    let pdfs = (try? host.modelContext.fetch(FetchDescriptor<PdfModel>())) ?? []
    let lower = trimmed.lowercased()
    let pdf =
      pdfs.first { $0.id == id }
      ?? pdfs.first { $0.bibEntry?.citationKey?.lowercased() == lower }
      ?? pdfs.first { PdfText.title(of: $0).lowercased() == lower }
      ?? pdfs.first { PdfText.title(of: $0).lowercased().contains(lower) }
    guard let pdf, !trimmed.isEmpty else { return nil }
    let title = PdfText.title(of: pdf)
    record("Read “\(title)”")
    var headline = "id: \(PdfSpotlightIndexer.identifier(for: pdf.id)), title: \(title)"
    if let key = pdf.bibEntry?.citationKey {
      headline += ", citation key: \(key) (cite it as [[cite:\(key)]])"
    }
    // Pages are longer than notes; allow a few notes' worth.
    return PdfToRead(data: pdf.data, title: title, headline: headline, limit: noteTextLimit * 3)
  }

  // MARK: - Notes

  func allNotes() -> [NoteModel] {
    (try? host.modelContext.fetch(FetchDescriptor<NoteModel>())) ?? []
  }

  func note(id: String) -> NoteModel? {
    let descriptor = FetchDescriptor<NoteModel>(predicate: #Predicate<NoteModel> { note in note.id == id })
    return try? host.modelContext.fetch(descriptor).first
  }

  /// Finds a note by id, or failing that by exact then partial title (case-insensitive).
  func findNote(_ reference: String) -> NoteModel? {
    let trimmed = reference.trimmingCharacters(in: .whitespacesAndNewlines)
    if let byId = note(id: trimmed) { return byId }
    let lower = trimmed.lowercased()
    let notes = allNotes()
    if let exact = notes.first(where: { $0.getPreferedTitle().lowercased() == lower }) {
      return exact
    }
    return notes
      .filter { $0.getPreferedTitle().lowercased().contains(lower) }
      .max(by: { $0.utime < $1.utime })
  }

  var focusedNote: NoteModel? {
    host.focusedNoteId.flatMap { note(id: $0) }
  }

  /// One line naming a note, for lists.
  func headline(_ note: NoteModel) -> String {
    var parts = ["id: \(note.id)", "title: \(note.getPreferedTitle())"]
    if let subject = note.subject?.value { parts.append("subject: \(subject)") }
    if let topic = note.topic?.value { parts.append("topic: \(topic)") }
    if !note.tags.isEmpty { parts.append("tags: \(note.tags.map(\.value).joined(separator: ", "))") }
    parts.append("edited: \(note.utime.formatted(date: .abbreviated, time: .omitted))")
    return parts.joined(separator: " | ")
  }

  /// A note's metadata and, optionally, its text, cut to `noteTextLimit`.
  func describe(_ note: NoteModel, includeText: Bool) async -> String {
    var out = headline(note)
    if let summary = note.frontMatter.summary?.body, !summary.isEmpty {
      out += "\nsummary: \(summary)"
    }
    if includeText {
      let text = await readableText(of: note)
      if text.count > noteTextLimit {
        out += "\ntext (first \(noteTextLimit) of \(text.count) characters):\n"
        out += String(text.prefix(noteTextLimit))
      } else {
        out += "\ntext:\n\(text)"
      }
    }
    return out
  }

  /// The open note, for the currentNote tool.
  func describeFocusedNote(includeText: Bool) async -> String {
    guard let note = focusedNote else { return "The user doesn't have a note open." }
    record("Read the open note", source: note)
    return await describe(note, includeText: includeText)
  }

  /// A note by id or title, for the readNote tool.
  func describeNote(matching reference: String) async -> String {
    guard let note = findNote(reference) else { return "No note matches \"\(reference)\"." }
    record("Read “\(note.getPreferedTitle())”", source: note)
    return await describe(note, includeText: true)
  }

  // MARK: - Note text for the model

  /// The note's text for a model: Conundrum's Markdown rendering for AI input, or the note's
  /// source if that fails.
  func readableText(of note: NoteModel) async -> String {
    let source = note.markdown.body
    let rendered = try? await source.conundrumToAIInput(noteId: note.id, uiParams: host.uiParams)
    guard let rendered, !rendered.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
      return source
    }
    return rendered
  }
}
