import Foundation
import AVFoundation
import MediaPlayer
import UIKit

final class NativeAudioEngine: NSObject {
    static let shared = NativeAudioEngine()

    private var player: AVPlayer?
    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?
    private var currentTitle: String = ""
    private var currentArtist: String = ""
    private var currentCover: String = ""

    var onStateUpdate: ((_ isPlaying: Bool, _ currentTime: Double, _ duration: Double) -> Void)?
    var onTrackEnded: (() -> Void)?
    var onRemoteNext: (() -> Void)?
    var onRemotePrev: (() -> Void)?

    private override init() {
        super.init()
        setupRemoteCommands()
    }

    private func setupRemoteCommands() {
        let cc = MPRemoteCommandCenter.shared()
        cc.playCommand.addTarget { [weak self] _ in
            self?.resume()
            return .success
        }
        cc.pauseCommand.addTarget { [weak self] _ in
            self?.pause()
            return .success
        }
        cc.nextTrackCommand.addTarget { [weak self] _ in
            self?.onRemoteNext?()
            return .success
        }
        cc.previousTrackCommand.addTarget { [weak self] _ in
            self?.onRemotePrev?()
            return .success
        }
    }

    func playYouTubeVideo(videoId: String, title: String, artist: String, cover: String) {
        self.currentTitle = title
        self.currentArtist = artist
        self.currentCover = cover

        resolveDirectAudioUrl(videoId: videoId) { [weak self] streamUrl in
            guard let self = self, let url = streamUrl else { return }
            DispatchQueue.main.async {
                self.startAVPlayer(url: url)
            }
        }
    }

    private func resolveDirectAudioUrl(videoId: String, completion: @escaping (URL?) -> Void) {
        guard let endpoint = URL(string: "https://youtubei.googleapis.com/youtubei/v1/player?prettyPrint=false") else {
            completion(nil)
            return
        }

        var req = URLRequest(url: endpoint)
        req.httpMethod = "POST"
        req.timeoutInterval = 10
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("com.google.ios.youtube/20.10.4 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X;)", forHTTPHeaderField: "User-Agent")

        let body: [String: Any] = [
            "videoId": videoId,
            "context": [
                "client": [
                    "clientName": "IOS",
                    "clientVersion": "20.10.4",
                    "deviceMake": "Apple",
                    "deviceModel": "iPhone16,2",
                    "osName": "iPhone",
                    "osVersion": "18.3.2.22D82",
                    "hl": "it",
                    "gl": "IT"
                ]
            ]
        ]
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)

        URLSession.shared.dataTask(with: req) { data, _, _ in
            guard let data = data,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let streamingData = json["streamingData"] as? [String: Any] else {
                completion(nil)
                return
            }

            // 1. Prefer highest-bitrate direct audio/mp4 (m4a) adaptive format (zero ads, instant start!)
            if let formats = streamingData["adaptiveFormats"] as? [[String: Any]] {
                let audioFormats = formats.filter { f in
                    let mime = (f["mimeType"] as? String) ?? ""
                    return mime.hasPrefix("audio/mp4") && (f["url"] as? String) != nil
                }.sorted {
                    (($0["bitrate"] as? Int) ?? 0) > (($1["bitrate"] as? Int) ?? 0)
                }
                if let bestUrlStr = audioFormats.first?["url"] as? String, let url = URL(string: bestUrlStr) {
                    completion(url)
                    return
                }
            }

            // 2. Fallback to HLS manifest URL if present
            if let hlsStr = streamingData["hlsManifestUrl"] as? String, let url = URL(string: hlsStr) {
                completion(url)
                return
            }

            completion(nil)
        }.resume()
    }

    private func startAVPlayer(url: URL) {
        if let obs = timeObserver {
            player?.removeTimeObserver(obs)
            timeObserver = nil
        }
        if let endObs = endObserver {
            NotificationCenter.default.removeObserver(endObs)
            endObserver = nil
        }

        let item = AVPlayerItem(url: url)
        if player == nil {
            player = AVPlayer(playerItem: item)
        } else {
            player?.replaceCurrentItem(with: item)
        }
        player?.automaticallyWaitsToMinimizeStalling = false
        player?.play()

        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            self?.onTrackEnded?()
        }

        let interval = CMTime(seconds: 0.5, preferredTimescale: CMTimeScale(NSEC_PER_SEC))
        timeObserver = player?.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            guard let self = self, let p = self.player else { return }
            let cur = time.seconds.isFinite ? time.seconds : 0
            let dur = p.currentItem?.duration.seconds ?? 0
            let safeDur = dur.isFinite && dur > 0 ? dur : 0
            let playing = p.rate > 0 && p.error == nil
            self.onStateUpdate?(playing, cur, safeDur)
            self.updateNowPlaying(isPlaying: playing, currentTime: cur, duration: safeDur)
        }

        updateNowPlaying(isPlaying: true, currentTime: 0, duration: 0)
    }

    func pause() {
        player?.pause()
        emitImmediateState(playing: false)
    }

    func resume() {
        player?.play()
        emitImmediateState(playing: true)
    }

    func seek(seconds: Double) {
        let target = CMTime(seconds: max(0, seconds), preferredTimescale: 600)
        player?.seek(to: target)
    }

    private func emitImmediateState(playing: Bool) {
        let cur = player?.currentTime().seconds ?? 0
        let dur = player?.currentItem?.duration.seconds ?? 0
        let safeCur = cur.isFinite ? cur : 0
        let safeDur = dur.isFinite && dur > 0 ? dur : 0
        onStateUpdate?(playing, safeCur, safeDur)
        updateNowPlaying(isPlaying: playing, currentTime: safeCur, duration: safeDur)
    }

    private func updateNowPlaying(isPlaying: Bool, currentTime: Double, duration: Double) {
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: currentTitle,
            MPMediaItemPropertyArtist: currentArtist,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: currentTime,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0
        ]
        if duration > 0 {
            info[MPMediaItemPropertyPlaybackDuration] = duration
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }
}
