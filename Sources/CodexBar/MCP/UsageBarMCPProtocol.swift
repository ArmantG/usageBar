import CryptoKit
import Foundation

// MARK: - UsageBarMCPJSONValue

enum UsageBarMCPJSONValue: Codable, Equatable, Sendable {
    case null
    case bool(Bool)
    case integer(Int)
    case number(Double)
    case string(String)
    case array([UsageBarMCPJSONValue])
    case object([String: UsageBarMCPJSONValue])

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let boolValue = try? container.decode(Bool.self) {
            self = .bool(boolValue)
        } else if let intValue = try? container.decode(Int.self) {
            self = .integer(intValue)
        } else if let doubleValue = try? container.decode(Double.self) {
            self = .number(doubleValue)
        } else if let stringValue = try? container.decode(String.self) {
            self = .string(stringValue)
        } else if let arrayValue = try? container.decode([UsageBarMCPJSONValue].self) {
            self = .array(arrayValue)
        } else if let objectValue = try? container.decode([String: UsageBarMCPJSONValue].self) {
            self = .object(objectValue)
        } else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Unsupported JSON value")
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .null:
            try container.encodeNil()
        case let .bool(value):
            try container.encode(value)
        case let .integer(value):
            try container.encode(value)
        case let .number(value):
            try container.encode(value)
        case let .string(value):
            try container.encode(value)
        case let .array(value):
            try container.encode(value)
        case let .object(value):
            try container.encode(value)
        }
    }

    var stringValue: String? {
        guard case let .string(value) = self else { return nil }
        return value
    }

    var objectValue: [String: UsageBarMCPJSONValue]? {
        guard case let .object(value) = self else { return nil }
        return value
    }

    static func fromEncodable(_ value: some Encodable) -> UsageBarMCPJSONValue? {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(value) else { return nil }
        return try? JSONDecoder().decode(UsageBarMCPJSONValue.self, from: data)
    }
}

// MARK: - UsageBarMCPToolResult

struct UsageBarMCPToolResult: Equatable, Sendable {
    let text: String
    let structuredContent: UsageBarMCPJSONValue?
    let isError: Bool

    static func success(_ payload: some Encodable) -> UsageBarMCPToolResult {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        let text = (try? encoder.encode(payload)).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
        return UsageBarMCPToolResult(
            text: text,
            structuredContent: UsageBarMCPJSONValue.fromEncodable(payload),
            isError: false)
    }

    static func failure(_ message: String) -> UsageBarMCPToolResult {
        UsageBarMCPToolResult(text: message, structuredContent: nil, isError: true)
    }
}

// MARK: - UsageBarMCPBackend

protocol UsageBarMCPBackend: Sendable {
    func readUsage(provider: String?, account: String?) async -> UsageBarMCPToolResult
    func refreshUsage(provider: String?) async -> UsageBarMCPToolResult
}

// MARK: - UsageBarMCPHTTPRequest

struct UsageBarMCPHTTPRequest: Equatable, Sendable {
    let method: String
    let path: String
    let headers: [String: String]
    let body: Data
}

// MARK: - UsageBarMCPHTTPResponse

struct UsageBarMCPHTTPResponse: Equatable, Sendable {
    struct Header: Equatable, Sendable {
        let name: String
        let value: String
    }

    let statusCode: Int
    let reasonPhrase: String
    let headers: [Header]
    let body: Data

    init(
        statusCode: Int,
        reasonPhrase: String,
        headers: [Header] = [],
        body: Data = Data())
    {
        self.statusCode = statusCode
        self.reasonPhrase = reasonPhrase
        self.headers = headers
        self.body = body
    }

