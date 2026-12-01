//
//  terminal_input_decoder.swift
//  ConundrumEditor
//

/// Turns the bytes a terminal emits for keyboard and mouse input (what Ghostty hands the in-memory session's
/// `write` closure) into `EditorInputEvent`s.
///
/// Understands legacy/xterm key encodings (including `CSI 1;<mods> X` modifier forms), the kitty keyboard
/// protocol's `CSI <code>;<mods> u` form, SGR (1006) mouse reports, focus reports and bracketed paste.
///
/// Decoding is incremental: a sequence split across two `decode` calls is held back until it is complete.
/// One exception is deliberate: an `ESC` at the very end of a chunk is reported as the Escape key straight
/// away, because Ghostty writes each key's encoding in a single call. (With the kitty protocol enabled
/// Escape is unambiguous anyway — see the vim-mode notes in the README.)
public struct TerminalInputDecoder: Sendable {
  private var pending: [UInt8] = []
  private var pasteBytes: [UInt8]?

  public init() {}

  /// `ESC [ 2 0 1 ~`
  private static let pasteEnd: [UInt8] = [0x1B, 0x5B, 0x32, 0x30, 0x31, 0x7E]

  public mutating func decode<S: Sequence>(_ bytes: S) -> [EditorInputEvent] where S.Element == UInt8 {
    var buffer = pending
    buffer.append(contentsOf: bytes)
    pending.removeAll()

    var events: [EditorInputEvent] = []
    var i = 0
    while i < buffer.count {
      if pasteBytes != nil {
        if let end = Self.find(Self.pasteEnd, in: buffer, from: i) {
          pasteBytes?.append(contentsOf: buffer[i..<end])
          events.append(.paste(String(decoding: pasteBytes ?? [], as: UTF8.self)))
          pasteBytes = nil
          i = end + Self.pasteEnd.count
          continue
        }
        // Hold back anything that could be the start of the terminator.
        let keep = Self.partialSuffixLength(of: buffer, from: i, matching: Self.pasteEnd)
        pasteBytes?.append(contentsOf: buffer[i..<(buffer.count - keep)])
        pending = Array(buffer[(buffer.count - keep)...])
        return events
      }

      let byte = buffer[i]
      switch byte {
        case 0x1B:
          let result = decodeEscape(buffer, at: i)
          if result.needsMore {
            pending = Array(buffer[i...])
            return events
          }
          if let event = result.event { events.append(event) }
          i += result.consumed
        case 0x0D, 0x0A:
          events.append(.key(.enter, []))
          i += 1
        case 0x09:
          events.append(.key(.tab, []))
          i += 1
        case 0x7F, 0x08:
          events.append(.key(.backspace, []))
          i += 1
        case 0x00:
          events.append(.key(.character(" "), .control))
          i += 1
        case 0x01...0x1A:
          events.append(.key(.character(Character(Unicode.Scalar(byte + 0x60))), .control))
          i += 1
        case 0x1C...0x1F:
          i += 1
        default:
          // A run of printable UTF-8.
          var j = i
          while j < buffer.count, buffer[j] >= 0x20, buffer[j] != 0x7F, buffer[j] != 0x1B { j += 1 }
          var end = j
          if j == buffer.count {
            end = Self.completeUTF8Prefix(buffer, from: i, to: j)
          }
          if end == i {
            // Only an incomplete multi-byte sequence is left; wait for the rest.
            pending = Array(buffer[i...])
            return events
          }
          for character in String(decoding: buffer[i..<end], as: UTF8.self) {
            events.append(.key(.character(character), []))
          }
          i = end
      }
    }
    return events
  }

  // MARK: - Escape sequences

  private mutating func decodeEscape(_ buffer: [UInt8], at i: Int) -> (consumed: Int, event: EditorInputEvent?, needsMore: Bool) {
    guard i + 1 < buffer.count else { return (1, .key(.escape, []), false) }
    let next = buffer[i + 1]

    switch next {
      case 0x5B:  // '[' → CSI
        guard i + 2 < buffer.count else { return (2, .key(.character("["), .alt), false) }
        var j = i + 2
        while j < buffer.count, (0x20...0x3F).contains(buffer[j]) { j += 1 }
        guard j < buffer.count else { return (0, nil, true) }
        let final = buffer[j]
        let consumed = j - i + 1
        guard (0x40...0x7E).contains(final) else { return (consumed, nil, false) }
        let params = String(decoding: buffer[(i + 2)..<j], as: UTF8.self)
        if final == 0x7E, params == "200" {
          pasteBytes = []
          return (consumed, nil, false)
        }
        return (consumed, Self.interpretCSI(params: params, final: final), false)

      case 0x4F:  // 'O' → SS3
        guard i + 2 < buffer.count else { return (2, .key(.character("O"), .alt), false) }
        let key: EditorKey?
        switch Character(Unicode.Scalar(buffer[i + 2])) {
          case "A": key = .up
          case "B": key = .down
          case "C": key = .right
          case "D": key = .left
          case "H": key = .home
          case "F": key = .end
          case "P": key = .function(1)
          case "Q": key = .function(2)
          case "R": key = .function(3)
          case "S": key = .function(4)
          default: key = nil
        }
        return (3, key.map { .key($0, []) }, false)

      case 0x1B:
        return (1, .key(.escape, []), false)

      case 0x7F, 0x08:
        return (2, .key(.backspace, .alt), false)

      case 0x0D, 0x0A:
        return (2, .key(.enter, .alt), false)

      case 0x09:
        return (2, .key(.tab, .alt), false)

      case 0x01...0x1A:
        return (2, .key(.character(Character(Unicode.Scalar(next + 0x60))), [.alt, .control]), false)

      default:
        // Alt + a (possibly multi-byte) character.
        let length = Self.utf8SequenceLength(leadByte: next)
        guard i + 1 + length <= buffer.count else { return (0, nil, true) }
        let text = String(decoding: buffer[(i + 1)..<(i + 1 + length)], as: UTF8.self)
        guard let character = text.first else { return (1 + length, nil, false) }
        return (1 + length, .key(.character(character), .alt), false)
    }
  }

