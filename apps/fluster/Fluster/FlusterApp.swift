//
//  FlusterApp.swift
//  Fluster
//
//  Created by Andrew on 10/28/25.
//

import ConundrumEditor
import FlusterData
import FlusterSwift
import SwiftData
import SwiftUI
import UniformTypeIdentifiers
import WebKit

// typealias NoteModel = AppSchemaV1.NoteModel
// typealias BibEntryModel = AppSchemaV1.BibEntryModel
// typealias SubjectModel = AppSchemaV1.SubjectModel
// typealias TagModel = AppSchemaV1.TagModel
// typealias TopicModel = AppSchemaV1.TopicModel
// typealias MarkdownNote = AppSchemaV1.MarkdownNote

@main
struct FlusterApp: App {
  let appData: AppDataContainer
  /// Fluster Pro subscription state, shared with every view.
  @StateObject private var authManager = AuthManager()
  @AppStorage(AppStorageKeys.hasLaunchedPreviously.rawValue) private var hasPreviouslyLaunched:
    Bool = false

  init() {
    // Must run before any Ghostty editor exists. See `ConundrumEditor.prepareProcessEnvironment()`.
    ConundrumEditor.prepareProcessEnvironment()
    SchemeRegistration.registerCustomScheme()
    AppDataContainer.setup()
    self.appData = AppDataContainer.shared
    // Syncs notes with the user's other devices through iCloud.
    CloudSync.shared.start(
      local: appData.sharedModelContainer, cloud: appData.cloudKitModelContainer)
  }

  var body: some Scene {
    WindowGroup {
      MainView()
        .ignoresSafeArea()
        .environmentObject(authManager)
        .environment(\.createDataHandler, appData.dataHandlerCreator())
    }
    .modelContainer(appData.sharedModelContainer)
  }
}

struct SchemeRegistration {
  static func registerCustomScheme() {
    let register = NSSelectorFromString("registerSchemeForCustomProtocol:")

    // We cast to NSObjectProtocol to check for the selector safely
    if let webViewClass = WKWebView.self as Any as? NSObjectProtocol,
      webViewClass.responds(to: register)
    {
      // Registering "app" as a custom protocol makes WebKit treat it
      // like "file://" or "https://", enabling persistent IndexedDB.
      webViewClass.perform(register, with: "app")

      print("🚀 Registered 'app://' as a secure custom scheme.")
    }
  }
}