    func headerValue(named name: String) -> String? {
        self.headers.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }?.value
    }

    func serializedData() -> Data {
        var lines = [
            "HTTP/1.1 \(self.statusCode) \(self.reasonPhrase)",
            "Cache-Control: no-store",
            "Connection: close",
            "Content-Length: \(self.body.count)",
        ]
        if !self.body.isEmpty, self.headerValue(named: "Content-Type") == nil {
            lines.append("Content-Type: application/json; charset=utf-8")
        }
        for header in self.headers {
            lines.append("\(header.name): \(header.value)")
        }
        var data = Data((lines.joined(separator: "\r\n") + "\r\n\r\n").utf8)
        data.append(self.body)
        return data
    }

    static func json(
        statusCode: Int,
        reasonPhrase: String,
        headers: [Header] = [],
        value: UsageBarMCPJSONValue) -> UsageBarMCPHTTPResponse
    {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let body = (try? encoder.encode(value)) ?? Data("{}".utf8)
        return UsageBarMCPHTTPResponse(
            statusCode: statusCode,
            reasonPhrase: reasonPhrase,
            headers: headers,
            body: body)
    }

    static func httpError(
        statusCode: Int,
        reasonPhrase: String,
        message: String,
        headers: [Header] = []) -> UsageBarMCPHTTPResponse
    {
        self.json(
            statusCode: statusCode,
            reasonPhrase: reasonPhrase,
            headers: headers,
            value: .object(["error": .string(message)]))
    }
}

// MARK: - UsageBarMCPHTTPParser

enum UsageBarMCPHTTPParser {
    enum ParseOutcome: Equatable, Sendable {
        case incomplete
        case complete(UsageBarMCPHTTPRequest)
        case error(UsageBarMCPHTTPResponse)
    }

    static let maxHeaderBytes = 16 * 1024
    static let maxBodyBytes = 64 * 1024

    private static let headerDelimiter = Data([0x0D, 0x0A, 0x0D, 0x0A])

    static func parse(_ buffer: Data) -> ParseOutcome {
        guard let delimiterRange = buffer.range(of: self.headerDelimiter) else {
            if buffer.count > self.maxHeaderBytes {
                return .error(UsageBarMCPHTTPResponse.httpError(
                    statusCode: 431,
                    reasonPhrase: "Request Header Fields Too Large",
                    message: "Request headers exceed maximum size."))
            }
            return .incomplete
        }

        if delimiterRange.lowerBound > self.maxHeaderBytes {
            return .error(UsageBarMCPHTTPResponse.httpError(
                statusCode: 431,
                reasonPhrase: "Request Header Fields Too Large",
                message: "Request headers exceed maximum size."))
        }

        let headerData = buffer[..<delimiterRange.lowerBound]
        guard let headerText = String(data: headerData, encoding: .utf8) else {
            return .error(UsageBarMCPHTTPResponse.httpError(
                statusCode: 400,
                reasonPhrase: "Bad Request",
                message: "Malformed HTTP header encoding."))
        }

        let lines = headerText.components(separatedBy: "\r\n")
        guard let requestLine = lines.first,
              let parsedLine = self.parseRequestLine(requestLine)
        else {
            return .error(UsageBarMCPHTTPResponse.httpError(
                statusCode: 400,
                reasonPhrase: "Bad Request",
                message: "Malformed HTTP request line."))
        }

        switch self.parseHeaders(lines.dropFirst()) {
        case let .failure(errorResponse):
            return .error(errorResponse)
        case let .success(headers, contentLength):
            let bodyStart = delimiterRange.upperBound
            let requiredCount = bodyStart + contentLength
            guard buffer.count >= requiredCount else {
                return .incomplete
            }
            let body = Data(buffer[bodyStart..<requiredCount])
            return .complete(UsageBarMCPHTTPRequest(
                method: parsedLine.method,
                path: parsedLine.path,
                headers: headers,
                body: body))
        }
    }

