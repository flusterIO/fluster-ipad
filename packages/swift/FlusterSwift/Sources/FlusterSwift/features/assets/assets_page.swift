//
//  assets_page.swift
//  FlusterSwift
//
//  Created by Andrew on 12/4/26.
//

import AVFoundation
import FlusterData
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

/// The kinds of asset the Assets page shows.
public enum AssetKind: String, CaseIterable, Identifiable, Sendable {
  case recordings, images, models

  public var id: String { rawValue }

  var label: String {
    switch self {
      case .recordings: "Recordings"
      case .images: "Images"
      case .models: "3D Models"
    }
  }

  var systemImage: String {
    switch self {
      case .recordings: "waveform"
      case .images: "photo"
      case .models: "cube"
    }
  }
}

/// The library of things notes can embed: audio recordings, images and, later, 3D models. Each has
/// an id, set here, that notes use to embed it: `<Audio id="lecture-4" />`,
/// `<Image src="my-diagram" />`, and `[the proof](audio:lecture-4@12:30)` for a moment in a
/// recording.
///
/// Used by the Mac's Assets page and the iPad's Assets tab.
public struct AssetsPage: View {
  @State private var kind: AssetKind = .recordings
  @State private var searchText = ""
  @State private var selectedRecordingId: String?
  @State private var selectedImageId: String?
  @State private var importing = false
  @State private var importError: String?
  @Environment(\.modelContext) private var modelContext
  #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    private var isCompact: Bool { sizeClass == .compact }
  #else
    private let isCompact = false
  #endif

  public init() {}

  public var body: some View {
    content
      .searchable(text: $searchText, prompt: "Search \(kind.label.lowercased())")
      .toolbar {
        ToolbarItem(placement: .principal) {
          Picker("Kind", selection: $kind) {
            ForEach(AssetKind.allCases) { kind in
              Label(kind.label, systemImage: kind.systemImage).tag(kind)
            }
          }
          .pickerStyle(.segmented)
          .fixedSize()
        }
        ToolbarItem(placement: .primaryAction) {
          Button {
            importing = true
          } label: {
            Label("Import", systemImage: "square.and.arrow.down")
          }
          .help(kind == .images ? "Add images to your library" : "Add audio files to your library")
          .disabled(kind == .models)
        }
      }
      .fileImporter(
        isPresented: $importing,
        allowedContentTypes: kind == .images ? [.image] : [.audio],
        allowsMultipleSelection: true
      ) { result in
        switch result {
          case .success(let urls): importFiles(urls)
          case .failure(let error): importError = error.localizedDescription
        }
      }
      .alert(
        "Couldn't Import",
        isPresented: Binding(get: { importError != nil }, set: { if !$0 { importError = nil } })
      ) {
        Button("OK", role: .cancel) {}
      } message: {
        Text(importError ?? "")
      }
  }

  @ViewBuilder private var content: some View {
    switch kind {
      case .recordings:
        AssetSplit(hasSelection: selectedRecordingId != nil, compact: isCompact) {
          RecordingsList(searchText: searchText, selection: $selectedRecordingId)
        } detail: {
          if let id = selectedRecordingId,
            let recording = AudioRecordingModel.fetch(id: id, in: modelContext)
          {
            RecordingDetail(recording: recording) { selectedRecordingId = nil }
              .id(id)
          }
        }
      case .images:
        AssetSplit(hasSelection: selectedImageId != nil, compact: isCompact) {
          ImagesGrid(searchText: searchText, selection: $selectedImageId)
        } detail: {
          if let id = selectedImageId, let image = Self.image(id: id, in: modelContext) {
            ImageDetail(image: image) { selectedImageId = nil }
              .id(id)
          }
        }
      case .models:
        ContentUnavailableView {
          Label("3D Models Are Coming", systemImage: "cube.transparent")
        } description: {
          Text("Soon you'll keep 3D models here and embed them in notes, like images and recordings.")
        }
    }
  }

