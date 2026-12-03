//
//  editor_settng_section_view.swift
//  Fluster
//
//  Created by Andrew on 1/20/26.
//

import FlusterData
import SwiftUI

/// The Editor section, and the experimental Ghostty editor's section below it.
struct EditorSettingSectionView: View {
  @AppStorage(AppStorageKeys.editorKeymap.rawValue) private var editorKeymap: CodeEditorKeymap =
    .base
  @AppStorage(AppStorageKeys.editorThemeDark.rawValue) private var editorThemeDark:
    CodeEditorTheme = .dracula
  @AppStorage(AppStorageKeys.editorThemeLight.rawValue) private var editorThemeLight:
    CodeEditorTheme = .materialLight
  @AppStorage(AppStorageKeys.lockEditorScrollToPreview.rawValue) private var lockEditorScroll:
    Bool = false
  @AppStorage(AppStorageKeys.editorSaveMethod.rawValue) private var saveMethod: EditorSaveMethod =
    .onChange
  @AppStorage(AppStorageKeys.useGhosttyEditor.rawValue) private var useGhosttyEditor: Bool = false
  @AppStorage(AppStorageKeys.editorShowLineNumbers.rawValue) private var editorShowLineNumbers:
    Bool = true
  @AppStorage(AppStorageKeys.editorPreviewInterval.rawValue) private var previewInterval: Double =
    150

  var body: some View {
    Group {
      Section {
        Picker(selection: $editorKeymap) {
          Text("Basic").tag(CodeEditorKeymap.base)
          Text("Vim").tag(CodeEditorKeymap.vim)
          Text("Emacs").tag(CodeEditorKeymap.emacs)
        } label: {
          Text("Keymap")
          Text("With the Ghostty editor turned on, Vim opens notes in Helix.")
        }
        .pickerStyle(.segmented)
        Picker(selection: $saveMethod) {
          Text("Change").tag(EditorSaveMethod.onChange)
          Text("Save").tag(EditorSaveMethod.onSave)
        } label: {
          Text("Save method")
          Text(
            "Use ⌘+S to save manually. Automatic save may become too jittery when notes contain nested math or other content that requires a second pass. Note that the content is still saved on change when method is set to 'save', but the content is not rendered until ⌘+S is pressed."
          )
        }
        .pickerStyle(.segmented)
        Picker("Light theme", selection: $editorThemeLight) {
          ForEach(CodeEditorTheme.allCases, id: \.rawValue) { item in
            Text(item.toThemeLabel()).tag(item)
          }
        }
        Picker("Dark theme", selection: $editorThemeDark) {
          ForEach(CodeEditorTheme.allCases, id: \.rawValue) { item in
            Text(item.toThemeLabel()).tag(item)
          }
        }
        Toggle(isOn: $lockEditorScroll) {
          Text("Lock editor scroll")
          Text(
            "Lock the editor scroll to automatically scroll the preview portionally to the scroll position of the editor. This calculates position based on percentage so estimates may not be perfect. This feature is still finicky, but will be improved significantly once the app is released and I have time to dedicate to it, or I'm less homeless... whichever comes first."
          )
        }
      } header: {
        Text("Editor")
      }

      Section {
        Toggle(isOn: $useGhosttyEditor) {
          Text("Use the Ghostty editor")
          Text(
            "Edit bibliography entries in the new Ghostty-based editor. With the Vim keymap it runs Helix, with BibLaTeX snippets, and notes are edited in Helix too (Conundrum highlighting and snippets), next to the preview. With the basic keymap, note editing is unchanged."
          )
        }
        if useGhosttyEditor {
          Toggle(isOn: $editorShowLineNumbers) {
            Text("Line numbers")
            Text("Show line numbers in the Ghostty editor. Turn this off for more room.")
          }
          LabeledContent {
            HStack(spacing: 10) {
              Slider(value: $previewInterval, in: 0...1000, step: 25)
                .frame(minWidth: 140, maxWidth: 220)
              Text("\(Int(previewInterval)) ms")
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(width: 64, alignment: .trailing)
            }
          } label: {
            Text("Preview update interval")
            Text(
              "How often the preview re-renders while you type in the Ghostty editor. Lower is more responsive; raise it if typing in long notes feels heavy."
            )
          }
        }
      } header: {
        HStack(spacing: 8) {
          Text("Ghostty Editor")
          Text("Experimental")
            .font(.caption2)
            .fontWeight(.semibold)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .foregroundStyle(.orange)
            .background(Capsule().fill(Color.orange.opacity(0.15)))
        }
      }
    }
  }
}

#Preview {
  Form { EditorSettingSectionView() }.formStyle(.grouped)
}
