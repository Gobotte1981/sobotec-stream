import SwiftUI
import WebKit
import UIKit
import Metal
import Libmpv
import MobileVLCKit

@main struct NovaApp: App {
    var body: some Scene {
        WindowGroup { NovaWebView().ignoresSafeArea(edges: .bottom) }
    }
}

struct NovaWebView: UIViewRepresentable {
    func makeCoordinator() -> Bridge { Bridge() }
    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.websiteDataStore = .default()
        config.userContentController.add(context.coordinator, name: "novaMPV")
        config.userContentController.add(context.coordinator, name: "novaCarPlayMedia")
        config.userContentController.add(context.coordinator, name: "novaCarPlayCatalog")
        let server = URL(string: "https://sobotec-stream.sobotec-allround.workers.dev/")!
        if let file = Bundle.main.url(forResource: "index", withExtension: "html", subdirectory: "Web"),
           let html = try? String(contentsOf: file, encoding: .utf8),
           let start = html.range(of: "let watchTV=mergePrivateTV(privateTVSeed,"),
           let end = html.range(of: ",oldPrivateRows,savedPrivateRows)", range: start.upperBound..<html.endIndex) {
            let catalog = String(html[start.upperBound..<end.lowerBound])
            let script = """
            if (location.origin === 'https://sobotec-stream.sobotec-allround.workers.dev') {
              try {
                const bundled = \(catalog);
                const saved = JSON.parse(localStorage.getItem('novaPrivateTvCatalog.v2') || '[]');
                const merged = new Map(bundled.map(x => [String(x.id), x]));
                if (Array.isArray(saved)) for (const x of saved) if (x && x.id) merged.set(String(x.id), x);
                localStorage.setItem('novaPrivateTvCatalog.v2', JSON.stringify([...merged.values()]));
              } catch(e) { console.error('Catalog initialization', e); }
            }
            """
            config.userContentController.addUserScript(WKUserScript(source: script, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        }
        let web = WKWebView(frame: .zero, configuration: config)
        context.coordinator.web = web
        web.load(URLRequest(url: server))
        return web
    }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
    static func dismantleUIView(_ uiView: WKWebView, coordinator: Bridge) {
        uiView.configuration.userContentController.removeScriptMessageHandler(forName: "novaMPV")
        uiView.configuration.userContentController.removeScriptMessageHandler(forName: "novaCarPlayMedia")
        uiView.configuration.userContentController.removeScriptMessageHandler(forName: "novaCarPlayCatalog")
    }
    final class Bridge: NSObject, WKScriptMessageHandler {
        weak var web: WKWebView?
        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            if message.name == "novaCarPlayCatalog" {
                guard message.frameInfo.isMainFrame,
                      message.frameInfo.securityOrigin.protocol == "https",
                      message.frameInfo.securityOrigin.host == "sobotec-stream.sobotec-allround.workers.dev",
                      let rows = message.body as? [[String: String]] else { return }
                let media = rows.prefix(2000).compactMap { row -> CarPlayMedia? in
                    guard let title = row["title"], let raw = row["url"],
                          let url = URL(string: raw), url.scheme == "https", url.host != nil,
                          url.user == nil, url.password == nil,
                          let category = row["category"],
                          ["Live-TV", "Filme", "Serien", "Favoriten"].contains(category) else { return nil }
                    return CarPlayMedia(title: String(title.prefix(200)), url: raw, category: category)
                }
                Task { @MainActor in CarPlayLibrary.shared.merge(media) }
                return
            }
            if message.name == "novaCarPlayMedia" {
                guard message.frameInfo.isMainFrame,
                      message.frameInfo.securityOrigin.protocol == "https",
                      message.frameInfo.securityOrigin.host == "sobotec-stream.sobotec-allround.workers.dev",
                      let body = message.body as? [String: String],
                      let title = body["title"], let raw = body["url"],
                      let url = URL(string: raw), url.scheme == "https",
                      url.user == nil, url.password == nil,
                      let category = body["category"],
                      ["Live-TV", "Filme", "Serien", "Favoriten"].contains(category) else { return }
                Task { @MainActor in
                    CarPlayLibrary.shared.remember(CarPlayMedia(title: String(title.prefix(200)), url: raw, category: category))
                }
                return
            }
            guard message.frameInfo.isMainFrame, message.frameInfo.securityOrigin.protocol == "https",
                  message.frameInfo.securityOrigin.host == "sobotec-stream.sobotec-allround.workers.dev",
                  let body = message.body as? [String: String], let raw = body["url"],
                  let url = URL(string: raw), ["http", "https"].contains(url.scheme?.lowercased() ?? ""),
                  let root = web?.window?.rootViewController else { return }
            var host = root
            while let next = host.presentedViewController { host = next }
            guard !(host is NovaMPVController), !(host is NovaVLCController), !(host is OriginalGLPlayer) else { return }
            if let engine = body["engine"], engine == "originalgl" || engine == "vlc" {
                let player: UIViewController = engine == "originalgl" ? OriginalGLPlayer(url: url, name: body["title"] ?? "Zenser Live Sport") : NovaVLCController(url: url, name: body["title"] ?? "Zenser Live Sport")
                player.modalPresentationStyle = .fullScreen
                host.present(player, animated: true)
                return
            }
            let chooser = UIAlertController(title: "Player auswählen", message: body["title"], preferredStyle: .alert)
            chooser.addAction(UIAlertAction(title: "Original MPV (OpenGL ES)", style: .default) { _ in
                let player = OriginalGLPlayer(url: url, name: body["title"] ?? "Zenser Live Sport")
                player.modalPresentationStyle = .fullScreen
                host.present(player, animated: true)
            })
            chooser.addAction(UIAlertAction(title: "VLC", style: .default) { _ in
                let player = NovaVLCController(url: url, name: body["title"] ?? "Zenser Live Sport")
                player.modalPresentationStyle = .fullScreen
                host.present(player, animated: true)
            })
            chooser.addAction(UIAlertAction(title: "MPV", style: .default) { _ in
            let player = NovaMPVController(url: url, name: body["title"] ?? "NOVA STREAM")
            player.modalPresentationStyle = .fullScreen
            host.present(player, animated: true)
            })
            chooser.addAction(UIAlertAction(title: "Abbrechen", style: .cancel))
            host.present(chooser, animated: true)
        }
    }
}

