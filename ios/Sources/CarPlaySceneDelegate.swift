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
    func remember(_ item: CarPlayMedia) {
        items.removeAll { $0.url == item.url }
        items.insert(item, at: 0)
        if items.count > 100 { items.removeLast() }
    }
}


@MainActor
final class CarPlaySceneDelegate: UIResponder, CPTemplateApplicationSceneDelegate {
    private var player: AVPlayer?
    private var interfaceController: CPInterfaceController?
    private var sessionConfiguration: CPSessionConfiguration?

    func templateApplicationScene(_ templateApplicationScene: CPTemplateApplicationScene,
                                  didConnect interfaceController: CPInterfaceController) {
        self.interfaceController = interfaceController
        let configuration = CPSessionConfiguration(delegate: nil)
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
        player?.pause()
        player = AVPlayer(url: url)
        player?.allowsExternalPlayback = true
        player?.play()
        MPNowPlayingInfoCenter.default().nowPlayingInfo = [MPMediaItemPropertyTitle: media.title]
    }

    func templateApplicationScene(_ templateApplicationScene: CPTemplateApplicationScene,
                                  didDisconnect interfaceController: CPInterfaceController) {
        player?.pause()
        player = nil
        self.interfaceController = nil
        sessionConfiguration = nil
    }
}
