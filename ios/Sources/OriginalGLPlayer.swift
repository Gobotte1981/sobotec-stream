import UIKit
import GLKit
import OpenGLES
import Darwin

private struct RenderParam {
    var type: Int32
    var data: UnsafeMutableRawPointer?
}
private struct GLInit {
    var getProc: (@convention(c) (UnsafeMutableRawPointer?, UnsafePointer<CChar>?) -> UnsafeMutableRawPointer?)?
    var context: UnsafeMutableRawPointer?
    var extensions: UnsafePointer<CChar>?
}
private struct FBO {
    var fbo: Int32
    var w: Int32
    var h: Int32
    var internalFormat: Int32 = 0
}
final class OriginalGLPlayer: GLKViewController {
    private let url: URL
    private let titleText: String
    private var library: UnsafeMutableRawPointer?
    private var glLibrary: UnsafeMutableRawPointer?
    private var handle: OpaquePointer?
    private var renderer: OpaquePointer?
    private var gl: EAGLContext?
    private let status = UILabel()
    private typealias Create = @convention(c) () -> OpaquePointer?
    private typealias Init = @convention(c) (OpaquePointer?) -> Int32
    private typealias Option = @convention(c) (OpaquePointer?, UnsafePointer<CChar>?, UnsafePointer<CChar>?) -> Int32
    private typealias Command = @convention(c) (OpaquePointer?, UnsafePointer<UnsafePointer<CChar>?>?) -> Int32
    private typealias RenderCreate = @convention(c) (UnsafeMutablePointer<OpaquePointer?>?, OpaquePointer?, UnsafeMutableRawPointer?) -> Int32
    private typealias Render = @convention(c) (OpaquePointer?, UnsafeMutableRawPointer?) -> Int32
    private typealias Free = @convention(c) (OpaquePointer?) -> Void
    init(url: URL, name: String) { self.url = url; self.titleText = name; super.init(nibName: nil, bundle: nil) }
    required init?(coder: NSCoder) { return nil }
    private func symbol<T>(_ name: String, _ type: T.Type) -> T? {
        guard let library, let p = dlsym(library, name) else { return nil }
        return unsafeBitCast(p, to: type)
    }
    override func loadView() {
        guard let context = EAGLContext(api: .openGLES3) ?? EAGLContext(api: .openGLES2) else { view = UIView(); return }
        gl = context
        view = GLKView(frame: .zero, context: context)
    }
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        preferredFramesPerSecond = 30
        let controls = UIStackView()
        controls.axis = .vertical
        controls.spacing = 12
        controls.layoutMargins = UIEdgeInsets(top: 12, left: 16, bottom: 12, right: 16)
        controls.isLayoutMarginsRelativeArrangement = true
        controls.backgroundColor = UIColor(white: 0.08, alpha: 0.94)
        controls.layer.cornerRadius = 20
        controls.layer.zPosition = 10000
        controls.translatesAutoresizingMaskIntoConstraints = false
        let heading = status
        heading.text = "MPV OpenGL ES · " + titleText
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
        guard let gl, EAGLContext.setCurrent(gl), let base = Bundle.main.privateFrameworksPath else { status.text = "OpenGL ES nicht verfügbar"; return }
        library = dlopen(base + "/libMPVPlayer.framework/libMPVPlayer", RTLD_NOW | RTLD_LOCAL)
        glLibrary = dlopen("/System/Library/Frameworks/OpenGLES.framework/OpenGLES", RTLD_LAZY)
        guard let create = symbol("mpv_create", Create.self), let initialize = symbol("mpv_initialize", Init.self), let option = symbol("mpv_set_option_string", Option.self), let renderCreate = symbol("mpv_render_context_create", RenderCreate.self), let h = create() else { status.text = "Original MPV nicht verfügbar"; return }
        handle = h
        _ = option(h, "vo", "libmpv")
        _ = option(h, "hwdec", "videotoolbox")
        _ = option(h, "config", "no")
        _ = option(h, "tls-verify", "yes")
        guard initialize(h) >= 0 else { status.text = "MPV Initialisierung fehlgeschlagen"; return }
        var initGL = GLInit(getProc: { ctx, name in guard let ctx, let name else { return nil }; return dlsym(ctx, name) }, context: glLibrary, extensions: nil)
        let result = "opengl".withCString { api in
            withUnsafeMutablePointer(to: &initGL) { ptr in
                var params = [RenderParam(type: 1, data: UnsafeMutableRawPointer(mutating: api)), RenderParam(type: 2, data: UnsafeMutableRawPointer(ptr)), RenderParam(type: 0, data: nil)]
                return params.withUnsafeMutableBufferPointer { renderCreate(&renderer, h, UnsafeMutableRawPointer($0.baseAddress)) }
            }
        }
        guard result >= 0 else { status.text = "OpenGL Renderfehler: " + String(result); return }
        command(["loadfile", url.absoluteString, "replace"])
    }
    private func command(_ args: [String]) {
        guard let handle, let call = symbol("mpv_command", Command.self) else { return }
        let allocated = args.map { strdup($0) }
        defer { allocated.forEach { free($0) } }
        var pointers = allocated.map { $0.map { UnsafePointer<CChar>($0) } }
        pointers.append(nil)
        _ = pointers.withUnsafeBufferPointer { call(handle, $0.baseAddress) }
    }
    override func glkView(_ view: GLKView, drawIn rect: CGRect) {
        guard let renderer, let render = symbol("mpv_render_context_render", Render.self) else { return }
        var framebuffer: GLint = 0
        glGetIntegerv(GLenum(GL_FRAMEBUFFER_BINDING), &framebuffer)
        var fbo = FBO(fbo: framebuffer, w: Int32(view.drawableWidth), h: Int32(view.drawableHeight))
        var flip: Int32 = 1
        withUnsafeMutablePointer(to: &fbo) { fp in
            withUnsafeMutablePointer(to: &flip) { yp in
                var params = [RenderParam(type: 3, data: UnsafeMutableRawPointer(fp)),RenderParam(type: 4, data: UnsafeMutableRawPointer(yp)),RenderParam(type: 0, data: nil)]
                _ = params.withUnsafeMutableBufferPointer { render(renderer, UnsafeMutableRawPointer($0.baseAddress)) }
            }
        }
    }
    @objc private func togglePause() { command(["cycle", "pause"]) }
    @objc private func toggleMute() { command(["cycle", "mute"]) }
    @objc private func reloadStream() { command(["loadfile", url.absoluteString, "replace"]) }
    @objc private func closePlayer() { dismiss(animated: true) }
    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        isPaused = true
        if let gl { EAGLContext.setCurrent(gl) }
        if let renderer { symbol("mpv_render_context_free", Free.self)?(renderer); self.renderer = nil }
        if let handle { symbol("mpv_terminate_destroy", Free.self)?(handle); self.handle = nil }
        if let library { dlclose(library); self.library = nil }
        if let glLibrary { dlclose(glLibrary); self.glLibrary = nil }
    }
}