final class NovaMPVController: UIViewController {
    private let url: URL
    private let name: String
    private let surface = CAMetalLayer()
    private var mpv: OpaquePointer?
    private var timer: Timer?
    private let status = UILabel()
    init(url: URL, name: String) { self.url = url; self.name = name; super.init(nibName: nil, bundle: nil) }
    required init?(coder: NSCoder) { return nil }
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        surface.device = MTLCreateSystemDefaultDevice()
        surface.framebufferOnly = true
        surface.contentsScale = UIScreen.main.scale
        view.layer.addSublayer(surface)
        status.text = name + " · Laden …"
        status.textColor = .white
        status.numberOfLines = 2
        let close = UIButton(type: .system)
        close.setTitle("Schließen", for: .normal)
        close.addTarget(self, action: #selector(closePlayer), for: .touchUpInside)
        let pause = UIButton(type: .system)
        pause.setTitle("Play / Pause", for: .normal)
        pause.addTarget(self, action: #selector(togglePause), for: .touchUpInside)
        let bar = UIStackView(arrangedSubviews: [close, status, pause])
        bar.spacing = 16
        bar.alignment = .center
        bar.backgroundColor = UIColor.black.withAlphaComponent(0.75)
        bar.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(bar)
        NSLayoutConstraint.activate([bar.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor), bar.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 12), bar.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -12), bar.heightAnchor.constraint(greaterThanOrEqualToConstant: 48)])
        var wid = Int64(Int(bitPattern: Unmanaged.passUnretained(surface).toOpaque()))
        var failures: [String] = []
        for renderer in ["gpu-next", "gpu"] {
            guard let handle = mpv_create() else { failures.append("mpv_create"); continue }
            let windowResult = mpv_set_option(handle, "wid", MPV_FORMAT_INT64, &wid)
            if windowResult < 0 {
                failures.append("wid: " + String(cString: mpv_error_string(windowResult)))
                mpv_terminate_destroy(handle)
                continue
            }
            let options = [("vo",renderer),("gpu-api","vulkan"),("gpu-context","moltenvk"),("hwdec","videotoolbox"),("config","no"),("ytdl","no"),("tls-verify","yes")]
            for (key,value) in options {
                let result = mpv_set_option_string(handle,key,value)
                if result < 0 { failures.append(key + ": " + String(cString: mpv_error_string(result))) }
            }
            let result = mpv_initialize(handle)
            if result >= 0 { mpv = handle; break }
            failures.append(renderer + ": " + String(cString: mpv_error_string(result)))
            mpv_terminate_destroy(handle)
        }
        guard mpv != nil else {
            status.text = "LibMPV: " + failures.joined(separator: " · ")
            status.numberOfLines = 0
            return
        }
        command(["loadfile", url.absoluteString, "replace"])
        timer = Timer.scheduledTimer(withTimeInterval: 0.15, repeats: true) { [weak self] _ in self?.events() }
    }
    override func viewDidLayoutSubviews() { super.viewDidLayoutSubviews(); surface.frame = view.bounds }
    private func command(_ args: [String]) {
        guard let mpv else { return }
        let allocated = args.map { strdup($0) }
        defer { allocated.forEach { free($0) } }
        var pointers = allocated.map { $0.map { UnsafePointer<CChar>($0) } }
        pointers.append(nil)
        if mpv_command(mpv, &pointers) < 0 { status.text = "LibMPV Wiedergabefehler" }
    }
    private func events() {
        guard let mpv else { return }
        while let event = mpv_wait_event(mpv, 0) {
            switch event.pointee.event_id {
            case MPV_EVENT_NONE: return
            case MPV_EVENT_FILE_LOADED: status.text = name
            case MPV_EVENT_END_FILE: status.text = "Wiedergabe beendet / Streamfehler"
            case MPV_EVENT_SHUTDOWN: shutdown(); return
            default: break
            }
        }
    }
    @objc private func togglePause() { command(["cycle", "pause"]) }
    @objc private func closePlayer() { shutdown(); dismiss(animated: true) }
    private func shutdown() {
        timer?.invalidate(); timer = nil
        if let handle = mpv { mpv = nil; mpv_terminate_destroy(handle) }
    }
    override func viewDidDisappear(_ animated: Bool) { super.viewDidDisappear(animated); shutdown() }
}

