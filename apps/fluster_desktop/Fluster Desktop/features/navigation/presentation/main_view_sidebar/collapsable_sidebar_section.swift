//
//  note_sidebar_section.swift
//  Fluster
//
//  Created by Andrew on 1/17/26.
//

import FlusterData
import SwiftUI
import TipKit

/// One collapsible group of sidebar rows. Selection, highlighting and keyboard navigation come
/// from the enclosing sidebar `List`; each row is tagged with the main view it opens.
struct CollapsableSidebarSection<Header: View>: View {
  @Binding var open: Bool
  let items: [SidebarItem]
  let title: LocalizedStringKey
  /// Shown at the top of the section, above its rows (the current note, for the Note section).
  let header: Header
  /// Counts shown at the trailing edge of rows, by the view they open.
  var badges: [MainViewKey: Int] = [:]
  let createNoteTip = CreateNoteTip()

  init(
    open: Binding<Bool>,
    items: [SidebarItem],
    title: LocalizedStringKey,
    badges: [MainViewKey: Int] = [:],
    @ViewBuilder header: () -> Header
  ) {
    self._open = open
    self.items = items
    self.title = title
    self.badges = badges
    self.header = header()
  }

  var body: some View {
    Section(
      isExpanded: $open,
      content: {
        header
        ForEach(items) { item in
          row(for: item)
            .tag(item.id)
            .badge(badges[item.id] ?? 0)
        }
      },
      header: {
        Text(title)
      }
    )
  }

  @ViewBuilder
  private func row(for item: SidebarItem) -> some View {
    if item.id == .createNote {
      Label(item.label, systemImage: item.icon.toSfIcon())
        .popoverTip(createNoteTip)
    } else {
      Label(item.label, systemImage: item.icon.toSfIcon())
    }
  }
}

extension CollapsableSidebarSection where Header == EmptyView {
  init(
    open: Binding<Bool>,
    items: [SidebarItem],
    title: LocalizedStringKey,
    badges: [MainViewKey: Int] = [:]
  ) {
    self.init(open: open, items: items, title: title, badges: badges, header: { EmptyView() })
  }
}

#Preview {
  List {
    CollapsableSidebarSection(
      open: .constant(true),
      items: noteSideBarItems,
      title: "Test"
    )
  }
  .listStyle(.sidebar)
}
