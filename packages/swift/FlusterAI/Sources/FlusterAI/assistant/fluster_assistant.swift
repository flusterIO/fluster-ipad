//
//  fluster_assistant.swift
//  FlusterAI
//
//  The note assistant: a chat with Apple's models that can search, read, open and create the
//  user's notes. It prefers Apple's server model through Private Cloud Compute (macOS/iOS 27,
//  needs the managed entitlement) and falls back to the on-device model when PCC is unavailable,
//  fails, or the user's daily quota runs out.
//

import FlusterData
import Foundation
import FoundationModels
import Observation

@available(macOS 27.0, iOS 27.0, *)
@MainActor
@Observable
public final class FlusterAssistant {
  /// Where the user stands against their Private Cloud Compute daily limit.
  public enum QuotaState: Equatable, Sendable {
    case unknown
    case belowLimit
    case approachingLimit
    case limitReached(resetDate: Date?)
  }

  public private(set) var messages: [AssistantMessage]
  public private(set) var isResponding = false
  /// The model the next message goes to, or nil when neither is available.
  public private(set) var modelKind: AssistantModelKind?
  public private(set) var quota: QuotaState = .unknown
  /// Which AI setting decides the route (server scale or on device).
  public let feature: AIFeature

  /// Tools from outside the app, such as the Conundrum server's MCP tools. Setting this starts a
  /// new model session on the next message; the conversation itself carries over as a recap.
  @ObservationIgnored public var extraTools: [any Tool] = [] {
    didSet { session = nil }
  }

  @ObservationIgnored private let context: AssistantToolContext
  @ObservationIgnored private let persist: @MainActor ([AssistantMessage]) -> Void
  @ObservationIgnored private let serverModel = PrivateCloudComputeLanguageModel()
  @ObservationIgnored private var session: LanguageModelSession?
  @ObservationIgnored private var sessionKind: AssistantModelKind?
  @ObservationIgnored private var responseTask: Task<Void, Never>?
  /// The suggestion from the last quota error, if the model's own usage didn't offer one.
  @ObservationIgnored private var quotaSuggestion:
    PrivateCloudComputeLanguageModel.QuotaUsage.LimitIncreaseSuggestion?
  /// Set when a PCC request fails for a reason other than quota, so later messages stay on
  /// device until the conversation is reset.
  @ObservationIgnored private var serverFailed = false

  /// - Parameters:
  ///   - feature: The AI setting that picks the route.
  ///   - messages: The conversation to continue. Nil loads the assistant panel's saved one.
  ///   - persist: Saves the conversation after each change. Nil saves the assistant panel's.
  public init(
    host: any FlusterAssistantHost, feature: AIFeature = .assistant,
    messages: [AssistantMessage]? = nil,
    persist: (@MainActor ([AssistantMessage]) -> Void)? = nil
  ) {
    self.feature = feature
    context = AssistantToolContext(host: host)
    self.messages = messages ?? AssistantConversationStore.load()
    self.persist = persist ?? { AssistantConversationStore.save($0) }
    refreshStatus()
  }

  /// The Conundrum server's tools this assistant can use, by their names on the server.
  public private(set) var serverToolNames: [String] = []

  /// Lets the model use the Conundrum server's MCP tools (pass an empty list to stop).
  public func useServerTools(_ descriptors: [MCPToolDescriptor], client: ConundrumMCPClient) {
    let names = descriptors.map(\.name)
    guard names != serverToolNames else { return }
    serverToolNames = names
    extraTools = MCPToolBridge.tools(for: descriptors, client: client, context: context)
  }

  /// Whether any model can answer right now.
  public var isAvailable: Bool { modelKind != nil }

  /// Whether the user can raise their PCC limit (for example by upgrading iCloud+).
  public var canRaiseLimit: Bool {
    guard AIPreferences.hasPrivateCloudComputeEntitlement else { return false }
    return serverModel.quotaUsage.limitIncreaseSuggestion != nil || quotaSuggestion != nil
  }

  /// Shows the system's options for raising the PCC limit.
  public func showLimitOptions() {
    if let suggestion = serverModel.quotaUsage.limitIncreaseSuggestion ?? quotaSuggestion {
      suggestion.show()
    }
  }

