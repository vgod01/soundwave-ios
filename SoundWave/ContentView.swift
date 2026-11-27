import SwiftUI
import WebKit

struct ContentView: View {
    private let liveAppUrl = URL(string: "https://cdn.statically.io/gist/vgod01/159099dc90b425bb77a59c15a0661438/raw/c117e31f63467d9202e4498827eb2bf0be5b9396/soundwave_ios.html")!

    var body: some View {
        ZStack {
            Color(red: 9/255, green: 11/255, blue: 16/255)
                .ignoresSafeArea()
            SoundWaveWebView(url: liveAppUrl)
                .ignoresSafeArea(edges: .bottom)
        }
    }
}

struct SoundWaveWebView: UIViewRepresentable {
    let url: URL

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.allowsAirPlayForMediaPlayback = true
        config.allowsPictureInPictureMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.isOpaque = false
        webView.backgroundColor = UIColor(red: 9/255, green: 11/255, blue: 16/255, alpha: 1.0)
        webView.scrollView.backgroundColor = UIColor(red: 9/255, green: 11/255, blue: 16/255, alpha: 1.0)
        webView.scrollView.bounces = true

        let refreshControl = UIRefreshControl()
        refreshControl.tintColor = UIColor(red: 139/255, green: 124/255, blue: 255/255, alpha: 1.0)
        refreshControl.addTarget(context.coordinator, action: #selector(Coordinator.handleRefresh(_:)), for: .valueChanged)
        webView.scrollView.refreshControl = refreshControl
        context.coordinator.webView = webView

        var request = URLRequest(url: url)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        webView.load(request)
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    class Coordinator: NSObject, WKNavigationDelegate {
        weak var webView: WKWebView?

        @objc func handleRefresh(_ sender: UIRefreshControl) {
            webView?.reload()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                sender.endRefreshing()
            }
        }

        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            if let targetUrl = navigationAction.request.url,
               navigationAction.navigationType == .linkActivated,
               let host = targetUrl.host,
               !host.contains("statically.io") && !host.contains("a-ads.com") {
                UIApplication.shared.open(targetUrl)
                decisionHandler(.cancel)
                return
            }
            decisionHandler(.allow)
        }
    }
}
