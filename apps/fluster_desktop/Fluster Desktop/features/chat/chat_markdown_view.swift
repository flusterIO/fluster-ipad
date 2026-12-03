//
//  chat_markdown_view.swift
//  Fluster
//
//  Renders a model reply's Markdown: headings, paragraphs, lists, quotes, code blocks and display
//  math, with inline styling (bold, italics, code, links) inside each. Display math is shown as
//  LaTeX source for now.
//

import AppKit
import SwiftUI

struct ChatMarkdownView: View {
  let text: String

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      ForEach(Array(ChatMarkdownBlock.parse(text).enumerated()), id: \.offset) { _, block in
        blockView(block)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  @ViewBuilder
  private func blockView(_ block: ChatMarkdownBlock) -> some View {
    switch block {
      case .heading(let level, let content):
        Text(inline(content))
          .font(level == 1 ? .title2.bold() : level == 2 ? .title3.bold() : .headline)
          .padding(.top, 4)
      case .paragraph(let content):
        Text(inline(content))
          .lineSpacing(3)
      case .list(let items, let ordered):
        VStack(alignment: .leading, spacing: 5) {
          ForEach(Array(items.enumerated()), id: \.offset) { index, item in
            HStack(alignment: .firstTextBaseline, spacing: 8) {
              Text(ordered ? "\(index + 1)." : "•")
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .frame(minWidth: 14, alignment: .trailing)
              Text(inline(item.text))
                .lineSpacing(3)
            }
            .padding(.leading, CGFloat(item.depth) * 18)
          }
        }
      case .quote(let content):
        HStack(spacing: 10) {
          RoundedRectangle(cornerRadius: 1.5)
            .fill(.tertiary)
            .frame(width: 3)
          Text(inline(content))
            .foregroundStyle(.secondary)
        }
        .fixedSize(horizontal: false, vertical: true)
      case .code(let language, let code):
        ChatCodeBlockView(language: language, code: code)
      case .math(let latex):
        Text(latex)
          .font(.system(.body, design: .monospaced))
          .textSelection(.enabled)
          .frame(maxWidth: .infinity)
          .padding(10)
          .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
      case .rule:
        Divider()
    }
  }

  private func inline(_ markdown: String) -> AttributedString {
    (try? AttributedString(
      markdown: markdown,
      options: .init(
        allowsExtendedAttributes: true, interpretedSyntax: .inlineOnlyPreservingWhitespace,
        failurePolicy: .returnPartiallyParsedIfPossible)))
      ?? AttributedString(markdown)
  }
}

/// A code block with its language and a copy button.
private struct ChatCodeBlockView: View {
  let language: String?
  let code: String
  @State private var copied = false

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack {
        Text(language?.isEmpty == false ? language! : "code")
          .font(.caption)
          .foregroundStyle(.secondary)
        Spacer()
        Button {
          NSPasteboard.general.clearContents()
          NSPasteboard.general.setString(code, forType: .string)
          copied = true
          Task {
            try? await Task.sleep(for: .seconds(1.5))
            copied = false
          }
        } label: {
          Label(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc")
            .font(.caption)
        }
        .buttonStyle(.borderless)
      }
      .padding(.horizontal, 12)
      .padding(.vertical, 6)
      .background(.quaternary.opacity(0.6))
      ScrollView(.horizontal, showsIndicators: false) {
        Text(code)
          .font(.system(.callout, design: .monospaced))
          .textSelection(.enabled)
          .padding(12)
      }
    }
    .background(.quaternary.opacity(0.3))
    .clipShape(RoundedRectangle(cornerRadius: 8))
    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.quaternary))
  }
}

// MARK: - Parsing

enum ChatMarkdownBlock: Equatable {
  struct ListItem: Equatable {
    let text: String
    let depth: Int
  }

  case heading(level: Int, text: String)
  case paragraph(String)
  case list([ListItem], ordered: Bool)
  case quote(String)
  case code(language: String?, code: String)
  case math(String)
  case rule

