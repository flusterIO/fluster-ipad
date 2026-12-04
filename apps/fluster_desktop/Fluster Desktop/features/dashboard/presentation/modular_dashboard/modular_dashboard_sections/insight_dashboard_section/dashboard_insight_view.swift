//
//  dashboard_insight_view.swift
//  Fluster
//

import FlusterAI
import FlusterData
import SwiftData
import SwiftUI

/// A short Apple Intelligence read on what the user has been working on, with a suggestion for
/// what to look at next. Runs on the model the "Dashboard insight" AI setting allows (on device
/// only by default). The dashboard only shows it when `isAvailable`.
struct DashboardInsightView: View {
  @Query(sort: \NoteModel.utime, order: .reverse) private var notes: [NoteModel]
  @State private var insight: String?
  /// Why the last attempt failed, shown in place of the insight.
  @State private var failure: String?
  /// Bumped by Retry to run the task again.
  @State private var attempt = 0
  @State private var model: AssistantModelKind?

  /// One insight per set of recent notes for the life of the app, so returning to the dashboard
  /// doesn't run the model again.
  @MainActor private static var cache: (key: String, text: String, model: AssistantModelKind)?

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
    DashboardCard(icon: "sparkles", title: "Your week, in brief", subtitle: subtitle) {
      Group {
        if let insight {
          Text(insight)
            .textSelection(.enabled)
        } else if let failure {
          VStack(alignment: .leading, spacing: 8) {
            Text(failure)
            Button("Try again") { attempt += 1 }
              .controlSize(.small)
          }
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
    .task(id: "\(attempt)\n\(digest)") {
      await generate(for: digest)
    }
  }

  private var subtitle: String {
    switch model ?? AIFeatureRunner.preferredModel(for: .dashboardInsight) {
      case .privateCloudCompute: return "Apple Intelligence, Private Cloud Compute"
      default: return "Apple Intelligence, on device"
    }
  }

  /// Whether the card can be shown: the insight is turned on and a model it may use is ready.
  static var isAvailable: Bool {
    AIFeatureRunner.isAvailable(.dashboardInsight)
  }

  private func generate(for digest: String) async {
    // A newer digest cancels this task (`.task(id:)`), so nothing from it is shown after that.
    if let cached = Self.cache, cached.key == digest {
      insight = cached.text
      model = cached.model
      return
    }
    insight = nil
    failure = nil
    do {
      let reply = try await AIFeatureRunner.respond(
        for: .dashboardInsight,
        instructions: """
        You help a student or researcher using a note-taking app for science and math. Given the \
        notes they edited most recently, write two short sentences: first, what they have been \
        focused on; second, one specific, encouraging suggestion for what to explore or review \
        next. Speak to them directly as "you". No lists, no headings, no markdown.
        """,
        prompt: "My most recently edited notes:\n\(digest)")
      let text = reply.text.trimmingCharacters(in: .whitespacesAndNewlines)
      guard !text.isEmpty, !Task.isCancelled else { return }
      Self.cache = (key: digest, text: text, model: reply.model)
      insight = text
      model = reply.model
    } catch {
      if !Task.isCancelled {
        failure = AIFeatureRunner.describe(error, feature: .dashboardInsight)
      }
    }
  }
}
