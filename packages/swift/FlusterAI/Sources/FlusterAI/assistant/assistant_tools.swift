//
//  assistant_tools.swift
//  FlusterAI
//
//  The tools the assistant can call. Each hops to the main actor, where the note store lives.
//  Note search itself is Apple's `SpotlightSearchTool` over the index `NoteSpotlightIndexer` keeps.
//

import CoreSpotlight
import FlusterData
import Foundation
import FoundationModels

@available(macOS 27.0, iOS 27.0, *)
enum AssistantTools {
  /// Every tool, for a session on the given model.
  @MainActor
  static func all(context: AssistantToolContext, model: AssistantModelKind) -> [any Tool] {
    var tools: [any Tool] = []
    // The SDK only ships `SpotlightSearchTool` for Apple silicon, so Intel builds go without it.
    #if arch(arm64)
      switch model {
        case .privateCloudCompute:
          tools.append(SpotlightSearchTool())
        case .onDevice:
          // The on-device model has a small context, so ask for compact results.
          tools.append(SpotlightSearchTool(configuration: .init(guide: .init(level: .focused(.items)))))
      }
    #endif
    return tools + [
      CurrentNoteTool(context: context),
      ReadNoteTool(context: context),
      ListNotesTool(context: context),
      OpenNoteTool(context: context),
      CreateNoteTool(context: context),
      NoteCitationsTool(context: context),
      ReadPdfTool(context: context),
    ]
  }
}

// MARK: - Current note

@available(macOS 27.0, iOS 27.0, *)
struct CurrentNoteTool: Tool {
  let context: AssistantToolContext
  let name = "currentNote"
  let description =
    "Gets the note the user has open right now. Use it when the user says \"this note\" or asks about what they're looking at."

  @Generable
  struct Arguments {
    @Guide(description: "Whether to include the note's text, not just its title and metadata.")
    var includeText: Bool
  }

  func call(arguments: Arguments) async throws -> String {
    // Copy the arguments out first: only plain values cross to the main actor.
    let includeText = arguments.includeText
    return await context.describeFocusedNote(includeText: includeText)
  }
}

// MARK: - Read note

@available(macOS 27.0, iOS 27.0, *)
struct ReadNoteTool: Tool {
  let context: AssistantToolContext
  let name = "readNote"
  let description =
    "Reads one of the user's notes by id or title. Use it before quoting or summarizing a note found by search."

  @Generable
  struct Arguments {
    @Guide(description: "The note's id, or its title.")
    var note: String
  }

  func call(arguments: Arguments) async throws -> String {
    let reference = arguments.note
    return await context.describeNote(matching: reference)
  }
}

// MARK: - List notes

@available(macOS 27.0, iOS 27.0, *)
struct ListNotesTool: Tool {
  let context: AssistantToolContext
  let name = "listNotes"
  let description =
    "Lists the user's notes, most recently edited first, optionally only those with a given subject, topic or tag. Use it for questions like \"what have I written about X lately\" or \"my physics notes\"."

  @Generable
  struct Arguments {
    @Guide(description: "Only notes with this subject. Leave empty for any subject.")
    var subject: String?
    @Guide(description: "Only notes with this topic. Leave empty for any topic.")
    var topic: String?
    @Guide(description: "Only notes with this tag. Leave empty for any tag.")
    var tag: String?
    @Guide(description: "How many notes to list.", .range(1...30))
    var limit: Int
  }

  func call(arguments: Arguments) async throws -> String {
    let subject = arguments.subject
    let topic = arguments.topic
    let tag = arguments.tag
    let requestedLimit = arguments.limit
    return await MainActor.run {
      func matches(_ value: String?, _ wanted: String?) -> Bool {
        guard let wanted = wanted?.trimmingCharacters(in: .whitespaces), !wanted.isEmpty else {
          return true
        }
        return value?.lowercased() == wanted.lowercased()
      }
      let wantedTag = tag?.trimmingCharacters(in: .whitespaces).lowercased() ?? ""
      let notes = context.allNotes()
        .filter { matches($0.subject?.value, subject) }
        .filter { matches($0.topic?.value, topic) }
        .filter { wantedTag.isEmpty || $0.tags.contains(where: { $0.value.lowercased() == wantedTag }) }
        .sorted { $0.utime > $1.utime }
      let limit = min(max(requestedLimit, 1), context.listLimit)
      let shown = notes.prefix(limit)
      context.record("Listed \(shown.count) note\(shown.count == 1 ? "" : "s")")
      if shown.isEmpty { return "No notes match." }
      var out = "\(notes.count) matching note\(notes.count == 1 ? "" : "s")"
      if notes.count > shown.count { out += ", showing the \(shown.count) most recent" }
      out += ":\n"
      out += shown.map { "- " + context.headline($0) }.joined(separator: "\n")
      return out
    }
  }
}