    static func isLoopbackHost(_ hostHeader: String?) -> Bool {
        guard let raw = hostHeader?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              !raw.isEmpty
        else {
            return false
        }
        let hostWithoutPort: String
        if raw.hasPrefix("[") {
            guard let closingBracket = raw.firstIndex(of: "]") else { return false }
            let hostPart = String(raw[raw.index(after: raw.startIndex)..<closingBracket])
            let remainder = raw[raw.index(after: closingBracket)...]
            if !remainder.isEmpty {
                guard remainder.hasPrefix(":"), self.isValidPortString(String(remainder.dropFirst())) else {
                    return false
                }
            }
            hostWithoutPort = hostPart
        } else if let colonIndex = raw.lastIndex(of: ":") {
            let portText = String(raw[raw.index(after: colonIndex)...])
            guard self.isValidPortString(portText) else { return false }
            hostWithoutPort = String(raw[..<colonIndex])
        } else {
            hostWithoutPort = raw
        }
        return hostWithoutPort == "127.0.0.1" || hostWithoutPort == "localhost" || hostWithoutPort == "::1"
    }

    static func isAllowedOrigin(_ originHeader: String?) -> Bool {
        guard let raw = originHeader?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty
        else {
            return true
        }
        guard let url = URL(string: raw),
              let scheme = url.scheme?.lowercased(),
              scheme == "http",
              let host = url.host?.lowercased()
        else {
            return false
        }
        return host == "127.0.0.1" || host == "localhost" || host == "::1" || host == "[::1]"
    }

    static func isAuthorized(_ authorizationHeader: String?, expectedToken: String?) -> Bool {
        guard let expectedToken, !expectedToken.isEmpty else { return true }
        guard let authorizationHeader else { return false }
        let expected = Data("Bearer \(expectedToken)".utf8)
        let actual = Data(authorizationHeader.trimmingCharacters(in: .whitespacesAndNewlines).utf8)
        return self.constantTimeEquals(actual, expected)
    }

    private static func parseRequestLine(_ line: String) -> (method: String, path: String)? {
        let parts = line.split(separator: " ")
        guard parts.count == 3 else { return nil }
        let method = String(parts[0]).uppercased()
        let target = String(parts[1])
        let version = String(parts[2]).uppercased()
        guard !method.isEmpty, target.hasPrefix("/"), version.hasPrefix("HTTP/1.") else { return nil }
        let path = URLComponents(string: "http://localhost\(target)")?.path ?? target
        return (method: method, path: path)
    }

    private enum HeaderParseResult {
        case success([String: String], Int)
        case failure(UsageBarMCPHTTPResponse)
    }

    private static func parseHeaders(_ lines: ArraySlice<String>) -> HeaderParseResult {
        var headers: [String: String] = [:]
        var contentLength: Int?
        for line in lines where !line.isEmpty {
            guard let colonIndex = line.firstIndex(of: ":") else {
                return .failure(UsageBarMCPHTTPResponse.httpError(
                    statusCode: 400,
                    reasonPhrase: "Bad Request",
                    message: "Malformed HTTP header."))
            }
            let name = line[..<colonIndex].trimmingCharacters(in: .whitespaces).lowercased()
            let value = line[line.index(after: colonIndex)...].trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty else {
                return .failure(UsageBarMCPHTTPResponse.httpError(
                    statusCode: 400,
                    reasonPhrase: "Bad Request",
                    message: "Empty HTTP header name."))
            }
            if name == "transfer-encoding", value.lowercased().contains("chunked") {
                return .failure(UsageBarMCPHTTPResponse.httpError(
                    statusCode: 501,
                    reasonPhrase: "Not Implemented",
                    message: "Chunked transfer encoding is not supported."))
            }
            if name == "host" || name == "authorization", headers[name] != nil {
                return .failure(UsageBarMCPHTTPResponse.httpError(
                    statusCode: 400,
                    reasonPhrase: "Bad Request",
                    message: "Duplicate \(name) header."))
            }
            if name == "content-length" {
                guard let parsed = Int(value), parsed >= 0 else {
                    return .failure(UsageBarMCPHTTPResponse.httpError(
                        statusCode: 400,
                        reasonPhrase: "Bad Request",
                        message: "Invalid Content-Length."))
                }
                if let existing = contentLength, existing != parsed {
                    return .failure(UsageBarMCPHTTPResponse.httpError(
                        statusCode: 400,
                        reasonPhrase: "Bad Request",
                        message: "Conflicting Content-Length headers."))
                }
                if parsed > self.maxBodyBytes {
                    return .failure(UsageBarMCPHTTPResponse.httpError(
                        statusCode: 413,
                        reasonPhrase: "Payload Too Large",
                        message: "Request body exceeds 64 KiB limit."))
                }
                contentLength = parsed
            }
            headers[name] = value
        }
        return .success(headers, contentLength ?? 0)
    }

