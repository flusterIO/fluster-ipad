//
//  bibliography_setting_section_view.swift
//  Fluster
//
//  Created by Andrew on 2/21/26.
//

import FlusterData
import SwiftUI

struct BibliographySettingSectionView: View {
  @AppStorage(AppStorageKeys.embeddedCslFile.rawValue) private var embeddedCslFile:
    EmbeddedCslFileSwift = .apa

  var body: some View {
    Section {
      Picker(selection: $embeddedCslFile) {
        ForEach(EmbeddedCslFileSwift.allCases, id: \.rawValue) { item in
          Text(item.rawValue).tag(item)
        }
      } label: {
        Text("Citation format")
        Text("The style citations and bibliographies are rendered in.")
      }
    } header: {
      Text("Bibliography")
    }
  }
}

#Preview {
  Form { BibliographySettingSectionView() }.formStyle(.grouped)
}
