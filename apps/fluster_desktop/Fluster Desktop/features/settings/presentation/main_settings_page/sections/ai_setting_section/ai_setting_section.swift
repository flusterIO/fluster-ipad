//
//  ai_setting_section.swift
//  Fluster
//
//  Created by Andrew on 3/23/26.
//

import FlusterAI
import FlusterData
import FlusterSwift
import FoundationModels
import SwiftUI

/// Apple Intelligence: personalization, and which model each AI feature may use.
struct AISettingSectionView: View {
  @AppStorage(AppStorageKeys.userPreferredName.rawValue) private var userName: String = ""
  @AppStorage(AppStorageKeys.noteSummaryGenerationStrategy.rawValue) private var summaryStrategy:
    NoteSummaryGenerationStrategy = .ifNoSummaryExists
  @AppStorage(AIFeature.noteSummary.storageKey) private var summaryMode: String =
    AIOptionalMode.localOnly.rawValue

  var body: some View {
    Section {
      if !SystemLanguageModel.default.isAvailable {
        Label(
          "Apple Intelligence is off or not ready on this Mac. Turn it on in System Settings to use these features.",
          systemImage: "exclamationmark.triangle"
        )
        .foregroundStyle(.secondary)
      }
      TextField(text: $userName, prompt: Text("Dr. Albert Einstein")) {
        Text("Preferred name")
        Text("Only used to personalize AI replies. It should read naturally in “Hello, this is my friend …”.")
      }
    } header: {
      Text("Apple Intelligence")
    }

    Section {
      ForEach(AIFeature.allCases) { feature in
        AIFeatureSettingRow(feature: feature)
      }
      if summaryMode != AIOptionalMode.disabled.rawValue {
        Picker(selection: $summaryStrategy) {
          ForEach(NoteSummaryGenerationStrategy.allCases, id: \.rawValue) { strategy in
            Text(strategy.rawValue).tag(strategy)
          }
        } label: {
          Text("Automatic summaries")
          Text("When notes are summarized without you asking. You can always summarize a note yourself, or write one under the “summary” key in its front matter.")
        }
      }
    } header: {
      Text("AI features")
    } footer: {
      Text(footer)
        .font(.caption)
        .foregroundStyle(.secondary)
    }
  }

  private var footer: String {
    var text =
      "“Server scale” uses Apple’s larger model through Private Cloud Compute when it’s available, and the on-device model otherwise. Your notes aren’t stored or seen by Apple either way. Private Cloud Compute has a daily limit per Apple Account, so keep less important features on device to save it for chat."
    if #unavailable(macOS 27.0) {
      text += " Private Cloud Compute needs macOS 27; until then everything runs on device."
    }
    return text
  }
}

/// One feature's model setting: a route for features that are always on, or on/on-device/off for
/// optional ones.
private struct AIFeatureSettingRow: View {
  let feature: AIFeature
  @AppStorage private var value: String

  init(feature: AIFeature) {
    self.feature = feature
    let fallback: String
    switch feature.kind {
      case .route(let route): fallback = route.rawValue
      case .optional(let mode): fallback = mode.rawValue
    }
    _value = AppStorage(wrappedValue: fallback, feature.storageKey)
  }

  var body: some View {
    Picker(selection: $value) {
      switch feature.kind {
        case .route:
          ForEach(AIRoute.allCases) { route in
            Text(route.label).tag(route.rawValue)
          }
        case .optional:
          ForEach(AIOptionalMode.allCases) { mode in
            Text(mode.label).tag(mode.rawValue)
          }
      }
    } label: {
      Text(feature.title)
      Text(feature.explanation)
    }
  }
}

#Preview {
  Form { AISettingSectionView() }.formStyle(.grouped)
}
