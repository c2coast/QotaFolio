import Foundation
import QotaFolioCore

nonisolated enum LoopbackRequestResult: Sendable {
  case authorized(code: SecretString)
  case denied
  case badRequest
  case notFound
}

nonisolated enum LoopbackRequestParser {
  static func parse(
    _ data: Data,
    expectedPort: UInt16,
    expectedState: SecretString
  ) -> LoopbackRequestResult {
    guard let request = String(data: data, encoding: .utf8) else { return .badRequest }
    let lines = request.components(separatedBy: "\r\n")
    guard let requestLine = lines.first else { return .badRequest }
    let requestParts = requestLine.split(separator: " ", omittingEmptySubsequences: false)
    guard requestParts.count == 3 else { return .badRequest }
    guard requestParts[0] == "GET" else { return .badRequest }
    guard requestParts[2] == "HTTP/1.1" || requestParts[2] == "HTTP/1.0" else {
      return .badRequest
    }

    let target = String(requestParts[1])
    guard !target.contains("#"), let components = URLComponents(string: target) else {
      return .badRequest
    }
    guard components.scheme == nil, components.host == nil, components.path == "/callback" else {
      return components.path == "/callback" ? .badRequest : .notFound
    }

    var headers = [String: [String]]()
    for line in lines.dropFirst() where !line.isEmpty {
      guard let colon = line.firstIndex(of: ":") else { return .badRequest }
      let name = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
      let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
      guard !name.isEmpty else { return .badRequest }
      headers[name, default: []].append(value)
    }

    guard
      let hosts = headers["host"],
      hosts.count == 1,
      hosts[0].lowercased() == "localhost:\(expectedPort)"
    else {
      return .badRequest
    }
    guard headers["transfer-encoding"] == nil else { return .badRequest }
    if let lengths = headers["content-length"] {
      guard lengths.count == 1, lengths[0] == "0" else { return .badRequest }
    }

    let items = components.queryItems ?? []
    let states = items.filter { $0.name == "state" }
    let codes = items.filter { $0.name == "code" }
    let errors = items.filter { $0.name == "error" }
    guard states.count == 1,
          let observedState = states[0].value,
          SecretString(observedState) == expectedState else { return .badRequest }
    guard codes.count <= 1, errors.count <= 1, codes.isEmpty || errors.isEmpty else {
      return .badRequest
    }

    if let code = codes.first?.value, !code.isEmpty {
      return .authorized(code: SecretString(code))
    }
    if let error = errors.first?.value, !error.isEmpty {
      return .denied
    }
    return .badRequest
  }
}

nonisolated struct LoopbackHTTPResponse: Sendable {
  let status: Int
  let reason: String
  let contentType: String
  let body: Data

  static let success = Self.html(
    status: 200,
    reason: "OK",
    message: "Authorization received. You can return to QotaFolio."
  )
  static let denied = Self.html(
    status: 200,
    reason: "OK",
    message: "Authorization was denied. You can return to QotaFolio."
  )
  static let badRequest = Self.text(status: 400, reason: "Bad Request")
  static let notFound = Self.text(status: 404, reason: "Not Found")

  var wireData: Data {
    var result = Data(
      "HTTP/1.1 \(status) \(reason)\r\nContent-Type: \(contentType)\r\nContent-Length: \(body.count)\r\nCache-Control: no-store\r\nConnection: close\r\n\r\n".utf8
    )
    result.append(body)
    return result
  }

  private static func html(status: Int, reason: String, message: String) -> Self {
    let escaped = message
      .replacingOccurrences(of: "&", with: "&amp;")
      .replacingOccurrences(of: "<", with: "&lt;")
      .replacingOccurrences(of: ">", with: "&gt;")
    return Self(
      status: status,
      reason: reason,
      contentType: "text/html; charset=utf-8",
      body: Data("<!doctype html><meta charset=utf-8><title>QotaFolio</title><p>\(escaped)</p>".utf8)
    )
  }

  private static func text(status: Int, reason: String) -> Self {
    Self(
      status: status,
      reason: reason,
      contentType: "text/plain; charset=utf-8",
      body: Data("\(reason)\n".utf8)
    )
  }
}
