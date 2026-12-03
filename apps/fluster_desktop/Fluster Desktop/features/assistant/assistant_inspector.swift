//
//  assistant_inspector.swift
//  Fluster
//
//  The assistant as an inspector beside any page (macOS 27 and later). On earlier systems the
//  modifier does nothing, so the toolbar button and panel simply don't appear.
//

import FlusterAI
import FlusterData
import FlusterSwift
import SwiftData
import SwiftUI

extension View {
  /// Adds the assistant inspector and its toolbar button, on macOS 27 and later.
  @ViewBuilder
  func assistantInspector(appState: AppState) -> some View {
    if #available(macOS 27.0, *) {
      modifier(AssistantInspectorModifier(appState: appState))
    } else {
      self
    }
  }
}

@available(macOS 27.0, *)
private struct AssistantInspectorModifier: ViewModifier {
  @ObservedObject var appState: AppState

  func body(content: Content) -> some View {
    content
      .inspector(isPresented: $appState.showAssistant) {
        AssistantInspectorContainer(appState: appState)
          .inspectorColumnWidth(min: 300, ideal: 360, max: 520)
      }
      .toolbar {
        ToolbarItem(placement: .primaryAction) {
          Button {
            appState.showAssistant.toggle()
          } label: {
            Label("Assistant", systemImage: "sparkles")
          }
          .help("Ask about your notes")
        }
      }
  }
}

/// Creates the assistant once, with the app's model context and subscription state.
@available(macOS 27.0, *)
private struct AssistantInspectorContainer: View {
  @ObservedObject var appState: AppState
  @Environment(\.modelContext) private var modelContext
  @EnvironmentObject private var auth: AuthManager
  @State private var assistant: FlusterAssistant?

  var body: some View {
    Group {
      if let assistant {
        AssistantInspectorView(assistant: assistant, appState: appState)
      } else {
        ProgressView()
          .frame(maxWidth: .infinity, maxHeight: .infinity)
      }
    }
    .task {
      guard assistant == nil else { return }
      let authManager = auth
      let host = AppAssistantHost(
        modelContext: modelContext, appState: appState,
        isSubscribed: { [weak authManager] in authManager?.hasActiveSubscriptions ?? false })
      assistant = FlusterAssistant(host: host)
    }
  }
}