  /// Re-reads model availability and quota. Call when the inspector appears.
  public func refreshStatus() {
    // Without the PCC entitlement, even reading the quota is an unentitled request.
    guard AIPreferences.hasPrivateCloudComputeEntitlement else {
      quota = .unknown
      modelKind = preferredModel()
      return
    }
    let usage = serverModel.quotaUsage
    if usage.isLimitReached {
      quota = .limitReached(resetDate: nil)
    } else if case .belowLimit(let info) = usage.status {
      quota = info.isApproachingLimit ? .approachingLimit : .belowLimit
    } else {
      quota = .unknown
    }
    modelKind = preferredModel()
  }

  private func preferredModel() -> AssistantModelKind? {
    if AIPreferences.allowsServerModel(feature), serverModel.isAvailable, !serverFailed,
      !isQuotaReached
    {
      return .privateCloudCompute
    }
    if SystemLanguageModel.default.isAvailable {
      return .onDevice
    }
    return nil
  }

  private var isQuotaReached: Bool {
    if case .limitReached = quota { return true }
    return false
  }

  /// Clears the conversation.
  public func reset() {
    responseTask?.cancel()
    responseTask = nil
    isResponding = false
    messages = []
    session = nil
    sessionKind = nil
    serverFailed = false
    persist(messages)
    refreshStatus()
  }

  /// Stops the reply being written.
  public func stop() {
    responseTask?.cancel()
  }

  /// Sends a message and streams the reply into `messages`.
  /// - Parameter attachments: Notes whose text is sent along with the message.
  public func send(_ text: String, attachments: [AssistantSource] = []) {
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty, !isResponding else { return }
    messages.append(
      AssistantMessage(
        role: .user, text: trimmed, attachments: attachments.isEmpty ? nil : attachments))
    messages.append(AssistantMessage(role: .assistant, text: ""))
    let replyIndex = messages.count - 1
    isResponding = true
    persist(messages)
    responseTask = Task { [weak self] in
      await self?.respond(to: trimmed, attachments: attachments, replyIndex: replyIndex)
    }
  }

  /// Whether the last reply can be written again.
  public var canRetry: Bool {
    !isResponding && messages.last?.role == .assistant
      && messages.dropLast().last?.role == .user
  }

  /// Writes the last reply again, for the same message.
  public func retryLastReply() {
    guard canRetry, let question = messages.dropLast().last else { return }
    messages.removeLast(2)
    // A new session, so the model doesn't see its own discarded answer.
    session = nil
    send(question.text, attachments: question.attachments ?? [])
  }

  // MARK: - Responding

  private func respond(to text: String, attachments: [AssistantSource], replyIndex: Int) async {
    defer {
      isResponding = false
      responseTask = nil
      persist(messages)
    }
    refreshStatus()
    context.beginReply()
    context.onActivity = { [weak self] in self?.syncActivity(replyIndex: replyIndex) }

    var retriedOnDevice = false
    var rebuiltForContext = false
    while true {
      guard let kind = modelKind else {
        fail(replyIndex, "Apple Intelligence isn't available on this Mac right now.")
        return
      }
      do {
        try await stream(text, attachments: attachments, kind: kind, replyIndex: replyIndex)
        syncActivity(replyIndex: replyIndex)
        return
      } catch is CancellationError {
        return
      } catch let error as PrivateCloudComputeLanguageModel.Error {
        if case .quotaLimitReached(let info) = error {
          quota = .limitReached(resetDate: info.resetDate)
          quotaSuggestion = info.limitIncreaseSuggestion
        } else {
          serverFailed = true
        }
        guard kind == .privateCloudCompute, !retriedOnDevice,
          SystemLanguageModel.default.isAvailable
        else {
          fail(replyIndex, error.localizedDescription)
          return
        }
        retriedOnDevice = true
        modelKind = .onDevice
        resetReply(replyIndex)
      } catch LanguageModelSession.GenerationError.exceededContextWindowSize {
        guard !rebuiltForContext else {
          fail(replyIndex, "That's more than the model can take in at once. Start a new chat and try again.")
          return
        }
        // Start a fresh session that carries a short recap of the conversation.
        rebuiltForContext = true
        session = nil
        resetReply(replyIndex)
      } catch {
        // A network or service failure on PCC: answer on device instead.
        if kind == .privateCloudCompute, !retriedOnDevice, SystemLanguageModel.default.isAvailable {
          serverFailed = true
          retriedOnDevice = true
          modelKind = .onDevice
          resetReply(replyIndex)
          continue
        }
        fail(replyIndex, error.localizedDescription)
        return
      }
    }
  }

