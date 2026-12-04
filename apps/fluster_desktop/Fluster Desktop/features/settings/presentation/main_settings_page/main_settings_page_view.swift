//
//  main_settings_page.swift
//  fluster_desktop
//
//  Created by Andrew on 1/14/26.
//

import FlusterSwift
import SwiftUI

/// Settings, as a native grouped form (the look of System Settings): one section per area, a
/// label on the left and its control on the right, with any explanation underneath.
struct MainSettingsPageView: View {
  @Environment(FsSyncController.self) private var syncController: FsSyncController?

  var body: some View {
    Form {
      SettingPageLogo()
      UISettingSection()
      NotesDirSettingSection()
      if syncController != nil {
        Section {
          FsSyncSettingsPanel()
        } header: {
          Text("Synchronization")
        }
      }
      EditorSettingSectionView()
      BibliographySettingSectionView()
      MathSettingSectionView()
      SearchSettingSectionView()
      AISettingSectionView()
      ConundrumServerSettingSectionView()
      LegalSettingSectionView()
      // AutoSettingSettingSection()
    }
    .formStyle(.grouped)
    .scrollIndicators(.never)
    .frame(maxWidth: 760)
    .frame(maxWidth: .infinity)
  }
}

#Preview {
  MainSettingsPageView()
}
