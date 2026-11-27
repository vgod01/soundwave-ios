import SwiftUI
import WebKit

struct ContentView: View {
    private let liveAppUrl = URL(string: "https://vgod01.github.io/soundwave-ios/")!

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
        config.userContentController.add(context.coordinator, name: "soundwaveNative")

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.isOpaque = false
        webView.backgroundColor = UIColor(red: 9/255, green: 11/255, blue: 16/255, alpha: 1.0)
        webView.scrollView.backgroundColor = UIColor(red: 9/255, green: 11/255, blue: 16/255, alpha: 1.0)
        webView.scrollView.bounces = true

        context.coordinator.webView = webView
        context.coordinator.bindNativeEngine()

        var request = URLRequest(url: url)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        webView.load(request)
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        weak var webView: WKWebView?

        func bindNativeEngine() {
            let engine = NativeAudioEngine.shared
            engine.onStateUpdate = { [weak self] playing, cur, dur in
                let js = "window.onNativePlayerUpdate && window.onNativePlayerUpdate(\(playing ? "true" : "false"), \(cur), \(dur));"
                self?.webView?.evaluateJavaScript(js, completionHandler: nil)
            }
            engine.onTrackEnded = { [weak self] in
                self?.webView?.evaluateJavaScript("window.onNativeTrackEnded && window.onNativeTrackEnded();", completionHandler: nil)
            }
            engine.onRemoteNext = { [weak self] in
                self?.webView?.evaluateJavaScript("window.playNext && window.playNext();", completionHandler: nil)
            }
            engine.onRemotePrev = { [weak self] in
                self?.webView?.evaluateJavaScript("window.playPrev && window.playPrev();", completionHandler: nil)
            }
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.name == "soundwaveNative",
                  let dict = message.body as? [String: Any],
                  let action = dict["action"] as? String else { return }

            let engine = NativeAudioEngine.shared
            switch action {
            case "play":
                let vid = (dict["videoId"] as? String) ?? ""
                let title = (dict["title"] as? String) ?? ""
                let artist = (dict["artist"] as? String) ?? ""
                let cover = (dict["cover"] as? String) ?? ""
                engine.playYouTubeVideo(videoId: vid, title: title, artist: artist, cover: cover)
            case "pause":
                engine.pause()
            case "resume":
                engine.resume()
            case "seek":
                if let sec = dict["seconds"] as? Double {
                    engine.seek(seconds: sec)
                }
            default:
                break
            }
        }

        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            if let targetUrl = navigationAction.request.url,
               navigationAction.navigationType == .linkActivated,
               let host = targetUrl.host,
               !host.contains("github.io") && !host.contains("a-ads.com") {
                UIApplication.shared.open(targetUrl)
                decisionHandler(.cancel)
                return
            }
            decisionHandler(.allow)
        }
    }
}