  static func interpretCSI(params rawParams: String, final: UInt8) -> EditorInputEvent? {
    var params = Substring(rawParams)
    var marker: Character?
    if let first = params.first, "<=>?".contains(first) {
      marker = first
      params.removeFirst()
    }
    let fields: [Int?] = params.split(separator: ";", omittingEmptySubsequences: false).map { field in
      Int(field.split(separator: ":", omittingEmptySubsequences: false).first ?? "")
    }
    func field(_ n: Int) -> Int? { n < fields.count ? fields[n] : nil }
    let modifiers = KeyModifiers(xtermParameter: field(1) ?? 1)
    let finalCharacter = Character(Unicode.Scalar(final))

    if marker == "<" {
      guard finalCharacter == "M" || finalCharacter == "m" else { return nil }
      return mouseEvent(fields: fields, isRelease: finalCharacter == "m")
    }
    guard marker == nil else { return nil }

    switch finalCharacter {
      case "A": return .key(.up, modifiers)
      case "B": return .key(.down, modifiers)
      case "C": return .key(.right, modifiers)
      case "D": return .key(.left, modifiers)
      case "H": return .key(.home, modifiers)
      case "F": return .key(.end, modifiers)
      case "P": return .key(.function(1), modifiers)
      case "Q": return .key(.function(2), modifiers)
      case "R": return .key(.function(3), modifiers)
      case "S": return .key(.function(4), modifiers)
      case "Z": return .key(.tab, [.shift])
      case "I" where params.isEmpty: return .focus(true)
      case "O" where params.isEmpty: return .focus(false)
      case "~":
        guard let code = field(0) else { return nil }
        let key: EditorKey
        switch code {
          case 1, 7: key = .home
          case 2: key = .insert
          case 3: key = .delete
          case 4, 8: key = .end
          case 5: key = .pageUp
          case 6: key = .pageDown
          case 11...15: key = .function(code - 10)
          case 17...21: key = .function(code - 11)
          case 23, 24: key = .function(code - 12)
          default: return nil
        }
        return .key(key, modifiers)
      case "u":
        // kitty keyboard protocol: CSI <unicode-key-code>[:alternates] ; <modifiers> u
        guard let code = field(0) else { return nil }
        switch code {
          case 13: return .key(.enter, modifiers)
          case 9: return .key(.tab, modifiers)
          case 127, 8: return .key(.backspace, modifiers)
          case 27: return .key(.escape, modifiers)
          default:
            guard let value = UInt32(exactly: code), let scalar = Unicode.Scalar(value) else { return nil }
            // Private-use code points are kitty's functional keys (keypad, media, lone modifiers).
            if (0xE000...0xF8FF).contains(value) { return nil }
            return .key(.character(Character(scalar)), modifiers)
        }
      default:
        return nil
    }
  }

  private static func mouseEvent(fields: [Int?], isRelease: Bool) -> EditorInputEvent? {
    guard fields.count >= 3, let b = fields[0], let x = fields[1], let y = fields[2] else { return nil }
    var modifiers: KeyModifiers = []
    if b & 4 != 0 { modifiers.insert(.shift) }
    if b & 8 != 0 { modifiers.insert(.alt) }
    if b & 16 != 0 { modifiers.insert(.control) }
    let button = b & 3
    let kind: EditorMouseEvent.Kind
    if b & 64 != 0 {
      switch button {
        case 0: kind = .scrollUp
        case 1: kind = .scrollDown
        default: return nil  // horizontal wheel
      }
    } else if b & 32 != 0 {
      guard button != 3 else { return nil }  // motion with no button held
      kind = .drag
    } else {
      kind = isRelease ? .release : .press
    }
    return .mouse(EditorMouseEvent(kind: kind, button: button, row: y - 1, column: x - 1, modifiers: modifiers))
  }

  // MARK: - Byte helpers

  static func utf8SequenceLength(leadByte: UInt8) -> Int {
    switch leadByte {
      case 0xF0...0xF7: return 4
      case 0xE0...0xEF: return 3
      case 0xC0...0xDF: return 2
      default: return 1
    }
  }

  /// End index of the longest prefix of `buffer[start..<end]` that doesn't finish on a truncated UTF-8 sequence.
  static func completeUTF8Prefix(_ buffer: [UInt8], from start: Int, to end: Int) -> Int {
    var lead = end - 1
    // Walk back over at most three continuation bytes to find the last lead byte.
    while lead >= start, lead > end - 4, buffer[lead] & 0xC0 == 0x80 { lead -= 1 }
    guard lead >= start else { return end }
    let length = utf8SequenceLength(leadByte: buffer[lead])
    return lead + length > end ? lead : end
  }

  static func find(_ needle: [UInt8], in haystack: [UInt8], from start: Int) -> Int? {
    var i = start
    while i + needle.count <= haystack.count {
      if haystack[i..<(i + needle.count)].elementsEqual(needle) { return i }
      i += 1
    }
    return nil
  }

  /// Length of the longest suffix of `haystack[start...]` that is a proper prefix of `needle`.
  static func partialSuffixLength(of haystack: [UInt8], from start: Int, matching needle: [UInt8]) -> Int {
    var k = min(needle.count - 1, haystack.count - start)
    while k > 0 {
      if haystack[(haystack.count - k)...].elementsEqual(needle[0..<k]) { return k }
      k -= 1
    }
    return 0
  }
}
