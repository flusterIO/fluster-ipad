//
//  fluster_app_shortcuts.swift
//  Fluster (iPad)
//
//  Fluster's notes in Siri, Shortcuts and Spotlight. The intents and the note entity live in
//  FlusterAI (shared with the iPad app); the App Shortcuts, which make them work by voice with no
//  setup, have to be declared in the app itself.
//

import AppIntents
import FlusterAI

struct FlusterAppIntentsPackage: AppIntentsPackage {
  static var includedPackages: [any AppIntentsPackage.Type] {
    [FlusterAIAppIntents.self]
  }
}

struct FlusterShortcuts: AppShortcutsProvider {
  static var appShortcuts: [AppShortcut] {
    AppShortcut(
      intent: OpenNoteIntent(),
      phrases: [
        "Open \(\.$target) in \(.applicationName)",
        "Show \(\.$target) in \(.applicationName)",
        "Open a note in \(.applicationName)",
      ],
      shortTitle: "Open Note",
      systemImageName: "doc.text"
    )
    AppShortcut(
      intent: CreateNoteIntent(),
      phrases: [
        "Create a note in \(.applicationName)",
        "New \(.applicationName) note",
        "Make a \(.applicationName) note",
      ],
      shortTitle: "Create Note",
      systemImageName: "square.and.pencil"
    )
    AppShortcut(
      intent: SearchNotesIntent(),
      phrases: [
        "Search \(.applicationName)",
        "Search my \(.applicationName) notes",
        "Find a note in \(.applicationName)",
      ],
      shortTitle: "Search Notes",
      systemImageName: "magnifyingglass"
    )
  }
}
