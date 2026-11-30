import Foundation
import QotaFolioCore

private nonisolated enum OpenAIRequestConstructionError: Error, Sendable {
    case invalidURL
}

nonisolated extension OpenAIDeviceCodeClient {
    func emit(
        operation: DiagOperation,
        outcome: DiagOutcome,
        host: StaticString,
        path: StaticString,
        started: ContinuousClock.Instant,
        response: (Data, HTTPURLResponse)? = nil
    ) {
        log.emit(
            DiagEvent(
                provider: .openai,
                operation: operation,
                outcome: outcome,
                host: host,
                path: path,
                httpStatus: response?.1.statusCode,
                durationMS: clock.elapsedMS(since: started),
                sizeBucket: response.map { diagnosticSizeBucket(forByteCount: $0.0.count) }
            )
        )
    }

    static func jsonRequest<Body: Encodable>(
        urlString: String,
        body: Body
    ) throws -> URLRequest {
        guard let url = URL(string: urlString) else {
            throw OpenAIRequestConstructionError.invalidURL
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(body)
        return request
    }

    /// The secret-free half: URL, method and headers. The body is attached separately, so nothing that
    /// touches a raw credential has to be built through a returning closure.
    static func formRequest(urlString: String) throws -> URLRequest {
        guard let url = URL(string: urlString) else {
            throw OpenAIRequestConstructionError.invalidURL
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(
            "application/x-www-form-urlencoded",
            forHTTPHeaderField: "Content-Type"
        )
        return request
    }

    static func formBody(_ fields: [(String, String)]) -> Data {
        Data(
            fields
                .map { "\(formEncode($0.0))=\(formEncode($0.1))" }
                .joined(separator: "&")
                .utf8
        )
    }

    private static func formEncode(_ value: String) -> String {
        let hexadecimal = Array("0123456789ABCDEF".utf8)
        var result = [UInt8]()
        result.reserveCapacity(value.utf8.count)
        for byte in value.utf8 {
            switch byte {
            case 0x41...0x5A, 0x61...0x7A, 0x30...0x39, 0x2A, 0x2D, 0x2E, 0x5F:
                result.append(byte)
            case 0x20:
                result.append(0x2B)
            default:
                result.append(0x25)
                result.append(hexadecimal[Int(byte >> 4)])
                result.append(hexadecimal[Int(byte & 0x0F)])
            }
        }
        return String(decoding: result, as: UTF8.self)
    }
}
