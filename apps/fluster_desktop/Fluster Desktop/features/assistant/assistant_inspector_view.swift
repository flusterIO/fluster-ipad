//
//  assistant_inspector_view.swift
//  Fluster
//

import FlusterAI
import FlusterData
import SwiftData
import SwiftUI

@available(macOS 27.0, *)
struct AssistantInspectorView: View {
  @Bindable var assistant: FlusterAssistant
  @ObservedObject var appState: AppState
  @Environment(\.modelContext) private var modelContext
  @State private var draft = ""
  @FocusState private var inputFocused: Bool

  var body: some View {
    VStack(spacing: 0) {
      AssistantStatusBar(assistant: assistant)
      Divider()
      if assistant.messages.isEmpty {
        AssistantEmptyState(hasOpenNote: openNoteTitle != nil) { prompt in
          if prompt.hasSuffix("…") {
            // An open-ended suggestion: start the message and let the user finish it.
            draft = String(prompt.dropLast()) + " "
            inputFocused = true
          } else {
            send(prompt)
          }
        }
      } else {
        messageList
      }
      Divider()
      inputArea
    }
    .onAppear {
      assistant.refreshStatus()
      inputFocused = true
    }
  }

  // MARK: - Messages

  private var messageList: some View {
    ScrollViewReader { proxy in
      ScrollView {
        LazyVStack(alignment: .leading, spacing: 14) {
          ForEach(assistant.messages) { message in
            AssistantMessageView(
              message: message,
              isStreaming: assistant.isResponding && message.id == assistant.messages.last?.id,
              openNote: open
            )
            .id(message.id)
          }
          Color.clear.frame(height: 1).id(bottomId)
        }
        .padding(14)
      }
      .onChange(of: assistant.messages.last?.text) {
        proxy.scrollTo(bottomId, anchor: .bottom)
      }
      .onChange(of: assistant.messages.count) {
        withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo(bottomId, anchor: .bottom) }
      }
      .onAppear { proxy.scrollTo(bottomId, anchor: .bottom) }
    }
  }

  private let bottomId = "assistant-bottom"

  // MARK: - Input

  private var inputArea: some View {
    VStack(alignment: .leading, spacing: 8) {
      if let title = openNoteTitle {
        Label(title, systemImage: "doc.text")
          .font(.caption)
          .foregroundStyle(.secondary)
          .lineLimit(1)
          .help("The assistant can see the note you have open")
      }
      HStack(alignment: .bottom, spacing: 8) {
        TextField(
          assistant.isAvailable ? "Ask about your notes" : "Apple Intelligence is unavailable",
          text: $draft, axis: .vertical
        )
        .textFieldStyle(.plain)
        .lineLimit(1...6)
        .focused($inputFocused)
        .onSubmit { send(draft) }
        .disabled(!assistant.isAvailable)

        if assistant.isResponding {
          Button {
            assistant.stop()
          } label: {
            Image(systemName: "stop.circle.fill").font(.title2)
          }
          .buttonStyle(.plain)
          .help("Stop")
        } else {
          Button {
            send(draft)
          } label: {
            Image(systemName: "arrow.up.circle.fill").font(.title2)
          }
          .buttonStyle(.plain)
          .foregroundStyle(canSend ? Color.accentColor : Color.secondary)
          .disabled(!canSend)
          .keyboardShortcut(.return, modifiers: .command)
          .help("Send")
        }
      }
      .padding(10)
      .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12))
    }
    .padding(12)
  }

  private var canSend: Bool {
    assistant.isAvailable && !assistant.isResponding
      && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
  }

  private func send(_ text: String) {
    guard assistant.isAvailable, !assistant.isResponding else { return }
    assistant.send(text)
    draft = ""
  }

  private func open(_ source: AssistantSource) {
    let key =
      UserDefaults.standard.string(forKey: AppStorageKeys.defaultNoteView.rawValue)
      .flatMap(DefaultNoteView.init(rawValue:)) ?? .editor
    appState.openNote(id: source.id, in: key.toMainKey())
  }

  /// The title of the note on screen, if any. Mirrors `AppAssistantHost.focusedNoteId`.
  private var openNoteTitle: String? {
    switch appState.mainView {
      case .noteEditingPage, .noteViewMdx, .paper, .editingNoteBibliography, .editingNoteDetails:
        guard let id = appState.editingNoteId else { return nil }
        let descriptor = FetchDescriptor<NoteModel>(
          predicate: #Predicate<NoteModel> { note in note.id == id })
        return (try? modelContext.fetch(descriptor).first)?.getPreferedTitle()
      default:
        return nil
    }
  }
}

// MARK: - Status bar

@available(macOS 27.0, *)
private struct AssistantStatusBar: View {
  let assistant: FlusterAssistant

  var body: some View {
    HStack(spacing: 8) {
      Label(modelName, systemImage: modelIcon)
        .font(.caption.weight(.medium))
        .foregroundStyle(.secondary)
        .help(modelHelp)
      quotaView
      Spacer()
      Button {
        assistant.reset()
      } label: {
        Image(systemName: "square.and.pencil")
      }
      .buttonStyle(.borderless)
      .disabled(assistant.messages.isEmpty)
      .help("New chat")
    }
    .padding(.horizontal, 14)
    .padding(.vertical, 10)
  }

