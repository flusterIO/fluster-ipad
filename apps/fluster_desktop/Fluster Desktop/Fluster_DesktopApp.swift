//
//  Fluster_DesktopApp.swift
//  Fluster Desktop
//
//  Created by Andrew on 1/14/26.
//

import ConundrumEditor
import FlusterData
import FlusterSwift
import SwiftData
import SwiftUI
import TipKit
import UniformTypeIdentifiers
import WebKit

struct WindowAccessor: NSViewRepresentable {
  var color: NSColor

  func makeNSView(context: Context) -> NSView {
    let view = NSView()
    DispatchQueue.main.async {
      // Reaches up to the parent window
      view.window?.backgroundColor = color
    }
    return view
  }

  func updateNSView(_ nsView: NSView, context: Context) {}
}

@main
struct Fluster_DesktopApp: App {
  private var appData: AppDataContainer { AppDataContainer.shared }
  private var paletteController = CommandPaletteController()
  @StateObject private var authManager = AuthManager()
  @State private var fsSyncController = FsSyncController(
    modelContainer: AppDataContainer.shared.sharedModelContainer)
  init() {
    // Must run before any Ghostty editor exists. See `ConundrumEditor.prepareProcessEnvironment()`.
    ConundrumEditor.prepareProcessEnvironment()
    SchemeRegistration.registerCustomScheme()
    #if DEBUG
      // Run once with the `-InitCloudKitSchema` launch argument before deploying the
      // CloudKit schema to Production. See `CKModels.initializeDevelopmentSchema()`.
      if ProcessInfo.processInfo.arguments.contains("-InitCloudKitSchema") {
        do {
          try CKModels.initializeDevelopmentSchema()
          print("CloudKit Development schema initialized.")
        } catch {
          print("CloudKit schema initialization failed: \(error)")
        }
      }
    #endif
    // Syncs notes with the user's other devices through iCloud.
    CloudSync.shared.start(
      local: AppDataContainer.shared.sharedModelContainer,
      cloud: AppDataContainer.shared.cloudKitModelContainer)
    do {
      try Tips.configure()
    } catch {
      print("Error initializing tips: \(error)")
    }
  }
  var body: some Scene {
    WindowGroup("Fluster", id: DesktopWindowId.mainDesktopWindowGroup.rawValue) {
      ContentView()
        .environmentObject(authManager)
        .environment(fsSyncController)
        // Sync is a Pro feature: entitling the controller also starts the watcher
        // (if enabled), and losing the subscription stops it.
        .onChange(of: authManager.hasActiveSubscriptions, initial: true) { _, subscribed in
          fsSyncController.isEntitled = subscribed
        }
        .background(WindowAccessor(color: NSColor.windowBackground))
        .toolbarBackground(.hidden, for: .automatic)
    }
    .modelContainer(appData.sharedModelContainer)
    .environment(\.createDataHandler, appData.dataHandlerCreator())
    .windowStyle(.automatic)
    .windowToolbarStyle(.unified)
    .commands {
      SidebarCommands()
      TextEditingCommands()
      ToolbarCommands()

      // Or define your own custom one:
      CommandMenu("Layout") {
        Button("Toggle Sidebar") {
          NSApp.sendAction(#selector(NSSplitViewController.toggleSidebar(_:)), to: nil, from: nil)
        }
        .keyboardShortcut("l", modifiers: [.command, .shift])
      }
      CommandMenu("Tools") {
        Button("Command Palette") {
          paletteController.toggle()
        }
        .keyboardShortcut("p", modifiers: [.command, .shift])
        Button("Sync Notes Directory") {
          fsSyncController.syncNow()
        }
        .disabled(!fsSyncController.canSync)
      }
    }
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
