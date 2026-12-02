//
//  cloud_sync.swift
//  FlusterData
//
//  Decides when `SyncEngine` runs in the apps. All the sync logic is in the engine;
//  this file only listens for the moments a sync is due.
//

import CoreData
import Foundation
import OSLog
import SwiftData

#if canImport(UIKit)
  import UIKit
#elseif canImport(AppKit)
  import AppKit
#endif

/// Runs sync in the app: shortly after local edits stop, shortly after CloudKit brings
/// in other devices' changes, and whenever the app becomes active.
///
/// Call `start(local:cloud:)` once at launch, with the same local container the UI uses.
@MainActor
public final class CloudSync {
  public static let shared = CloudSync()

  /// How long after the last local save to sync, so typing doesn't sync every keystroke.
  public static let localChangeDelay: Duration = .seconds(2)
  /// How long after a CloudKit import to sync, so a burst of incoming records is handled
  /// in one pass.
  public static let remoteChangeDelay: Duration = .seconds(1)

  /// The result of the last pass, for diagnostics.
  public private(set) var lastReport: SyncEngine.Report?
  public private(set) var lastError: (any Error)?
  public private(set) var lastSyncedAt: Date?

  private var engine: SyncEngine?
  private var localContainer: ModelContainer?
  private var observers: [NSObjectProtocol] = []
  private var scheduled: Task<Void, Never>?
  private var isSyncing = false
  private let logger = Logger(subsystem: "com.flusterapp.fluster", category: "Sync")

  private init() {}

  /// Starts syncing. Calling it again does nothing.
  /// - Parameters:
  ///   - local: The app's local store: the container the UI uses.
  ///   - cloud: The CloudKit envelope store (`CKModels.makeContainer()`).
  public func start(local: ModelContainer, cloud: ModelContainer) {
    guard engine == nil else { return }
    let stateURL: URL
    do {
      stateURL = try FileSyncStateStore.defaultURL()
    } catch {
      logger.error("Sync not started: no Application Support folder: \(error.localizedDescription, privacy: .public)")
      return
    }
    engine = SyncEngine(
      local: local.mainContext, cloud: cloud.mainContext,
      stateStore: FileSyncStateStore(url: stateURL),
      localStoreIdentity: Self.identity(of: local))
    localContainer = local

    let center = NotificationCenter.default
    observers.append(
      center.addObserver(forName: ModelContext.didSave, object: nil, queue: .main) {
        [weak self] notification in
        // `Notification` and `ModelContext` aren't Sendable, so only the (Sendable)
        // container crosses into the main actor.
        guard let container = (notification.object as? ModelContext)?.container else { return }
        MainActor.assumeIsolated { self?.localStoreDidSave(in: container) }
      })
    // Posted when CloudKit imports changes into the envelope store.
    observers.append(
      center.addObserver(forName: .NSPersistentStoreRemoteChange, object: nil, queue: .main) {
        [weak self] _ in
        MainActor.assumeIsolated { self?.schedule(after: Self.remoteChangeDelay) }
      })
    observers.append(
      center.addObserver(forName: Self.didBecomeActive, object: nil, queue: .main) {
        [weak self] _ in
        MainActor.assumeIsolated { self?.schedule(after: .zero) }
      })

    schedule(after: .zero)
  }

  /// Syncs right away. Useful for a "Sync now" button or when debugging.
  public func syncNow() {
    scheduled?.cancel()
    run()
  }

  // MARK: - Private

  private static var didBecomeActive: Notification.Name {
    #if canImport(UIKit)
      UIApplication.didBecomeActiveNotification
    #else
      NSApplication.didBecomeActiveNotification
    #endif
  }

  private func localStoreDidSave(in container: ModelContainer) {
    // Saves to the envelope store, and the engine's own saves, aren't local edits.
    guard !isSyncing, let localContainer, container === localContainer else { return }
    schedule(after: Self.localChangeDelay)
  }

  /// Runs a pass after `delay`, replacing any pass already waiting.
  private func schedule(after delay: Duration) {
    scheduled?.cancel()
    scheduled = Task { [weak self] in
      if delay > .zero {
        try? await Task.sleep(for: delay)
      }
      guard !Task.isCancelled else { return }
      self?.run()
    }
  }

  private func run() {
    guard let engine, !isSyncing else { return }
    isSyncing = true
    defer { isSyncing = false }
    do {
      lastReport = try engine.sync()
      lastError = nil
      lastSyncedAt = .now
    } catch {
      lastError = error
      logger.error("Sync failed: \(error.localizedDescription, privacy: .public)")
    }
  }

  /// Identifies the local store file by name and creation date, so a replaced store
  /// gets a fresh `SyncState` (see `SyncState.localStoreIdentity`).
  static func identity(of container: ModelContainer) -> String {
    guard let url = container.configurations.first?.url else { return "unknown" }
    let attributes = try? FileManager.default.attributesOfItem(atPath: url.path(percentEncoded: false))
    let created = (attributes?[.creationDate] as? Date).map { SyncCoding.time($0) } ?? 0
    return "\(url.lastPathComponent)@\(created)"
  }
}
