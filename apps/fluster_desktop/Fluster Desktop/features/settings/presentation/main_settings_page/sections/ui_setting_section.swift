//
//  ui_setting_section.swift
//  Fluster Desktop
//
//  Created by Andrew on 1/15/26.
//

import ConundrumSwift
import FlusterData
import FlusterSwift
import SwiftUI

struct UISettingSection: View {
  @AppStorage(AppStorageKeys.colorScheme.rawValue) private var selectedTheme: AppTheme =
    .dark
  // Same keys and defaults as FlusterSwift's CodeBlockThemePickerLight/Dark.
  @AppStorage(AppStorageKeys.codeBlockThemeLight.rawValue) private var codeBlockThemeLight:
    SupportedCodeBlockTheme = .monokaiExtendedLight
  @AppStorage(AppStorageKeys.codeBlockThemeDark.rawValue) private var codeBlockThemeDark:
    SupportedCodeBlockTheme = .darkneon

  var body: some View {
    Section {
      Picker("Color scheme", selection: $selectedTheme) {
        ForEach(AppTheme.allCases, id: \.self) { theme in
          Text(theme.rawValue).tag(theme)
        }
      }
      .pickerStyle(.segmented)
      Picker("Code blocks in light mode", selection: $codeBlockThemeLight) {
        ForEach(SupportedCodeBlockTheme.allCases, id: \.self) { theme in
          Text(theme.toString()).tag(theme)
        }
      }
      Picker("Code blocks in dark mode", selection: $codeBlockThemeDark) {
        ForEach(SupportedCodeBlockTheme.allCases, id: \.self) { theme in
          Text(theme.toString()).tag(theme)
        }
      }
    } header: {
      Text("Appearance")
    }
  }
}

#Preview {
  Form { UISettingSection() }.formStyle(.grouped)
}
