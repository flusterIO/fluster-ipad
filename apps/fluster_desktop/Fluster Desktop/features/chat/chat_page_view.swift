//
//  chat_page_view.swift
//  Fluster
//
//  The Chat page: saved conversations on the left, the open conversation on the right. Answers
//  come from Apple's models (server scale or on device, per Settings › AI features › Chat) with
//  the app's note tools, plus whatever tools the Conundrum server offers over MCP.
//

import FlusterAI
import FlusterData
import FlusterSwift
import SwiftData
import SwiftUI

/// Keys for the chat page's own preferences.
enum ChatStorageKeys {
  /// Whether the note open in the editor is shared with the chat. Defaults to true.
  static let includeOpenNote = "chatIncludesOpenNote"
  /// Whether the chat may use the Conundrum server's tools. Defaults to true.
  static let useServerTools = "chatUsesConundrumTools"
  static let showsConversationList = "chatShowsConversationList"
}

@available(macOS 27.0, *)
struct ChatPageView: View {
  @EnvironmentObject private var appState: AppState
  @EnvironmentObject private var auth: AuthManager
  @Environment(\.modelContext) private var modelContext
  @AppStorage(ChatStorageKeys.showsConversationList) private var showsList = true
  @AppStorage(ChatStorageKeys.useServerTools) private var useServerTools = true
  @AppStorage(AIFeature.chat.storageKey) private var chatRoute: String = AIRoute.remote.rawValue

  @State private var library = ChatLibrary()
  @State private var sessions = ChatSessions()
  @State private var toolbox = ConundrumToolbox()
  @State private var server = ConundrumServerController.shared

  var body: some View {
    HStack(spacing: 0) {
      if showsList {
        ChatConversationList(library: library, sessions: sessions)
          .frame(width: 260)
          .transition(.move(edge: .leading).combined(with: .opacity))
        Divider()
      }
      Group {
        if let conversation = library.selected {
          let assistant = sessions.assistant(for: conversation, makeHost: makeHost, library: library)
          ChatThreadView(
            conversation: conversation, assistant: assistant, toolbox: toolbox, server: server,
            library: library
          )
          .id(conversation.id)
          .onAppear { applyServerTools(to: assistant) }
        } else {
          ChatNoConversationView { library.newConversation() }
        }
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    .animation(.easeOut(duration: 0.2), value: showsList)
    .toolbar {
      ToolbarItem(placement: .navigation) {
        Button {
          showsList.toggle()
        } label: {
          Label("Conversations", systemImage: "sidebar.squares.leading")
        }
        .help(showsList ? "Hide conversations" : "Show conversations")
      }
      ToolbarItem(placement: .primaryAction) {
        Button {
          library.newConversation()
        } label: {
          Label("New Chat", systemImage: "square.and.pencil")
        }
        .keyboardShortcut("n", modifiers: [.command, .option])
        .help("New chat (⌥⌘N)")
      }
    }
    .task {
      if library.conversations.isEmpty { library.newConversation() }
      await server.monitor()
    }
    .task(id: server.status.isRunning) {
      await toolbox.refresh(serverRunning: server.status.isRunning, endpoint: server.mcpEndpoint)
      sessions.forEach { applyServerTools(to: $0) }
    }
    .onChange(of: useServerTools) {
      sessions.forEach { applyServerTools(to: $0) }
    }
    .onChange(of: chatRoute) {
      sessions.forEach { $0.refreshStatus() }
    }
  }

  private func makeHost() -> AppAssistantHost {
    let authManager = auth
    return AppAssistantHost(
      modelContext: modelContext, appState: appState,
      isSubscribed: { [weak authManager] in authManager?.hasActiveSubscriptions ?? false },
      includesEditingNote: {
        UserDefaults.standard.object(forKey: ChatStorageKeys.includeOpenNote) as? Bool ?? true
      })
  }

  private func applyServerTools(to assistant: FlusterAssistant) {
    if useServerTools, case .ready(let tools) = toolbox.state, let client = toolbox.client {
      assistant.useServerTools(tools, client: client)
    } else if let client = toolbox.client {
      assistant.useServerTools([], client: client)
    }
  }
}

// MARK: - Sessions

/// One assistant per conversation opened this launch, so a reply keeps streaming while the user
/// looks at another conversation.
@available(macOS 27.0, *)
@MainActor
@Observable
final class ChatSessions {
  @ObservationIgnored private var assistants: [UUID: FlusterAssistant] = [:]

  func assistant(
    for conversation: ChatConversation, makeHost: () -> AppAssistantHost, library: ChatLibrary
  ) -> FlusterAssistant {
    if let existing = assistants[conversation.id] { return existing }
    let id = conversation.id
    let assistant = FlusterAssistant(
      host: makeHost(), feature: .chat, messages: conversation.messages,
      persist: { [weak library] messages in library?.update(id: id, messages: messages) })
    assistants[id] = assistant
    return assistant
  }

  func isResponding(_ id: UUID) -> Bool {
    assistants[id]?.isResponding ?? false
  }

  func discard(_ id: UUID) {
    assistants[id]?.stop()
    assistants[id] = nil
  }

  func forEach(_ body: (FlusterAssistant) -> Void) {
    assistants.values.forEach(body)
  }
}

// MARK: - Conundrum server tools

/// The Conundrum server's MCP tools, fetched whenever the server comes up.
@available(macOS 27.0, *)
@MainActor
@Observable
final class ConundrumToolbox {
  enum State: Equatable {
    case serverStopped
    case loading
    case ready([MCPToolDescriptor])
    case failed(String)
  }

  private(set) var state: State = .serverStopped
  @ObservationIgnored private(set) var client: ConundrumMCPClient?

  var tools: [MCPToolDescriptor] {
    if case .ready(let tools) = state { return tools }
    return []
  }

  func refresh(serverRunning: Bool, endpoint: URL) async {
    guard serverRunning else {
      state = .serverStopped
      await client?.disconnect()
      return
    }
    if client?.endpoint != endpoint {
      client = ConundrumMCPClient(endpoint: endpoint)
    }
    guard let client else { return }
    state = .loading
    do {
      try await client.connect()
      state = .ready(try await client.listTools())
    } catch is CancellationError {
      return
    } catch {
      state = .failed(error.localizedDescription)
    }
  }
}

// MARK: - Empty

private struct ChatNoConversationView: View {
  let newChat: () -> Void

  var body: some View {
    ContentUnavailableView {
      Label("No chat selected", systemImage: "bubble.left.and.text.bubble.right")
    } description: {
      Text("Pick a conversation, or start a new one.")
    } actions: {
      Button("New Chat", action: newChat)
        .buttonStyle(.borderedProminent)
    }
  }
}
