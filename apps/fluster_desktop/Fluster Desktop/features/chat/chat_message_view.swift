//
//  chat_message_view.swift
//  Fluster
//

import AppKit
import FlusterAI
import SwiftUI

/// One message. The user's sit in a bubble on the right; replies run full width with their
/// sources, the steps taken, and copy/retry actions on hover.
struct ChatMessageView: View {
  let message: AssistantMessage
  let isStreaming: Bool
  let isLast: Bool
  let canRetry: Bool
  let retry: () -> Void
  let open: (AssistantSource) -> Void

  @State private var hovering = false
  @State private var showsSteps = false
  @State private var copied = false

  var body: some View {
    switch message.role {
      case .user: userMessage
      case .assistant: reply
    }
  }

  // MARK: - User

  private var userMessage: some View {
    VStack(alignment: .trailing, spacing: 6) {
      if let attachments = message.attachments, !attachments.isEmpty {
        ChatSourceChips(sources: attachments, icon: "paperclip", open: open)
      }
      Text(message.text)
        .textSelection(.enabled)
        .lineSpacing(3)
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(Color.accentColor.opacity(0.14), in: RoundedRectangle(cornerRadius: 16))
    }
    .frame(maxWidth: .infinity, alignment: .trailing)
    .padding(.leading, 80)
  }

  // MARK: - Reply

  private var reply: some View {
    HStack(alignment: .top, spacing: 12) {
      Image(systemName: "sparkles")
        .font(.system(size: 13, weight: .semibold))
        .foregroundStyle(.white)
        .frame(width: 26, height: 26)
        .background(Circle().fill(Color.accentColor.gradient))
      VStack(alignment: .leading, spacing: 10) {
        if message.text.isEmpty && isStreaming {
          HStack(spacing: 8) {
            ProgressView().controlSize(.small)
            Text(message.activity.last ?? "Thinking…")
              .foregroundStyle(.secondary)
              .contentTransition(.opacity)
          }
          .padding(.top, 4)
        } else if message.failed {
          Label(message.text, systemImage: "exclamationmark.triangle")
            .foregroundStyle(.red)
            .textSelection(.enabled)
            .padding(.top, 4)
        } else {
          ChatMarkdownView(text: message.text)
            .textSelection(.enabled)
            .padding(.top, 3)
        }
        if !message.sources.isEmpty {
          ChatSourceChips(sources: message.sources, icon: "doc.text", open: open)
        }
        if !isStreaming {
          footer
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
    .onHover { hovering = $0 }
  }

  private var footer: some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack(spacing: 14) {
        if !message.activity.isEmpty {
          Button {
            withAnimation(.easeOut(duration: 0.15)) { showsSteps.toggle() }
          } label: {
            Label(
              "\(message.activity.count) step\(message.activity.count == 1 ? "" : "s")",
              systemImage: showsSteps ? "chevron.down" : "chevron.right")
          }
        }
        Group {
          Button {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(message.text, forType: .string)
            copied = true
            Task {
              try? await Task.sleep(for: .seconds(1.5))
              copied = false
            }
          } label: {
            Label(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc")
          }
          if isLast && canRetry {
            Button(action: retry) {
              Label("Retry", systemImage: "arrow.clockwise")
            }
          }
        }
        .opacity(hovering || isLast ? 1 : 0)
      }
      .buttonStyle(.borderless)
      .font(.caption)
      .foregroundStyle(.secondary)
      .labelStyle(.titleAndIcon)

      if showsSteps {
        VStack(alignment: .leading, spacing: 3) {
          ForEach(Array(message.activity.enumerated()), id: \.offset) { _, step in
            Label(step, systemImage: "checkmark.circle")
          }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .padding(.leading, 4)
      }
    }
  }
}

/// Notes as small buttons that open them.
struct ChatSourceChips: View {
  let sources: [AssistantSource]
  let icon: String
  let open: (AssistantSource) -> Void

  var body: some View {
    FlowLayout(spacing: 6) {
      ForEach(sources) { source in
        Button {
          open(source)
        } label: {
          Label(source.title, systemImage: icon)
            .font(.caption)
            .lineLimit(1)
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(.background.secondary, in: Capsule())
            .overlay(Capsule().strokeBorder(.quaternary))
        }
        .buttonStyle(.plain)
        .help("Open “\(source.title)”")
        .opensNoteInNewTab(source.id)
      }
    }
  }
}