  private static func image(id: String, in modelContext: ModelContext) -> ImageModel? {
    var descriptor = FetchDescriptor<ImageModel>(predicate: #Predicate { $0.id == id })
    descriptor.fetchLimit = 1
    return try? modelContext.fetch(descriptor).first
  }

  // MARK: Importing

  private func importFiles(_ urls: [URL]) {
    var failures: [String] = []
    for url in urls {
      let accessing = url.startAccessingSecurityScopedResource()
      defer { if accessing { url.stopAccessingSecurityScopedResource() } }
      let stem = url.deletingPathExtension().lastPathComponent
      do {
        let data = try Data(contentsOf: url)
        switch kind {
          case .images:
            guard let format = ImageFormat(path: url.lastPathComponent) else {
              failures.append("\(url.lastPathComponent): Fluster can't read this kind of image.")
              continue
            }
            let name = Self.availableImageName(from: stem, in: modelContext)
            let image = try ImageModel.save(data: data, sourceFormat: format, name: name, in: modelContext)
            selectedImageId = image.id
          case .recordings:
            let duration = (try? AVAudioPlayer(data: data).duration) ?? 0
            let recording = AudioRecordingModel(
              name: AudioRecordingModel.availableName(from: stem, in: modelContext), title: stem,
              data: data, fileExtension: url.pathExtension.lowercased(), duration: duration)
            modelContext.insert(recording)
            try? modelContext.save()
            AudioTranscription.shared.transcribe(recordingId: recording.id, in: modelContext)
            selectedRecordingId = recording.id
          case .models:
            break
        }
      } catch {
        failures.append("\(url.lastPathComponent): \(error.localizedDescription)")
      }
    }
    try? modelContext.save()
    if !failures.isEmpty {
      importError = failures.joined(separator: "\n")
    }
  }

  static func availableImageName(from base: String, in modelContext: ModelContext) -> String {
    let base = AssetName.sanitized(base, fallback: "image")
    var candidate = base
    var suffix = 2
    while (try? ImageModel.isNameAvailable(candidate, in: modelContext)) == false {
      candidate = "\(base)-\(suffix)"
      suffix += 1
    }
    return candidate
  }
}

// MARK: - Layout

/// A list with a detail pane beside it, or, in compact widths, the detail on its own.
private struct AssetSplit<List: View, Detail: View>: View {
  let hasSelection: Bool
  let compact: Bool
  @ViewBuilder let list: () -> List
  @ViewBuilder let detail: () -> Detail

  var body: some View {
    if compact {
      if hasSelection { detail() } else { list() }
    } else {
      HStack(spacing: 0) {
        list()
          .frame(maxWidth: .infinity, maxHeight: .infinity)
        if hasSelection {
          Divider()
          detail()
            .frame(width: 340)
            .frame(maxHeight: .infinity)
            .transition(.move(edge: .trailing))
        }
      }
      .animation(.easeInOut(duration: 0.2), value: hasSelection)
    }
  }
}

// MARK: - Recordings

private struct RecordingsList: View {
  let searchText: String
  @Binding var selection: String?
  @Query(sort: \AudioRecordingModel.ctime, order: .reverse) private var recordings: [AudioRecordingModel]

  private var filtered: [AudioRecordingModel] {
    let query = searchText.trimmingCharacters(in: .whitespaces)
    guard !query.isEmpty else { return recordings }
    return recordings.filter {
      $0.title.localizedCaseInsensitiveContains(query)
        || $0.reference.localizedCaseInsensitiveContains(query)
        || ($0.transcriptText ?? "").localizedCaseInsensitiveContains(query)
    }
  }

