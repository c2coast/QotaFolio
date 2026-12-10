// The scheme `deck:`: the one way the page's files reach the web view. It serves the files inside one folder,
// each with the policy header, and keeps the requests it refused.
import Foundation
import WebKit

@MainActor
final class Folder: NSObject {
    static let scheme = "deck"
    static let origin = "deck://app/"

    /// The page's policy. It is a header, so the page cannot loosen it: a `<meta>` policy can only add limits.
    /// `default-src 'none'` covers `connect-src`, so no `fetch`, `XMLHttpRequest`, `WebSocket` or beacon leaves
    /// the page, and an image, a font or a frame from another origin is blocked the same way.
    static let policy = "default-src 'none'; script-src 'self'; style-src 'self'; img-src 'self' data:; font-src 'self'; base-uri 'none'; form-action 'none'"

    private static let types = [
        "html": "text/html; charset=utf-8",
        "js": "text/javascript; charset=utf-8",
        "mjs": "text/javascript; charset=utf-8",
        "css": "text/css; charset=utf-8",
        "json": "application/json",
        "svg": "image/svg+xml",
        "png": "image/png",
        "woff2": "font/woff2",
    ]

    /// The folder, with its links resolved, so a file is inside it only by its real path.
    private let root: URL
    private(set) var refused: [Refusal] = []

    init(_ folder: URL) {
        root = folder.standardizedFileURL.resolvingSymlinksInPath()
    }

    private enum Answer {
        case file(URL, Data)
        case refused(Refusal.Kind)
    }

    /// What an address gets. The path is decoded first, so `..%2F` is a step out like `../`, and links are
    /// resolved, so a link inside the folder that points out of it is outside.
    private func answer(_ url: URL) -> Answer {
        guard url.scheme == Self.scheme, url.host() == "app" else { return .refused(.outside) }
        let file = root.appending(path: url.path(percentEncoded: false)).standardizedFileURL.resolvingSymlinksInPath()
        guard file.path.hasPrefix(root.path + "/") else { return .refused(.outside) }
        guard let data = try? Data(contentsOf: file) else { return .refused(.missing) }
        return .file(file, data)
    }
}

extension Folder: WKURLSchemeHandler {
    func webView(_ webView: WKWebView, start task: any WKURLSchemeTask) {
        guard let url = task.request.url else { return task.didFailWithError(URLError(.badURL)) }
        switch answer(url) {
        case .file(let file, let data):
            let headers = [
                "Content-Type": Self.types[file.pathExtension] ?? "application/octet-stream",
                "Content-Security-Policy": Self.policy,
            ]
            task.didReceive(HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: headers)!)
            task.didReceive(data)
            task.didFinish()
        case .refused(let kind):
            refused.append(Refusal(kind, url.absoluteString))
            task.didFailWithError(URLError(kind == .missing ? .fileDoesNotExist : .noPermissionsToReadFile))
        }
    }

    /// Every file is served whole in `start`, so there is nothing to stop.
    func webView(_ webView: WKWebView, stop task: any WKURLSchemeTask) {}
}
