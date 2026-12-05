//
//  audio_recording_sync.swift
//  FlusterData
//
//  Syncs audio recordings and their transcripts. The audio travels as the payload's data (stored
//  as an external asset), so a recording made on the iPad plays on the Mac.
//

import Foundation
import SwiftData

public struct AudioRecordingPayload: SyncPayload {
  public var id: String
  /// Missing from payloads written before recordings had names.
  public var name: String?
  public var title: String
  public var data: Data
  public var fileExtension: String
  public var duration: Double
  public var noteId: String?
  public var transcriptData: Data?
  public var transcriptText: String?
  public var transcriptLocale: String?
  public var ctime: Double
  public var utime: Double
}

public enum AudioRecordingSync: SyncRecordType {
  public typealias Model = AudioRecordingModel
  public typealias Payload = AudioRecordingPayload

  public static let typeName = "AudioRecording"

  public static func allModels(in context: ModelContext) throws -> [AudioRecordingModel] {
    try context.fetch(FetchDescriptor<AudioRecordingModel>())
  }

  public static func model(withID id: String, in context: ModelContext) throws -> AudioRecordingModel? {
    AudioRecordingModel.fetch(id: id, in: context)
  }

  public static func id(of model: AudioRecordingModel) -> String { model.id }

  public static func modifiedAt(of model: AudioRecordingModel) -> Date { model.utime }

  public static func payload(of model: AudioRecordingModel) -> AudioRecordingPayload {
    AudioRecordingPayload(
      id: model.id, name: model.name, title: model.title, data: model.data, fileExtension: model.fileExtension,
      duration: model.duration, noteId: model.noteId, transcriptData: model.transcriptData,
      transcriptText: model.transcriptText, transcriptLocale: model.transcriptLocale,
      ctime: SyncCoding.time(model.ctime), utime: SyncCoding.time(model.utime))
  }

  /// Hashes the raw bytes rather than the JSON payload, which would base64 the audio on every
  /// sync.
  public static func fingerprint(of model: AudioRecordingModel) throws -> String {
    let metadata = [
      model.name ?? "", model.title, model.fileExtension, "\(model.duration)", model.noteId ?? "",
      model.transcriptLocale ?? "", "\(SyncCoding.time(model.ctime))",
      "\(SyncCoding.time(model.utime))"
    ].joined(separator: "|")
    return SyncCoding.sha256([Data(metadata.utf8), model.data, model.transcriptData ?? Data()])
  }

  public static func insert(_ payload: AudioRecordingPayload, in sync: SyncApplyContext) throws
    -> SyncApplyOutcome
  {
    let model = AudioRecordingModel(
      id: payload.id, name: payload.name, title: payload.title, data: payload.data,
      fileExtension: payload.fileExtension, duration: payload.duration, noteId: payload.noteId)
    apply(payload, to: model)
    sync.modelContext.insert(model)
    return .applied
  }

  public static func update(
    _ model: AudioRecordingModel, with payload: AudioRecordingPayload, in sync: SyncApplyContext
  ) throws -> SyncApplyOutcome {
    apply(payload, to: model)
    return .applied
  }

  public static func delete(_ model: AudioRecordingModel, in context: ModelContext) {
    context.delete(model)
  }

  private static func apply(_ payload: AudioRecordingPayload, to model: AudioRecordingModel) {
    model.name = payload.name
    model.title = payload.title
    if model.data != payload.data { model.data = payload.data }
    model.fileExtension = payload.fileExtension
    model.duration = payload.duration
    model.noteId = payload.noteId
    if model.transcriptData != payload.transcriptData { model.transcriptData = payload.transcriptData }
    model.transcriptText = payload.transcriptText
    model.transcriptLocale = payload.transcriptLocale
    model.ctime = SyncCoding.date(payload.ctime)
    model.utime = SyncCoding.date(payload.utime)
  }
}