  /// Splits Markdown into blocks. Tolerates a reply that's still streaming: an unclosed code
  /// fence or math block runs to the end.
  static func parse(_ text: String) -> [ChatMarkdownBlock] {
    var blocks: [ChatMarkdownBlock] = []
    var paragraph: [String] = []
    var listItems: [ListItem] = []
    var listOrdered = false
    var quote: [String] = []

    func flush() {
      if !paragraph.isEmpty {
        blocks.append(.paragraph(paragraph.joined(separator: "\n")))
        paragraph = []
      }
      if !listItems.isEmpty {
        blocks.append(.list(listItems, ordered: listOrdered))
        listItems = []
      }
      if !quote.isEmpty {
        blocks.append(.quote(quote.joined(separator: "\n")))
        quote = []
      }
    }

    let lines = text.components(separatedBy: "\n")
    var index = 0
    while index < lines.count {
      let line = lines[index]
      let trimmed = line.trimmingCharacters(in: .whitespaces)

      if trimmed.hasPrefix("```") {
        flush()
        let language = String(trimmed.dropFirst(3)).trimmingCharacters(in: .whitespaces)
        var code: [String] = []
        index += 1
        while index < lines.count,
          !lines[index].trimmingCharacters(in: .whitespaces).hasPrefix("```")
        {
          code.append(lines[index])
          index += 1
        }
        blocks.append(.code(language: language.isEmpty ? nil : language, code: code.joined(separator: "\n")))
        index += 1
        continue
      }

      if trimmed.hasPrefix("$$") {
        flush()
        var body = String(trimmed.dropFirst(2))
        if body.hasSuffix("$$"), !body.isEmpty {
          blocks.append(.math(String(body.dropLast(2)).trimmingCharacters(in: .whitespaces)))
          index += 1
          continue
        }
        var math: [String] = body.isEmpty ? [] : [body]
        index += 1
        while index < lines.count {
          let next = lines[index].trimmingCharacters(in: .whitespaces)
          if next.hasSuffix("$$") {
            body = String(next.dropLast(2))
            if !body.isEmpty { math.append(body) }
            break
          }
          math.append(lines[index])
          index += 1
        }
        blocks.append(.math(math.joined(separator: "\n")))
        index += 1
        continue
      }

      if trimmed.isEmpty {
        flush()
        index += 1
        continue
      }

      if trimmed == "---" || trimmed == "***" || trimmed == "___" {
        flush()
        blocks.append(.rule)
        index += 1
        continue
      }

      if let level = headingLevel(trimmed) {
        flush()
        blocks.append(.heading(level: level, text: String(trimmed.dropFirst(level + 1))))
        index += 1
        continue
      }

      if trimmed.hasPrefix(">") {
        if !paragraph.isEmpty || !listItems.isEmpty {
          let pendingQuote = quote
          quote = []
          flush()
          quote = pendingQuote
        }
        quote.append(String(trimmed.dropFirst()).trimmingCharacters(in: .whitespaces))
        index += 1
        continue
      }

      if let item = listItem(line) {
        if listItems.isEmpty {
          let pending = (paragraph, quote)
          if !pending.0.isEmpty || !pending.1.isEmpty { flush() }
          listOrdered = item.ordered
        }
        listItems.append(ListItem(text: item.text, depth: item.depth))
        index += 1
        continue
      }

      // A line that continues the previous list item.
      if !listItems.isEmpty, line.hasPrefix("  ") {
        let last = listItems.removeLast()
        listItems.append(ListItem(text: last.text + " " + trimmed, depth: last.depth))
        index += 1
        continue
      }

      if !listItems.isEmpty || !quote.isEmpty { flush() }
      paragraph.append(line)
      index += 1
    }
    flush()
    return blocks
  }

  private static func headingLevel(_ line: String) -> Int? {
    let hashes = line.prefix(while: { $0 == "#" }).count
    guard (1...6).contains(hashes), line.dropFirst(hashes).first == " " else { return nil }
    return hashes
  }

  private static func listItem(_ line: String) -> (text: String, depth: Int, ordered: Bool)? {
    let indent = line.prefix(while: { $0 == " " || $0 == "\t" }).reduce(0) { $0 + ($1 == "\t" ? 4 : 1) }
    let rest = line.drop(while: { $0 == " " || $0 == "\t" })
    let depth = min(indent / 2, 4)
    if let marker = rest.first, "-*+".contains(marker), rest.dropFirst().first == " " {
      return (String(rest.dropFirst(2)), depth, false)
    }
    let digits = rest.prefix(while: \.isNumber)
    if !digits.isEmpty, digits.count <= 3 {
      let after = rest.dropFirst(digits.count)
      if let dot = after.first, dot == "." || dot == ")", after.dropFirst().first == " " {
        return (String(after.dropFirst(2)), depth, true)
      }
    }
    return nil
  }
}
