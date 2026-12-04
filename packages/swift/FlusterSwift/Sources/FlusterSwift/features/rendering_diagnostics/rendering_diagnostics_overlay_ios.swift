//
//  rendering_diagnostics_overlay_ios.swift
//  FlusterSwift
//
//  Created by Andrew on 12/4/26.
//

#if os(iOS)
  import FlusterData
  import SwiftUI

  extension View {
    /// Floats a Liquid Glass capsule over the page's bottom corner whenever the note has rendering
    /// problems ("⛔ 2 errors, 1 warning"). Tapping it opens a sheet listing them, which updates
    /// as the note re-renders and shows a calm empty state once everything is fixed. The capsule
    /// disappears when the note renders cleanly.
    public func renderingDiagnosticsOverlay(noteId: String?, noteBody: String?) -> some View {
      modifier(RenderingDiagnosticsOverlayModifier(noteId: noteId, noteBody: noteBody))
    }
  }

  private struct RenderingDiagnosticsOverlayModifier: ViewModifier {
    let noteId: String?
    let noteBody: String?
    @State private var isPresented = false

    func body(content: Content) -> some View {
      let diagnostics = RenderingDiagnosticsStore.shared.diagnostics(for: noteId)
      content
        .overlay(alignment: .bottomTrailing) {
          if let worst = diagnostics.first?.severity {
            RenderingDiagnosticsCapsule(
              diagnostics: diagnostics, worst: worst, open: { isPresented = true }
            )
            .padding(20)
            .transition(.scale(scale: 0.85, anchor: .bottomTrailing).combined(with: .opacity))
          }
        }
        .animation(.spring(duration: 0.35, bounce: 0.2), value: diagnostics.isEmpty)
        .sheet(isPresented: $isPresented) {
          RenderingDiagnosticsSheet(noteId: noteId, noteBody: noteBody)
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
    }
  }

  /// The floating capsule: the most serious problem's icon and a short count.
  private struct RenderingDiagnosticsCapsule: View {
    let diagnostics: [RenderingDiagnostic]
    let worst: RenderingDiagnostic.Severity
    let open: () -> Void

    var body: some View {
      Button(action: open) {
        HStack(spacing: 8) {
          Image(systemName: worst.systemImage)
            .foregroundStyle(worst.tint)
            .symbolEffect(.bounce, value: diagnostics.map(\.id))
          Text(RenderingDiagnostic.summary(of: diagnostics))
            .font(.subheadline.weight(.semibold))
            .contentTransition(.numericText())
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
        .contentShape(Capsule())
      }
      .buttonStyle(.plain)
      .glassEffect(.regular.interactive(), in: .capsule)
      .animation(.snappy, value: diagnostics.count)
      .accessibilityHint("Shows the rendering errors")
      .hoverEffect(.highlight)
    }
  }

  /// The sheet: the live list, with Copy All and Done.
  private struct RenderingDiagnosticsSheet: View {
    let noteId: String?
    let noteBody: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
      let diagnostics = RenderingDiagnosticsStore.shared.diagnostics(for: noteId)
      NavigationStack {
        RenderingDiagnosticsList(diagnostics: diagnostics, noteBody: noteBody)
          .navigationTitle("Rendering Errors")
          .navigationBarTitleDisplayMode(.inline)
          .toolbar {
            ToolbarItem(placement: .topBarLeading) {
              Button {
                copyToPasteboard(RenderingDiagnostic.copyableText(of: diagnostics))
              } label: {
                Label("Copy All", systemImage: "doc.on.doc")
              }
              .disabled(diagnostics.isEmpty)
            }
            ToolbarItem(placement: .confirmationAction) {
              Button("Done") { dismiss() }
            }
          }
      }
    }
  }
#endif
