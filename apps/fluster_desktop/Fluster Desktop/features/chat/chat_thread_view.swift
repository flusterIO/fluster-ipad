//
//  chat_thread_view.swift
//  Fluster
//

import FlusterAI
import FlusterData
import SwiftData
import SwiftUI

/// One conversation: a header with the model and Conundrum server, the messages, and the composer.
@available(macOS 27.0, *)
struct ChatThreadView: View {
  let conversation: ChatConversation
  let assistant: FlusterAssistant
  let toolbox: ConundrumToolbox
  let server: ConundrumServerController
  let library: ChatLibrary

  @EnvironmentObject private var appState: AppState
  @AppStorage(ChatStorageKeys.includeOpenNote) private var includeOpenNote = true
  @State private var draft = ""
  @State private var attachments: [AssistantSource] = []

  /// Messages are set in a column this wide at most, for comfortable reading.
  static let readingWidth: CGFloat = 760

  var body: some View {
    VStack(spacing: 0) {
      ChatHeaderView(
        assistant: assistant, toolbox: toolbox, server: server, title: conversation.title)
      Divider()
      if assistant.messages.isEmpty {
        ChatEmptyStateView(openNoteTitle: openNoteTitle) { prompt, attachOpenNote in
          if prompt.hasSuffix("…") {
            draft = String(prompt.dropLast()) + " "
          } else {
            var attached = attachments
            if attachOpenNote, let source = openNoteSource, !attached.contains(source) {
              attached.append(source)
            }
            assistant.send(prompt, attachments: attached)
            attachments = []
          }
        }
      } else {
        transcript
      }
      ChatComposerView(
        assistant: assistant, draft: $draft, attachments: $attachments,
        openNoteTitle: openNoteTitle, includeOpenNote: $includeOpenNote
      )
      .frame(maxWidth: Self.readingWidth + 40)
      .frame(maxWidth: .infinity)
      .padding(.horizontal, 20)
      .padding(.bottom, 16)
      .padding(.top, 8)
    }
    .onAppear { assistant.refreshStatus() }
  }

  private var transcript: some View {
    ScrollViewReader { proxy in
      ScrollView {
        LazyVStack(alignment: .leading, spacing: 22) {
          ForEach(assistant.messages) { message in
            ChatMessageView(
              message: message,
              isStreaming: assistant.isResponding && message.id == assistant.messages.last?.id,
              isLast: message.id == assistant.messages.last?.id,
              canRetry: assistant.canRetry,
              retry: { assistant.retryLastReply() },
              open: open
            )
            .id(message.id)
          }
          Color.clear.frame(height: 1).id(Self.bottomId)
        }
        .frame(maxWidth: Self.readingWidth)
        .padding(.horizontal, 28)
        .padding(.vertical, 24)
        .frame(maxWidth: .infinity)
      }
      .scrollIndicators(.automatic)
      .onChange(of: assistant.messages.last?.text) {
        proxy.scrollTo(Self.bottomId, anchor: .bottom)
      }
      .onChange(of: assistant.messages.count) {
        withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo(Self.bottomId, anchor: .bottom) }
      }
      .onAppear { proxy.scrollTo(Self.bottomId, anchor: .bottom) }
    }
  }

  private static let bottomId = "chat-bottom"

  // MARK: - Notes

  @Environment(\.modelContext) private var modelContext

  private var openNote: NoteModel? {
    guard let id = appState.editingNoteId else { return nil }
    let descriptor = FetchDescriptor<NoteModel>(
      predicate: #Predicate<NoteModel> { note in note.id == id })
    return try? modelContext.fetch(descriptor).first
  }

  private var openNoteTitle: String? { openNote?.getPreferedTitle() }

  private var openNoteSource: AssistantSource? {
    openNote.map { AssistantSource(id: $0.id, title: $0.getPreferedTitle()) }
  }

  private func open(_ source: AssistantSource) {
    let key =
      UserDefaults.standard.string(forKey: AppStorageKeys.defaultNoteView.rawValue)
      .flatMap(DefaultNoteView.init(rawValue:)) ?? .editor
    appState.openNote(id: source.id, in: key.toMainKey())
  }
}

// MARK: - Header

@available(macOS 27.0, *)
private struct ChatHeaderView: View {
  let assistant: FlusterAssistant
  let toolbox: ConundrumToolbox
  let server: ConundrumServerController
  let title: String
  @AppStorage(AIFeature.chat.storageKey) private var route: String = AIRoute.remote.rawValue
  @AppStorage(ChatStorageKeys.useServerTools) private var useServerTools = true
  @State private var showsServer = false

