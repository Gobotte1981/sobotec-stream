import UIKit
import CarPlay
import AVFoundation
import MediaPlayer

struct CarPlayMedia: Codable {
    let title: String
    let url: String
    let category: String
}

@MainActor
final class CarPlayLibrary {
    static let shared = CarPlayLibrary()
    private(set) var items: [CarPlayMedia] = []
    func merge(_ incoming: [CarPlayMedia]) {
        var seen = Set<String>()
        items = (items + incoming).filter { seen.insert($0.category + "|" + $0.url).inserted }
        if items.count > 4000 { items = Array(items.prefix(4000)) }
    }
    func remember(_ item: CarPlayMedia) {
        items.removeAll { $0.url == item.url }
        items.insert(item, at: 0)
        if items.count > 4000 { items.removeLast() }
    }
}


@MainActor
final class CarPlaySceneDelegate: UIResponder, CPTemplateApplicationSceneDelegate, CPSessionConfigurationDelegate {
    private var player: AVPlayer?
    private var timeObserver: Any?
    private var commandTargets: [(MPRemoteCommand, Any)] = []
    private var mediaTitle = ""
    private var interfaceController: CPInterfaceController?
    private var sessionConfiguration: CPSessionConfiguration?

    func templateApplicationScene(_ templateApplicationScene: CPTemplateApplicationScene,
                                  didConnect interfaceController: CPInterfaceController) {
        self.interfaceController = interfaceController
        let configuration = CPSessionConfiguration(delegate: self)
        sessionConfiguration = configuration
        let status: String
        #if compiler(>=6.4)
        if #available(iOS 27.3, *) {
            status = configuration.supportsVideoPlayback ? "Fahrzeug unterstützt Video" : "Nur Audio verfügbar"
        } else {
            status = "Video benötigt ein neueres iOS"
        }
        #else
        status = "Video-SDK noch nicht verfügbar"
        #endif
        let categories = ["Live-TV", "Filme", "Serien", "Favoriten"]
        let items = categories.map { category -> CPListItem in
            let item = CPListItem(text: category, detailText: "Medienbibliothek")
            item.handler = { [weak self] _, completion in
                let rows = CarPlayLibrary.shared.items.filter { $0.category == category }
                let mediaItems = rows.prefix(50).map { media -> CPListItem in
                    let row = CPListItem(text: media.title, detailText: "Wiedergabe")
                    #if compiler(>=6.4)
                    if #available(iOS 27.3, *) {
                        row.playbackConfiguration = CPPlaybackConfiguration(
                            preferredPresentation: self?.sessionConfiguration?.supportsVideoPlayback == true ? .video : .audio,
                            playbackAction: .play,
                            elapsedTime: .zero,
                            duration: .indefinite)
                    }
                    #endif
                    row.handler = { [weak self] _, done in
                        self?.playMedia(media)
                        done()
                    }
                    return row
                }
                let placeholder = CPListItem(text: "Noch keine Medien verfügbar", detailText: "Medien zuerst am iPhone öffnen")
                let template = CPListTemplate(title: category, sections: [CPListSection(items: mediaItems.isEmpty ? [placeholder] : mediaItems)])
                self?.interfaceController?.pushTemplate(template, animated: true, completion: nil)
                completion()
            }
            return item
        }
        let root = CPListTemplate(title: "Zenser Live Sport", sections: [
            CPListSection(items: items),
            CPListSection(items: [CPListItem(text: "CarPlay verbunden", detailText: status)])
        ])
        interfaceController.setRootTemplate(root, animated: false, completion: nil)
    }

    private func playMedia(_ media: CarPlayMedia) {
        guard let url = URL(string: media.url), url.scheme == "https" else { return }
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
            try AVAudioSession.sharedInstance().setActive(true)
        } catch { return }
        clearPlayback()
        mediaTitle = media.title
        player = AVPlayer(url: url)
        player?.allowsExternalPlayback = true
        player?.play()
        updateNowPlaying()
        let center = MPRemoteCommandCenter.shared()
        commandTargets = [
            (center.playCommand, center.playCommand.addTarget { [weak self] _ in
                Task { @MainActor in self?.player?.play(); self?.updateNowPlaying() }
                return .success
            }),
            (center.pauseCommand, center.pauseCommand.addTarget { [weak self] _ in
                Task { @MainActor in self?.player?.pause(); self?.updateNowPlaying() }
                return .success
            }),
            (center.changePlaybackPositionCommand, center.changePlaybackPositionCommand.addTarget { [weak self] event in
                guard let event = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
                let position = event.positionTime
                Task { @MainActor in self?.player?.seek(to: CMTime(seconds: position, preferredTimescale: 600)) }
                return .success
            })
        ]
        timeObserver = player?.addPeriodicTimeObserver(forInterval: CMTime(seconds: 1, preferredTimescale: 600), queue: .main) { [weak self] _ in
            Task { @MainActor in self?.updateNowPlaying() }
        }
        #if compiler(>=6.4)
        if #available(iOS 27.3, *) { return }
        #endif
        interfaceController?.pushTemplate(CPNowPlayingTemplate.shared, animated: true, completion: nil)
    }

    private func updateNowPlaying() {
        guard let player = player else { return }
        var info: [String: Any] = [MPMediaItemPropertyTitle: mediaTitle, MPNowPlayingInfoPropertyPlaybackRate: player.rate]
        let elapsed = player.currentTime().seconds
        let duration = player.currentItem?.duration.seconds ?? .nan
        if elapsed.isFinite { info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = elapsed }
        if duration.isFinite && duration > 0 { info[MPMediaItemPropertyPlaybackDuration] = duration }
        MPRemoteCommandCenter.shared().changePlaybackPositionCommand.isEnabled = duration.isFinite && duration > 0
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    private func clearPlayback() {
        if let observer = timeObserver { player?.removeTimeObserver(observer) }
        timeObserver = nil
        for (command, target) in commandTargets { command.removeTarget(target) }
        commandTargets.removeAll()
        player?.pause()
        player = nil
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    func templateApplicationScene(_ templateApplicationScene: CPTemplateApplicationScene,
                                  didDisconnect interfaceController: CPInterfaceController) {
        clearPlayback()
        self.interfaceController = nil
        sessionConfiguration = nil
    }
}
