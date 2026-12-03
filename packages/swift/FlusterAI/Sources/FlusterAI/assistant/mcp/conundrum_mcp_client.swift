//
//  conundrum_mcp_client.swift
//  FlusterAI
//
//  A small MCP client for the Conundrum server's Streamable HTTP endpoint (`/api/mcp`, served by
//  rmcp). It covers what the chat needs: initialize, list tools, call a tool. Responses may come
//  back as plain JSON or as a server-sent event stream; both are handled.
//

import Foundation

public struct MCPToolDescriptor: Sendable, Hashable, Identifiable {
  public let name: String
  public let title: String?
  public let description: String
  /// The tool's input, as JSON Schema.
  public let inputSchema: JSONValue

  public var id: String { name }
}

public struct MCPToolResult: Sendable {
  /// The text parts of the result, joined.
  public let text: String
  public let isError: Bool
}

public struct MCPServerInfo: Sendable, Equatable {
  public let name: String
  public let version: String
}

public enum MCPClientError: LocalizedError, Sendable {
  case unreachable(String)
  case http(Int, String)
  case protocolError(String)
  case server(code: Int, message: String)

  public var errorDescription: String? {
    switch self {
      case .unreachable(let message): return "The Conundrum server isn't reachable: \(message)"
      case .http(let status, let message): return "The Conundrum server returned \(status): \(message)"
      case .protocolError(let message): return "Unexpected reply from the Conundrum server: \(message)"
      case .server(_, let message): return message
    }
  }
}

