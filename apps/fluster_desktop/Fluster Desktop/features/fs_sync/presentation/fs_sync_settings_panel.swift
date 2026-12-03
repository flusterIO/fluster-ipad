//
//  fs_sync_settings_panel.swift
//  Fluster Desktop
//

import FlusterData
import FlusterSwift
import SwiftData
import SwiftUI

/// "Sync now", sync policies, and the last sync's result, as rows of the settings form's
/// Synchronization section.
struct FsSyncSettingsPanel: View {
  @Environment(FsSyncController.self) private var controller: FsSyncController?
  @EnvironmentObject private var auth: AuthManager
  @State private var showPaywall = false
  @AppStorage(AppStorageKeys.notesDirectory.rawValue) private var notesDirectory: String = ""
  @AppStorage(FsSyncStorageKeys.watchForChanges.rawValue) private var watchForChanges: Bool = false
  @AppStorage(FsSyncStorageKeys.writeBackEdits.rawValue) private var writeBackEdits: Bool = false
  @AppStorage(FsSyncStorageKeys.conflictPolicy.rawValue) private var conflictPolicy:
    FsSyncConflictPolicy = .preferNewest
  @AppStorage(FsSyncStorageKeys.missingFilePolicy.rawValue) private var missingFilePolicy:
    FsSyncMissingFilePolicy = .keepNote

  var body: some View {
    if let controller {
      // Each child is its own row of the settings form. (Modifiers on the Group would be applied to
      // every row, so the paywall sheet hangs off the first one only.)
      Group {
        syncControls(controller)
          .sheet(isPresented: $showPaywall) {
            PaywallView(reason: .feature("File system sync"))
              .environmentObject(auth)
          }
        Toggle("Sync automatically when files change", isOn: $watchForChanges)
          .disabled(!controller.isEntitled)
          .onChange(of: watchForChanges) { _, enabled in
            if enabled {
              controller.startWatching()
              controller.syncNow()
            } else {
              controller.stopWatching()
            }
          }
          .onChange(of: notesDirectory) { _, _ in
            controller.notesDirectoryChanged()
            if watchForChanges { controller.startWatching() }
          }
        Toggle(isOn: $writeBackEdits) {
          Text("Write edits back to files")
          Text(
            "When you edit a note that came from your notes directory, Fluster saves the change to its file too. A file that was changed outside Fluster is never overwritten; Fluster syncs it first instead."
          )
        }
        .disabled(!controller.isEntitled)
        .onChange(of: writeBackEdits) { _, enabled in
          if enabled { controller.writeBackNow() }
        }
        if writeBackEdits && !controller.writeBackIssues.isEmpty {
          DisclosureGroup("Not written back (\(controller.writeBackIssues.count))") {
            ForEach(controller.writeBackIssues, id: \.self) { issue in
              Text(issue)
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
          }
        }
        statusView(controller)
        policyPickers
      }
    }
  }

  private func syncControls(_ controller: FsSyncController) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack(spacing: 12) {
        Button(
          action: { controller.syncNow() },
          label: { Label("Sync Now", systemImage: "arrow.triangle.2.circlepath") }
        )
        .buttonStyle(.borderedProminent)
        .disabled(!controller.canSync || notesDirectory.isEmpty)
        if controller.isRunning {
          Button("Cancel") { controller.cancel() }
        }
        if !auth.hasActiveSubscriptions {
          Button("Upgrade to Fluster Pro") { showPaywall = true }
        }
      }
      if !auth.hasActiveSubscriptions {
        Text("Sync is part of Fluster Pro.")
          .font(.caption)
          .foregroundStyle(.secondary)
      }
      Text(
        writeBackEdits
          ? "Imports new and changed files from your notes directory into Fluster through the Conundrum server, and writes edits made in Fluster back to their files."
          : "Imports new and changed files from your notes directory into Fluster through the Conundrum server. Files are only read, never modified."
      )
      .font(.caption)
      .foregroundStyle(.secondary)
    }
  }

  @ViewBuilder
  private func statusView(_ controller: FsSyncController) -> some View {
    switch controller.status {
      case .idle:
        if let report = controller.lastReport {
          FsSyncReportView(report: report)
        }
      case .running(let progress):
        VStack(alignment: .leading, spacing: 6) {
          if let fraction = progress.fractionCompleted {
            ProgressView(value: fraction)
          } else {
            ProgressView().progressViewStyle(.linear)
          }
          Text(progress.description)
            .font(.caption)
            .foregroundStyle(.secondary)
        }
      case .finished(let report):
        FsSyncReportView(report: report)
      case .failed(let message):
        Label(message, systemImage: "exclamationmark.triangle.fill")
          .foregroundStyle(.red)
          .font(.callout)
    }
  }

  @ViewBuilder
  private var policyPickers: some View {
    Picker(selection: $conflictPolicy) {
      ForEach(FsSyncConflictPolicy.allCases) { policy in
        Text(policy.label).tag(policy)
      }
    } label: {
      Text("When a note changed in both places")
      Text(
        "\"Newest wins\" takes the file only if it was saved after the note was last changed in Fluster."
      )
    }
    Picker(selection: $missingFilePolicy) {
      ForEach(FsSyncMissingFilePolicy.allCases) { policy in
        Text(policy.label).tag(policy)
      }
    } label: {
      Text("When a synced file is deleted")
      Text(
        "Files hidden by .gitignore count as deleted. If no note files are found at all, nothing is unlinked or deleted."
      )
    }
  }
}

/// Summary of a finished sync, with any per-file problems listed underneath.
struct FsSyncReportView: View {
  let report: FsSyncReport
  private static let maxIssuesShown = 50

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      Label(
        report.summary,
        systemImage: report.failures.isEmpty ? "checkmark.circle.fill" : "exclamationmark.circle.fill"
      )
      .foregroundStyle(report.failures.isEmpty ? Color.green : Color.orange)
      .font(.callout)
      Text("Finished \(report.finishedAt.formatted(.relative(presentation: .named)))")
        .font(.caption)
        .foregroundStyle(.secondary)
      issueGroup("Conflicts", report.conflicts)
      issueGroup("Failures", report.failures)
      issueGroup("Warnings", report.warnings)
    }
  }

  @ViewBuilder
  private func issueGroup(_ title: String, _ issues: [FsSyncIssue]) -> some View {
    if !issues.isEmpty {
      DisclosureGroup("\(title) (\(issues.count))") {
        VStack(alignment: .leading, spacing: 4) {
          ForEach(issues.prefix(Self.maxIssuesShown)) { issue in
            VStack(alignment: .leading, spacing: 0) {
              Text(issue.relativePath).font(.caption.monospaced())
              Text(issue.message).font(.caption).foregroundStyle(.secondary)
            }
          }
          if issues.count > Self.maxIssuesShown {
            Text("…and \(issues.count - Self.maxIssuesShown) more")
              .font(.caption)
              .foregroundStyle(.secondary)
          }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .textSelection(.enabled)
      }
    }
  }
}

#Preview {
  FsSyncSettingsPanel()
    .environment(FsSyncController(modelContainer: AppDataContainer.shared.sharedModelContainer))
    .environmentObject(AuthManager())
    .padding()
}
