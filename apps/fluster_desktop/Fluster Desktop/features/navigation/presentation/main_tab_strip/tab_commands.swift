//
//  tab_commands.swift
//  Fluster
//
//  Tab menu items and shortcuts, laid out like Safari's: File › New Tab / Close Tab / Reopen
//  Closed Tab, Window › Show Previous / Next Tab and ⌘1–9.
//

import AppKit
import SwiftUI

struct TabCommands: Commands {
  @ObservedObject private var appState = AppState.shared

  var body: some Commands {
    CommandGroup(after: .newItem) {
      Button("New Tab") { appState.newTab() }
        .keyboardShortcut("t", modifiers: .command)
      Button("Close Tab") {
        // With one tab left, ⌘W closes the window as usual.
        if !appState.closeActiveTab() {
          NSApp.keyWindow?.performClose(nil)
        }
      }
      .keyboardShortcut("w", modifiers: .command)
      Button("Reopen Closed Tab") { appState.reopenClosedTab() }
        .keyboardShortcut("t", modifiers: [.command, .shift])
        .disabled(!appState.canReopenClosedTab)
    }
    CommandGroup(before: .windowArrangement) {
      Button("Show Previous Tab") { appState.selectPreviousTab() }
        .keyboardShortcut("[", modifiers: [.command, .shift])
        .disabled(appState.tabs.count < 2)
      Button("Show Next Tab") { appState.selectNextTab() }
        .keyboardShortcut("]", modifiers: [.command, .shift])
        .disabled(appState.tabs.count < 2)
      Menu("Select Tab") {
        ForEach(1...9, id: \.self) { number in
          Button(number == 9 ? "Last Tab" : "Tab \(number)") {
            appState.selectTab(number: number)
          }
          .keyboardShortcut(KeyEquivalent(Character("\(number)")), modifiers: .command)
        }
      }
      Divider()
    }
  }
}
