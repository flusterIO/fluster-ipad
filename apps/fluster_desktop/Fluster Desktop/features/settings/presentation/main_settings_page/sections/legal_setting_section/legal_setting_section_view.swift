//
//  legal_setting_section_view.swift
//  Fluster
//
//  Created by Andrew on 12/4/26.
//

import AppKit
import SwiftUI

/// Links to Fluster's terms of service and privacy policy. The App Store requires both to be
/// reachable from inside an app that sells subscriptions; the same links are in the Help menu
/// (`LegalCommands`) and on the paywall.
enum LegalLinks {
  static let termsOfService = URL(string: "https://flusterapp.com/tos")!
  static let privacyPolicy = URL(string: "https://flusterapp.com/privacy")!
}

struct LegalSettingSectionView: View {
  var body: some View {
    Section {
      LegalLinkRow(
        title: "Terms of Service",
        subtitle: "The terms for using Fluster and Fluster Pro.",
        systemImage: "doc.text",
        destination: LegalLinks.termsOfService
      )
      LegalLinkRow(
        title: "Privacy Policy",
        subtitle: "What Fluster collects, and what it doesn't.",
        systemImage: "hand.raised",
        destination: LegalLinks.privacyPolicy
      )
    } header: {
      Text("Legal")
    }
  }
}

private struct LegalLinkRow: View {
  let title: String
  let subtitle: String
  let systemImage: String
  let destination: URL

  var body: some View {
    Link(destination: destination) {
      HStack(spacing: 12) {
        Image(systemName: systemImage)
          .foregroundStyle(.tint)
          .frame(width: 20)
        VStack(alignment: .leading, spacing: 2) {
          Text(title)
            .foregroundStyle(.primary)
          Text(subtitle)
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        Spacer()
        Image(systemName: "arrow.up.right")
          .font(.caption)
          .foregroundStyle(.secondary)
      }
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
  }
}

/// Terms of Service and Privacy Policy in the Help menu.
struct LegalCommands: Commands {
  var body: some Commands {
    CommandGroup(after: .help) {
      Divider()
      Button("Terms of Service") { NSWorkspace.shared.open(LegalLinks.termsOfService) }
      Button("Privacy Policy") { NSWorkspace.shared.open(LegalLinks.privacyPolicy) }
    }
  }
}

#Preview {
  Form { LegalSettingSectionView() }.formStyle(.grouped)
}
