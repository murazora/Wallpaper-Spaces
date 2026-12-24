import WebKit

/// Local web projects must be approved before assignment. Limit file access
/// to the project and keep web data out of the user's default browser store.
final class WebWallpaperViewModel: NSObject, WKNavigationDelegate {
    var onFailure: (() -> Void)?
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        if (error as NSError).code != NSURLErrorCancelled { onFailure?() }
    }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        if (error as NSError).code != NSURLErrorCancelled { onFailure?() }
    }
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { onFailure?() }
}
