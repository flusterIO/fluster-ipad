//
//  auth_manager.swift
//  FlusterSwift
//
//  Created by Andrew on 6/8/26.
//

import StoreKit
import SwiftUI

/// Owns the user's Fluster Pro subscription state. Inject one instance into the
/// environment at app launch with `.environmentObject(_:)`.
@MainActor
public final class AuthManager: ObservableObject {
  @Published public private(set) var products: [Product] = []
  @Published public private(set) var purchasedProductIDs: Set<String> = []
  @Published public private(set) var isLoading = false
  /// True once entitlements have been read at least once. Until then, don't treat
  /// "not subscribed" as final (e.g. don't flash a paywall at a paying user on launch).
  @Published public private(set) var hasLoadedEntitlements = false
  @Published public var err: String? = nil

  private let productIds = [YEARLY_PRO, MONTHLY_PRO]
  private var transactionListener: Task<Void, Never>? = nil

  public var hasActiveSubscriptions: Bool {
    !purchasedProductIDs.isEmpty
  }

  public init() {
    transactionListener = listenForTransactions()
    Task {
      await fetchProductData()
      await updatePurchased()
    }
  }

  deinit {
    transactionListener?.cancel()
  }

  private nonisolated func checkVerified<T>(_ result: VerificationResult<T>) throws -> T {
    switch result {
      case .unverified:
        throw StoreError.failedVerification
      case .verified(let value):
        return value
    }
  }

  /// Rebuilds the active entitlements from scratch, so expired and refunded
  /// subscriptions drop out.
  public func updatePurchased() async {
    var active: Set<String> = []
    for await result in Transaction.currentEntitlements {
      guard let transaction = try? checkVerified(result) else { continue }
      let notExpired = transaction.expirationDate.map { $0 >= .now } ?? true
      if transaction.revocationDate == nil && notExpired {
        active.insert(transaction.productID)
      }
    }
    purchasedProductIDs = active
    hasLoadedEntitlements = true
  }

  private func fetchProductData() async {
    isLoading = true
    defer { isLoading = false }
    do {
      products = try await Product.products(for: productIds).sorted { $0.price < $1.price }
    } catch {
      err = error.localizedDescription
    }
  }

  @discardableResult
  public func purchase(_ product: Product) async throws -> StoreKit.Transaction? {
    let result = try await product.purchase()
    switch result {
      case .success(let verification):
        let transaction = try checkVerified(verification)
        await updatePurchased()
        await transaction.finish()
        return transaction
      case .pending, .userCancelled:
        return nil
      @unknown default:
        return nil
    }
  }

  /// Required by App Review: lets a user recover a subscription bought on another device.
  public func restorePurchases() async {
    do {
      try await AppStore.sync()
      await updatePurchased()
    } catch {
      err = error.localizedDescription
    }
  }

  private func listenForTransactions() -> Task<Void, Never> {
    Task { [weak self] in
      for await update in Transaction.updates {
        if case .verified(let transaction) = update {
          await self?.updatePurchased()
          await transaction.finish()
        }
      }
    }
  }
}
