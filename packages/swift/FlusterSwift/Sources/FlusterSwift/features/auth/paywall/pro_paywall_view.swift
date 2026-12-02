//
//  pro_paywall_view.swift
//  FlusterSwift
//
//  The Fluster Pro paywall, shared by the iPad and desktop apps. Built on
//  StoreKit's `SubscriptionStoreView`, which handles pricing, purchase,
//  restore and the legally required policy links.
//

import FlusterData
import StoreKit
import SwiftUI

public struct ProPaywallView: View {
  public enum Reason: Sendable {
    /// The user hit the free note limit.
    case noteLimitReached
    /// The user tried to use a Pro-only feature.
    case feature(String)
  }

  @EnvironmentObject private var auth: AuthManager
  private let reason: Reason
  private let onSubscribed: (() -> Void)?

  /// - Parameter onSubscribed: Called once the purchase completes, e.g. to dismiss a sheet.
  public init(reason: Reason = .noteLimitReached, onSubscribed: (() -> Void)? = nil) {
    self.reason = reason
    self.onSubscribed = onSubscribed
  }

  private var headline: String {
    switch reason {
      case .noteLimitReached:
        return "You've used all \(FreeTier.noteLimit) free notes"
      case .feature(let name):
        return "\(name) is part of Fluster Pro"
    }
  }

  /// What Pro includes. Kept per platform so it only lists what this app actually offers.
  private var pitch: String {
    #if os(iOS)
      return
        "If you see the potential in Fluster and Conundrum, please consider subscribing. You'll get unlimited notes, and you'll be supporting the future growth of the Conundrum ecosystem."
    #else
      return
        "If you see the potential in Fluster and Conundrum, please consider subscribing. You'll get unlimited notes, file system sync, the mobile app, and you'll be supporting the future growth of the Conundrum ecosystem."
    #endif
  }

  public var body: some View {
    SubscriptionStoreView(groupID: PRO_SUBSCRIPTION_GROUP) {
      VStack(spacing: 12) {
        Image("flusterIcon")
          .resizable()
          .aspectRatio(contentMode: .fit)
          .frame(width: 80, height: 80)
        Text(headline)
          .font(.title2)
          .fontWeight(.semibold)
          .multilineTextAlignment(.center)
        Text(pitch)
        .frame(maxWidth: 450)
        .multilineTextAlignment(.center)
        .foregroundStyle(.secondary)
      }
      .padding()
    }
    .storeButton(.visible, for: .restorePurchases)
    .storeButton(.visible, for: .policies)
    .subscriptionStorePolicyDestination(
      url: URL(string: "https://flusterapp.com/tos")!, for: .termsOfService
    )
    .subscriptionStorePolicyDestination(
      url: URL(string: "https://flusterapp.com/privacy")!, for: .privacyPolicy
    )
    .subscriptionStatusTask(for: PRO_SUBSCRIPTION_GROUP, priority: .userInitiated) { _ in
      await auth.updatePurchased()
    }
    .onInAppPurchaseCompletion { _, result in
      await auth.updatePurchased()
      if case .success(.success) = result, auth.hasActiveSubscriptions {
        onSubscribed?()
      }
    }
  }
}

#Preview {
  ProPaywallView()
    .environmentObject(AuthManager())
}