// MARK: - Open note

@available(macOS 27.0, iOS 27.0, *)
struct OpenNoteTool: Tool {
  let context: AssistantToolContext
  let name = "openNote"
  let description = "Opens a note in the editor so the user can see it. Only use it when the user asks to open or go to a note."

  @Generable
  struct Arguments {
    @Guide(description: "The note's id, or its title.")
    var note: String
  }

  func call(arguments: Arguments) async throws -> String {
    let reference = arguments.note
    return await MainActor.run {
      guard let note = context.findNote(reference) else {
        return "No note matches \"\(reference)\"."
      }
      context.host.openNote(id: note.id)
      context.record("Opened “\(note.getPreferedTitle())”", source: note)
      return "Opened \"\(note.getPreferedTitle())\"."
    }
  }
}

// MARK: - Create note

@available(macOS 27.0, iOS 27.0, *)
struct CreateNoteTool: Tool {
  let context: AssistantToolContext
  let name = "createNote"
  let description =
    "Creates a new note and opens it. Only use it when the user asks for a new note, such as a study guide or a summary saved as a note."

  @Generable
  struct Arguments {
    @Guide(description: "The note's title.")
    var title: String
    @Guide(
      description:
        "The note's body in Markdown. Math goes in $...$ or $$...$$. Don't repeat the title as a heading."
    )
    var body: String
  }

  func call(arguments: Arguments) async throws -> String {
    let title = arguments.title.trimmingCharacters(in: .whitespacesAndNewlines)
    let source = "# \(title.isEmpty ? "Untitled" : title)\n\n\(arguments.body)"
    let host = await MainActor.run { context.host }
    do {
      let id = try await host.createNote(markdown: source)
      await MainActor.run {
        context.addSource(id: id, title: title)
        context.record("Created “\(title)”")
      }
      return "Created and opened the note \"\(title)\"."
    } catch {
      return "Couldn't create the note: \(error.localizedDescription)"
    }
  }
}

// MARK: - Citations

@available(macOS 27.0, iOS 27.0, *)
struct NoteCitationsTool: Tool {
  let context: AssistantToolContext
  let name = "noteCitations"
  let description = "Lists the bibliography entries a note cites. Use it for questions about a note's sources or references."

  @Generable
  struct Arguments {
    @Guide(description: "The note's id or title. Leave empty for the note the user has open.")
    var note: String?
  }

  func call(arguments: Arguments) async throws -> String {
    let reference = arguments.note?.trimmingCharacters(in: .whitespaces) ?? ""
    return await MainActor.run {
      guard let note = reference.isEmpty ? context.focusedNote : context.findNote(reference) else {
        return reference.isEmpty
          ? "The user doesn't have a note open." : "No note matches \"\(reference)\"."
      }
      context.record("Checked the citations in “\(note.getPreferedTitle())”", source: note)
      if note.citations.isEmpty {
        return "\"\(note.getPreferedTitle())\" doesn't cite anything."
      }
      return note.citations.map { entry in
        let key = entry.citationKey ?? "no key"
        let title = entry.title.isEmpty ? "untitled" : entry.title
        return "- [\(key)] \(title)"
      }.joined(separator: "\n")
    }
  }
}

// MARK: - PDFs

@available(macOS 27.0, iOS 27.0, *)
struct ReadPdfTool: Tool {
  let context: AssistantToolContext
  let name = "readPdf"
  let description =
    "Reads pages of one of the user's PDFs (papers attached to their bibliography). Find PDFs with search (their ids start with \"pdf:\") or by citation key. Use it before quoting or summarizing a paper."

  @Generable
  struct Arguments {
    @Guide(description: "The PDF's id (as search returns it), its citation key, or its title.")
    var pdf: String
    @Guide(description: "The first page to read, counting from 1.", .range(1...10_000))
    var firstPage: Int
    @Guide(description: "How many pages to read.", .range(1...10))
    var pageCount: Int
  }

  func call(arguments: Arguments) async throws -> String {
    let reference = arguments.pdf
    let first = arguments.firstPage
    let count = arguments.pageCount
    guard let found = await MainActor.run(body: { context.pdfToRead(reference) }) else {
      return "No PDF matches \"\(reference)\"."
    }
    let (text, total) = await PdfText.pages(
      of: found.data, first: first, count: count, maxCharacters: found.limit)
    if total == 0 {
      return "\"\(found.title)\" couldn't be read."
    }
    if text.isEmpty {
      return "\"\(found.title)\" has \(total) pages; page \(first) is past the end."
    }
    return "\(found.headline), \(total) pages\n\n\(text)"
  }
}