  var body: some View {
    HStack(spacing: 12) {
      Text(title)
        .font(.headline)
        .lineLimit(1)
        .truncationMode(.tail)
      Spacer(minLength: 12)
      modelMenu
      serverButton
    }
    .padding(.horizontal, 16)
    .padding(.vertical, 9)
  }

  private var modelMenu: some View {
    Menu {
      Picker("Model", selection: $route) {
        ForEach(AIRoute.allCases) { option in
          Text(option.label).tag(option.rawValue)
        }
      }
      .pickerStyle(.inline)
      if assistant.canRaiseLimit {
        Divider()
        Button("Usage Limit Options…") { assistant.showLimitOptions() }
      }
    } label: {
      HStack(spacing: 5) {
        Image(systemName: modelIcon)
        Text(modelLabel)
        if let quota = quotaLabel {
          Text(quota.text)
            .foregroundStyle(quota.color)
        }
      }
      .font(.callout)
    }
    .menuStyle(.borderlessButton)
    .fixedSize()
    .help(modelHelp)
  }

  private var serverButton: some View {
    Button {
      showsServer.toggle()
    } label: {
      HStack(spacing: 5) {
        Circle()
          .fill(serverColor)
          .frame(width: 7, height: 7)
        Text(serverLabel)
      }
      .font(.callout)
    }
    .buttonStyle(.borderless)
    .help("Conundrum server")
    .popover(isPresented: $showsServer, arrowEdge: .bottom) {
      ChatServerPopover(toolbox: toolbox, server: server, useServerTools: $useServerTools)
    }
  }

  private var modelIcon: String {
    switch assistant.modelKind {
      case .privateCloudCompute: return "cloud"
      case .onDevice: return "laptopcomputer"
      case nil: return "exclamationmark.triangle"
    }
  }

  private var modelLabel: String {
    switch assistant.modelKind {
      case .privateCloudCompute: return "Server scale"
      case .onDevice: return "On device"
      case nil: return "Unavailable"
    }
  }

  private var modelHelp: String {
    switch assistant.modelKind {
      case .privateCloudCompute:
        return "Apple’s server model, through Private Cloud Compute."
      case .onDevice:
        return route == AIRoute.remote.rawValue
          ? "The on-device model. The server model isn’t available right now."
          : "The Apple Intelligence model on this Mac."
      case nil:
        return "Turn on Apple Intelligence in System Settings to chat."
    }
  }

  private var quotaLabel: (text: String, color: Color)? {
    switch assistant.quota {
      case .approachingLimit: return ("· nearing limit", .orange)
      case .limitReached: return ("· limit reached", .red)
      default: return nil
    }
  }

  private var serverLabel: String {
    switch toolbox.state {
      case .ready(let tools) where useServerTools:
        return "Conundrum · \(tools.count) tool\(tools.count == 1 ? "" : "s")"
      case .ready: return "Conundrum · tools off"
      case .loading: return "Conundrum"
      case .failed: return "Conundrum · error"
      case .serverStopped: return server.status == .starting ? "Conundrum · starting" : "Conundrum · off"
    }
  }

  private var serverColor: Color {
    switch toolbox.state {
      case .ready: return useServerTools ? .green : .secondary
      case .loading: return .yellow
      case .failed: return .red
      case .serverStopped: return server.status == .starting ? .yellow : .secondary
    }
  }
}

