//
//  seed_ids.swift
//  FlusterData
//
//  The notes and bibliography entries every new install starts with get the same ids
//  on every device, so sync sees one note rather than one copy per device.
//

import Foundation

public enum SeedIDs {
  /// - Parameter path: The seed note's path, e.g. `/welcome_to_fluster`.
  public static func note(path: String) -> String {
    "seed:note\(path)"
  }

  public static func bibEntry(citationKey: String) -> String {
    "seed:bib/\(citationKey)"
  }
}
