//
//  fs_sync_image_contents_dto.swift
//  Fluster Desktop
//

import Foundation

// Wire types for `POST /api/v1/fs_sync/image_contents`. The request is `FsContentsRequest`.

nonisolated struct FsImageContentsResponse: Decodable, Sendable, Equatable {
  let protocolVersion: Int
  let files: [FsImageContent]
  let failures: [FsFileIssue]
}

nonisolated struct FsImageContent: Decodable, Sendable, Equatable {
  let relativePath: String
  let fileKind: FsNoteFileKind
  let dataBase64: String
  let contentHash: String
  let modifiedAtMs: Int64
  let createdAtMs: Int64?

  var data: Data? { Data(base64Encoded: dataBase64) }
  var modifiedAt: Date { Date(millisecondsSince1970: modifiedAtMs) }
  var createdAt: Date? { createdAtMs.map { Date(millisecondsSince1970: $0) } }
}
