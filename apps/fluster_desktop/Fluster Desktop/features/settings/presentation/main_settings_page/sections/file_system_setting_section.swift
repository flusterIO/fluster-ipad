//
//  notes_directory_setting_section.swift
//  Fluster Desktop
//
//  Created by Andrew on 1/16/26.
//

import FlusterData
import SwiftUI
import UniformTypeIdentifiers

struct NotesDirSettingSection: View {
  @AppStorage(AppStorageKeys.notesDirectory.rawValue) private var notesDirectory: String = ""
  @AppStorage(AppStorageKeys.respectGitIgnore.rawValue) private var respectGitIgnore: Bool =
    true
  @AppStorage(AppStorageKeys.defaultNoteView.rawValue) private var defaultNoteView:
    DefaultNoteView = .markdown
  @State private var showNotesDirPicker: Bool = false

  var body: some View {
    Section {
      Picker(selection: $defaultNoteView) {
        ForEach(DefaultNoteView.allCases, id: \.rawValue) { item in
          Text(item.toString()).tag(item)
        }
      } label: {
        Text("Default view")
        Text("The view that will be shown when a note is initially selected.")
      }
      LabeledContent {
        HStack(spacing: 8) {
          TextField(
            text: $notesDirectory, prompt: Text("No folder chosen"),
            label: {
              Text("Notes Directory")
            }
          )
          .labelsHidden()
          .textFieldStyle(.roundedBorder)
          .truncationMode(.middle)
          .frame(minWidth: 180, maxWidth: 280)
          Button("Choose…") {
            showNotesDirPicker = true
          }
        }
      } label: {
        Text("Notes directory")
        Text(
          "This is the directory that will be synchronized with your database. This directory can contain any number of folders, each with as many supported files as you like. Unsupported files will simply be ignored. Explicitly set the fsPath in your notes front matter to override its default location which will be set to the path relative root of this directory."
        )
      }
      .fileImporter(
        isPresented: $showNotesDirPicker, allowedContentTypes: [.directory],
        allowsMultipleSelection: false,
        onCompletion: { res in
          switch res {
            case .success(let urls):
              if let url = urls.first {
                let didAccess = url.startAccessingSecurityScopedResource()
                defer { if didAccess { url.stopAccessingSecurityScopedResource() } }
                do {
                  try NotesDirectoryBookmark.save(url)
                } catch {
                  print("Couldn't save notes directory bookmark: \(error.localizedDescription)")
                }
                notesDirectory = urls.first!.absoluteString.replacingOccurrences(
                  of: "file://", with: "")
              }
            case .failure(let error):
              print("File Import Error: \(error.localizedDescription)")
          }
        })
      Toggle(isOn: $respectGitIgnore) {
        Text("Respect .gitignore")
        Text(
          "If true, files ignored by a .gitignore file within your notes will be ignored by Fluster as well. Be aware that some notes may be visible under file glob based search even when ignored in this manner, but they will not be saved to your database."
        )
      }
    } header: {
      Text("Notes")
    } footer: {
      Text(
        "The file system re-integration is still a work in progress after Fluster was migrated from a primarily file-system based storage layer to a database driven system. While the database will remain the single source of truth, a thorough and complete integration with the user's file system will be available soon."
      )
      .font(.caption)
      .foregroundStyle(.secondary)
      .frame(maxWidth: .infinity, alignment: .leading)
    }
  }
}

#Preview {
  Form { NotesDirSettingSection() }.formStyle(.grouped)
}