  var body: some View {
    if recordings.isEmpty {
      ContentUnavailableView {
        Label("No Recordings", systemImage: "waveform")
      } description: {
        Text("Record in a note with the microphone button, or import audio files. Each recording gets an id you can embed with `<Audio id=\"…\" />`.")
      }
    } else if filtered.isEmpty {
      ContentUnavailableView.search(text: searchText)
    } else {
      // Rows select on tap, which works the same on the Mac and the iPad (where `List` selection
      // needs edit mode).
      List(filtered, id: \.id) { recording in
        RecordingRow(recording: recording)
          .contentShape(Rectangle())
          .onTapGesture { selection = recording.id }
          .listRowBackground(
            selection == recording.id ? Color.accentColor.opacity(0.18) : Color.clear)
      }
    }
  }
}

private struct RecordingRow: View {
  let recording: AudioRecordingModel
  private var player: AudioPlayer { .shared }

  var body: some View {
    HStack(spacing: 12) {
      Button {
        if player.recordingId == recording.id {
          player.togglePlayback()
        } else {
          player.play(recordingId: recording.id)
        }
      } label: {
        Image(
          systemName: player.recordingId == recording.id && player.isPlaying
            ? "pause.circle.fill" : "play.circle.fill"
        )
        .font(.title2)
        .foregroundStyle(.tint)
      }
      .buttonStyle(.plain)
      .accessibilityLabel(player.recordingId == recording.id && player.isPlaying ? "Pause" : "Play")
      VStack(alignment: .leading, spacing: 2) {
        Text(recording.title)
          .lineLimit(1)
        Text(recording.reference)
          .font(.caption.monospaced())
          .foregroundStyle(.secondary)
          .lineLimit(1)
      }
      Spacer(minLength: 8)
      if AudioTranscription.shared.inProgress.contains(recording.id) {
        ProgressView().controlSize(.small)
      } else if recording.isTranscribed {
        Image(systemName: "text.bubble")
          .foregroundStyle(.secondary)
          .help("Transcribed")
      }
      VStack(alignment: .trailing, spacing: 2) {
        Text(AudioTime.format(recording.duration))
          .font(.callout.monospacedDigit())
        Text(recording.ctime, format: .dateTime.month(.abbreviated).day().year())
          .font(.caption)
          .foregroundStyle(.secondary)
      }
    }
    .padding(.vertical, 2)
  }
}

private struct RecordingDetail: View {
  @Bindable var recording: AudioRecordingModel
  let close: () -> Void
  @State private var name = ""
  @State private var confirmsDelete = false
  @State private var showsTranscript = false
  @Environment(\.modelContext) private var modelContext

  var body: some View {
    Form {
      Section {
        TextField("Title", text: $recording.title)
        AssetIdField(
          name: $name, current: recording.name,
          problem: nameProblem,
          footer: "Notes embed this recording by its id. Notes that use the old id need the new one."
        ) {
          recording.name = name
          recording.utime = .now
          try? modelContext.save()
        }
      }
      Section {
        LabeledContent("Length", value: AudioTime.format(recording.duration))
        LabeledContent("Recorded") {
          Text(recording.ctime, format: .dateTime.month().day().year().hour().minute())
        }
        LabeledContent("Size") {
          Text(Int64(recording.data.count), format: .byteCount(style: .file))
        }
      }
      Section("Embed") {
        EmbedRow(label: "Component", text: recording.component)
        EmbedRow(
          label: "Link", text: "[\(recording.title)](\(AudioLink.string(reference: recording.reference)))")
      }
      Section {
        Button("Play", systemImage: "play.fill") {
          AudioPlayer.shared.play(recordingId: recording.id)
        }
        Button("Transcript", systemImage: "text.bubble") {
          showsTranscript = true
        }
        Button("Delete Recording…", systemImage: "trash", role: .destructive) {
          confirmsDelete = true
        }
      }
    }
    .formStyle(.grouped)
    .navigationTitle(recording.title)
    .toolbar {
      ToolbarItem(placement: .cancellationAction) {
        Button("Close", systemImage: "xmark", action: close)
      }
    }
    .onAppear { name = recording.reference }
    .sheet(isPresented: $showsTranscript) {
      NavigationStack {
        AudioTranscriptView(recording: recording)
          .navigationTitle("Transcript")
          .toolbar {
            ToolbarItem(placement: .confirmationAction) {
              Button("Done") { showsTranscript = false }
            }
          }
      }
    }
    .confirmationDialog(
      "Delete \u{201C}\(recording.title)\u{201D}?", isPresented: $confirmsDelete, titleVisibility: .visible
    ) {
      Button("Delete Recording", role: .destructive) {
        if AudioPlayer.shared.recordingId == recording.id { AudioPlayer.shared.close() }
        modelContext.delete(recording)
        try? modelContext.save()
        close()
      }
    } message: {
      Text("Its audio and transcript are deleted on all your devices. Notes that embed it show it as missing.")
    }
  }

