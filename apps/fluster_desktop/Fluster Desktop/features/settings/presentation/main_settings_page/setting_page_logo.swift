//
//  setting_page_logo.swift
//  Fluster
//
//  Created by Andrew on 2/8/26.
//

import FlusterSwift
import SwiftUI

/// The settings page's title row: the app icon, name and version.
struct SettingPageLogo: View {
  private var version: String? {
    let info = Bundle.main.infoDictionary
    guard let short = info?["CFBundleShortVersionString"] as? String else { return nil }
    if let build = info?["CFBundleVersion"] as? String, build != short {
      return "Version \(short) (\(build))"
    }
    return "Version \(short)"
  }

  var body: some View {
    Section {
      HStack(spacing: 14) {
        Image("flusterIcon")
          .resizable()
          .aspectRatio(contentMode: .fit)
          .frame(width: 52, height: 52)
        VStack(alignment: .leading, spacing: 2) {
          Text("Fluster Settings")
            .font(.title2)
            .fontWeight(.bold)
          if let version {
            Text(version)
              .font(.callout)
              .foregroundStyle(.secondary)
          }
        }
        Spacer()
      }
      .padding(.vertical, 4)
    }
  }
}

#Preview {
  Form { SettingPageLogo() }.formStyle(.grouped)
}