  private func stream(
    _ text: String, attachments: [AssistantSource], kind: AssistantModelKind, replyIndex: Int
  ) async throws {
    let session = sessionFor(kind)
    let prompt = await promptText(for: text, attachments: attachments)
    for try await snapshot in session.streamResponse(to: prompt) {
      try Task.checkCancellation()
      messages[replyIndex].text = snapshot.content
    }
  }

  private func sessionFor(_ kind: AssistantModelKind) -> LanguageModelSession {
    if let session, sessionKind == kind { return session }
    switch kind {
      case .privateCloudCompute:
        context.noteTextLimit = 12_000
        context.listLimit = 30
      case .onDevice:
        context.noteTextLimit = 1_500
        context.listLimit = 10
    }
    let tools = AssistantTools.all(context: context, model: kind) + extraTools
    let instructions = instructionsText(recap: recap(for: kind))
    let newSession: LanguageModelSession
    switch kind {
      case .privateCloudCompute:
        newSession = LanguageModelSession(
          model: serverModel, tools: tools, instructions: instructions)
      case .onDevice:
        newSession = LanguageModelSession(
          model: SystemLanguageModel.default, tools: tools, instructions: instructions)
    }
    session = newSession
    sessionKind = kind
    return newSession
  }

  private func instructionsText(recap: String?) -> String {
    var text = """
      You are the assistant in Fluster, a note-taking app for academics and researchers. You help \
      the user find, understand and build on their own notes.

      - Search the user's notes with the Spotlight search tool, and read a note with readNote \
      before quoting or summarizing it.
      - "This note" means the note the user has open; get it with currentNote.
      - Base answers about the user's work on their notes, and say so when the notes don't cover \
      something. Name the notes you used by title.
      - Only open or create notes when the user asks.
      - Be concise. Use Markdown, and write math in LaTeX between $ signs.
      - Today is \(Date.now.formatted(date: .complete, time: .omitted)).
      """
    if let recap {
      text += "\n\nThe conversation so far, for context:\n\(recap)"
    }
    return text
  }

  /// A recap of recent turns for a new session, so switching model or overflowing the context
  /// doesn't lose the thread.
  private func recap(for kind: AssistantModelKind) -> String? {
    // Skip the user message and empty reply just added.
    let earlier = messages.dropLast(2).filter { !$0.text.isEmpty && !$0.failed }
    guard !earlier.isEmpty else { return nil }
    let turns = kind == .onDevice ? 4 : 12
    let perMessage = kind == .onDevice ? 300 : 1_500
    return earlier.suffix(turns).map { message in
      let who = message.role == .user ? "User" : "Assistant"
      let body =
        message.text.count > perMessage ? String(message.text.prefix(perMessage)) + "…" : message.text
      return "\(who): \(body)"
    }.joined(separator: "\n")
  }

  /// The user's message, plus the text of any attached notes and which note is open.
  private func promptText(for text: String, attachments: [AssistantSource]) async -> String {
    var prompt = text
    let attached = attachments.compactMap { context.note(id: $0.id) }
    if !attached.isEmpty {
      // Attached notes share the per-note limit, so several still fit the context.
      let saved = context.noteTextLimit
      context.noteTextLimit = max(saved / attached.count, 600)
      prompt += "\n\nNotes the user attached:"
      for note in attached {
        prompt += "\n\n---\n" + (await context.describe(note, includeText: true))
        context.record("Read the attached note “\(note.getPreferedTitle())”", source: note)
      }
      context.noteTextLimit = saved
    }
    if let note = context.focusedNote, !attached.contains(where: { $0.id == note.id }) {
      prompt += "\n\n(The user has the note \"\(note.getPreferedTitle())\" open, id \(note.id).)"
    }
    return prompt
  }

  // MARK: - Reply state

  private func syncActivity(replyIndex: Int) {
    guard messages.indices.contains(replyIndex) else { return }
    messages[replyIndex].sources = context.sources
    messages[replyIndex].activity = context.activity
  }

  private func resetReply(_ index: Int) {
    guard messages.indices.contains(index) else { return }
    messages[index].text = ""
  }

  private func fail(_ index: Int, _ reason: String) {
    guard messages.indices.contains(index) else { return }
    messages[index].text = reason
    messages[index].failed = true
    syncActivity(replyIndex: index)
  }
}