  private var nameProblem: String? {
    if let problem = AssetName.problem(with: name) { return problem }
    if !AudioRecordingModel.isNameAvailable(name, excluding: recording.id, in: modelContext) {
      return "Another recording has this id."
    }
    return nil
  }
}

// MARK: - Images

private struct ImagesGrid: View {
  let searchText: String
  @Binding var selection: String?
  @Query(sort: \ImageModel.ctime, order: .reverse) private var images: [ImageModel]

  private var filtered: [ImageModel] {
    let query = searchText.trimmingCharacters(in: .whitespaces)
    guard !query.isEmpty else { return images }
    return images.filter {
      ($0.name ?? "").localizedCaseInsensitiveContains(query)
        || ($0.fsPath ?? "").localizedCaseInsensitiveContains(query)
        || ($0.altText ?? "").localizedCaseInsensitiveContains(query)
    }
  }

  var body: some View {
    if images.isEmpty {
      ContentUnavailableView {
        Label("No Images", systemImage: "photo.on.rectangle")
      } description: {
        Text("Import images to embed them in notes with `<Image src=\"…\" />`, using the id you give them here.")
      }
    } else if filtered.isEmpty {
      ContentUnavailableView.search(text: searchText)
    } else {
      ScrollView {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 150, maximum: 220), spacing: 16)], spacing: 16) {
          ForEach(filtered, id: \.id) { image in
            Button {
              selection = image.id
            } label: {
              ImageTile(image: image, isSelected: selection == image.id)
            }
            .buttonStyle(.plain)
          }
        }
        .padding()
      }
    }
  }
}

private struct ImageTile: View {
  let image: ImageModel
  let isSelected: Bool

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      AssetImagePreview(data: image.data)
        .frame(height: 120)
        .frame(maxWidth: .infinity)
        .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 10))
        .clipShape(.rect(cornerRadius: 10))
        .overlay {
          RoundedRectangle(cornerRadius: 10)
            .strokeBorder(isSelected ? Color.accentColor : .clear, lineWidth: 3)
        }
      Text(image.name ?? image.fsPath ?? "Untitled")
        .font(.caption.monospaced())
        .lineLimit(1)
        .truncationMode(.middle)
    }
    .contentShape(Rectangle())
  }
}

private struct ImageDetail: View {
  @Bindable var image: ImageModel
  let close: () -> Void
  @State private var name = ""
  @State private var confirmsDelete = false
  @Environment(\.modelContext) private var modelContext

  private var reference: String { image.name ?? image.fsPath ?? "" }

