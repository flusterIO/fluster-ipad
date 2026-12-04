//
//  rendering_diagnostics_panel_mac.swift
//  FlusterSwift
//
//  Created by Andrew on 12/4/26.
//

#if os(macOS)
  import FlusterData
  import SwiftUI

  extension View {
    /// Adds the rendering errors panel below a note's page, like Xcode's debug area, with a toolbar
    /// toggle that shows the error count. Whether it's open and its height are remembered across
    /// notes and launches; View ▸ Show Rendering Errors (⌥⌘E) toggles it too.
    ///
    /// Pass `isEnabled: false` for a page shown beside another that already has the panel.
    @ViewBuilder
    public func renderingDiagnosticsPanel(
      noteId: String?, noteBody: String?, isEnabled: Bool = true
    ) -> some View {
      if isEnabled {
        modifier(RenderingDiagnosticsPanelModifier(noteId: noteId, noteBody: noteBody))
      } else {
        self
      }
    }
  }

  /// View ▸ Show Rendering Errors. Add to the app's `.commands`.
  public struct RenderingDiagnosticsCommands: Commands {
    @AppStorage(AppStorageKeys.showRenderingErrorsPanel.rawValue) private var isShown = false

    public init() {}

    public var body: some Commands {
      CommandGroup(after: .toolbar) {
        Toggle("Show Rendering Errors", isOn: $isShown)
          .keyboardShortcut("e", modifiers: [.command, .option])
      }
    }
  }

  private struct RenderingDiagnosticsPanelModifier: ViewModifier {
    let noteId: String?
    let noteBody: String?
    @AppStorage(AppStorageKeys.showRenderingErrorsPanel.rawValue) private var isShown = false
    @AppStorage(AppStorageKeys.renderingErrorsPanelHeight.rawValue) private var height: Double = 200

    func body(content: Content) -> some View {
      // Reading the store here re-renders when this note's problems change.
      let diagnostics = RenderingDiagnosticsStore.shared.diagnostics(for: noteId)
      VStack(spacing: 0) {
        content
          .frame(maxHeight: .infinity)
        if isShown {
          RenderingDiagnosticsPanel(
            diagnostics: diagnostics, noteBody: noteBody, height: $height,
            close: { isShown = false }
          )
          .transition(.move(edge: .bottom).combined(with: .opacity))
        }
      }
      .animation(.snappy(duration: 0.25), value: isShown)
      .toolbar {
        ToolbarItem(placement: .primaryAction) {
          Toggle(isOn: $isShown) {
            RenderingDiagnosticsToolbarLabel(diagnostics: diagnostics)
          }
          .toggleStyle(.button)
          .help(toggleHelp(diagnostics))
        }
      }
    }
  }

  extension RenderingDiagnosticsPanelModifier {
    fileprivate func toggleHelp(_ diagnostics: [RenderingDiagnostic]) -> String {
      isShown
        ? "Hide rendering errors (⌥⌘E)"
        : "\(RenderingDiagnostic.summary(of: diagnostics)). Show them (⌥⌘E)"
    }
  }

  /// The toolbar toggle's label: a quiet icon when the note rendered cleanly, the counts when it
  /// didn't.
  private struct RenderingDiagnosticsToolbarLabel: View {
    let diagnostics: [RenderingDiagnostic]

    var body: some View {
      if diagnostics.isEmpty {
        Label("Rendering Errors", systemImage: "checkmark.circle")
      } else {
        RenderingDiagnosticsSummary(diagnostics: diagnostics)
          .font(.callout)
          .padding(.horizontal, 2)
      }
    }
  }

  /// The panel itself: a drag handle along its top edge, a header with the counts and actions, and
  /// the list.
  private struct RenderingDiagnosticsPanel: View {
    let diagnostics: [RenderingDiagnostic]
    let noteBody: String?
    @Binding var height: Double
    let close: () -> Void
    /// The height when the current drag began.
    @State private var dragStartHeight: Double?

    private static let heights: ClosedRange<Double> = 100...640

    var body: some View {
      VStack(spacing: 0) {
        resizeHandle
        header
        Divider()
        RenderingDiagnosticsList(diagnostics: diagnostics, noteBody: noteBody)
      }
      .frame(height: height)
      .background(.background)
    }

    /// A hairline that can be dragged to resize the panel, with a taller invisible grab area.
    private var resizeHandle: some View {
      Divider()
        .overlay {
          Color.clear
            .frame(height: 8)
            .contentShape(Rectangle())
            .pointerStyle(.frameResize(position: .top))
            .gesture(
              DragGesture(minimumDistance: 1, coordinateSpace: .global)
                .onChanged { drag in
                  let start = dragStartHeight ?? height
                  dragStartHeight = start
                  height = min(
                    max(start - drag.translation.height, Self.heights.lowerBound),
                    Self.heights.upperBound)
                }
                .onEnded { _ in dragStartHeight = nil }
            )
        }
        .zIndex(1)
    }

    private var header: some View {
      HStack(spacing: 12) {
        Text("Rendering Errors")
          .font(.headline)
        RenderingDiagnosticsSummary(diagnostics: diagnostics)
          .font(.callout)
          .foregroundStyle(.secondary)
        Spacer()
        Button {
          copyToPasteboard(RenderingDiagnostic.copyableText(of: diagnostics))
        } label: {
          Label("Copy All", systemImage: "doc.on.doc")
        }
        .labelStyle(.iconOnly)
        .help("Copy all rendering errors")
        .disabled(diagnostics.isEmpty)
        Button(action: close) {
          Label("Hide", systemImage: "xmark")
        }
        .labelStyle(.iconOnly)
        .help("Hide rendering errors (⌥⌘E)")
      }
      .buttonStyle(.borderless)
      .padding(.horizontal, 12)
      .padding(.vertical, 8)
    }
  }
#endif
