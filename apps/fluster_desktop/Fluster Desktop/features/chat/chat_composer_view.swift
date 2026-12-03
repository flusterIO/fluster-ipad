//
//  chat_composer_view.swift
//  Fluster
//

import FlusterAI
import FlusterData
import SwiftData
import SwiftUI

/// Where the user writes: attached notes, the open-note toggle, the text, and send/stop.
/// Return sends; Option-Return starts a new line.
@available(macOS 27.0, *)
struct ChatComposerView: View {
  let assistant: FlusterAssistant
  @Binding var draft: String
  @Binding var attachments: [AssistantSource]
  let openNoteTitle: String?
  @Binding var includeOpenNote: Bool

  @FocusState private var focused: Bool
  @State private var showsNotePicker = false

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      if !attachments.isEmpty {
        FlowLayout(spacing: 6) {
          ForEach(attachments) { source in
            HStack(spacing: 4) {
              Image(systemName: "paperclip")
              Text(source.title).lineLimit(1)
              Button {
                attachments.removeAll { $0.id == source.id }
              } label: {
                Image(systemName: "xmark.circle.fill")
              }
              .buttonStyle(.plain)
              .foregroundStyle(.secondary)
              .help("Remove")
            }
            .font(.caption)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(.quaternary.opacity(0.6), in: Capsule())
          }
        }
      }

      TextField(placeholder, text: $draft, axis: .vertical)
        .textFieldStyle(.plain)
        .font(.body)
        .lineLimit(1...10)
        .focused($focused)
        .onSubmit(send)
        .disabled(!assistant.isAvailable)

      HStack(spacing: 10) {
        Button {
          showsNotePicker.toggle()
        } label: {
          Image(systemName: "paperclip")
        }
        .buttonStyle(.borderless)
        .help("Attach notes")
        .popover(isPresented: $showsNotePicker, arrowEdge: .top) {
          ChatNotePicker(attachments: $attachments)
        }

        if let openNoteTitle {
          Toggle(isOn: $includeOpenNote) {
            Label(openNoteTitle, systemImage: "doc.text")
              .lineLimit(1)
          }
          .toggleStyle(.button)
          .buttonStyle(.borderless)
          .font(.caption)
          .foregroundStyle(includeOpenNote ? Color.accentColor : Color.secondary)
          .help(
            includeOpenNote
              ? "The chat can see the note open in the editor. Click to stop sharing it."
              : "Share the note open in the editor with the chat.")
        }

        Spacer()

        if assistant.isResponding {
          Button(action: assistant.stop) {
            Image(systemName: "stop.circle.fill")
              .font(.system(size: 22))
          }
          .buttonStyle(.plain)
          .keyboardShortcut(".", modifiers: .command)
          .help("Stop (⌘.)")
        } else {
          Button(action: send) {
            Image(systemName: "arrow.up.circle.fill")
              .font(.system(size: 22))
          }
          .buttonStyle(.plain)
          .foregroundStyle(canSend ? Color.accentColor : Color.secondary.opacity(0.5))
          .disabled(!canSend)
          .help("Send (Return)")
        }
      }
    }
    .padding(12)
    .background(.background, in: RoundedRectangle(cornerRadius: 16))
    .overlay(
      RoundedRectangle(cornerRadius: 16)
        .strokeBorder(focused ? Color.accentColor.opacity(0.5) : Color.secondary.opacity(0.25))
    )
    .shadow(color: .black.opacity(0.06), radius: 8, y: 2)
    .onAppear { focused = true }
  }

  private var placeholder: String {
    assistant.isAvailable ? "Ask about your notes" : "Apple Intelligence isn’t available"
  }

  private var canSend: Bool {
    assistant.isAvailable && !assistant.isResponding
      && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
  }

  private func send() {
    guard canSend else { return }
    assistant.send(draft, attachments: attachments)
    draft = ""
    attachments = []
  }
}

/// Search the user's notes and attach them to the next message.
@available(macOS 27.0, *)
private struct ChatNotePicker: View {
  @Binding var attachments: [AssistantSource]
  @Query(sort: \NoteModel.utime, order: .reverse) private var notes: [NoteModel]
  @State private var query = ""

  private var matches: [NoteModel] {
    let needle = query.trimmingCharacters(in: .whitespaces).lowercased()
    let filtered =
      needle.isEmpty
      ? notes
      : notes.filter {
        $0.getPreferedTitle().lowercased().contains(needle)
          || ($0.subject?.value.lowercased().contains(needle) ?? false)
          || ($0.topic?.value.lowercased().contains(needle) ?? false)
      }
    return Array(filtered.prefix(40))
  }

  var body: some View {
    VStack(spacing: 0) {
      TextField("Search notes", text: $query)
        .textFieldStyle(.roundedBorder)
        .padding(10)
      Divider()
      List(matches) { note in
        let attached = attachments.contains { $0.id == note.id }
        Button {
          if attached {
            attachments.removeAll { $0.id == note.id }
          } else {
            attachments.append(AssistantSource(id: note.id, title: note.getPreferedTitle()))
          }
        } label: {
          HStack {
            VStack(alignment: .leading, spacing: 1) {
              Text(note.getPreferedTitle()).lineLimit(1)
              if let subject = note.subject?.value {
                Text(subject).font(.caption).foregroundStyle(.secondary)
              }
            }
            Spacer()
            if attached {
              Image(systemName: "checkmark").foregroundStyle(.tint)
            }
          }
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
      }
      .listStyle(.plain)
    }
    .frame(width: 320, height: 360)
  }
}
