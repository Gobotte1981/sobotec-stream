import SwiftUI
import WebKit

@main struct NovaApp: App {
    var body: some Scene {
        WindowGroup { NovaWebView().ignoresSafeArea(edges: .bottom) }
    }
}

struct NovaWebView: UIViewRepresentable {
    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.websiteDataStore = .default()
        let web = WKWebView(frame: .zero, configuration: config)
        if let url = Bundle.main.url(forResource: "index", withExtension: "html", subdirectory: "Web") {
            web.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
        }
        return web
    }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}