final class NovaVLCController: UIViewController {
    private let url: URL
    private let name: String
    private var player: VLCMediaPlayer?
    private var closing = false
    private let video = UIView()
    init(url: URL, name: String) { self.url = url; self.name = name; super.init(nibName: nil, bundle: nil) }
    required init?(coder: NSCoder) { return nil }
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        video.frame = view.bounds
        video.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(video)
        let controls = UIStackView()
        controls.axis = .vertical
        controls.spacing = 12
        controls.layoutMargins = UIEdgeInsets(top: 12, left: 16, bottom: 12, right: 16)
        controls.isLayoutMarginsRelativeArrangement = true
        controls.backgroundColor = UIColor(white: 0.08, alpha: 0.94)
        controls.layer.cornerRadius = 20
        controls.layer.zPosition = 10000
        controls.translatesAutoresizingMaskIntoConstraints = false
        let heading = UILabel()
        heading.text = "VLC · " + name
        heading.textColor = .white
        heading.numberOfLines = 2
        controls.addArrangedSubview(heading)
        let buttons = UIStackView()
        buttons.distribution = .fillEqually
        buttons.spacing = 8
        for (symbol, label, action) in [("xmark", "Schließen", #selector(closePlayer)), ("playpause.fill", "Play / Pause", #selector(togglePause)), ("arrow.clockwise", "Neu laden", #selector(reloadStream)), ("speaker.wave.2", "Ton", #selector(toggleMute))] {
            let button = UIButton(type: .system)
            var config = UIButton.Configuration.filled()
            config.image = UIImage(systemName: symbol)
            config.title = label
            config.imagePlacement = .top
            config.imagePadding = 6
            config.baseBackgroundColor = UIColor(red: 0.08, green: 0.24, blue: 0.43, alpha: 1)
            config.baseForegroundColor = .white
            button.configuration = config
            button.addTarget(self, action: action, for: .touchUpInside)
            buttons.addArrangedSubview(button)
        }
        controls.addArrangedSubview(buttons)
        view.addSubview(controls)
        NSLayoutConstraint.activate([controls.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -12), controls.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 12), controls.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -12), buttons.heightAnchor.constraint(greaterThanOrEqualToConstant: 64)])
        view.bringSubviewToFront(controls)
    }
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard !closing, player == nil, video.window != nil else { return }
        view.layoutIfNeeded()
        let instance = VLCMediaPlayer()
        player = instance
        instance.drawable = video
        let media = VLCMedia(url: url)
        media.addOptions(["network-caching": 1500, "avcodec-hw": "none"])
        instance.media = media
        instance.play()
    }
    @objc private func togglePause() {
        guard !closing, let player else { return }
        if player.isPlaying { player.pause() } else { player.play() }
    }
    private func shutdown() {
        guard !closing else { return }
        closing = true
        guard let instance = player else { return }
        instance.stop()
        instance.drawable = nil
        player = nil
    }
    private var muted = false
    @objc private func toggleMute() { muted.toggle(); player?.audio?.isMuted = muted }
    @objc private func reloadStream() { guard !closing, let player else { return }; player.stop(); player.play() }
    @objc private func closePlayer() { shutdown(); dismiss(animated: true) }
    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        if isBeingDismissed || presentingViewController == nil { shutdown() }
    }
}
