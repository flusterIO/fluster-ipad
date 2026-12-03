//
//  dashboard_insight_view.swift
//  Fluster
//

import FlusterData
import FoundationModels
import SwiftData
import SwiftUI

/// A short, on-device Apple Intelligence read on what the user has been working on, with a
/// suggestion for what to look at next. The dashboard only shows it when `isAvailable`; nothing
/// leaves the device.
struct DashboardInsightView: View {
  @Query(sort: \NoteModel.utime, order: .reverse) private var notes: [NoteModel]
  @State private var insight: String?
  @State private var failed = false

  /// One insight per set of recent notes for the life of the app, so returning to the dashboard
  /// doesn't run the model again.
  @MainActor private static var cache: (key: String, text: String)?

  private var recentNotes: ArraySlice<NoteModel> { notes.prefix(8) }

  /// What the model is told about: titles, subjects, topics and summaries of recent notes.
  private var digest: String {
    var lines: [String] = []
    for note in recentNotes {
      var line: String = "- \(note.getPreferedTitle())"
      var context: [String] = []
      if let subject = note.subject?.value { context.append("subject: \(subject)") }
      if let topic = note.topic?.value { context.append("topic: \(topic)") }
      if !context.isEmpty { line += " (\(context.joined(separator: ", ")))" }
      if let summary = note.frontMatter.summary?.body, !summary.isEmpty {
        line += ": \(String(summary.prefix(200)))"
      }
      lines.append(line)
    }
    return lines.joined(separator: "\n")
  }

  var body: some View {
    DashboardCard(icon: "sparkles", title: "Your week, in brief", subtitle: "Apple Intelligence, on device") {
      Group {
        if let insight {
          Text(insight)
            .textSelection(.enabled)
        } else if failed {
          Text("Apple Intelligence couldn't summarize your notes right now.")
        } else {
          HStack(spacing: 8) {
            ProgressView()
              .controlSize(.small)
            Text("Reading your recent notes…")
          }
        }
      }
      .font(.callout)
      .foregroundStyle(.secondary)
      .fixedSize(horizontal: false, vertical: true)
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
    .task(id: digest) {
      await generate(for: digest)
    }
  }

  /// Whether the card can be shown: Apple Intelligence is on and ready on this Mac.
  static var isAvailable: Bool {
    SystemLanguageModel.default.isAvailable
  }

  private func generate(for digest: String) async {
    // A newer digest cancels this task (`.task(id:)`), so nothing from it is shown after that.
    if let cached = Self.cache, cached.key == digest {
      insight = cached.text
      return
    }
    insight = nil
    failed = false
    do {
      let session = LanguageModelSession(instructions: {
        """
        You help a student or researcher using a note-taking app for science and math. Given the \
        notes they edited most recently, write two short sentences: first, what they have been \
        focused on; second, one specific, encouraging suggestion for what to explore or review \
        next. Speak to them directly as "you". No lists, no headings, no markdown.
        """
      })
      let response = try await session.respond(to: "My most recently edited notes:\n\(digest)")
      let text = response.content.trimmingCharacters(in: .whitespacesAndNewlines)
      guard !text.isEmpty, !Task.isCancelled else { return }
      Self.cache = (key: digest, text: text)
      insight = text
    } catch {
      if !Task.isCancelled {
        failed = true
      }
    }
  }
}
