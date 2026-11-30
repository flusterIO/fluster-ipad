//
//  paywall_view.swift
//  Fluster
//
//  Created by Andrew on 6/8/26.
//

import FlusterSwift
import SwiftUI

/// The desktop paywall. A thin wrapper so desktop call sites stay unchanged;
/// the paywall itself is shared with the iPad app (`ProPaywallView`).
struct PaywallView: View {
  var reason: ProPaywallView.Reason = .noteLimitReached
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    ProPaywallView(reason: reason, onSubscribed: { dismiss() })
      .frame(minWidth: 480, minHeight: 520)
  }
}

#Preview {
  PaywallView()
    .environmentObject(AuthManager())
}
