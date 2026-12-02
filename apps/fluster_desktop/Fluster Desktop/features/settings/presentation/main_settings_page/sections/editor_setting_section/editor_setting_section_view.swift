//
//  editor_settng_section_view.swift
//  Fluster
//
//  Created by Andrew on 1/20/26.
//

import FlusterData
import SwiftUI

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
    SettingsSection(
      title: "Editor", subtitle: nil,
      content: {
        VStack(alignment: .leading, spacing: 8) {
          Text("Keymap").font(.headline)
          Picker(
            selection: $editorKeymap,
            content: {
              Text("Basic").tag(CodeEditorKeymap.base)
              Text("Vim").tag(CodeEditorKeymap.vim)
              Text("Emacs").tag(CodeEditorKeymap.emacs)
            },
            label: {
              Text("Keymap Scheme")
            }
          )
          .labelsHidden()
          .pickerStyle(.segmented)
          Text("Save Method").font(.headline)
          Picker(
            selection: $saveMethod,
            content: {
              Text("Change").tag(EditorSaveMethod.onChange)
              Text("Save").tag(EditorSaveMethod.onSave)
            },
            label: {
            }
          )
          .labelsHidden()
          .pickerStyle(.segmented)
          Text(
           "Use ⌘+S to save manually. Automatic save may become too jittery when notes contain nested math or other content that requires a second pass. Note that the content is still saved on change when method is set to 'save', but the content is not rendered until ⌘+S is pressed."
          )
          .foregroundStyle(.secondary)
          .font(.caption)
          Text("Theme").font(.headline)
            .padding(.top)
          Picker(
            selection: $editorThemeLight,
            content: {
              ForEach(CodeEditorTheme.allCases, id: \.rawValue) { item in
                Text(item.toThemeLabel()).tag(item)
              }
            },
            label: {
              Text("Light")
            }
          )
          Picker(
            selection: $editorThemeDark,
            content: {
              ForEach(CodeEditorTheme.allCases, id: \.rawValue) { item in
                Text(item.toThemeLabel()).tag(item)
              }
            },
            label: {
              Text("Dark")
            }
          )
          SwitchGroup(
            isOn: $lockEditorScroll, title: "Lock Editor Scroll",
            desc:
             "Lock the editor scroll to automatically scroll the preview portionally to the scroll position of the editor. This calculates position based on percentage so estimates may not be perfect. This feature is still finicky, but will be improved significantly once the app is released and I have time to dedicate to it, or I'm less homeless... whichever comes first."
          )
          .padding(.top)
          SwitchGroup(
            isOn: $useGhosttyEditor, title: "Ghostty Editor (Experimental)",
            desc:
              "Edit bibliography entries in the new Ghostty-based editor. With the Vim keymap it runs Helix, with BibLaTeX snippets, and notes are edited in Helix too (Conundrum highlighting and snippets), next to the preview. With the basic keymap, note editing is unchanged."
          )
          .padding(.top)
          if useGhosttyEditor {
            SwitchGroup(
              isOn: $editorShowLineNumbers, title: "Line Numbers",
              desc: "Show line numbers in the Ghostty editor. Turn this off for more room."
            )
            .padding(.top)
            VStack(alignment: .leading) {
              Text("Preview Update Interval")
                .font(.title3)
              HStack {
                Slider(value: $previewInterval, in: 0...1000, step: 25)
                Text("\(Int(previewInterval)) ms")
                  .monospacedDigit()
                  .frame(minWidth: 64, alignment: .trailing)
              }
              Text(
                "How often the preview re-renders while you type in the Ghostty editor. Lower is more responsive; raise it if typing in long notes feels heavy."
              )
              .foregroundStyle(.secondary)
            }
            .padding(.top)
          }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
      })
  }
}

#Preview {
  EditorSettingSectionView()
}
