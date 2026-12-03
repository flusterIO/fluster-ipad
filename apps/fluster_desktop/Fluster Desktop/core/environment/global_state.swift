//
//  global_state.swift
//  Fluster
//
//  Created by Andrew on 1/18/26.
//

import AppKit
import Combine
import FlusterData
import Foundation
import Observation
import SwiftData
import SwiftUI

/// One tab in the main window: a page, and the note that page acts on.
struct AppTab: Identifiable, Codable, Equatable {
  var id = UUID()
  var mainView: MainViewKey
  var editingNoteId: String?
}

public class AppState: ObservableObject {
  static let shared = AppState()

  /// The active tab's page. Setting it navigates the active tab, so existing navigation code
  /// works unchanged with tabs.
  @Published var mainView: MainViewKey = .dashboard {
    didSet { storeActiveTab() }
  }
  /// The active tab's note.
  @Published private(set) var editingNoteId: String? {
    didSet { storeActiveTab() }
  }
  @Published var commandPaletteNavigation = NavigationPath()
  /// Whether the assistant inspector is open (macOS 27 and later).
  @Published var showAssistant = false

  @Published private(set) var tabs: [AppTab]
  @Published private(set) var activeTabId: UUID
  /// Most recently closed last, for Reopen Closed Tab.
  private var closedTabs: [AppTab] = []
  /// Set while a tab's values are copied into `mainView`/`editingNoteId`, so the half-copied
  /// state isn't written back into the tab.
  private var isActivatingTab = false

  private static let tabsKey = "openTabs"
  private static let activeTabKey = "activeTabId"

  init() {
    let defaults = UserDefaults.standard
    let saved =
      defaults.data(forKey: Self.tabsKey)
      .flatMap { try? JSONDecoder().decode([AppTab].self, from: $0) } ?? []
    let restored = saved.isEmpty ? [AppTab(mainView: .dashboard)] : saved
    let activeId =
      defaults.string(forKey: Self.activeTabKey).flatMap(UUID.init(uuidString:))
      .flatMap { id in restored.contains(where: { $0.id == id }) ? id : nil }
      ?? restored[0].id
    tabs = restored
    activeTabId = activeId
    if let active = restored.first(where: { $0.id == activeId }) {
      isActivatingTab = true
      mainView = active.mainView
      editingNoteId = active.editingNoteId
      isActivatingTab = false
    }
  }

  func setEditingNote(editingNote: NoteModel?) {
    self.editingNoteId = editingNote?.id
  }

  func setEditingNoteId(editingNoteId: String?) {
    self.editingNoteId = editingNoteId
  }

  /// Opens a note in the active tab, or in a new background tab when ⌘ is held (as in Safari).
  func openNote(id: String, in view: MainViewKey) {
    if NSEvent.modifierFlags.contains(.command) {
      openInNewTab(noteId: id, view: view, activate: false)
    } else {
      setEditingNoteId(editingNoteId: id)
      mainView = view
    }
  }

  func commandPaletteNavigate(to route: CommandPaletteSecondaryView) {
    // Pushing to the path overlays the sidebar selection
    commandPaletteNavigation.append(route)
  }

  // MARK: - Tabs

  var activeTabIndex: Int? { tabs.firstIndex(where: { $0.id == activeTabId }) }

  /// A new tab after the active one, on the dashboard.
  func newTab() {
    openInNewTab(noteId: nil, view: .dashboard, activate: true)
  }

  func openInNewTab(noteId: String?, view: MainViewKey, activate: Bool = true) {
    let tab = AppTab(mainView: view, editingNoteId: noteId)
    tabs.insert(tab, at: (activeTabIndex ?? tabs.count - 1) + 1)
    if activate { selectTab(tab.id) } else { saveTabs() }
  }

  func selectTab(_ id: UUID) {
    guard let tab = tabs.first(where: { $0.id == id }) else { return }
    activeTabId = id
    isActivatingTab = true
    mainView = tab.mainView
    editingNoteId = tab.editingNoteId
    isActivatingTab = false
    // Pages pushed from the command palette belong to the tab that pushed them.
    if !commandPaletteNavigation.isEmpty {
      commandPaletteNavigation.removeLast(commandPaletteNavigation.count)
    }
    saveTabs()
  }

  /// ⌘1–8 pick that tab; ⌘9 picks the last, as in Safari.
  func selectTab(number: Int) {
    guard !tabs.isEmpty else { return }
    let index = number >= 9 ? tabs.count - 1 : number - 1
    guard tabs.indices.contains(index) else { return }
    selectTab(tabs[index].id)
  }

  func selectNextTab() { selectTab(offset: 1) }
  func selectPreviousTab() { selectTab(offset: -1) }

  private func selectTab(offset: Int) {
    guard let index = activeTabIndex, tabs.count > 1 else { return }
    selectTab(tabs[(index + offset + tabs.count) % tabs.count].id)
  }

  /// Closes a tab. The last tab can't be closed; returns false so the caller can close the window.
  @discardableResult
  func closeTab(_ id: UUID) -> Bool {
    guard tabs.count > 1, let index = tabs.firstIndex(where: { $0.id == id }) else { return false }
    closedTabs.append(tabs.remove(at: index))
    if closedTabs.count > 20 { closedTabs.removeFirst() }
    if id == activeTabId {
      selectTab(tabs[min(index, tabs.count - 1)].id)
    } else {
      saveTabs()
    }
    return true
  }

  @discardableResult
  func closeActiveTab() -> Bool { closeTab(activeTabId) }

  func closeOtherTabs(_ id: UUID) {
    guard let keep = tabs.first(where: { $0.id == id }) else { return }
    closedTabs.append(contentsOf: tabs.filter { $0.id != id })
    tabs = [keep]
    selectTab(id)
  }

  var canReopenClosedTab: Bool { !closedTabs.isEmpty }

  func reopenClosedTab() {
    guard let tab = closedTabs.popLast() else { return }
    tabs.insert(tab, at: (activeTabIndex ?? tabs.count - 1) + 1)
    selectTab(tab.id)
  }

  /// Moves a tab to where another one is, for drag to reorder.
  func moveTab(_ id: UUID, to targetId: UUID) {
    guard id != targetId, let from = tabs.firstIndex(where: { $0.id == id }),
      let to = tabs.firstIndex(where: { $0.id == targetId })
    else { return }
    tabs.move(fromOffsets: IndexSet(integer: from), toOffset: to > from ? to + 1 : to)
    saveTabs()
  }

  private func storeActiveTab() {
    guard !isActivatingTab, let index = activeTabIndex else { return }
    let tab = tabs[index]
    guard tab.mainView != mainView || tab.editingNoteId != editingNoteId else { return }
    tabs[index].mainView = mainView
    tabs[index].editingNoteId = editingNoteId
    saveTabs()
  }

  private func saveTabs() {
    let defaults = UserDefaults.standard
    defaults.set(try? JSONEncoder().encode(tabs), forKey: Self.tabsKey)
    defaults.set(activeTabId.uuidString, forKey: Self.activeTabKey)
  }
}
