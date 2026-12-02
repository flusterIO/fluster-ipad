//
//  process_environment.swift
//  ConundrumEditor
//

import Foundation

extension ConundrumEditor {
  /// Call once at launch, before any editor is created.
  ///
  /// `ghostty_init` keeps a pointer to the process environment, and Ghostty walks it again on
  /// every config load (e.g. when the editor follows a light/dark change). Helix sets
  /// `HELIX_RUNTIME` when its first session starts. If that *adds* a variable, `setenv` may
  /// reallocate the environment and free the array Ghostty still points at, and Ghostty's next
  /// config load reads freed memory: a crash in `ghostty_config_finalize` that only shows up in
  /// some builds, depending on heap layout. Exporting the variable here, before Ghostty starts,
  /// means Helix's later call only replaces an existing value, which never moves the array.
  @MainActor
  public static func prepareProcessEnvironment() {
    HelixEditorBridge.exportRuntimeDirectory()
  }
}
