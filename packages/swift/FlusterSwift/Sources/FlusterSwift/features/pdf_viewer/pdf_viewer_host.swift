//
//  pdf_viewer_host.swift
//  FlusterSwift
//
//  Created by Andrew on 12/4/26.
//

import FlusterAI
import FlusterData
import SwiftUI

extension View {
  /// Shows the open PDF (`PdfViewerState`) in place of this view while its layout is one of
  /// `layouts`.
  ///
  /// The view underneath stays alive, only hidden, so an editor or webview keeps its state and
  /// doesn't reload when the PDF closes. Mark the preview beside the Ghostty editor with
  /// `[.preview]` and the whole editor with `[.fullWidth]`; a page with no separate preview (the
  /// webview editor) takes both.
  ///
  /// - Parameters:
  ///   - layouts: The layouts this view gives its place to.
  ///   - canExpand: Shows the panel's expand button, for hosts beside an editor.
  ///   - isEnabled: False for a view that's already inside another host.
  @ViewBuilder
  public func pdfViewerHost(
    layouts: Set<PdfViewerState.Layout> = [.preview, .fullWidth], canExpand: Bool = false,
    isEnabled: Bool = true
  ) -> some View {
    if isEnabled {
      modifier(PdfViewerHostModifier(layouts: layouts, canExpand: canExpand))
    } else {
      self
    }
  }

  /// Shows the open PDF in a sheet when no `pdfViewerHost` is on screen, for PDFs opened from
  /// pages without a preview (note details, say). Also opens PDFs picked in Spotlight. Add once,
  /// at the root of the window.
  public func pdfViewerFallback() -> some View {
    modifier(PdfViewerFallbackModifier())
  }
}

private struct PdfViewerHostModifier: ViewModifier {
  let layouts: Set<PdfViewerState.Layout>
  let canExpand: Bool

  func body(content: Content) -> some View {
    let state = PdfViewerState.shared
    let shownId = layouts.contains(state.layout) ? state.pdfId : nil
    ZStack {
      content
        .opacity(shownId == nil ? 1 : 0)
        .allowsHitTesting(shownId == nil)
        .accessibilityHidden(shownId != nil)
      if let shownId {
        PdfViewerPanel(pdfId: shownId, canExpand: canExpand)
          .transition(.opacity)
      }
    }
    .animation(.snappy(duration: 0.2), value: shownId)
    .onAppear { state.hostAppeared() }
    .onDisappear { state.hostDisappeared() }
  }
}

private struct PdfViewerFallbackModifier: ViewModifier {
  func body(content: Content) -> some View {
    let state = PdfViewerState.shared
    content
      .task {
        FlusterIntentRouter.shared.setOpenPdfHandler { id in
          PdfViewerState.shared.open(pdfId: id)
        }
      }
      .sheet(
        isPresented: Binding(
          get: { state.isOpen && !state.hasHost },
          set: { presented in if !presented { state.close() } }
        )
      ) {
        if let id = state.pdfId {
          PdfViewerPanel(pdfId: id)
            #if os(macOS)
              .frame(minWidth: 640, idealWidth: 820, minHeight: 600, idealHeight: 900)
            #else
              .presentationDetents([.large])
              .presentationDragIndicator(.visible)
            #endif
        }
      }
  }
}
