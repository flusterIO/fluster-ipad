//
//  chat_conversation_list.swift
//  Fluster
//

import FlusterAI
import SwiftUI

/// Saved conversations, grouped by when they were last used, with search, pinning, renaming and
/// deleting.
@available(macOS 27.0, *)
struct ChatConversationList: View {
  @Bindable var library: ChatLibrary
  let sessions: ChatSessions
  @State private var query = ""
  @State private var renaming: ChatConversation?
  @State private var renameText = ""
  @State private var deleting: ChatConversation?

  var body: some View {
    VStack(spacing: 0) {
      TextField("Search chats", text: $query)
        .textFieldStyle(.roundedBorder)
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
      List(selection: $library.selectedId) {
        ForEach(groups, id: \.title) { group in
          Section(group.title) {
            ForEach(group.conversations) { conversation in
              ChatConversationRow(
                conversation: conversation,
                isResponding: sessions.isResponding(conversation.id)
              )
              .tag(conversation.id)
              .contextMenu { menu(for: conversation) }
            }
          }
        }
      }
      .listStyle(.sidebar)
      .overlay {
        if groups.isEmpty {
          Text(query.isEmpty ? "No chats yet" : "No matching chats")
            .font(.callout)
            .foregroundStyle(.secondary)
        }
      }
    }
    .alert("Rename Chat", isPresented: isRenaming) {
      TextField("Title", text: $renameText)
      Button("Rename") {
        if let renaming { library.rename(id: renaming.id, to: renameText) }
        renaming = nil
      }
      Button("Cancel", role: .cancel) { renaming = nil }
    }
    .confirmationDialog(
      "Delete “\(deleting?.title ?? "")”?", isPresented: isDeleting, titleVisibility: .visible
    ) {
      Button("Delete", role: .destructive) {
        if let deleting {
          sessions.discard(deleting.id)
          library.delete(id: deleting.id)
        }
        deleting = nil
      }
    } message: {
      Text("This conversation will be deleted from this Mac. This can’t be undone.")
    }
  }

  @ViewBuilder
  private func menu(for conversation: ChatConversation) -> some View {
    Button(conversation.pinned ? "Unpin" : "Pin") {
      library.togglePinned(id: conversation.id)
    }
    Button("Rename…") {
      renameText = conversation.title
      renaming = conversation
    }
    Divider()
    Button("Delete…", role: .destructive) {
      deleting = conversation
    }
  }

  private var isRenaming: Binding<Bool> {
    Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })
  }

  private var isDeleting: Binding<Bool> {
    Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })
  }

  // MARK: - Grouping

  private struct ConversationGroup {
    let title: String
    let conversations: [ChatConversation]
  }

  private var groups: [ConversationGroup] {
    let needle = query.trimmingCharacters(in: .whitespaces).lowercased()
    let matching = library.conversations.filter { conversation in
      needle.isEmpty
        || conversation.title.lowercased().contains(needle)
        || conversation.messages.contains { $0.text.lowercased().contains(needle) }
    }
    let calendar = Calendar.current
    let now = Date.now
    var pinned: [ChatConversation] = []
    var today: [ChatConversation] = []
    var week: [ChatConversation] = []
    var month: [ChatConversation] = []
    var older: [ChatConversation] = []
    for conversation in matching {
      if conversation.pinned {
        pinned.append(conversation)
      } else if calendar.isDateInToday(conversation.updated) {
        today.append(conversation)
      } else if let days = calendar.dateComponents([.day], from: conversation.updated, to: now).day,
        days < 7
      {
        week.append(conversation)
      } else if let days = calendar.dateComponents([.day], from: conversation.updated, to: now).day,
        days < 30
      {
        month.append(conversation)
      } else {
        older.append(conversation)
      }
    }
    return [
      ConversationGroup(title: "Pinned", conversations: pinned),
      ConversationGroup(title: "Today", conversations: today),
      ConversationGroup(title: "Previous 7 Days", conversations: week),
      ConversationGroup(title: "Previous 30 Days", conversations: month),
      ConversationGroup(title: "Older", conversations: older),
    ].filter { !$0.conversations.isEmpty }
  }
}

@available(macOS 27.0, *)
private struct ChatConversationRow: View {
  let conversation: ChatConversation
  let isResponding: Bool

  var body: some View {
    VStack(alignment: .leading, spacing: 2) {
      HStack(spacing: 6) {
        if conversation.pinned {
          Image(systemName: "pin.fill")
            .font(.caption2)
            .foregroundStyle(.secondary)
        }
        Text(conversation.title)
          .fontWeight(.medium)
          .lineLimit(1)
        Spacer(minLength: 4)
        if isResponding {
          ProgressView().controlSize(.mini)
        } else {
          Text(conversation.updated, format: .relative(presentation: .named, unitsStyle: .abbreviated))
            .font(.caption2)
            .foregroundStyle(.tertiary)
            .lineLimit(1)
        }
      }
      Text(conversation.preview)
        .font(.caption)
        .foregroundStyle(.secondary)
        .lineLimit(2)
    }
    .padding(.vertical, 3)
  }
}
