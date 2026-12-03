//
//  dashboard_layout.swift
//  Fluster
//
//  The dashboard's grid: one gap size, one card style, and rows whose cards share a height, the
//  way a CSS grid or a stretched flexbox row would lay them out.
//

import SwiftUI

enum DashboardLayout {
  /// The gap between every card, horizontally and vertically.
  static let gutter: CGFloat = 16
  /// Padding inside a card.
  static let cardPadding: CGFloat = 20
  /// Padding inside a small tile (stats, quick actions).
  static let tilePadding: CGFloat = 16
  static let cornerRadius: CGFloat = 16
  /// Corner radius of highlights inside a card.
  static let innerCornerRadius: CGFloat = 10
  static let maxContentWidth: CGFloat = 1200
  static let pagePadding: CGFloat = 24
  /// Below this content width, multi-column rows stack into one column.
  static let wideBreakpoint: CGFloat = 900
}

/// Column math for a content area `width` points wide.
struct DashboardMetrics {
  let width: CGFloat

  var isWide: Bool { width >= DashboardLayout.wideBreakpoint }

  /// The width of `span` columns out of `columns`, gutters between them included.
  func span(_ span: Int, of columns: Int) -> CGFloat {
    let gutter = DashboardLayout.gutter
    let column = (width - gutter * CGFloat(columns - 1)) / CGFloat(columns)
    return max(column * CGFloat(span) + gutter * CGFloat(span - 1), 0)
  }
}

// MARK: - Cards

private struct DashboardCardBackground: ViewModifier {
  let padding: CGFloat

  func body(content: Content) -> some View {
    content
      .padding(padding)
      // Fill whatever height the row gives the card, so cards side by side line up.
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
      .glassEffect(in: .rect(cornerRadius: DashboardLayout.cornerRadius))
  }
}

extension View {
  /// The dashboard's card surface.
  func dashboardCard(padding: CGFloat = DashboardLayout.cardPadding) -> some View {
    modifier(DashboardCardBackground(padding: padding))
  }

  /// A subtle highlight while the pointer is over a row inside a card.
  func dashboardRowHover() -> some View {
    modifier(DashboardRowHover())
  }
}

private struct DashboardRowHover: ViewModifier {
  @State private var hovering = false

  func body(content: Content) -> some View {
    content
      .background(
        RoundedRectangle(cornerRadius: DashboardLayout.innerCornerRadius)
          .fill(Color.primary.opacity(hovering ? 0.07 : 0))
      )
      .contentShape(RoundedRectangle(cornerRadius: DashboardLayout.innerCornerRadius))
      .onHover { hovering = $0 }
      .animation(.easeOut(duration: 0.12), value: hovering)
  }
}

/// The icon, title and caption every dashboard card starts with.
struct DashboardSectionTitle: View {
  let icon: String
  let title: String
  var subtitle: String? = nil

  var body: some View {
    VStack(alignment: .leading, spacing: 2) {
      Label {
        Text(title)
      } icon: {
        Image(systemName: icon)
          .foregroundStyle(Color.accentColor)
      }
      .font(.title3)
      .fontWeight(.semibold)
      .lineLimit(1)
      if let subtitle {
        Text(subtitle)
          .font(.caption)
          .foregroundStyle(.secondary)
          .lineLimit(1)
      }
    }
  }
}

/// A titled card. `accessory` sits at the trailing end of the title row ("See all" and the like).
struct DashboardCard<Accessory: View, Content: View>: View {
  let icon: String
  let title: String
  let subtitle: String?
  let accessory: Accessory
  let content: Content

  init(
    icon: String,
    title: String,
    subtitle: String? = nil,
    @ViewBuilder accessory: () -> Accessory,
    @ViewBuilder content: () -> Content
  ) {
    self.icon = icon
    self.title = title
    self.subtitle = subtitle
    self.accessory = accessory()
    self.content = content()
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      HStack(alignment: .firstTextBaseline, spacing: 12) {
        DashboardSectionTitle(icon: icon, title: title, subtitle: subtitle)
        Spacer(minLength: 0)
        accessory
      }
      content
    }
    .dashboardCard()
  }
}

extension DashboardCard where Accessory == EmptyView {
  init(
    icon: String,
    title: String,
    subtitle: String? = nil,
    @ViewBuilder content: () -> Content
  ) {
    self.init(
      icon: icon, title: title, subtitle: subtitle, accessory: { EmptyView() }, content: content)
  }
}

/// A "See all" link for a card's title row.
struct DashboardSeeAllButton: View {
  let action: () -> Void

  var body: some View {
    Button("See all", action: action)
      .buttonStyle(.link)
      .font(.callout)
  }
}