    private static func isValidPortString(_ value: String) -> Bool {
        guard !value.isEmpty, let port = Int(value), (1...65535).contains(port) else { return false }
        return true
    }

    private static func constantTimeEquals(_ lhs: Data, _ rhs: Data) -> Bool {
        let lhsDigest = SHA256.hash(data: lhs)
        let rhsDigest = SHA256.hash(data: rhs)
        return zip(lhsDigest, rhsDigest).reduce(0) { $0 | ($1.0 ^ $1.1) } == 0 && lhs.count == rhs.count
    }
}

// MARK: - UsageBarMCPDispatcher

final class UsageBarMCPDispatcher: Sendable {
    static let supportedProtocolVersions = ["2025-06-18", "2025-03-26", "2024-11-05"]
    static let defaultProtocolVersion = "2025-03-26"

    private let serverVersion: String
    private let authToken: String?
    private let backend: any UsageBarMCPBackend
    private let sessionID: String

    init(
        serverVersion: String,
        authToken: String? = nil,
        backend: any UsageBarMCPBackend,
        sessionID: String = UUID().uuidString.lowercased())
    {
        self.serverVersion = serverVersion
        self.authToken = authToken
        self.backend = backend
        self.sessionID = sessionID
    }

    func handleHTTPRequest(_ request: UsageBarMCPHTTPRequest) async -> UsageBarMCPHTTPResponse {
        guard UsageBarMCPHTTPParser.isLoopbackHost(request.headers["host"]) else {
            return UsageBarMCPHTTPResponse.httpError(
                statusCode: 403,
                reasonPhrase: "Forbidden",
                message: "Loopback Host header is required.")
        }
        guard UsageBarMCPHTTPParser.isAllowedOrigin(request.headers["origin"]) else {
            return UsageBarMCPHTTPResponse.httpError(
                statusCode: 403,
                reasonPhrase: "Forbidden",
                message: "Cross-origin requests are rejected.")
        }
        guard UsageBarMCPHTTPParser.isAuthorized(request.headers["authorization"], expectedToken: self.authToken) else {
            return UsageBarMCPHTTPResponse.httpError(
                statusCode: 401,
                reasonPhrase: "Unauthorized",
                message: "Valid bearer token is required.",
                headers: [.init(name: "WWW-Authenticate", value: "Bearer")])
        }

        switch (request.method, request.path) {
        case ("GET", "/health"):
            return UsageBarMCPHTTPResponse.json(
                statusCode: 200,
                reasonPhrase: "OK",
                value: .object([
                    "ok": .bool(true),
                    "service": .string("usagebar-mcp"),
                    "version": .string(self.serverVersion),
                ]))
        case ("GET", "/mcp"):
            return UsageBarMCPHTTPResponse.httpError(
                statusCode: 405,
                reasonPhrase: "Method Not Allowed",
                message: "SSE streams are not offered; use POST /mcp.",
                headers: [.init(name: "Allow", value: "POST, DELETE")])
        case ("DELETE", "/mcp"):
            return UsageBarMCPHTTPResponse(statusCode: 204, reasonPhrase: "No Content")
        case ("POST", "/mcp"):
            return await self.handleJSONRPC(request.body)
        case (_, "/mcp"):
            return UsageBarMCPHTTPResponse.httpError(
                statusCode: 405,
                reasonPhrase: "Method Not Allowed",
                message: "Method not allowed for /mcp.",
                headers: [.init(name: "Allow", value: "POST, DELETE")])
        default:
            return UsageBarMCPHTTPResponse.httpError(
                statusCode: 404,
                reasonPhrase: "Not Found",
                message: "Unknown endpoint.")
        }
    }

