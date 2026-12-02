//
//  sync_coding.swift
//  FlusterData
//
//  How payloads are turned into bytes, and how changes are detected.
//

import CryptoKit
import Foundation

enum SyncCoding {
  /// Encodes a payload. The output is deterministic (sorted keys), so the same payload
  /// always produces the same bytes and the same fingerprint.
  static func encode<T: Encodable>(_ value: T) throws -> Data {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    encoder.dataEncodingStrategy = .base64
    return try encoder.encode(value)
  }

  static func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
    let decoder = JSONDecoder()
    decoder.dataDecodingStrategy = .base64
    return try decoder.decode(type, from: data)
  }

  /// Lowercase hex SHA-256 of `data`.
  static func sha256(_ data: Data) -> String {
    SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
  }

  /// Lowercase hex SHA-256 over several pieces, without concatenating them first.
  static func sha256(_ parts: [Data]) -> String {
    var hasher = SHA256()
    for part in parts {
      // Prefix each part with its length, so ("ab", "c") and ("a", "bc") differ.
      withUnsafeBytes(of: UInt64(part.count).littleEndian) { hasher.update(bufferPointer: $0) }
      hasher.update(data: part)
    }
    return hasher.finalize().map { String(format: "%02x", $0) }.joined()
  }

  /// The fingerprint of an encodable payload: the hash of its encoding.
  static func fingerprint<T: Encodable>(_ value: T) throws -> String {
    sha256(try encode(value))
  }

  // MARK: - Time

  /// Dates travel as seconds since 1970, rounded to the millisecond, so a date
  /// survives encode → apply → encode without floating point drift.
  static func time(_ date: Date) -> Double {
    (date.timeIntervalSince1970 * 1000).rounded() / 1000
  }

  static func date(_ time: Double) -> Date {
    Date(timeIntervalSince1970: time)
  }
}
