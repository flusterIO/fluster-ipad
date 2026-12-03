//
//  conundrum_server_setting_section.swift
//  Fluster
//

import FlusterData
import SwiftUI

/// The local Conundrum server: its port, whether it's running, and starting it from Fluster.
struct ConundrumServerSettingSectionView: View {
  @AppStorage(ConundrumServerStorageKeys.serverPort.rawValue) private var storedPort: Int =
    ConundrumServerConfiguration.defaultPort
  @AppStorage(ConundrumServerController.autoStartKey) private var startWithApp = false
  @State private var server = ConundrumServerController.shared
  @State private var portText = ""
  @State private var showsLog = false

  var body: some View {
    Section {
      LabeledContent {
        HStack(spacing: 8) {
          ConundrumServerStatusBadge(status: server.status)
          serverButtons
        }
      } label: {
        Text("Status")
        Text(statusDetail)
      }

      LabeledContent {
        HStack(spacing: 6) {
          TextField("Port", text: $portText, prompt: Text(String(ConundrumServerConfiguration.defaultPort)))
            .labelsHidden()
            .multilineTextAlignment(.trailing)
            .frame(width: 80)
            .onSubmit(commitPort)
          if storedPort != ConundrumServerConfiguration.defaultPort {
            Button("Reset") {
              storedPort = ConundrumServerConfiguration.defaultPort
              portText = String(storedPort)
            }
            .buttonStyle(.link)
          }
        }
      } label: {
        Text("Port")
        Text(portDetail)
      }

      Toggle(isOn: $startWithApp) {
        Text("Start with Fluster")
        Text("Starts the server when Fluster opens, if it isn’t already running.")
      }
      .disabled(server.executableURL == nil)

      if !server.log.isEmpty {
        DisclosureGroup("Server output", isExpanded: $showsLog) {
          ScrollView {
            Text(server.log.suffix(200).joined(separator: "\n"))
              .font(.system(.caption, design: .monospaced))
              .textSelection(.enabled)
              .frame(maxWidth: .infinity, alignment: .leading)
          }
          .frame(height: 160)
        }
      }
    } header: {
      Text("Conundrum Server")
    } footer: {
      Text(
        "The Conundrum server gives chat its tools, and will hold the vector store your notes are searched with. Fluster includes the Conundrum CLI and starts the server with it. A server started here runs inside Fluster’s sandbox, keeps its data in Fluster’s own folder, and stops when Fluster quits. If you have the CLI installed, run `cdrm run-server` in a terminal to use your usual Conundrum data instead; Fluster finds it on the same port."
      )
      .font(.caption)
      .foregroundStyle(.secondary)
    }
    .onAppear {
      portText = String(storedPort)
    }
    .task {
      await server.monitor()
    }
  }

  @ViewBuilder
  private var serverButtons: some View {
    switch server.status {
      case .running:
        if server.ownsServer {
          Button("Restart") { Task { await server.restart() } }
          Button("Stop") { server.stop() }
        }
      case .starting, .checking, .unknown:
        ProgressView().controlSize(.small)
      case .stopped, .failed:
        Button("Start") { Task { await server.start() } }
          .disabled(server.executableURL == nil)
      case .portInUse:
        EmptyView()
    }
  }

  private var statusDetail: String {
    switch server.status {
      case .running(let version):
        var text = "Version \(version) on port \(server.port)"
        if !server.ownsServer { text += ", started outside Fluster" }
        if let launched = server.launchedPort, launched != storedPort {
          text += ". Restart to use port \(storedPort)"
        }
        return text + "."
      case .stopped: return "Nothing is answering on port \(server.port)."
      case .starting: return "Starting on port \(storedPort)…"
      case .checking, .unknown: return "Checking port \(server.port)…"
      case .portInUse: return "Another app is using port \(server.port). Choose a different port."
      case .failed(let message): return message
    }
  }

  private var portDetail: String {
    "Where Fluster looks for the server, and the port it starts it on. Between 1024 and 65535; the default is \(ConundrumServerConfiguration.defaultPort)."
  }

  private func commitPort() {
    guard let port = Int(portText.trimmingCharacters(in: .whitespaces)), (1024...65535).contains(port)
    else {
      portText = String(storedPort)
      return
    }
    storedPort = port
    Task { await server.refresh() }
  }
}

/// A colored dot and a word for the server's status.
struct ConundrumServerStatusBadge: View {
  let status: ConundrumServerController.Status

  var body: some View {
    HStack(spacing: 5) {
      Circle()
        .fill(color)
        .frame(width: 7, height: 7)
      Text(label)
        .font(.callout)
        .foregroundStyle(.secondary)
    }
    .accessibilityElement(children: .combine)
  }

  private var label: String {
    switch status {
      case .running: return "Running"
      case .stopped: return "Not running"
      case .starting: return "Starting"
      case .checking, .unknown: return "Checking"
      case .portInUse: return "Port in use"
      case .failed: return "Error"
    }
  }

  private var color: Color {
    switch status {
      case .running: return .green
      case .starting, .checking, .unknown: return .yellow
      case .stopped: return .secondary
      case .portInUse, .failed: return .red
    }
  }
}
