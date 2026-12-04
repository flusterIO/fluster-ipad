//
//  ai_feature_runner.swift
//  FlusterAI
//
//  One-shot requests for features that don't need a conversation (the dashboard insight, note
//  summaries), routed by the user's per-feature setting. Works on macOS/iOS 26, where only the
//  on-device model exists, and uses Private Cloud Compute on 27 when the setting allows it.
//

import Foundation
import FoundationModels

public enum AIFeatureRunnerError: LocalizedError {
  case disabled
  case unavailable

  public var errorDescription: String? {
    switch self {
      case .disabled: return "This feature is turned off in Settings."
      case .unavailable: return AIFeatureRunner.onDeviceUnavailableReason
    }
  }
}

@MainActor
public enum AIFeatureRunner {
  /// Whether the feature can run now: it's turned on and a model it may use is available.
  public static func isAvailable(_ feature: AIFeature) -> Bool {
    guard AIPreferences.isEnabled(feature) else { return false }
    return serverModelAvailable(for: feature) || SystemLanguageModel.default.isAvailable
  }

  /// The model the feature's next request would go to, or nil if it can't run.
  public static func preferredModel(for feature: AIFeature) -> AssistantModelKind? {
    guard AIPreferences.isEnabled(feature) else { return nil }
    if serverModelAvailable(for: feature) { return .privateCloudCompute }
    return SystemLanguageModel.default.isAvailable ? .onDevice : nil
  }

  /// Sends one prompt and returns the reply, with the model that wrote it. When the server model
  /// fails for any reason (network, quota, service), the request is retried on device.
  public static func respond(
    for feature: AIFeature, instructions: String, prompt: String
  ) async throws -> (text: String, model: AssistantModelKind) {
    guard AIPreferences.isEnabled(feature) else { throw AIFeatureRunnerError.disabled }
    if #available(macOS 27.0, iOS 27.0, *), serverModelAvailable(for: feature) {
      do {
        let session = LanguageModelSession(
          model: PrivateCloudComputeLanguageModel(), instructions: instructions)
        let response = try await session.respond(to: prompt)
        return (response.content, .privateCloudCompute)
      } catch is CancellationError {
        throw CancellationError()
      } catch {
        // Fall through to the on-device model.
        print("Private Cloud Compute failed for \(feature.rawValue), using the on-device model: \(error)")
      }
    }
    guard SystemLanguageModel.default.isAvailable else { throw AIFeatureRunnerError.unavailable }
    let session = LanguageModelSession(instructions: instructions)
    let response = try await session.respond(to: prompt)
    return (response.content, .onDevice)
  }

  /// A session on the model the feature's next request should use, for callers that stream or
  /// hold a conversation themselves. Nil when the feature is off or no model is available.
  /// Unlike `respond`, nothing retries on device if the server model fails mid-request.
  public static func makeSession(for feature: AIFeature, instructions: String)
    -> LanguageModelSession?
  {
    guard AIPreferences.isEnabled(feature) else { return nil }
    if #available(macOS 27.0, iOS 27.0, *), serverModelAvailable(for: feature) {
      return LanguageModelSession(
        model: PrivateCloudComputeLanguageModel(), instructions: instructions)
    }
    guard SystemLanguageModel.default.isAvailable else { return nil }
    return LanguageModelSession(instructions: instructions)
  }

  /// Why the on-device model can't be used, in words for the user.
  nonisolated public static var onDeviceUnavailableReason: String {
    switch SystemLanguageModel.default.availability {
      case .available:
        return "Apple Intelligence is available."
      case .unavailable(.appleIntelligenceNotEnabled):
        return "Apple Intelligence is turned off. Turn it on in System Settings › Apple Intelligence & Siri."
      case .unavailable(.modelNotReady):
        return "Apple Intelligence is still downloading its model. Try again in a few minutes."
      case .unavailable(.deviceNotEligible):
        return "This Mac doesn't support Apple Intelligence."
      default:
        return "Apple Intelligence isn't available on this device right now."
    }
  }

  /// A user-facing explanation of a failed request, so features can say what went wrong instead
  /// of a generic failure. Also logs the underlying error.
  public static func describe(_ error: Error, feature: AIFeature) -> String {
    print("\(feature.rawValue) failed: \(error)")
    if let error = error as? AIFeatureRunnerError {
      return error.localizedDescription
    }
    if let error = error as? LanguageModelSession.GenerationError {
      switch error {
        case .exceededContextWindowSize:
          return "There was more text than the model can read at once."
        case .assetsUnavailable:
          return AIFeatureRunner.onDeviceUnavailableReason
        case .guardrailViolation:
          return "Apple Intelligence declined to answer this one."
        case .unsupportedLanguageOrLocale:
          return "Apple Intelligence doesn't support this language yet."
        case .rateLimited:
          return "Apple Intelligence is busy, or Fluster wasn't the active app. Try again in a moment."
        case .concurrentRequests:
          return "Another request is still running. Try again when it finishes."
        default:
          return error.localizedDescription
      }
    }
    return error.localizedDescription
  }

  private static func serverModelAvailable(for feature: AIFeature) -> Bool {
    guard AIPreferences.allowsServerModel(feature) else { return false }
    if #available(macOS 27.0, iOS 27.0, *) {
      let model = PrivateCloudComputeLanguageModel()
      return model.isAvailable && !model.quotaUsage.isLimitReached
    }
    return false
  }
}
