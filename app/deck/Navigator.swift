// The web view's navigation and its new windows: a navigation stays on `deck:`, no window opens, and the one load
// the host waits on ends when WebKit says so.
import Foundation
import WebKit

@MainActor
final class Navigator: NSObject {
    private(set) var refused: [Refusal] = []
    /// Called when the web content process ends.
    var ended: (@MainActor () -> Void)?
    private var waiting: CheckedContinuation<Void, any Error>?

    /// Waits for the navigation that `start` begins. A wait still open when another begins, or when its task is
    /// cancelled, ends with an error, so no wait is ever left behind.
    func navigate(_ start: () -> Void) async throws {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                end(.failure(DeckHostError.loadFailed("another load began")))
                waiting = continuation
                start()
            }
        } onCancel: {
            Task { @MainActor in self.end(.failure(CancellationError())) }
        }
    }

    private func end(_ result: Result<Void, any Error>) {
        waiting?.resume(with: result)
        waiting = nil
    }
}

extension Navigator: WKNavigationDelegate {
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard let url = action.request.url, url.scheme == Folder.scheme else {
            refused.append(Refusal(.navigation, action.request.url?.absoluteString ?? ""))
            return .cancel
        }
        return .allow
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        end(.success(()))
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: any Error) {
        end(.failure(DeckHostError.loadFailed(error.localizedDescription)))
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error) {
        end(.failure(DeckHostError.loadFailed(error.localizedDescription)))
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        end(.failure(DeckHostError.pageEnded))
        ended?()
    }
}

extension Navigator: WKUIDelegate {
    /// The page opens no window: `window.open` and a link with a target get nothing.
    func webView(
        _ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
        for action: WKNavigationAction, windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        refused.append(Refusal(.window, action.request.url?.absoluteString ?? ""))
        return nil
    }
}