    func handleJSONRPC(_ body: Data) async -> UsageBarMCPHTTPResponse {
        guard !body.isEmpty,
              let root = try? JSONDecoder().decode(UsageBarMCPJSONValue.self, from: body)
        else {
            return self.jsonRPCError(
                statusCode: 400,
                reasonPhrase: "Bad Request",
                id: .null,
                code: -32700,
                message: "Parse error")
        }
        guard let object = root.objectValue,
              object["jsonrpc"]?.stringValue == "2.0",
              let method = object["method"]?.stringValue,
              !method.isEmpty
        else {
            let id = root.objectValue?["id"] ?? .null
            return self.jsonRPCError(
                statusCode: 400,
                reasonPhrase: "Bad Request",
                id: id,
                code: -32600,
                message: "Invalid Request")
        }

        guard let id = object["id"] else {
            return UsageBarMCPHTTPResponse(statusCode: 202, reasonPhrase: "Accepted")
        }

        let params = object["params"]?.objectValue ?? [:]
        switch method {
        case "initialize":
            let requested = params["protocolVersion"]?.stringValue
            let negotiated = requested.flatMap {
                Self.supportedProtocolVersions.contains($0) ? $0 : nil
            } ?? Self.defaultProtocolVersion
            return self.jsonRPCResult(
                id: id,
                headers: [.init(name: "Mcp-Session-Id", value: self.sessionID)],
                result: .object([
                    "protocolVersion": .string(negotiated),
                    "capabilities": .object([
                        "tools": .object(["listChanged": .bool(false)]),
                    ]),
                    "serverInfo": .object([
                        "name": .string("usagebar"),
                        "version": .string(self.serverVersion),
                    ]),
                    "instructions": .string(
                        "Read cached UsageBar subscription quotas with read_usage, "
                            + "or trigger a live refresh with refresh_usage."),
                ]))
        case "ping":
            return self.jsonRPCResult(id: id, result: .object([:]))
        case "tools/list":
            return self.jsonRPCResult(id: id, result: .object(["tools": .array(Self.toolDefinitions)]))
        case "tools/call":
            return await self.handleToolCall(id: id, params: params)
        default:
            return self.jsonRPCError(id: id, code: -32601, message: "Method not found: \(method)")
        }
    }

    private func handleToolCall(
        id: UsageBarMCPJSONValue,
        params: [String: UsageBarMCPJSONValue]) async -> UsageBarMCPHTTPResponse
    {
        guard let name = params["name"]?.stringValue, !name.isEmpty else {
            return self.jsonRPCError(id: id, code: -32602, message: "Missing tool name.")
        }
        let arguments: [String: UsageBarMCPJSONValue]
        if let rawArguments = params["arguments"] {
            guard let object = rawArguments.objectValue else {
                return self.jsonRPCError(id: id, code: -32602, message: "Tool arguments must be an object.")
            }
            arguments = object
        } else {
            arguments = [:]
        }

        let result: UsageBarMCPToolResult
        switch name {
        case "read_usage":
            if let invalid = self.optionalStringArgument("provider", in: arguments) {
                return self.jsonRPCError(id: id, code: -32602, message: invalid)
            }
            if let invalid = self.optionalStringArgument("account", in: arguments) {
                return self.jsonRPCError(id: id, code: -32602, message: invalid)
            }
            result = await self.backend.readUsage(
                provider: arguments["provider"]?.stringValue,
                account: arguments["account"]?.stringValue)
        case "refresh_usage":
            if let invalid = self.optionalStringArgument("provider", in: arguments) {
                return self.jsonRPCError(id: id, code: -32602, message: invalid)
            }
            result = await self.backend.refreshUsage(provider: arguments["provider"]?.stringValue)
        default:
            return self.jsonRPCError(id: id, code: -32602, message: "Unknown tool: \(name)")
        }

        var responseObject: [String: UsageBarMCPJSONValue] = [
            "content": .array([
                .object([
                    "type": .string("text"),
                    "text": .string(result.text),
                ]),
            ]),
            "isError": .bool(result.isError),
        ]
        if let structuredContent = result.structuredContent {
            responseObject["structuredContent"] = structuredContent
        }
        return self.jsonRPCResult(id: id, result: .object(responseObject))
    }