/// What a card shows when it has nothing to list.
struct DashboardEmptyState: View {
  let icon: String
  let message: String

  var body: some View {
    VStack(spacing: 8) {
      Image(systemName: icon)
        .font(.title2)
        .foregroundStyle(.tertiary)
      Text(message)
        .font(.callout)
        .foregroundStyle(.secondary)
        .multilineTextAlignment(.center)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
    .padding(.vertical, 24)
  }
}

// MARK: - Rows and grids

/// Cards side by side, all as tall as the tallest one. On narrow windows they stack instead.
struct DashboardSplitRow<Leading: View, Trailing: View>: View {
  let metrics: DashboardMetrics
  let leading: Leading
  let trailing: Trailing

  init(
    metrics: DashboardMetrics,
    @ViewBuilder leading: () -> Leading,
    @ViewBuilder trailing: () -> Trailing
  ) {
    self.metrics = metrics
    self.leading = leading()
    self.trailing = trailing()
  }

  var body: some View {
    if metrics.isWide {
      HStack(alignment: .top, spacing: DashboardLayout.gutter) {
        leading.frame(width: metrics.span(2, of: 3))
        trailing.frame(width: metrics.span(1, of: 3))
      }
      // The row takes its tallest card's height; every card stretches to it.
      .fixedSize(horizontal: false, vertical: true)
    } else {
      VStack(spacing: DashboardLayout.gutter) {
        leading
        trailing
      }
    }
  }
}

/// `count` equal-width cells, `columns` to a row. Cells in a row share the tallest one's height.
struct DashboardTileGrid<Cell: View>: View {
  let count: Int
  let columns: Int
  let width: CGFloat
  let cell: (Int) -> Cell

  init(count: Int, columns: Int, width: CGFloat, @ViewBuilder cell: @escaping (Int) -> Cell) {
    self.count = count
    self.columns = max(columns, 1)
    self.width = width
    self.cell = cell
  }

  private var rows: [[Int]] {
    stride(from: 0, to: count, by: columns).map { start in
      Array(start..<min(start + columns, count))
    }
  }

  var body: some View {
    let cellWidth = DashboardMetrics(width: width).span(1, of: columns)
    VStack(alignment: .leading, spacing: DashboardLayout.gutter) {
      ForEach(rows, id: \.self) { row in
        HStack(alignment: .top, spacing: DashboardLayout.gutter) {
          ForEach(row, id: \.self) { index in
            cell(index)
              .frame(width: cellWidth)
              .frame(maxHeight: .infinity)
          }
        }
        .fixedSize(horizontal: false, vertical: true)
      }
    }
  }
}

/// One two-line row in a dashboard list: an icon, a title, a caption, and an optional trailing
/// note such as a date. The same shape in every list keeps the cards consistent.
struct DashboardListRow<Title: View>: View {
  let icon: String
  let iconColor: Color
  let subtitle: String
  var trailing: String? = nil
  let title: Title

  init(
    icon: String,
    iconColor: Color,
    subtitle: String,
    trailing: String? = nil,
    @ViewBuilder title: () -> Title
  ) {
    self.icon = icon
    self.iconColor = iconColor
    self.subtitle = subtitle
    self.trailing = trailing
    self.title = title()
  }

  var body: some View {
    HStack(spacing: 12) {
      Image(systemName: icon)
        .font(.system(size: 13, weight: .semibold))
        .foregroundStyle(.white)
        .frame(width: 28, height: 28)
        .background(
          RoundedRectangle(cornerRadius: 8)
            .fill(iconColor.gradient)
        )
      VStack(alignment: .leading, spacing: 2) {
        title
          .font(.callout)
          .fontWeight(.medium)
          .lineLimit(1)
        Text(subtitle)
          .font(.caption)
          .foregroundStyle(.secondary)
          .lineLimit(1)
      }
      Spacer(minLength: 8)
      if let trailing {
        Text(trailing)
          .font(.caption)
          .foregroundStyle(.secondary)
          .lineLimit(1)
          .fixedSize()
      }
    }
    .padding(.horizontal, 8)
    .padding(.vertical, 6)
    .frame(maxWidth: .infinity, alignment: .leading)
    .dashboardRowHover()
  }
}

/// A small colored label for a subject or topic.
struct DashboardChip: View {
  let text: String
  let color: Color

  var body: some View {
    Text(text)
      .font(.caption)
      .fontWeight(.medium)
      .lineLimit(1)
      .padding(.horizontal, 8)
      .padding(.vertical, 3)
      .foregroundStyle(.white)
      .background(Capsule().fill(color))
  }
}
