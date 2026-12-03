//
//  File.swift
//  FlusterAI
//
//  Created by Andrew on 3/23/26.
//

import ConundrumSwift
import FlusterData
import Foundation
import FoundationModels

private let noteSummaryInstructions = """
  You are a brilliant assistant for a top tier academic's note taking application. Write an a paragraph representing an abstract for this note as if it were a peer reviewed paper, in no more than 150 words.

  An example summary:

  "Dr. Philips reviews his findings regarding the recent cooperative effort with Dr. Stevens. The efforts seem to be showing promise as demonstrated by a MAPE of just 0.3%. The note goes on to show this agreement through a series of plots, and is finalized by a short plan to follow through with Dr. Stevens."
  """

/// A session for streaming a note summary, on the model the "Note summaries" setting allows.
/// Nil when summaries are turned off or no model is available.
@MainActor
public func getNoteSummaryLanguageModelSession(_ details: AIUserDetails) -> LanguageModelSession? {
  var instructions = noteSummaryInstructions
  if details.preferred_name?.isEmpty == false {
    instructions += "\n\n" + details.toUserDescription()
  }
  return AIFeatureRunner.makeSession(for: .noteSummary, instructions: instructions)
}

/// Summarizes a note, on the model the user's "Note summaries" setting allows.
/// Throws `AIFeatureRunnerError.disabled` when summaries are turned off.
@MainActor
public func generateNoteSummary(focusedNote: NoteModel, details: AIUserDetails)
  async throws -> AiPhase2Response
{
  let content = try await focusedNote.markdown.body.conundrumToAIInput(
    noteId: focusedNote.id,
    // uiParams should be completely irrelevant here since we're only rendering for AI.
    uiParams: UiParams(
      darkMode: true, fontScalar: 1, mathFontScalar: 1.2, syntaxTheme: .solarizedDark))
  var instructions = noteSummaryInstructions
  if details.preferred_name?.isEmpty == false {
    instructions += "\n\n" + details.toUserDescription()
  }
  let reply = try await AIFeatureRunner.respond(
    for: .noteSummary, instructions: instructions, prompt: content)
  return AiPhase2Response(
    success: true, replaceWith: nil,
    // The model's summary. (This previously returned the note's own text by mistake.)
    res: reply.text.trimmingCharacters(in: .whitespacesAndNewlines),
    userMessage: nil, id: nil,
    model: reply.model == .privateCloudCompute ? .privateCloudCompute : .localFoundationModels)
}