  var body: some View {
    Form {
      Section {
        AssetImagePreview(data: image.data)
          .frame(maxWidth: .infinity, minHeight: 160, maxHeight: 240)
        AssetIdField(
          name: $name, current: image.name, problem: nameProblem,
          footer: image.fsPath.map { "Synced from \($0), which notes can also use." }
            ?? "Notes embed this image by its id. Notes that use the old id need the new one."
        ) {
          image.name = name
          image.utime = .now
          try? modelContext.save()
        }
        TextField(
          "Description",
          text: Binding(get: { image.altText ?? "" }, set: { image.altText = $0.isEmpty ? nil : $0 }),
          prompt: Text("For screen readers"), axis: .vertical)
      }
      Section {
        if let width = image.width, let height = image.height {
          LabeledContent("Size", value: "\(width) × \(height)")
        }
        LabeledContent("Format", value: image.format.rawValue.uppercased())
        LabeledContent("File Size") {
          Text(Int64(image.byteCount), format: .byteCount(style: .file))
        }
      }
      if !reference.isEmpty {
        Section("Embed") {
          EmbedRow(label: "Component", text: "<Image src=\"\(reference)\" />")
        }
      }
      Section {
        Button("Delete Image…", systemImage: "trash", role: .destructive) {
          confirmsDelete = true
        }
      }
    }
    .formStyle(.grouped)
    .toolbar {
      ToolbarItem(placement: .cancellationAction) {
        Button("Close", systemImage: "xmark", action: close)
      }
    }
    .onAppear { name = image.name ?? "" }
    .confirmationDialog("Delete this image?", isPresented: $confirmsDelete, titleVisibility: .visible) {
      Button("Delete Image", role: .destructive) {
        modelContext.delete(image)
        try? modelContext.save()
        close()
      }
    } message: {
      Text("It's deleted on all your devices. Notes that embed it show it as missing.")
    }
  }

  private var nameProblem: String? {
    if let problem = AssetName.problem(with: name) { return problem }
    if (try? ImageModel.isNameAvailable(name, excluding: image.id, in: modelContext)) == false {
      return "Another image has this id."
    }
    return nil
  }
}

// MARK: - Shared pieces

/// An asset's id, edited in place and saved when it's valid and submitted.
private struct AssetIdField: View {
  @Binding var name: String
  let current: String?
  let problem: String?
  let footer: String
  let save: () -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      HStack {
        TextField("Id", text: $name)
          .font(.body.monospaced())
          .autocorrectionDisabled()
          #if os(iOS)
            .textInputAutocapitalization(.never)
          #endif
          .onSubmit(commit)
        if name != (current ?? "") {
          Button("Save", action: commit)
            .disabled(problem != nil)
        }
      }
      if name != (current ?? ""), let problem {
        Text(problem)
          .font(.caption)
          .foregroundStyle(.red)
      } else {
        Text(footer)
          .font(.caption)
          .foregroundStyle(.secondary)
      }
    }
  }

  private func commit() {
    guard problem == nil, name != (current ?? "") else { return }
    save()
  }
}

/// A line of Conundrum to copy, or to put in the note being edited.
private struct EmbedRow: View {
  let label: String
  let text: String

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      Text(label)
        .font(.caption)
        .foregroundStyle(.secondary)
      Text(text)
        .font(.callout.monospaced())
        .textSelection(.enabled)
        .lineLimit(3)
      HStack {
        Button("Copy", systemImage: "doc.on.doc") {
          NoteInsertionCenter.copyToClipboard(text)
        }
        if NoteInsertionCenter.shared.hasEditor {
          Button("Insert in Note", systemImage: "text.insert") {
            NoteInsertionCenter.shared.insert(text)
          }
        }
      }
      .buttonStyle(.borderless)
      .labelStyle(.titleAndIcon)
      .font(.callout)
    }
    .padding(.vertical, 2)
  }
}

/// An image from its bytes, or a placeholder when the platform can't draw it (SVG).
private struct AssetImagePreview: View {
  let data: Data

  var body: some View {
    #if os(macOS)
      if let image = NSImage(data: data) {
        Image(nsImage: image).resizable().scaledToFit()
      } else {
        placeholder
      }
    #else
      if let image = UIImage(data: data) {
        Image(uiImage: image).resizable().scaledToFit()
      } else {
        placeholder
      }
    #endif
  }

  private var placeholder: some View {
    Image(systemName: "photo")
      .font(.largeTitle)
      .foregroundStyle(.secondary)
      .frame(maxWidth: .infinity, maxHeight: .infinity)
  }
}