    private func optionalStringArgument(_ key: String, in arguments: [String: UsageBarMCPJSONValue]) -> String? {
        guard let value = arguments[key], value != .null else { return nil }
        guard value.stringValue != nil else { return "Argument '\(key)' must be a string." }
        return nil
    }

    private func jsonRPCResult(
        id: UsageBarMCPJSONValue,
        headers: [UsageBarMCPHTTPResponse.Header] = [],
        result: UsageBarMCPJSONValue) -> UsageBarMCPHTTPResponse
    {
        UsageBarMCPHTTPResponse.json(
            statusCode: 200,
            reasonPhrase: "OK",
            headers: headers,
            value: .object([
                "jsonrpc": .string("2.0"),
                "id": id,
                "result": result,
            ]))
    }

    private func jsonRPCError(
        statusCode: Int = 200,
        reasonPhrase: String = "OK",
        id: UsageBarMCPJSONValue,
        code: Int,
        message: String) -> UsageBarMCPHTTPResponse
    {
        UsageBarMCPHTTPResponse.json(
            statusCode: statusCode,
            reasonPhrase: reasonPhrase,
            value: .object([
                "jsonrpc": .string("2.0"),
                "id": id,
                "error": .object([
                    "code": .integer(code),
                    "message": .string(message),
                ]),
            ]))
    }

    private static let toolDefinitions: [UsageBarMCPJSONValue] = [
        .object([
            "name": .string("read_usage"),
            "description": .string(
                "Read cached UsageBar subscription quotas across enabled providers "
                    + "and saved accounts without network calls."),
            "inputSchema": .object([
                "type": .string("object"),
                "additionalProperties": .bool(false),
                "properties": .object([
                    "provider": .object([
                        "type": .string("string"),
                        "description": .string("Optional provider ID filter, such as 'codex' or 'antigravity'."),
                    ]),
                    "account": .object([
                        "type": .string("string"),
                        "description": .string(
                            "Optional account label or opaque ID filter, such as 'Main' or 'Secondary'."),
                    ]),
                ]),
            ]),
            "annotations": .object([
                "readOnlyHint": .bool(true),
                "destructiveHint": .bool(false),
                "idempotentHint": .bool(true),
                "openWorldHint": .bool(false),
            ]),
        ]),
        .object([
            "name": .string("refresh_usage"),
            "description": .string(
                "Refresh UsageBar quota for one provider or all enabled providers "
                    + "(15s per-provider cooldown), update widgets, and return the refreshed usage."),
            "inputSchema": .object([
                "type": .string("object"),
                "additionalProperties": .bool(false),
                "properties": .object([
                    "provider": .object([
                        "type": .string("string"),
                        "description": .string("Provider ID such as 'codex', 'antigravity', or 'all' (default 'all')."),
                    ]),
                ]),
            ]),
            "annotations": .object([
                "readOnlyHint": .bool(false),
                "destructiveHint": .bool(false),
                "idempotentHint": .bool(true),
                "openWorldHint": .bool(true),
            ]),
        ]),
    ]
}
