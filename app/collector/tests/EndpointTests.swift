import Foundation
import Kit
import QotaFolioCore
import Testing

/// The endpoint guard admits each provider's usage request and each address its `provider.json` names, and
/// nothing else. For Claude and ChatGPT that is exactly what 1.4.0 admitted: the eight cases of its
/// `ProviderTransportEndpoint`, at `b55a8a2`, each written here by hand with the method, host and path it held.
@Suite("The endpoint guard's roster")
struct EndpointTests {
    static let held: Set<String> = [
        "anthropic.usage GET https://api.anthropic.com/api/oauth/usage",
        "anthropic.token POST https://platform.claude.com/v1/oauth/token",
        "anthropic.revoke POST https://platform.claude.com/v1/oauth/token/revoke",
        "anthropic.profile GET https://api.anthropic.com/api/oauth/profile",
        "openai.usage GET https://chatgpt.com/backend-api/wham/usage",
        "openai.deviceStart POST https://auth.openai.com/api/accounts/deviceauth/usercode",
        "openai.devicePoll POST https://auth.openai.com/api/accounts/deviceauth/token",
        "openai.token POST https://auth.openai.com/oauth/token",
    ]

    @Test func `the guard admits for Claude and ChatGPT what 1.4.0 admitted, and each address once`() {
        let theirs = ProviderTransportEndpoint.all.filter { [Provider.anthropic, .openai].contains($0.provider) }
        #expect(Set(theirs.map { "\($0) \($0.method) https://\($0.host)\($0.path)" }) == Self.held)
        #expect(theirs.count == Self.held.count)
    }

    @Test(arguments: held.sorted())
    func `each address is admitted as it is written, and refused with a query or on another port`(_ line: String) throws {
        let parts = line.split(separator: " ").map(String.init)
        let endpoint = try #require(ProviderTransportEndpoint.named(parts[0]))
        #expect(ProviderEndpointPolicy.permittedEndpoint(for: Self.request(parts[1], parts[2])) == endpoint)
        #expect(ProviderEndpointPolicy.permittedEndpoint(for: Self.request(parts[1], parts[2] + "?x=1")) == nil)
        let port = parts[2].replacingOccurrences(of: endpoint.host, with: endpoint.host + ":8443")
        #expect(ProviderEndpointPolicy.permittedEndpoint(for: Self.request(parts[1], port)) == nil)
        #expect(ProviderEndpointPolicy.permittedEndpoint(for: Self.request(parts[1] == "GET" ? "POST" : "GET", parts[2])) == nil)
    }

    static func request(_ method: String, _ address: String) -> URLRequest {
        var request = URLRequest(url: URL(string: address)!)
        request.httpMethod = method
        return request
    }
}
