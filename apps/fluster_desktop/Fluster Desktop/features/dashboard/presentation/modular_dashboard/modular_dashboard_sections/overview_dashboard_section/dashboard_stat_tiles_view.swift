//
//  dashboard_stat_tiles_view.swift
//  Fluster
//

import FlusterData
import SwiftData
import SwiftUI

/// The user's library at a glance, in equal tiles. Each tile opens the page it counts.
struct DashboardStatTilesView: View {
  let metrics: DashboardMetrics
  @Query private var notes: [NoteModel]
  @Query private var bibEntries: [BibEntryModel]
  @Query private var tags: [TagModel]
  @Query(filter: #Predicate<NoteModel> { $0.bookmarked == true }) private var bookmarked:
    [NoteModel]
  @EnvironmentObject private var appState: AppState

  private struct Tile {
    let title: String
    let value: Int
    let icon: String
    let color: Color
    let detail: String
    let destination: MainViewKey
  }

  private var notesEditedThisWeek: Int {
    guard let start = Calendar.current.dateInterval(of: .weekOfYear, for: .now)?.start else {
      return 0
    }
    return notes.filter { $0.utime >= start }.count
  }

  private var tiles: [Tile] {
    let edited = notesEditedThisWeek
    return [
      Tile(
        title: "Notes", value: notes.count, icon: "text.document", color: .blue,
        detail: edited == 1 ? "1 edited this week" : "\(edited) edited this week",
        destination: .search),
      Tile(
        title: "Bibliography", value: bibEntries.count, icon: "books.vertical", color: .purple,
        detail: "Sources you can cite", destination: .globalBibliography),
      Tile(
        title: "Tags", value: tags.count, icon: "tag", color: .orange,
        detail: "Across all notes", destination: .search),
      Tile(
        title: "Bookmarks", value: bookmarked.count, icon: "bookmark", color: .pink,
        detail: "Saved for later", destination: .bookmarks),
    ]
  }

  var body: some View {
    let tiles = self.tiles
    DashboardTileGrid(
      count: tiles.count, columns: metrics.isWide ? 4 : 2, width: metrics.width
    ) { index in
      let tile = tiles[index]
      DashboardStatTile(
        title: tile.title, value: tile.value, icon: tile.icon, color: tile.color,
        detail: tile.detail,
        action: { appState.mainView = tile.destination }
      )
    }
  }
}

struct DashboardStatTile: View {
  let title: String
  let value: Int
  let icon: String
  let color: Color
  let detail: String
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      HStack(alignment: .top) {
        VStack(alignment: .leading, spacing: 4) {
          Text(title)
            .font(.subheadline)
            .fontWeight(.medium)
            .foregroundStyle(.secondary)
          Text(value, format: .number)
            .font(.system(size: 32, weight: .bold, design: .rounded))
            .contentTransition(.numericText())
          Text(detail)
            .font(.caption)
            .foregroundStyle(.secondary)
            .lineLimit(1)
        }
        Spacer(minLength: 8)
        Image(systemName: icon)
          .font(.system(size: 15, weight: .semibold))
          .foregroundStyle(.white)
          .frame(width: 34, height: 34)
          .background(RoundedRectangle(cornerRadius: 9).fill(color.gradient))
      }
      .dashboardCard(padding: DashboardLayout.tilePadding)
      .contentShape(RoundedRectangle(cornerRadius: DashboardLayout.cornerRadius))
    }
    .buttonStyle(.plain)
    .accessibilityLabel("\(title): \(value). \(detail)")
  }
}
