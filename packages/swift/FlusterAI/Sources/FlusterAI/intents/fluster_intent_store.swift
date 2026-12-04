//
//  fluster_intent_store.swift
//  FlusterAI
//
//  What App Intents need from the running app: the note store, a way to open a note in the UI,
//  and whether the user has Fluster Pro (for the free plan's note limit).
//

import FlusterData
import Foundation
import StoreKit
import SwiftData

/// The note store intents read and write: the main context of the container the app gave
/// `FlusterIntentRouter`, so a note an intent creates shows up in the UI right away. Intents run in
/// the app's process, after `App.init`, which is where each app sets the container.
@MainActor
enum FlusterIntentStore {
  static var context: ModelContext {
    get throws {
      guard let container = FlusterIntentRouter.shared.modelContainer else {
        throw FlusterIntentError.storeUnavailable
      }
      return container.mainContext
    }
  }

  /// Whether the user has an active Fluster Pro subscription. The same rule as `AuthManager`:
  /// a verified entitlement that hasn't expired or been revoked.
  static func isSubscribed() async -> Bool {
    for await result in Transaction.currentEntitlements {
      guard case .verified(let transaction) = result else { continue }
      let notExpired = transaction.expirationDate.map { $0 >= .now } ?? true
      if transaction.revocationDate == nil && notExpired {
        return true
      }
    }
    return false
  }
}

/// Connects intents (Siri, Shortcuts, Spotlight) to the running app. Each app sets `modelContainer`
/// in `App.init`, and the note-opening handler once its main view exists (`syncsNotesWithSystem`);
/// a note opened before then (an intent that launched the app) waits and opens as soon as the
/// handler is set.
@MainActor
public final class FlusterIntentRouter {
  public static let shared = FlusterIntentRouter()

  /// The app's note store, the same container its UI uses.
  public var modelContainer: ModelContainer?

  private var openHandler: (@MainActor (String) -> Void)?
  private var pendingNoteId: String?
  private var openPdfHandler: (@MainActor (String) -> Void)?
  private var pendingPdfId: String?

  private init() {}

  public func setOpenNoteHandler(_ handler: @escaping @MainActor (String) -> Void) {
    openHandler = handler
    if let id = pendingNoteId {
      pendingNoteId = nil
      handler(id)
    }
  }

  public func openNote(id: String) {
    if let openHandler {
      openHandler(id)
    } else {
      pendingNoteId = id
    }
  }

  /// Set by the PDF viewer (FlusterSwift's `pdfViewerFallback`), which opens a stored PDF.
  public func setOpenPdfHandler(_ handler: @escaping @MainActor (String) -> Void) {
    openPdfHandler = handler
    if let id = pendingPdfId {
      pendingPdfId = nil
      handler(id)
    }
  }

  /// Opens a stored PDF (`PdfModel.id`) in the PDF viewer, e.g. one picked in Spotlight.
  public func openPdf(id: String) {
    if let openPdfHandler {
      openPdfHandler(id)
    } else {
      pendingPdfId = id
    }
  }
}

public enum FlusterIntentError: Error, CustomLocalizedStringResourceConvertible {
  case freeTierLimit
  case noteNotFound
  case storeUnavailable

  public var localizedStringResource: LocalizedStringResource {
    switch self {
      case .freeTierLimit:
        return "You've used all \(FreeTier.noteLimit) free notes. Upgrade to Fluster Pro in the app to create more."
      case .noteNotFound:
        return "That note couldn't be found. It may have been deleted."
      case .storeUnavailable:
        return "Fluster's notes aren't available yet. Open Fluster and try again."
    }
  }
}
