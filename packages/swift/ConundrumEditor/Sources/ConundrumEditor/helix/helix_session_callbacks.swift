//
//  helix_session_callbacks.swift
//  ConundrumEditor
//

import ConundrumHelix
import Foundation

#if canImport(AppKit)
  import AppKit
#elseif canImport(UIKit)
  import UIKit
#endif

/// Receives Helix's callbacks on Helix's thread and forwards them as closures.
final class HelixSessionCallbacks: HelixSessionDelegate, @unchecked Sendable {
  private let onOutput: @Sendable (Data) -> Void
  private let onTextChange: @Sendable (String) -> Void
  private let onExit: @Sendable () -> Void

  init(
    onOutput: @escaping @Sendable (Data) -> Void,
    onTextChange: @escaping @Sendable (String) -> Void,
    onExit: @escaping @Sendable () -> Void
  ) {
    self.onOutput = onOutput
    self.onTextChange = onTextChange
    self.onExit = onExit
  }

  func writeOutput(bytes: Data) {
    onOutput(bytes)
  }

  func textDidChange(text: String) {
    onTextChange(text)
  }

  func sessionDidExit() {
    onExit()
  }

  // Helix's `embedded` clipboard provider: yank/paste go through the system pasteboard.

  func clipboardContents() -> String? {
    Self.onMain { Self.readPasteboard() }
  }

  func setClipboardContents(text: String) {
    DispatchQueue.main.async { Self.writePasteboard(text) }
  }

  private static func onMain<T: Sendable>(_ work: @MainActor @Sendable () -> T) -> T {
    if Thread.isMainThread {
      return MainActor.assumeIsolated(work)
    }
    return DispatchQueue.main.sync { MainActor.assumeIsolated(work) }
  }

  @MainActor
  private static func readPasteboard() -> String? {
    #if canImport(AppKit)
      return NSPasteboard.general.string(forType: .string)
    #elseif canImport(UIKit)
      return UIPasteboard.general.string
    #else
      return nil
    #endif
  }

  @MainActor
  private static func writePasteboard(_ text: String) {
    #if canImport(AppKit)
      NSPasteboard.general.clearContents()
      NSPasteboard.general.setString(text, forType: .string)
    #elseif canImport(UIKit)
      UIPasteboard.general.string = text
    #endif
  }
}