/// The Conundrum server's state and tools, with a button to start it.
@available(macOS 27.0, *)
private struct ChatServerPopover: View {
  let toolbox: ConundrumToolbox
  let server: ConundrumServerController
  @Binding var useServerTools: Bool
  @EnvironmentObject private var appState: AppState

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        Text("Conundrum Server")
          .font(.headline)
        Spacer()
        ConundrumServerStatusBadge(status: server.status)
      }
      switch server.status {
        case .running:
          Toggle("Use the server’s tools in chat", isOn: $useServerTools)
          toolList
        case .stopped, .failed:
          Text(stoppedText)
            .font(.callout)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
          HStack {
            if server.executableURL != nil {
              Button("Start Server") { Task { await server.start() } }
                .buttonStyle(.borderedProminent)
            }
            Button("Server Settings…") { appState.mainView = .settings }
          }
        case .starting, .checking, .unknown:
          HStack(spacing: 8) {
            ProgressView().controlSize(.small)
            Text("Waiting for the server…").foregroundStyle(.secondary)
          }
        case .portInUse:
          Text("Another app is using port \(server.port). Choose a different port in Settings.")
            .font(.callout)
            .foregroundStyle(.secondary)
          Button("Server Settings…") { appState.mainView = .settings }
      }
    }
    .padding(16)
    .frame(width: 340)
  }

  @ViewBuilder
  private var toolList: some View {
    switch toolbox.state {
      case .ready(let tools) where tools.isEmpty:
        Text("The server doesn’t offer any tools yet.")
          .font(.callout)
          .foregroundStyle(.secondary)
      case .ready(let tools):
        ScrollView {
          VStack(alignment: .leading, spacing: 8) {
            ForEach(tools) { tool in
              VStack(alignment: .leading, spacing: 2) {
                Text(tool.title ?? tool.name)
                  .font(.callout.weight(.medium))
                if !tool.description.isEmpty {
                  Text(tool.description)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
                }
              }
              .frame(maxWidth: .infinity, alignment: .leading)
            }
          }
        }
        .frame(maxHeight: 220)
        .opacity(useServerTools ? 1 : 0.5)
      case .loading:
        ProgressView().controlSize(.small)
      case .failed(let message):
        Text(message)
          .font(.caption)
          .foregroundStyle(.red)
          .fixedSize(horizontal: false, vertical: true)
      case .serverStopped:
        EmptyView()
    }
  }

  private var stoppedText: String {
    if case .failed(let message) = server.status { return message }
    if server.executableURL == nil {
      return "The server isn’t running on port \(server.port), and this build of Fluster doesn’t include the Conundrum CLI. Run `cdrm run-server` in a terminal."
    }
    return "The server isn’t running on port \(server.port). Chat works without it, but can’t use its tools."
  }
}

// MARK: - Empty state

@available(macOS 27.0, *)
private struct ChatEmptyStateView: View {
  let openNoteTitle: String?
  /// The prompt, and whether to attach the open note.
  let pick: (String, Bool) -> Void

  private struct Suggestion: Identifiable {
    let icon: String
    let title: String
    let prompt: String
    let attachOpenNote: Bool
    var id: String { title }
  }

  private var suggestions: [Suggestion] {
    var items: [Suggestion] = []
    if let openNoteTitle {
      items.append(
        Suggestion(
          icon: "text.redaction", title: "Summarize “\(openNoteTitle)”",
          prompt: "Summarize this note in a short paragraph, then list its key points.",
          attachOpenNote: true))
      items.append(
        Suggestion(
          icon: "questionmark.bubble", title: "Quiz me on “\(openNoteTitle)”",
          prompt: "Ask me five questions that test whether I understand this note, one at a time.",
          attachOpenNote: true))
    }
    items.append(
      Suggestion(
        icon: "calendar", title: "What have I been working on?",
        prompt: "What have I been writing about over the last week? Group it by subject.",
        attachOpenNote: false))
    items.append(
      Suggestion(
        icon: "point.3.connected.trianglepath.dotted", title: "Find connections",
        prompt: "Find notes of mine that cover related ideas but don't cite each other, and explain the links.",
        attachOpenNote: false))
    if openNoteTitle == nil {
      items.append(
        Suggestion(
          icon: "list.bullet.clipboard", title: "Plan a study session",
          prompt: "Make a one-hour study plan from my most recently edited notes.",
          attachOpenNote: false))
      items.append(
        Suggestion(
          icon: "magnifyingglass", title: "Search my notes for…", prompt: "Find my notes about…",
          attachOpenNote: false))
    }
    return items
  }

  var body: some View {
    ScrollView {
      VStack(spacing: 24) {
        VStack(spacing: 8) {
          Image(systemName: "bubble.left.and.text.bubble.right")
            .font(.system(size: 36, weight: .light))
            .foregroundStyle(.tint)
          Text("What are we working on?")
            .font(.title2.weight(.semibold))
          Text("Ask about anything in your notes. Fluster finds, reads and cites them for you.")
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
        }
        LazyVGrid(
          columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)],
          spacing: 12
        ) {
          ForEach(suggestions) { suggestion in
            Button {
              pick(suggestion.prompt, suggestion.attachOpenNote)
            } label: {
              HStack(alignment: .top, spacing: 10) {
                Image(systemName: suggestion.icon)
                  .foregroundStyle(.tint)
                  .frame(width: 18)
                Text(suggestion.title)
                  .multilineTextAlignment(.leading)
                  .lineLimit(2)
                Spacer(minLength: 0)
              }
              .padding(14)
              .frame(maxWidth: .infinity, minHeight: 62, alignment: .topLeading)
              .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12))
              .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.quaternary))
              .contentShape(RoundedRectangle(cornerRadius: 12))
            }
            .buttonStyle(.plain)
          }
        }
        .frame(maxWidth: 560)
      }
      .padding(32)
      .frame(maxWidth: .infinity, minHeight: 360)
    }
    .defaultScrollAnchor(.center)
  }
}
