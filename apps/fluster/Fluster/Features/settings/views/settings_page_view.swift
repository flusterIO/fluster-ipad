//
//  settings_page_view.swift
//  Fluster
//
//  Created by Andrew on 11/17/25.
//

import FlusterSwift
import SwiftUI
import FlusterData
import ConundrumSwift

struct SettingsPageView: View {
  @AppStorage(AppStorageKeys.theme.rawValue) private var theme: FlusterTheme =
    .fluster
  @AppStorage(AppStorageKeys.editorThemeDark.rawValue) private
    var editorThemeDark: CodeEditorTheme = .dracula
  @AppStorage(AppStorageKeys.editorThemeLight.rawValue) private
    var editorThemeLight: CodeEditorTheme = .githubLight
  @AppStorage(AppStorageKeys.colorScheme.rawValue) private
    var colorSchemeSelection: ColorSchemeSelection = .dark
  @AppStorage(AppStorageKeys.silenceParsingErrors.rawValue) private
    var silenceParsingErrors: Bool = false
    @AppStorage(AppStorageKeys.codeBlockThemeDark.rawValue) private var codeBlockThemeDark: SupportedCodeBlockTheme = .dracula
    @AppStorage(AppStorageKeys.codeBlockThemeLight.rawValue) private var codeBlockThemeLight: SupportedCodeBlockTheme = .onehalflight
    @AppStorage(AppStorageKeys.editorSaveMethod.rawValue) private var editorSaveMethod: EditorSaveMethod = .onChange
  /// Experimental: with the Vim keymap, notes are edited in ConundrumEditor (Helix) next to a
  /// live preview instead of the split-view webview editor.
  @AppStorage(AppStorageKeys.useGhosttyEditor.rawValue) private var useGhosttyEditor: Bool = false
  @AppStorage(AppStorageKeys.editorShowLineNumbers.rawValue) private var editorShowLineNumbers:
    Bool = true
  @AppStorage(AppStorageKeys.editorPreviewInterval.rawValue) private var previewInterval: Double =
    150
  @Environment(ThemeManager.self) private var themeManager: ThemeManager

  var body: some View {
    Form {
      Text("Appearance")
            .font(.headline)
      Section(header: Text("Color Scheme")) {
        ColorSchemePickerView(scheme: $colorSchemeSelection)
      }
      Section(header: Text("Font Size")) {
        FontSizePicker()
      }
        Section(header: Text("Codeblock Theme")) {
            Picker(selection: $codeBlockThemeLight, label: Text("Light Mode")) {
                ForEach(SupportedCodeBlockTheme.allCases, id: \.rawValue) { item in
                    Text(item.toString()).tag(item)
              }
            }
            Picker(selection: $codeBlockThemeDark, label: Text("Dark Mode")) {
                ForEach(SupportedCodeBlockTheme.allCases, id: \.rawValue) { item in
                    Text(item.toString()).tag(item)
              }
            }
        }
      .listRowSeparator(.hidden)
      Text("Editor")
        .font(.headline)
      Section(header: Text("Keymap")) {
        EditorKeymapPickerView()
      }
      .listRowSeparator(.hidden)
      Section(
        header: Text("Ghostty Editor (Experimental)"),
        footer: Text(
          "With the Vim keymap, notes are edited in Helix, with Conundrum syntax highlighting, next to a live preview. Works best with a hardware keyboard. With the base keymap, note editing is unchanged."
        )
      ) {
        Toggle(isOn: $useGhosttyEditor) {
          Text("Use the Ghostty editor")
        }
        .tint(themeManager.theme.primary)
        if useGhosttyEditor {
          Toggle(isOn: $editorShowLineNumbers) {
            Text("Line numbers")
          }
          .tint(themeManager.theme.primary)
          VStack(alignment: .leading) {
            HStack {
              Text("Preview update interval")
              Spacer()
              Text("\(Int(previewInterval)) ms")
                .monospacedDigit()
                .foregroundStyle(.secondary)
            }
            Slider(value: $previewInterval, in: 0...1000, step: 25)
              .tint(themeManager.theme.primary)
          }
        }
      }
        Section(header: Text("Save Method"), footer: Text("Set this to 'on-save' and use cmd+s to save to avoid jittery re-renders.")) {
            Picker(selection: $editorSaveMethod, label: Text("Render Method")) {
                Text("On Save").tag(EditorSaveMethod.onSave)
                Text("On Change").tag(EditorSaveMethod.onChange)
            }
        }
      Section(header: Text("Editor Theme")) {
        EditorThemePickerView(
          theme: $editorThemeDark,
          title: "Dark Mode"
        )
        EditorThemePickerView(
          theme: $editorThemeLight,
          title: "Light Mode"
        )
      }
      Toggle(
        isOn: $silenceParsingErrors,
        label: {
          Text("Silence parsing errors")
        }
      )
      .tint(themeManager.theme.primary)

      Section {
        Link(destination: URL(string: "https://www.flusterapp.com/tos")!) {
          HStack(spacing: 12) {
            Image(systemName: "doc.text")
              .foregroundStyle(themeManager.theme.primary)
            VStack(alignment: .leading, spacing: 3) {
              Text("Fluster Terms of Service")
                .foregroundStyle(.primary)
              Text("View the terms of service")
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            Spacer()
            Image(systemName: "arrow.up.right")
              .font(.caption)
              .foregroundStyle(.secondary)
          }
          .padding(.vertical, 4)
          .contentShape(Rectangle())
        }
      }
    }
    .navigationTitle("Settings")
  }
}
