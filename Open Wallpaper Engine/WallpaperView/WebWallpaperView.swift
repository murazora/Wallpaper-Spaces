import WebKit

final class WebWallpaperView: WKWebView {
    private let model = WebWallpaperViewModel()
    init(frame: NSRect, url: URL, directory: URL, onFailure: @escaping () -> Void) {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.mediaTypesRequiringUserActionForPlayback = .audio
        super.init(frame: frame, configuration: configuration)
        model.onFailure = onFailure
        navigationDelegate = model
        autoresizingMask = [.width, .height]
        loadFileURL(url, allowingReadAccessTo: directory)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }
}
