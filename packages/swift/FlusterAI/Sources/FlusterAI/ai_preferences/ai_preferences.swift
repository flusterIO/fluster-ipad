//
//  ai_preferences.swift
//  FlusterAI
//
//  Per-feature control over which model a feature may use. Features that can't sensibly be hidden
//  (the chat page, the assistant panel) pick a route; lower-priority features (the dashboard
//  insight, note summaries) can also be limited to the on-device model or turned off, which keeps
//  the user's daily Private Cloud Compute quota for the work they care about.
//

import Foundation
import Security

/// Where a feature's requests go.
public enum AIRoute: String, CaseIterable, Identifiable, Sendable {
  /// Apple's server model through Private Cloud Compute when it's available (macOS 27 or later,
  /// signed in, under the daily limit), otherwise the on-device model.
  case remote
  /// Only the Apple Intelligence model on this Mac.
  case local

  public var id: String { rawValue }

  public var label: String {
    switch self {
      case .remote: return "Server scale"
      case .local: return "On device"
    }
  }
}

/// Whether an optional feature runs, and on which models.
public enum AIOptionalMode: String, CaseIterable, Identifiable, Sendable {
  /// Uses the best model available, the server model included.
  case enabled
  /// Only the on-device model. Never spends Private Cloud Compute quota.
  case localOnly
  /// Off: the feature doesn't appear and nothing is sent to any model.
  case disabled

  public var id: String { rawValue }

  public var label: String {
    switch self {
      case .enabled: return "Enabled"
      case .localOnly: return "On device only"
      case .disabled: return "Off"
    }
  }
}

/// A feature that uses a language model.
public enum AIFeature: String, CaseIterable, Identifiable, Sendable {
  /// The chat page.
  case chat
  /// The assistant panel beside every page.
  case assistant
  /// The "Your week, in brief" card on the dashboard.
  case dashboardInsight
  /// Generating a note's summary.
  case noteSummary

  public var id: String { rawValue }

  public enum Kind: Sendable {
    /// Always available; the user picks the route.
    case route(default: AIRoute)
    /// Can be limited to the device or turned off.
    case optional(default: AIOptionalMode)
  }

  public var kind: Kind {
    switch self {
      case .chat: return .route(default: .remote)
      case .assistant: return .route(default: .remote)
      // Both of these ran only on device before per-feature settings existed.
      case .dashboardInsight: return .optional(default: .localOnly)
      case .noteSummary: return .optional(default: .localOnly)
    }
  }

  public var title: String {
    switch self {
      case .chat: return "Chat"
      case .assistant: return "Assistant panel"
      case .dashboardInsight: return "Dashboard insight"
      case .noteSummary: return "Note summaries"
    }
  }

  public var explanation: String {
    switch self {
      case .chat:
        return "The Chat page, which can also use tools from the Conundrum server."
      case .assistant:
        return "The assistant beside every page, which knows about the note you have open."
      case .dashboardInsight:
        return "A two-sentence read on your recent notes, shown on the dashboard."
      case .noteSummary:
        return "Abstract-style summaries written into a note's front matter."
    }
  }

  /// Whether the feature only rewrites the user's own text (summarizing their notes) rather than
  /// answering open questions. These run the on-device model with
  /// `.permissiveContentTransformations` guardrails: the default guardrails often refuse
  /// ordinary notes (a physics note about decay, a history note about a war) as "unsafe".
  public var transformsUserContent: Bool {
    switch self {
      case .dashboardInsight, .noteSummary: return true
      case .chat, .assistant: return false
    }
  }

  /// The UserDefaults key holding this feature's setting. Use it with `@AppStorage`.
  public var storageKey: String { "aiFeatureMode_\(rawValue)" }
}

/// Reads the per-feature settings. Values are stored as the raw values of `AIRoute` or
/// `AIOptionalMode`, so views can bind to them with `@AppStorage(feature.storageKey)`.
public enum AIPreferences {
  public static func route(for feature: AIFeature, defaults: UserDefaults = .standard) -> AIRoute {
    guard case .route(let fallback) = feature.kind else {
      // An optional feature's route follows from its mode.
      return mode(for: feature, defaults: defaults) == .enabled ? .remote : .local
    }
    return defaults.string(forKey: feature.storageKey).flatMap(AIRoute.init(rawValue:)) ?? fallback
  }

  public static func mode(for feature: AIFeature, defaults: UserDefaults = .standard)
    -> AIOptionalMode
  {
    guard case .optional(let fallback) = feature.kind else { return .enabled }
    return defaults.string(forKey: feature.storageKey).flatMap(AIOptionalMode.init(rawValue:))
      ?? fallback
  }

  /// Whether the feature runs at all.
  public static func isEnabled(_ feature: AIFeature, defaults: UserDefaults = .standard) -> Bool {
    mode(for: feature, defaults: defaults) != .disabled
  }

  /// Whether the feature may use Apple's server model.
  public static func allowsServerModel(
    _ feature: AIFeature, defaults: UserDefaults = .standard
  ) -> Bool {
    hasPrivateCloudComputeEntitlement && isEnabled(feature, defaults: defaults)
      && route(for: feature, defaults: defaults) == .remote
  }

  /// Whether this build is signed with the managed PCC entitlement. Without it, FoundationModels
  /// traps (an uncatchable fatal error) on the first PCC request, and `availability` still reports
  /// `.available`, so this has to be checked before touching the server model at all.
  public static let hasPrivateCloudComputeEntitlement: Bool = {
    #if os(macOS)
      guard let task = SecTaskCreateFromSelf(nil) else { return false }
      let value = SecTaskCopyValueForEntitlement(
        task, "com.apple.developer.private-cloud-compute" as CFString, nil)
      return (value as? Bool) == true
    #else
      // SecTask isn't available here; the iOS app doesn't use PCC yet.
      return false
    #endif
  }()
}
