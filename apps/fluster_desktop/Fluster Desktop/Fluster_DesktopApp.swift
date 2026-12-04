//
//  Fluster_DesktopApp.swift
//  Fluster Desktop
//
//  Created by Andrew on 1/14/26.
//

import ConundrumEditor
import FlusterAI
import FlusterData
import FlusterSwift
import SwiftData
import SwiftUI
import TipKit
import UniformTypeIdentifiers
import WebKit
import AppIntents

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
      // Run once with the environment variable FLUSTER_INIT_CLOUDKIT_SCHEMA=1 (Edit Scheme > Run >
      // Arguments > Environment Variables) before deploying the CloudKit schema to Production.
      // See `CKModels.initializeDevelopmentSchema()`. An environment variable, not a launch
      // argument: AppKit interprets launch arguments, and that stopped the main window opening.
      // Sync is skipped for that run: two CloudKit stores mirroring one container block each other.
      let initializingCloudKitSchema =
        ProcessInfo.processInfo.environment["FLUSTER_INIT_CLOUDKIT_SCHEMA"] == "1"
      NSLog(
        "CloudKit schema: FLUSTER_INIT_CLOUDKIT_SCHEMA = %@",
        ProcessInfo.processInfo.environment["FLUSTER_INIT_CLOUDKIT_SCHEMA"] ?? "(not set)")
      if initializingCloudKitSchema {
        // Off the main thread: it talks to iCloud synchronously and can take a minute or more.
        Task.detached(priority: .utility) {
          NSLog("CloudKit schema: initializing Development schema (sync is off for this run)…")
          do {
            try CKModels.initializeDevelopmentSchema()
            NSLog("CloudKit schema: Development schema initialized. Quit, untick FLUSTER_INIT_CLOUDKIT_SCHEMA, and run again.")
          } catch {
            NSLog("CloudKit schema: initialization failed: %@", String(describing: error))
          }
        }
      }
    #else
      let initializingCloudKitSchema = false
    #endif
    if !initializingCloudKitSchema {
      // Syncs notes with the user's other devices through iCloud.
      CloudSync.shared.start(
        local: AppDataContainer.shared.sharedModelContainer,
        cloud: AppDataContainer.shared.cloudKitModelContainer)
    }
    // Siri, Shortcuts and Spotlight work with notes through this container (see FlusterAI's
    // intents), and Siri suggests notes by name in "Open … in Fluster".
    FlusterIntentRouter.shared.modelContainer = AppDataContainer.shared.sharedModelContainer
    FlusterShortcuts.updateAppShortcutParameters()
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
      TabCommands()
      LegalCommands()
      RenderingDiagnosticsCommands()
      AudioCommands()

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
        if #available(macOS 27.0, *) {
          Divider()
          Button("Assistant") {
            AppState.shared.showAssistant.toggle()
          }
          .keyboardShortcut("a", modifiers: [.command, .option])
        }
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