public actor ConundrumMCPClient {
  public static let protocolVersion = "2025-06-18"

  public nonisolated let endpoint: URL
  private let urlSession: URLSession
  private var sessionId: String?
  private var negotiatedVersion: String?
  private var nextId = 1
  public private(set) var serverInfo: MCPServerInfo?

  public init(endpoint: URL, urlSession: URLSession = .shared) {
    self.endpoint = endpoint
    self.urlSession = urlSession
  }

  // MARK: - Lifecycle

  /// Opens a session. Called automatically by the other methods when needed.
  public func connect() async throws {
    sessionId = nil
    let result = try await request(
      method: "initialize",
      params: .object([
        "protocolVersion": .string(Self.protocolVersion),
        "capabilities": .object([:]),
        "clientInfo": .object([
          "name": .string("fluster"),
          "version": .string(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"),
        ]),
      ]),
      reconnectIfExpired: false)
    negotiatedVersion = result["protocolVersion"]?.stringValue ?? Self.protocolVersion
    if let info = result["serverInfo"] {
      serverInfo = MCPServerInfo(
        name: info["name"]?.stringValue ?? "conundrum",
        version: info["version"]?.stringValue ?? "")
    }
    try await notify(method: "notifications/initialized")
  }

  /// Forgets the session, e.g. after the server restarts.
  public func disconnect() {
    sessionId = nil
    negotiatedVersion = nil
  }

  // MARK: - Tools

  public func listTools() async throws -> [MCPToolDescriptor] {
    var tools: [MCPToolDescriptor] = []
    var cursor: String?
    repeat {
      var params: [String: JSONValue] = [:]
      if let cursor { params["cursor"] = .string(cursor) }
      let result = try await request(method: "tools/list", params: .object(params))
      for tool in result["tools"]?.arrayValue ?? [] {
        guard let name = tool["name"]?.stringValue else { continue }
        tools.append(
          MCPToolDescriptor(
            name: name,
            title: tool["title"]?.stringValue,
            description: tool["description"]?.stringValue ?? "",
            inputSchema: tool["inputSchema"] ?? .object(["type": .string("object")])))
      }
      cursor = result["nextCursor"]?.stringValue
    } while cursor != nil && tools.count < 500
    return tools
  }

  public func callTool(name: String, arguments: JSONValue) async throws -> MCPToolResult {
    let result = try await request(
      method: "tools/call",
      params: .object(["name": .string(name), "arguments": arguments]))
    var parts: [String] = []
    for block in result["content"]?.arrayValue ?? [] {
      switch block["type"]?.stringValue {
        case "text":
          if let text = block["text"]?.stringValue { parts.append(text) }
        case "resource":
          if let text = block["resource"]?["text"]?.stringValue { parts.append(text) }
        case "resource_link":
          let name = block["name"]?.stringValue ?? block["uri"]?.stringValue ?? "resource"
          parts.append("[\(name)]")
        case let other?:
          parts.append("[\(other) content]")
        case nil:
          break
      }
    }
    if parts.isEmpty, let structured = result["structuredContent"],
      let data = try? JSONEncoder().encode(structured)
    {
      parts.append(String(decoding: data, as: UTF8.self))
    }
    return MCPToolResult(
      text: parts.joined(separator: "\n"), isError: result["isError"]?.boolValue ?? false)
  }

  // MARK: - JSON-RPC

  private func request(
    method: String, params: JSONValue, reconnectIfExpired: Bool = true
  ) async throws -> JSONValue {
    if sessionId == nil, method != "initialize" {
      try await connect()
    }
    let id = nextId
    nextId += 1
    let body: JSONValue = .object([
      "jsonrpc": .string("2.0"), "id": .number(Double(id)), "method": .string(method),
      "params": params,
    ])
    do {
      return try await post(body, expectingId: id)
    } catch MCPClientError.http(let status, _) where status == 404 && reconnectIfExpired {
      // The server forgot our session (it restarted). Start a new one and try once more.
      try await connect()
      return try await request(method: method, params: params, reconnectIfExpired: false)
    }
  }

  private func notify(method: String) async throws {
    let body: JSONValue = .object(["jsonrpc": .string("2.0"), "method": .string(method)])
    _ = try await post(body, expectingId: nil)
  }

  /// Sends one message. For a request, returns the `result` of the response with that id.
  private func post(_ body: JSONValue, expectingId id: Int?) async throws -> JSONValue {
    var request = URLRequest(url: endpoint)
    request.httpMethod = "POST"
    request.timeoutInterval = 120
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    request.setValue("application/json, text/event-stream", forHTTPHeaderField: "Accept")
    if let sessionId { request.setValue(sessionId, forHTTPHeaderField: "Mcp-Session-Id") }
    if let negotiatedVersion {
      request.setValue(negotiatedVersion, forHTTPHeaderField: "MCP-Protocol-Version")
    }
    request.httpBody = try JSONEncoder().encode(body)

    let bytes: URLSession.AsyncBytes
    let response: URLResponse
    do {
      (bytes, response) = try await urlSession.bytes(for: request)
    } catch let error as URLError where error.code == .cancelled {
      throw CancellationError()
    } catch {
      throw MCPClientError.unreachable(error.localizedDescription)
    }
    guard let http = response as? HTTPURLResponse else {
      throw MCPClientError.protocolError("not an HTTP response")
    }
    if let newSession = http.value(forHTTPHeaderField: "Mcp-Session-Id") {
      sessionId = newSession
    }
    guard (200..<300).contains(http.statusCode) else {
      var text = ""
      for try await line in bytes.lines {
        text += line
        if text.count > 500 { break }
      }
      throw MCPClientError.http(http.statusCode, text.isEmpty ? "no details" : text)
    }
    // Notifications are acknowledged with 202 and no body.
    guard let id else { return .null }

    let contentType = http.value(forHTTPHeaderField: "Content-Type") ?? ""
    if contentType.contains("text/event-stream") {
      // Each event's data is one JSON-RPC message. Read until our response arrives; the server
      // may send notifications first.
      var data = ""
      for try await line in bytes.lines {
        if line.hasPrefix("data:") {
          data += String(line.dropFirst(5)).trimmingCharacters(in: .whitespaces)
          // `lines` skips blank lines, so treat each complete JSON object as an event.
          if let message = try? JSONDecoder().decode(JSONValue.self, from: Data(data.utf8)) {
            data = ""
            if let result = try matchResponse(message, id: id) { return result }
          }
        }
      }
      throw MCPClientError.protocolError("the stream ended without a response")
    } else {
      var data = Data()
      for try await byte in bytes { data.append(byte) }
      let message = try JSONDecoder().decode(JSONValue.self, from: data)
      if let result = try matchResponse(message, id: id) { return result }
      throw MCPClientError.protocolError("no response with id \(id)")
    }
  }

  /// The result if `message` is the response to `id`; throws if it's an error response.
  private func matchResponse(_ message: JSONValue, id: Int) throws -> JSONValue? {
    let messages = message.arrayValue ?? [message]
    for message in messages {
      guard case .number(let messageId) = message["id"] ?? .null, Int(messageId) == id else {
        continue
      }
      if let error = message["error"] {
        let code: Int
        if case .number(let value) = error["code"] ?? .null { code = Int(value) } else { code = 0 }
        throw MCPClientError.server(
          code: code, message: error["message"]?.stringValue ?? "Unknown error")
      }
      return message["result"] ?? .null
    }
    return nil
  }
}
