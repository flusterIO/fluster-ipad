//
//  quick_action_item_view.swift
//  Fluster
//
//  Created by Andrew on 1/18/26.
//

import SwiftUI

struct QuickActionItemView: View {
  let item: QuickAction
  @EnvironmentObject private var appState: AppState
  @State private var hovering = false

  var body: some View {
    Button(
      action: { item.action(appState) },
      label: {
        VStack(spacing: 10) {
          Image(systemName: item.icon)
            .font(.system(size: 18, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: 40, height: 40)
            .background(RoundedRectangle(cornerRadius: 11).fill(item.color.gradient))
            .scaleEffect(hovering ? 1.06 : 1)
          Text(item.label)
            .font(.callout)
            .fontWeight(.medium)
            .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .dashboardCard(padding: DashboardLayout.tilePadding)
        .contentShape(RoundedRectangle(cornerRadius: DashboardLayout.cornerRadius))
      }
    )
    .buttonStyle(.plain)
    .onHover { hovering = $0 }
    .animation(.easeOut(duration: 0.15), value: hovering)
  }
}

#Preview {
  QuickActionItemView(item: quickActions.first!)
}
