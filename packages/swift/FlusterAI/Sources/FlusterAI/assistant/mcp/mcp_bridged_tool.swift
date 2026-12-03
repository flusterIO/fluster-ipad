//
//  mcp_bridged_tool.swift
//  FlusterAI
//
//  Exposes the Conundrum server's MCP tools to Apple's models: each MCP tool becomes a
//  Foundation Models `Tool` whose argument schema is built at runtime from the tool's JSON Schema.
//

import Foundation
import FoundationModels

@available(macOS 27.0, iOS 27.0, *)
struct MCPBridgedTool: Tool {
  typealias Arguments = GeneratedContent

  let name: String
  let description: String
  let parameters: GenerationSchema
  /// The tool's name on the server (the model sees a prefixed, sanitized one).
  let remoteName: String
  /// The arguments were collapsed into one JSON string because the schema couldn't be mapped.
  let takesRawJSON: Bool
  let client: ConundrumMCPClient
  let context: AssistantToolContext

  func call(arguments: GeneratedContent) async throws -> String {
    let argumentsJSON: JSONValue
    do {
      let generated = try JSONDecoder().decode(
        JSONValue.self, from: Data(arguments.jsonString.utf8))
      if takesRawJSON, let raw = generated["arguments_json"]?.stringValue {
        argumentsJSON = (try? JSONDecoder().decode(JSONValue.self, from: Data(raw.utf8)))
          ?? .object([:])
      } else {
        argumentsJSON = generated
      }
    } catch {
      return "The arguments couldn't be read: \(error.localizedDescription)"
    }
    let remoteName = remoteName
    await MainActor.run { context.record("Used Conundrum’s “\(remoteName)” tool") }
    do {
      let result = try await client.callTool(name: remoteName, arguments: argumentsJSON)
      let text = result.text.isEmpty ? "(The tool returned nothing.)" : result.text
      return result.isError ? "The tool reported an error: \(text)" : text
    } catch {
      return "The Conundrum server couldn't run the tool: \(error.localizedDescription)"
    }
  }
}

/// Builds model tools from the Conundrum server's MCP tool list.
@available(macOS 27.0, iOS 27.0, *)
enum MCPToolBridge {
  @MainActor
  static func tools(
    for descriptors: [MCPToolDescriptor], client: ConundrumMCPClient,
    context: AssistantToolContext
  ) -> [any Tool] {
    var used = Set<String>()
    return descriptors.map { descriptor in
      var name = "conundrum_" + sanitize(descriptor.name)
      while used.contains(name) { name += "_" }
      used.insert(name)
      let description =
        (descriptor.description.isEmpty ? descriptor.title ?? descriptor.name : descriptor.description)
        + " (From the user's Conundrum server.)"
      if let schema = try? schema(for: descriptor.inputSchema, name: name) {
        return MCPBridgedTool(
          name: name, description: description, parameters: schema,
          remoteName: descriptor.name, takesRawJSON: false, client: client, context: context)
      }
      return MCPBridgedTool(
        name: name, description: description, parameters: rawJSONSchema(name: name),
        remoteName: descriptor.name, takesRawJSON: true, client: client, context: context)
    }
  }

  private static func sanitize(_ name: String) -> String {
    String(name.map { $0.isLetter || $0.isNumber || $0 == "_" ? $0 : "_" })
  }

  // MARK: - JSON Schema → GenerationSchema

  private struct Unsupported: Error {}

  static func schema(for jsonSchema: JSONValue, name: String) throws -> GenerationSchema {
    var dependencies: [DynamicGenerationSchema] = []
    let root = try object(jsonSchema, name: name + "_arguments", dependencies: &dependencies)
    return try GenerationSchema(root: root, dependencies: dependencies)
  }

  private static func object(
    _ schema: JSONValue, name: String, dependencies: inout [DynamicGenerationSchema]
  ) throws -> DynamicGenerationSchema {
    let required = Set((schema["required"]?.arrayValue ?? []).compactMap(\.stringValue))
    let properties = (schema["properties"]?.objectValue ?? [:]).sorted { $0.key < $1.key }
    var result: [DynamicGenerationSchema.Property] = []
    for (key, property) in properties {
      result.append(
        DynamicGenerationSchema.Property(
          name: key,
          description: property["description"]?.stringValue,
          schema: try value(property, name: name + "_" + key, dependencies: &dependencies),
          isOptional: !required.contains(key)))
    }
    return DynamicGenerationSchema(
      name: name, description: schema["description"]?.stringValue, properties: result)
  }

  private static func value(
    _ schema: JSONValue, name: String, dependencies: inout [DynamicGenerationSchema]
  ) throws -> DynamicGenerationSchema {
    if let options = schema["enum"]?.arrayValue?.compactMap(\.stringValue), !options.isEmpty {
      return DynamicGenerationSchema(
        name: name, description: schema["description"]?.stringValue, anyOf: options)
    }
    // `"type": ["string", "null"]` is how optional values are often written.
    let type: String?
    if let types = schema["type"]?.arrayValue {
      type = types.compactMap(\.stringValue).first { $0 != "null" }
    } else {
      type = schema["type"]?.stringValue
    }
    switch type {
      case "string": return DynamicGenerationSchema(type: String.self)
      case "integer": return DynamicGenerationSchema(type: Int.self)
      case "number": return DynamicGenerationSchema(type: Double.self)
      case "boolean": return DynamicGenerationSchema(type: Bool.self)
      case "array":
        let items = schema["items"] ?? .object(["type": .string("string")])
        return DynamicGenerationSchema(
          arrayOf: try value(items, name: name + "_item", dependencies: &dependencies))
      case "object":
        return try object(schema, name: name, dependencies: &dependencies)
      default:
        throw Unsupported()
    }
  }

  /// A fallback for schemas the mapping can't express: one string holding the JSON arguments.
  private static func rawJSONSchema(name: String) -> GenerationSchema {
    let root = DynamicGenerationSchema(
      name: name + "_arguments",
      properties: [
        DynamicGenerationSchema.Property(
          name: "arguments_json",
          description: "The tool's arguments as a JSON object.",
          schema: DynamicGenerationSchema(type: String.self))
      ])
    // A single string property always maps.
    return try! GenerationSchema(root: root, dependencies: [])
  }
}