  private var modelName: String {
    assistant.modelKind?.displayName ?? "Unavailable"
  }

  private var modelIcon: String {
    switch assistant.modelKind {
      case .privateCloudCompute: return "cloud"
      case .onDevice: return "laptopcomputer"
      case nil: return "exclamationmark.triangle"
    }
  }

  private var modelHelp: String {
    switch assistant.modelKind {
      case .privateCloudCompute:
        return "Answered by Apple's server model through Private Cloud Compute. Your notes aren't stored or seen by Apple."
      case .onDevice:
        return "Answered by the Apple Intelligence model on this Mac."
      case nil:
        return "Turn on Apple Intelligence in System Settings to use the assistant."
    }
  }

  @ViewBuilder
  private var quotaView: some View {
    switch assistant.quota {
      case .approachingLimit:
        quotaLabel("Nearing daily limit", color: .orange)
      case .limitReached(let resetDate):
        quotaLabel(
          resetDate.map { "Limit reached until \($0.formatted(date: .omitted, time: .shortened))" }
            ?? "Daily limit reached",
          color: .red)
      case .belowLimit, .unknown:
        EmptyView()
    }
  }

  private func quotaLabel(_ text: String, color: Color) -> some View {
    HStack(spacing: 6) {
      Text(text)
        .font(.caption)
        .foregroundStyle(color)
      if assistant.canRaiseLimit {
        Button("Options") { assistant.showLimitOptions() }
          .buttonStyle(.link)
          .font(.caption)
      }
    }
  }
}

// MARK: - Empty state

private struct AssistantEmptyState: View {
  let hasOpenNote: Bool
  let send: (String) -> Void

  private var suggestions: [String] {
    var items: [String] = []
    if hasOpenNote {
      items.append("Summarize this note")
      items.append("Make a study guide from this note")
      items.append("What does this note cite?")
    }
    items.append("What have I written about lately?")
    items.append("Find my notes about…")
    return items
  }

  var body: some View {
    VStack(spacing: 16) {
      Spacer()
      Image(systemName: "sparkles")
        .font(.system(size: 34))
        .foregroundStyle(.tint)
      Text("Ask about your notes")
        .font(.title3.weight(.semibold))
      Text("Search, summarize and build on everything you've written.")
        .font(.callout)
        .foregroundStyle(.secondary)
        .multilineTextAlignment(.center)
      VStack(spacing: 6) {
        ForEach(suggestions, id: \.self) { suggestion in
          Button {
            send(suggestion)
          } label: {
            Text(suggestion)
              .frame(maxWidth: .infinity, alignment: .leading)
              .padding(.horizontal, 12)
              .padding(.vertical, 8)
              .background(.background.secondary, in: RoundedRectangle(cornerRadius: 8))
          }
          .buttonStyle(.plain)
        }
      }
      .padding(.top, 4)
      Spacer()
    }
    .padding(20)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }
}

// MARK: - Message

private struct AssistantMessageView: View {
  let message: AssistantMessage
  let isStreaming: Bool
  let openNote: (AssistantSource) -> Void
  @State private var showsActivity = false

  var body: some View {
    switch message.role {
      case .user:
        HStack {
          Spacer(minLength: 40)
          Text(message.text)
            .textSelection(.enabled)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Color.accentColor.opacity(0.15), in: RoundedRectangle(cornerRadius: 12))
        }
      case .assistant:
        VStack(alignment: .leading, spacing: 8) {
          if message.text.isEmpty && isStreaming {
            HStack(spacing: 6) {
              ProgressView().controlSize(.small)
              Text(message.activity.last ?? "Thinking…")
                .font(.callout)
                .foregroundStyle(.secondary)
            }
          } else {
            Text(rendered)
              .textSelection(.enabled)
              .foregroundStyle(message.failed ? Color.red : Color.primary)
          }
          if !message.sources.isEmpty {
            SourceChips(sources: message.sources, open: openNote)
          }
          if !message.activity.isEmpty && !isStreaming {
            DisclosureGroup(isExpanded: $showsActivity) {
              VStack(alignment: .leading, spacing: 2) {
                ForEach(Array(message.activity.enumerated()), id: \.offset) { _, line in
                  Text(line)
                }
              }
              .font(.caption)
              .foregroundStyle(.secondary)
              .frame(maxWidth: .infinity, alignment: .leading)
            } label: {
              Text("\(message.activity.count) step\(message.activity.count == 1 ? "" : "s")")
                .font(.caption)
                .foregroundStyle(.secondary)
            }
          }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
  }

  private var rendered: AttributedString {
    (try? AttributedString(
      markdown: message.text,
      options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
      ?? AttributedString(message.text)
  }
}

private struct SourceChips: View {
  let sources: [AssistantSource]
  let open: (AssistantSource) -> Void

  var body: some View {
    FlowLayout(spacing: 6) {
      ForEach(sources) { source in
        Button {
          open(source)
        } label: {
          Label(source.title, systemImage: "doc.text")
            .font(.caption)
            .lineLimit(1)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(.background.secondary, in: Capsule())
        }
        .buttonStyle(.plain)
        .help("Open “\(source.title)”")
      }
    }
  }
}
