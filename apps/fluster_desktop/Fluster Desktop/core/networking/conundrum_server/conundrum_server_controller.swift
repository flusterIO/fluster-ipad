//
//  conundrum_server_controller.swift
//  Fluster Desktop
//
//  Knows whether the Conundrum server is running on the configured port, and can start it from
//  the app by running the bundled Conundrum CLI as `cdrm run-server`.
//
//  The CLI ships inside Fluster.app (Contents/MacOS/cdrm), because a sandboxed app may only run
//  programs from its own bundle or container. scripts/build/bundle_cdrm.sh builds it, and Xcode's
//  "Embed Conundrum CLI" phase copies and signs it. It runs as a child process, so it inherits
//  Fluster's sandbox: it keeps its data in Fluster's container rather than
//  ~/Library/Application Support/conundrum, and it stops when Fluster quits. A server the user runs
//  themselves (`cdrm run-server` in a terminal) is found on the same port and used instead.
//

import AppKit
import Foundation
import Observation

@MainActor
@Observable
final class ConundrumServerController {
  static let shared = ConundrumServerController()

  enum Status: Equatable {
    case unknown
    case checking
    case stopped
    case starting
    case running(version: String)
    /// Something answered on the port, but it isn't the Conundrum server.
    case portInUse
    case failed(String)

    var isRunning: Bool {
      if case .running = self { return true }
      return false
    }
  }

  private(set) var status: Status = .unknown
  /// The port the server was last checked on.
  private(set) var port: Int = ConundrumServerConfiguration.current().port
  /// Output from a server this app started, most recent last.
  private(set) var log: [String] = []
  /// Whether the running server is one this app started (and so can stop).
  var ownsServer: Bool { process?.isRunning == true }
  /// The port a server started here is listening on, to tell when a port change needs a restart.
  private(set) var launchedPort: Int?

  @ObservationIgnored private var process: Process?

  private static let maxLogLines = 400
  static let autoStartKey = "conundrumServerStartWithApp"

  private init() {
    NotificationCenter.default.addObserver(
      forName: NSApplication.willTerminateNotification, object: nil, queue: .main
    ) { _ in
      MainActor.assumeIsolated {
        ConundrumServerController.shared.stop()
      }
    }
  }

  // MARK: - Status

  var configuration: ConundrumServerConfiguration { .current() }

  /// The MCP endpoint on the configured port.
  var mcpEndpoint: URL {
    var components = URLComponents()
    components.scheme = "http"
    components.host = configuration.host
    components.port = configuration.port
    components.path = "/api/mcp"
    return components.url!
  }

  /// Checks the server once.
  func refresh() async {
    var configuration = ConundrumServerConfiguration.current()
    configuration.defaultTimeout = 3
    port = configuration.port
    if status == .unknown { status = .checking }
    do {
      let health = try await ConundrumServerClient(configuration: configuration).send(
        ServerHealthEndpoint())
      status = .running(version: health.serverVersion)
    } catch ConundrumServerError.serverUnreachable, ConundrumServerError.timedOut {
      // While starting, keep saying so until the server answers or the process exits.
      if status != .starting { status = .stopped }
    } catch ConundrumServerError.decoding, ConundrumServerError.http {
      status = .portInUse
    } catch is CancellationError {
      return
    } catch {
      if status != .starting { status = .stopped }
    }
  }

  /// Checks the server every few seconds for as long as the calling task runs (use from `.task`).
  func monitor(every interval: Duration = .seconds(5)) async {
    while !Task.isCancelled {
      await refresh()
      try? await Task.sleep(for: interval)
    }
  }

  // MARK: - Executable

  /// The Conundrum CLI's executable name.
  static let cliName = "cdrm"

  /// The bundled Conundrum CLI, or nil if this build doesn't include it.
  var executableURL: URL? {
    Bundle.main.url(forAuxiliaryExecutable: Self.cliName)
  }

  // MARK: - Starting and stopping

  /// Starts the server on the configured port, unless one is already running there.
  func start() async {
    await refresh()
    guard !status.isRunning, process?.isRunning != true else { return }
    if status == .portInUse { return }
    guard let executable = executableURL else {
      status = .failed(
        "This build of Fluster doesn’t include the Conundrum CLI. Run `cdrm run-server` in a terminal instead.")
      return
    }

    let process = Process()
    process.executableURL = executable
    process.arguments = ["run-server"]
    var environment = ProcessInfo.processInfo.environment
    environment["CDRM_SERVER_PORT"] = String(configuration.port)
    process.environment = environment

    let output = Pipe()
    process.standardOutput = output
    process.standardError = output
    output.fileHandleForReading.readabilityHandler = { [weak self] handle in
      let data = handle.availableData
      guard !data.isEmpty else {
        handle.readabilityHandler = nil
        return
      }
      let text = String(decoding: data, as: UTF8.self)
      Task { @MainActor in self?.appendLog(text) }
    }
    process.terminationHandler = { [weak self] finished in
      let code = finished.terminationStatus
      Task { @MainActor in self?.processExited(code: code) }
    }

    log = []
    status = .starting
    do {
      try process.run()
    } catch {
      status = .failed("Couldn't start the server: \(error.localizedDescription)")
      return
    }
    self.process = process
    launchedPort = configuration.port

    // The server opens its database before listening, which can take a few seconds.
    for _ in 0..<40 {
      try? await Task.sleep(for: .milliseconds(500))
      guard process.isRunning else { return }
      await refresh()
      if status.isRunning { return }
      status = .starting
    }
    status = .failed("The server started but isn't answering on port \(configuration.port).")
  }

  /// Stops a server this app started. A server started elsewhere is left alone.
  func stop() {
    guard let process, process.isRunning else { return }
    process.interrupt()  // SIGINT: the server shuts down gracefully on Ctrl+C.
  }

  func restart() async {
    if let process, process.isRunning {
      stop()
      for _ in 0..<20 where process.isRunning {
        try? await Task.sleep(for: .milliseconds(250))
      }
      if process.isRunning { process.terminate() }
    }
    await start()
  }

  private func processExited(code: Int32) {
    process = nil
    launchedPort = nil
    if code == 0 || code == SIGINT || code == SIGTERM {
      status = .stopped
    } else {
      let lastLine = log.last(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty })
      status = .failed(
        "The server stopped (exit code \(code))" + (lastLine.map { ": \($0)" } ?? "."))
    }
  }

  private func appendLog(_ text: String) {
    log.append(contentsOf: text.split(whereSeparator: \.isNewline).map(String.init))
    if log.count > Self.maxLogLines {
      log.removeFirst(log.count - Self.maxLogLines)
    }
  }
}
