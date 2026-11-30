//
//  create_note_sheet_view.swift
//  Fluster
//
//  Created by Andrew on 11/5/25.
//

import FlusterData
import FlusterSwift
import PencilKit
import SwiftData
import SwiftUI

/// Shows the create form while the user is within the free tier or subscribed,
/// and the Fluster Pro paywall once they've used their free notes.
struct CreateNoteSheetView: View {
  @EnvironmentObject private var auth: AuthManager
  /// Only the count matters; the notes themselves stay faulted.
  @Query private var notes: [NoteModel]
  @State private var titleValue: String = ""
  @State private var selectedSubject: SubjectModel?
  @State private var selectedTopic: TopicModel?
  @State private var paths: [CreateNotePath] = []
  @FocusState private var textFieldFocused: Bool
  @Environment(\.modelContext) var modelContext
  @Environment(\.mainTab) var mainTab
  @Environment(\.dismiss) var dismiss
  @Binding var editingNote: NoteModel?
  let dismissOnSubmit: Bool

  var body: some View {
    if !auth.hasLoadedEntitlements {
      // Avoid flashing the paywall at a subscriber while StoreKit loads.
      ProgressView()
    } else if FreeTier.canCreateNote(
      existingNoteCount: notes.count, isSubscribed: auth.hasActiveSubscriptions)
    {
      createForm
    } else {
      ProPaywallView(reason: .noteLimitReached)
    }
  }

  private var createForm: some View {
    NavigationStack(path: $paths) {
      Form(content: {
        TextField("Title", text: $titleValue)
          .focused($textFieldFocused)
          .onAppear {
            textFieldFocused = true
          }
        NavigationLink(
          value: CreateNotePath.subjectSelect,
          label: {
            Text("Subject")
          }
        )
        NavigationLink(
          value: CreateNotePath.topicSelect,
          label: {
            Text("Topic")
          }
        )
        HStack(alignment: .lastTextBaseline) {
          Spacer()
          Button(
            action: {
              if titleValue.trimmingCharacters(
                in: .whitespacesAndNewlines
              ).isEmpty {
                return
              }
              // The sheet already shows the paywall past the limit; this guards against a stale view.
              guard
                FreeTier.canCreateNote(in: modelContext, isSubscribed: auth.hasActiveSubscriptions)
              else { return }
              let model = NoteModel(
                id: nil,
                markdown: MarkdownNote(
                  body: "# \(titleValue)",
                ),
                subject: selectedSubject,
                topic: selectedTopic,
              )
              modelContext.insert(model)
              editingNote = model
              titleValue = ""
              if dismissOnSubmit {
                dismiss()
              } else {
                mainTab.wrappedValue = .markdown
              }
            },
            label: {
              Text("Create")
            }
          )
          .buttonStyle(.glassProminent)
        }
      }
      )
      .onDisappear {
        if let note = editingNote {
          if let _subject = selectedSubject {
            note.subject = _subject
          }
          if let _topic = selectedTopic {
            note.topic = _topic
          }
        }
      }
      .navigationTitle("Create new note")
      .navigationDestination(for: CreateNotePath.self) { p in
        switch p {
          case .subjectSelect:
            LinkSubjectToNoteView(
              selection: $selectedSubject,
              paths: $paths
            )
            .navigationTitle("Subjects")
          case .topicSelect:
            LinkTopicToNoteView(
              selection: $selectedTopic,
              paths: $paths
            )
            .navigationTitle("Topics")
          case .createTopic:
            CreateTopicView(
              selectedTopic: $selectedTopic,
              paths: $paths
            )
          case .createSubject:
            CreateSubjectView(
              selectedSubject: $selectedSubject,
              paths: $paths
            )
        }
      }
    }
    .navigationTitle("Create note")
  }
}

#Preview {
  CreateNoteSheetView(
    editingNote: .constant(nil),
    dismissOnSubmit: false
  )
  .environmentObject(AuthManager())
}
