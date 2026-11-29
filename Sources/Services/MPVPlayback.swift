import Foundation
import UIKit
import AVFoundation
import Libmpv

/// 采集站直链识别的其他视频封装（MKV、AVI、RMVB、FLV…）
enum MPVFormats {
    static let formats: Set<String> = [
        "mkv", "mk3d", "avi", "divx", "rmvb", "rm", "flv", "f4v", "wmv", "asf", "webm", "ogv",
        "ts", "m2ts", "mts", "tp", "trp", "mpg", "mpeg", "vob", "iso", "3gp", "dat",
    ]
    static func isMPVMedia(_ url: String) -> Bool {
        guard let parsed = URL(string: url) else { return false }
        return formats.contains(parsed.pathExtension.lowercased())
    }
}

/// 视频播放内核（libmpv，Metal 画面）
@MainActor
final class MPVPlayback: ObservableObject {
    struct Track: Identifiable, Equatable, Sendable {
        let id: Int
        let title: String
        let selected: Bool
    }

    @Published private(set) var position: Double = 0
    @Published private(set) var duration: Double = 0
    /// 已经缓冲到的位置
    @Published private(set) var cachedUntil: Double = 0
    @Published private(set) var isPaused = false
    @Published private(set) var isBuffering = true
    @Published private(set) var isLoaded = false
    @Published private(set) var speed: Double = AppSettings.defaultPlaybackSpeed
    /// 长按临时倍速中（松手后恢复到 speedBeforeBoost）
    @Published private(set) var isSpeedBoosting = false
    @Published private(set) var boostSpeed: Double = 2
    /// 画面宽高比（全屏时决定要不要转横屏）
    @Published private(set) var videoAspect: Double = 16.0 / 9.0
    @Published private(set) var audioTracks: [Track] = []
    @Published private(set) var subtitleTracks: [Track] = []
    @Published private(set) var subtitleOff = true
    /// 播放信息（网速、缓冲、码率、解码方式），打开「播放信息」时每秒刷新
    @Published private(set) var stats: MPVStats?
    @Published var showStats = false {
        didSet { showStats ? startStats() : stopStats() }
    }

    var onEnd: (() -> Void)?
    var onFailure: ((String) -> Void)?
    /// 大约每 5 秒一次（保存观看进度）
    var onProgress: (() -> Void)?

    let surface = MPVSurfaceView()
    private var core: MPVCore?
    private var finalLogs: [String] = []
    private var waitingForPlayback = true
    private var waitingForCache = false
    private var progressTick = -1
    private var resumeAfterBackground = false
    private var observers: [NSObjectProtocol] = []
    private var statsTimer: Timer?
    private var speedBeforeBoost: Double?
    private var isActivePlayback = false
    private var inBackground = false
    private var keepingScreenAwake = false

    init() {
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.enterBackground() }
        })
        observers.append(center.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.enterForeground() }
        })
        observers.append(center.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.becameActive() }
        })
    }

    /// mpv 的警告和错误（复制日志时带上）
    var logs: [String] { core?.logSnapshot ?? finalLogs }

    // MARK: 控制

    func load(url: String, headers: [String: String], start: Double) {
        endSpeedBoost()
        if core == nil {
            let sink: @Sendable (MPVUpdate) -> Void = { [weak self] update in
                guard let owner = self else { return }
                DispatchQueue.main.async {
                    MainActor.assumeIsolated { owner.apply(update) }
                }
            }
            core = MPVCore(layer: surface.metalLayer, sink: sink)
            guard core != nil else {
                onFailure?("mpv 初始化失败")
                return
            }
        }
        position = max(start, 0)
        duration = 0
        cachedUntil = 0
        isPaused = false
        isLoaded = false
        waitingForPlayback = true
        waitingForCache = false
        isBuffering = true
        audioTracks = []
        subtitleTracks = []
        subtitleOff = true
        progressTick = -1
        isActivePlayback = true
        updateIdleTimer()
        core?.set("speed", String(format: "%.2f", speed))
        core?.load(url: url, headers: headers, start: start)
    }

    func stop() {
        endSpeedBoost()
        isActivePlayback = false
        updateIdleTimer()
        guard let core else { return }
        core.command(["stop"])
        isLoaded = false
    }

    func togglePause() { setPaused(!isPaused) }

    func setPaused(_ paused: Bool) {
        if paused { endSpeedBoost() }
        isPaused = paused
        core?.set("pause", paused ? "yes" : "no")
        updateIdleTimer()
    }

    func seek(to seconds: Double) {
        let target = max(0, duration > 0 ? min(seconds, duration - 1) : seconds)
        position = target
        core?.command(["seek", String(format: "%.3f", target), "absolute"])
    }

    func seek(by delta: Double) { seek(to: position + delta) }

    func selectAudio(_ id: Int) { core?.set("aid", String(id)) }

    func selectSubtitle(_ id: Int?) { core?.set("sid", id.map(String.init) ?? "no") }

    func setSpeed(_ value: Double) {
        let clamped = min(max(value, 0.25), 4.0)
        speed = clamped
        if isSpeedBoosting {
            speedBeforeBoost = clamped
        } else {
            core?.set("speed", String(format: "%.2f", clamped))
        }
    }

    /// 长按屏幕临时倍速：低于 2x 时加速到 2x，已经 2x 及以上时加速到 3x
    func beginSpeedBoost() {
        guard !isPaused, !isSpeedBoosting else { return }
        let target: Double = speed >= 2.0 ? 3.0 : 2.0
        speedBeforeBoost = speed
        boostSpeed = target
        isSpeedBoosting = true
        core?.set("speed", String(format: "%.2f", target))
    }

    /// 松手后恢复长按前的播放倍速
    func endSpeedBoost() {
        guard isSpeedBoosting else { return }
        isSpeedBoosting = false
        let restore = speedBeforeBoost ?? AppSettings.defaultPlaybackSpeed
        speedBeforeBoost = nil
        speed = restore
        core?.set("speed", String(format: "%.2f", restore))
    }

    /// 离开播放页时调用，之后不能再用
    func destroy() {
        endSpeedBoost()
        isActivePlayback = false
        updateIdleTimer()
        stopStats()
        finalLogs = core?.logSnapshot ?? finalLogs
        core?.destroy()
        core = nil
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
        observers = []
    }

    // MARK: 屏幕常亮

    /// mpv 通过 Metal 图层直接画画面，不会自动触发 AVPlayer 的防熄屏机制；
    /// 播放中主动保持屏幕常亮，暂停 / 结束 / 退后台 / 离开页面时恢复系统息屏
    private func updateIdleTimer(forceReassert: Bool = false) {
        let shouldKeepAwake = isActivePlayback && !isPaused && !inBackground
        if shouldKeepAwake != keepingScreenAwake {
            keepingScreenAwake = shouldKeepAwake
            UIApplication.shared.isIdleTimerDisabled = shouldKeepAwake
        } else if forceReassert, keepingScreenAwake {
            UIApplication.shared.isIdleTimerDisabled = true
        }
    }

    // MARK: 播放信息

    private func startStats() {
        statsTimer?.invalidate()
        refreshStats()
        statsTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshStats() }
        }
    }

    private func stopStats() {
        statsTimer?.invalidate()
        statsTimer = nil
    }

    private func refreshStats() {
        core?.readStats { [weak self] stats in
            guard let owner = self else { return }
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard owner.showStats else { return }
                    var stats = stats
                    stats.display = owner.surface.displayDiagnostics
                    owner.stats = stats
                }
            }
        }
    }

    // MARK: 前后台

    /// 后台不能用 GPU 画画面：关掉视频轨，回到前台再打开（不然回来是黑屏）
    private func enterBackground() {
        inBackground = true
        endSpeedBoost()
        updateIdleTimer()
        guard let core else { return }
        resumeAfterBackground = isLoaded && !isPaused
        if resumeAfterBackground { setPaused(true) }
        core.set("vid", "no")
    }

    private func enterForeground() {
        inBackground = false
        guard let core else {
            updateIdleTimer()
            return
        }
        core.set("vid", "auto")
        if resumeAfterBackground { setPaused(false) }
        resumeAfterBackground = false
        updateIdleTimer(forceReassert: true)
    }

    private func becameActive() {
        inBackground = false
        updateIdleTimer(forceReassert: true)
    }

    // MARK: 状态

    private func apply(_ update: MPVUpdate) {
        guard let core else { return }
        switch update {
        case .preloaded(let aspect, let hook):
            // 文件打开了、画面还没开始画：按视频宽高比定好画面尺寸，再让 mpv 继续
            surface.setAspect(aspect)
            core.continueHook(hook)
        case .time(let value):
            position = value
            let tick = Int(value / 5)
            if tick != progressTick {
                progressTick = tick
                onProgress?()
            }
        case .duration(let value):
            // 播完以后 duration 会变成没有值，留着最后一次的
            if value > 0 { duration = value }
        case .cache(let value):
            cachedUntil = value
        case .paused(let value):
            if value { endSpeedBoost() }
            isPaused = value
            updateIdleTimer()
        case .waitingForCache(let value):
            waitingForCache = value
        case .speed(let value):
            if !isSpeedBoosting { speed = value }
        case .aspect(let value):
            if value > 0 { videoAspect = value }
        case .loaded:
            isLoaded = true
            updateIdleTimer()
        case .playbackRestart:
            waitingForPlayback = false
        case .seeking:
            waitingForPlayback = true
        case .tracks(let audio, let subtitles, let off):
            audioTracks = audio
            subtitleTracks = subtitles
            subtitleOff = off
        case .ended:
            endSpeedBoost()
            isActivePlayback = false
            updateIdleTimer()
            onEnd?()
        case .failed(let message):
            endSpeedBoost()
            isActivePlayback = false
            updateIdleTimer()
            onFailure?(message)
        case .outputColor(let primaries, let gamma):
            guard !primaries.isEmpty || !gamma.isEmpty else { return }
            let applied = surface.syncOutputColor(primaries: primaries, gamma: gamma, hdrEnabled: AppSettings.mpvHDROutput)
            core.note("输出色彩 \(primaries) / \(gamma)\(applied.map { "，图层色彩空间设为 \($0)" } ?? "")；" + surface.displayDiagnostics)
            // EDR 余量要等 HDR 画面真正显示出来才会变，过几秒再记一次
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
                MainActor.assumeIsolated {
                    guard let self, let core = self.core else { return }
                    core.note("3 秒后：" + self.surface.displayDiagnostics)
                }
            }
        }
        let buffering = waitingForPlayback || waitingForCache
        if buffering != isBuffering {
            isBuffering = buffering
            // 播放中途卡住：记下当时的网速和码率，复制日志时能看出是网速不够还是解码跟不上
            if buffering, waitingForCache, isLoaded { core.noteStall(at: position) }
        }
    }
}

// MARK: - 画面

/// MoltenVK 交换链有时会把 drawableSize 设成 1x1 来强制结束显示，会闪烁甚至一直停在 1x1：忽略这种尺寸
/// （mpv 的做法：https://github.com/mpv-player/mpv/pull/13651）
final class MPVMetalLayer: CAMetalLayer {
    override var drawableSize: CGSize {
        get { super.drawableSize }
        set {
            if Int(newValue.width) > 1, Int(newValue.height) > 1 { super.drawableSize = newValue }
        }
    }
}

/// mpv 的画面。这个 MoltenVK 版本的 mpv 只在开始画面时读一次图层尺寸，中途尺寸变了它不知道
/// （切全屏后画面会缩在左上角一小块）。所以画面尺寸固定：按视频宽高比、以横屏全屏的大小定下来，
/// 内嵌 / 全屏 / 旋转时由 MPVContainerView 整体缩放
final class MPVSurfaceView: UIView {
    override class var layerClass: AnyClass { MPVMetalLayer.self }

    var metalLayer: MPVMetalLayer { layer as! MPVMetalLayer }

    enum Host: Equatable { case embedded, fullscreen }

    private weak var embeddedHost: MPVContainerView?
    private weak var fullscreenHost: MPVContainerView?
    private var wantsFullscreen = false

    func preferFullscreen(_ fullscreen: Bool) {
        wantsFullscreen = fullscreen
        updateHost()
    }

    fileprivate func register(_ container: MPVContainerView, as host: Host) {
        switch host {
        case .embedded: embeddedHost = container
        case .fullscreen: fullscreenHost = container
        }
        updateHost()
    }

    fileprivate func unregister(_ container: MPVContainerView) {
        // SwiftUI 可能先挂上新容器、再销毁之前的容器；旧回调不能撤销新登记。
        if embeddedHost === container { embeddedHost = nil }
        if fullscreenHost === container { fullscreenHost = nil }
        updateHost()
    }

    fileprivate func updateHost() {
        let preferred = wantsFullscreen ? fullscreenHost : embeddedHost
        let alternate = wantsFullscreen ? embeddedHost : fullscreenHost
        guard let next = [preferred, alternate].compactMap({ $0 }).first(where: { $0.isReadyForSurface }),
              superview !== next else { return }

        // addSubview 自行重新挂载。不要先 removeFromSuperview，也不要交给
        // 还没上窗或还没有实际大小的 UIHostingController。
        UIView.performWithoutAnimation {
            next.position(self)
            next.addSubview(self)
        }
    }

    /// 画面尺寸（点）
    private(set) var renderSize = MPVSurfaceView.size(forAspect: 16.0 / 9.0)

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .black
        isUserInteractionEnabled = false
        contentScaleFactor = UIScreen.main.nativeScale
        metalLayer.framebufferOnly = true
        metalLayer.backgroundColor = UIColor.black.cgColor
        applySize()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func setAspect(_ aspect: Double) {
        let size = Self.size(forAspect: aspect)
        guard size != renderSize else { return }
        renderSize = size
        applySize()
        superview?.setNeedsLayout()
        superview?.layoutIfNeeded()
    }

    /// 自己设过的色彩空间（换回 SDR 片源时要撤掉）
    private var assignedColorSpace: CFString?

    /// 按 mpv 实际输出的色彩设置图层色彩空间。MoltenVK 只在 macOS 上设置 CAMetalLayer 的 colorspace /
    /// wantsExtendedDynamicRangeContent，iOS 上不设的话，PQ 或线性数据会被当成 sRGB 显示（发灰、没有高亮）。
    /// 返回设置的色彩空间名字（没改就是 nil）
    @discardableResult
    func syncOutputColor(primaries: String, gamma: String, hdrEnabled: Bool) -> String? {
        let name = hdrEnabled ? Self.colorSpaceName(primaries: primaries, gamma: gamma) : nil
        if #available(iOS 16.0, *), name != nil {
            metalLayer.wantsExtendedDynamicRangeContent = true
        }
        guard name != assignedColorSpace else { return nil }
        if let name {
            metalLayer.colorspace = CGColorSpace(name: name)
        } else if assignedColorSpace != nil {
            metalLayer.colorspace = nil
        }
        assignedColorSpace = name
        return name.map { $0 as String } ?? "默认"
    }

    private static func colorSpaceName(primaries: String, gamma: String) -> CFString? {
        let wide = primaries == "bt.2020"
        let p3 = primaries == "display-p3" || primaries == "dci-p3"
        switch gamma {
        case "pq":
            if p3 { return CGColorSpace.displayP3_PQ }
            return CGColorSpace.itur_2100_PQ
        case "hlg":
            if p3 { return CGColorSpace.displayP3_HLG }
            return CGColorSpace.itur_2100_HLG
        case "linear":
            if wide { return CGColorSpace.extendedLinearITUR_2020 }
            if p3 { return CGColorSpace.extendedLinearDisplayP3 }
            return CGColorSpace.extendedLinearSRGB
        default:
            return nil
        }
    }

    /// 图层和屏幕的 HDR 状态（播放信息、日志用）
    var displayDiagnostics: String {
        let format: String
        switch metalLayer.pixelFormat {
        case .bgra8Unorm: format = "bgra8"
        case .bgra8Unorm_srgb: format = "bgra8_srgb"
        case .rgba16Float: format = "rgba16f"
        case .bgr10a2Unorm: format = "bgr10a2"
        case .rgb10a2Unorm: format = "rgb10a2"
        case .bgra10_xr: format = "bgra10_xr"
        case .bgra10_xr_srgb: format = "bgra10_xr_srgb"
        case .bgr10_xr: format = "bgr10_xr"
        case .bgr10_xr_srgb: format = "bgr10_xr_srgb"
        default: format = "\(metalLayer.pixelFormat.rawValue)"
        }
        let space = (metalLayer.colorspace?.name as String?)?.replacingOccurrences(of: "kCGColorSpace", with: "") ?? "未设置"
        var parts = ["图层 \(format) / \(space)"]
        if #available(iOS 16.0, *) {
            let screen = window?.windowScene?.screen ?? UIScreen.main
            parts.append("EDR \(metalLayer.wantsExtendedDynamicRangeContent ? "开" : "关")")
            parts.append(String(format: "屏幕余量 %.1f / 最高 %.1f", screen.currentEDRHeadroom, screen.potentialEDRHeadroom))
        } else {
            parts.append("EDR 需要 iOS 16")
        }
        if ProcessInfo.processInfo.isLowPowerModeEnabled { parts.append("低电量模式（会关掉 HDR）") }
        return parts.joined(separator: "，")
    }

    private func applySize() {
        bounds = CGRect(origin: .zero, size: renderSize)
        metalLayer.drawableSize = CGSize(width: renderSize.width * contentScaleFactor, height: renderSize.height * contentScaleFactor)
    }

    /// 视频宽高比放进横屏全屏（竖屏视频放进竖屏全屏）里的尺寸
    static func size(forAspect aspect: Double) -> CGSize {
        let screen = UIScreen.main.bounds.size
        let long = max(screen.width, screen.height)
        let short = min(screen.width, screen.height)
        let ratio = CGFloat(aspect.isFinite && aspect > 0 ? min(max(aspect, 0.2), 5) : 16.0 / 9.0)
        let box = ratio >= 1 ? CGSize(width: long, height: short) : CGSize(width: short, height: long)
        if box.width / box.height > ratio {
            return CGSize(width: (box.height * ratio).rounded(), height: box.height)
        }
        return CGSize(width: box.width, height: (box.width / ratio).rounded())
    }
}

/// 装 mpv 画面的容器：画面尺寸不变，按容器大小等比缩放、居中
final class MPVContainerView: UIView {
    private weak var surface: MPVSurfaceView?
    private var host: MPVSurfaceView.Host?

    fileprivate var isReadyForSurface: Bool {
        window != nil && bounds.width > 0 && bounds.height > 0
    }

    func bind(_ surface: MPVSurfaceView, as host: MPVSurfaceView.Host) {
        guard self.surface !== surface || self.host != host else { return }
        unbind()
        self.surface = surface
        self.host = host
        surface.register(self, as: host)
    }

    func unbind() {
        surface?.unregister(self)
        surface = nil
        host = nil
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        surface?.updateHost()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        // 有些 SwiftUI 承载先收到 didMoveToWindow、再拿到非零 bounds。
        surface?.updateHost()
        if let surface, surface.superview === self { position(surface) }
    }

    fileprivate func position(_ surface: MPVSurfaceView) {
        let size = surface.renderSize
        surface.center = CGPoint(x: bounds.midX, y: bounds.midY)
        let scale = min(bounds.width / size.width, bounds.height / size.height)
        surface.transform = scale.isFinite && scale > 0 ? CGAffineTransform(scaleX: scale, y: scale) : .identity
    }
}

// MARK: - libmpv

struct MPVStats: Sendable, Equatable {
    /// 网络读取速度（字节 / 秒）
    var speed: Double = 0
    /// 已经缓冲的秒数
    var buffered: Double = 0
    /// 平均码率（比特 / 秒，文件大小 ÷ 时长）
    var bitrate: Double = 0
    var hwdec = ""
    var codec = ""
    var width = 0
    var height = 0
    var dropped = 0
    var decoderDropped = 0
    var fps = 0.0
    var displayFPS = 0.0
    var avsync = 0.0
    /// pq / hlg 是 HDR
    var gamma = ""
    var pixelFormat = ""
    /// 实际输出到屏幕的色彩（pq 就是在输出 HDR，srgb / bt.1886 等是 SDR）
    var targetGamma = ""
    var targetPrimaries = ""
    /// 图层像素格式 / 色彩空间 / EDR、屏幕 EDR 余量（主线程读）
    var display = ""

    /// pq / hlg 是 HDR；linear 是扩展线性（scRGB 一类），iOS 上 MoltenVK 只给这类 HDR 交换链，数值可以超过 1
    static func isHDR(gamma: String) -> Bool { ["pq", "hlg", "linear"].contains(gamma) }

    var speedText: String { String(format: "%.1f MB/s", speed / 1_048_576) }
    /// 流畅播放需要的网速
    var neededText: String { bitrate > 0 ? String(format: "%.1f MB/s", bitrate / 8 / 1_048_576) : "未知" }
    var bitrateText: String { bitrate > 0 ? String(format: "%.1f Mbps", bitrate / 1_000_000) : "未知" }
    var decoderText: String {
        hwdec.isEmpty || hwdec == "no" ? "软件解码" : "硬件解码（\(hwdec)）"
    }

    var summary: String {
        var parts = ["网速 \(speedText)", "需要 \(neededText)", String(format: "缓冲 %.0f 秒", buffered), decoderText]
        if width > 0 { parts.append("\(codec.uppercased()) \(width)×\(height) \(pixelFormat)\(gamma == "pq" || gamma == "hlg" ? " HDR" : "")") }
        if !targetGamma.isEmpty {
            parts.append("输出 \(targetPrimaries) / \(targetGamma)\(Self.isHDR(gamma: targetGamma) ? "（HDR）" : "（SDR）")")
        }
        if !display.isEmpty { parts.append(display) }
        parts.append(String(format: "帧率 %.2f / 屏幕 %.0f", fps, displayFPS))
        parts.append("丢帧 \(dropped) / 解码丢帧 \(decoderDropped)")
        parts.append(String(format: "音画差 %.3f 秒", avsync))
        return parts.joined(separator: "，")
    }
}

enum MPVUpdate: Sendable {
    /// 文件打开了（还没开始解码）：视频宽高比，处理完要继续的钩子
    case preloaded(Double, UInt64)
    case time(Double)
    case duration(Double)
    case cache(Double)
    case paused(Bool)
    case waitingForCache(Bool)
    case speed(Double)
    case aspect(Double)
    case loaded
    case playbackRestart
    case seeking
    case tracks([MPVPlayback.Track], [MPVPlayback.Track], Bool)
    case ended
    case failed(String)
    /// 实际输出到屏幕的色彩（video-target-params 的 primaries / gamma）：交换链建好或换了以后会变
    case outputColor(String, String)
}

/// libmpv 句柄：所有调用都在自己的串行队列上做，事件也在这个队列上读
private final class MPVCore: @unchecked Sendable {
    private enum Observed: UInt64 {
        case time = 1, duration, pause, pausedForCache, cacheTime, speed, aspect, trackCount, audio, subtitle
        case targetPrimaries, targetGamma
    }

    private static let defaultAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"

    private let queue = DispatchQueue(label: "astra.mpv", qos: .userInitiated)
    private var handle: OpaquePointer?
    /// mpv 往这个图层上画，要保证它比 mpv 活得久
    private let layer: CAMetalLayer
    private let sink: @Sendable (MPVUpdate) -> Void
    private let logLock = NSLock()
    private var logLines: [String] = []
    private var lastError = ""
    private var lastTime = -1.0
    private var lastCache = -1.0
    private var lastLogText = ""
    private var repeatCount = 0
    /// 这个文件开头的音频断续次数（太多就自动重新同步一次：用户发现拖一下进度就好了）
    private var underruns = 0
    private var loadedAt: Date?
    private var resynced = false
    private var lastUnderrunNote = Date.distantPast
    private var generation = 0
    private var lastOutputColor = ""
    private static let preloadHook: UInt64 = 1000

    init?(layer: CAMetalLayer, sink: @escaping @Sendable (MPVUpdate) -> Void) {
        guard let created = mpv_create() else { return nil }
        handle = created
        self.layer = layer
        self.sink = sink

        var wid = Int64(Int(bitPattern: Unmanaged.passUnretained(layer).toOpaque()))
        mpv_set_option(created, "wid", MPV_FORMAT_INT64, &wid)
        let shaderCache = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("mpv-shaders")
        let subtitleFonts = Bundle.main.bundleURL.appendingPathComponent("SubtitleFonts")
        try? FileManager.default.createDirectory(at: shaderCache, withIntermediateDirectories: true)
        let hdrOutput = AppSettings.mpvHDROutput
        Self.configureHDR(layer, enabled: hdrOutput)
        var options: [(String, String)] = [
            // 手机上用轻量的画面处理（简单缩放、关掉 HDR 峰值检测等），4K 片源也不吃力
            ("profile", "fast"),
            ("vo", "gpu-next"),
            ("gpu-api", "vulkan"),
            ("gpu-context", "moltenvk"),
            // 硬件解码；画面直通不了时退到硬件解码后拷贝，不至于变成纯软件解码
            ("hwdec", "videotoolbox,videotoolbox-copy"),
            ("video-rotate", "no"),
            ("idle", "yes"),
            ("keep-open", "no"),
            ("input-default-bindings", "no"),
            ("input-vo-keyboard", "no"),
            ("ytdl", "no"),
            ("load-scripts", "no"),
            ("cache", "yes"),
            ("demuxer-max-bytes", "200MiB"),
            ("demuxer-max-back-bytes", "50MiB"),
            // 缓冲不够时先攒 4 秒再播（默认 1 秒，网速勉强够的时候会播一下停一下）
            ("cache-pause-wait", "4"),
            ("cache-pause-initial", "yes"),
            ("network-timeout", "30"),
            ("tls-verify", "no"),
            // 字幕：优先简体中文，没有就用文件里标成默认的那条
            ("slang", "chs,sc,zh-hans,zh-cn,chi,zho,zh,cht,tc,zh-hant"),
            ("subs-match-os-language", "yes"),
            ("subs-fallback", "yes"),
            // 字幕字体用 App 里带的 Noto Sans SC：系统苹方的字体文件字幕库（libass）读不了，
            // 每遇到缺字都去系统里找一遍、打开失败十几次，播放会被拖慢（片头特效字幕多时一直卡）。
            // 不再去系统里找字体，只用片子内嵌的字体和这个字体
            ("sub-font-provider", "none"),
            ("sub-fonts-dir", subtitleFonts.path),
            ("sub-font", "Noto Sans SC"),
            // 解码放到单独线程，4K 大帧解码慢的时候不耽误给音频续数据；音频多缓冲一点，偶尔慢一下不会断
            ("vd-queue-enable", "yes"),
            ("ad-queue-enable", "yes"),
            ("audio-buffer", "0.5"),
            // 着色器编译结果存下来，第二次播放开头不用再编译
            ("gpu-shader-cache", "yes"),
            ("gpu-shader-cache-dir", shaderCache.path),
        ]
        // mpv 0.41 起 target-colorspace-hint 默认 auto；关闭实验时明确设成 no，保证稳定输出 SDR
        options.append(("target-colorspace-hint", hdrOutput ? "yes" : "no"))
        if hdrOutput {
            // 实验：让 libplacebo 按片源请求 HDR10 (PQ) 交换链，不再色调映射成 SDR；
            // fast 档会关掉峰值检测，这里重新打开（必须放在 profile 之后才能覆盖）
            options.append(("hdr-compute-peak", "yes"))
        }
        for (name, value) in options { mpv_set_option_string(created, name, value) }
        mpv_request_log_messages(created, "info")
        appendLog("HDR 输出实验：\(hdrOutput ? "开（EDR / PQ 交换链）" : "关（色调映射成 SDR）")")
        guard mpv_initialize(created) >= 0 else {
            mpv_terminate_destroy(created)
            handle = nil
            return nil
        }

        // 文件打开后、开始画画面前停一下，先按视频宽高比定好画面尺寸
        mpv_hook_add(created, Self.preloadHook, "on_preloaded", 0)
        mpv_observe_property(created, Observed.time.rawValue, "time-pos", MPV_FORMAT_DOUBLE)
        mpv_observe_property(created, Observed.duration.rawValue, "duration", MPV_FORMAT_DOUBLE)
        mpv_observe_property(created, Observed.pause.rawValue, "pause", MPV_FORMAT_FLAG)
        mpv_observe_property(created, Observed.pausedForCache.rawValue, "paused-for-cache", MPV_FORMAT_FLAG)
        mpv_observe_property(created, Observed.cacheTime.rawValue, "demuxer-cache-time", MPV_FORMAT_DOUBLE)
        mpv_observe_property(created, Observed.speed.rawValue, "speed", MPV_FORMAT_DOUBLE)
        mpv_observe_property(created, Observed.aspect.rawValue, "video-params/aspect", MPV_FORMAT_DOUBLE)
        mpv_observe_property(created, Observed.trackCount.rawValue, "track-list/count", MPV_FORMAT_INT64)
        mpv_observe_property(created, Observed.audio.rawValue, "aid", MPV_FORMAT_STRING)
        mpv_observe_property(created, Observed.subtitle.rawValue, "sid", MPV_FORMAT_STRING)
        // 输出色彩变了要同步到图层（MoltenVK 在 iOS 上不会替我们设置图层的色彩空间）
        mpv_observe_property(created, Observed.targetPrimaries.rawValue, "video-target-params/primaries", MPV_FORMAT_STRING)
        mpv_observe_property(created, Observed.targetGamma.rawValue, "video-target-params/gamma", MPV_FORMAT_STRING)

        // 回调在 mpv 的线程上，里面不能调 mpv 的接口：转到自己的队列去读事件
        mpv_set_wakeup_callback(created, { context in
            guard let context else { return }
            Unmanaged<MPVCore>.fromOpaque(context).takeUnretainedValue().wake()
        }, Unmanaged.passUnretained(self).toOpaque())
    }

    deinit {
        // 正常情况下 destroy() 已经销毁了，这里兜底
        if let handle {
            mpv_set_wakeup_callback(handle, nil, nil)
            mpv_terminate_destroy(handle)
        }
    }

    var logSnapshot: [String] {
        logLock.lock()
        defer { logLock.unlock() }
        return logLines
    }

    // MARK: 命令

    func load(url: String, headers: [String: String], start: Double) {
        queue.async { [self] in
            guard let handle else { return }
            lastTime = -1
            lastCache = -1
            lastError = ""
            underruns = 0
            resynced = false
            loadedAt = nil
            generation += 1
            var agent = ""
            mpv_set_property_string(handle, "http-header-fields", "")
            for (key, value) in headers.sorted(by: { $0.key < $1.key }) {
                if key.lowercased() == "user-agent" {
                    agent = value
                    continue
                }
                // append 是整条加进去，Cookie 里的逗号不会被拆开
                run(["change-list", "http-header-fields", "append", "\(key): \(value)"])
            }
            mpv_set_property_string(handle, "user-agent", agent.isEmpty ? Self.defaultAgent : agent)
            mpv_set_property_string(handle, "start", start > 1 ? String(format: "%.1f", start) : "none")
            run(["loadfile", url, "replace"])
        }
    }

    func command(_ args: [String]) {
        queue.async { [self] in run(args) }
    }

    func set(_ name: String, _ value: String) {
        queue.async { [self] in
            guard let handle else { return }
            mpv_set_property_string(handle, name, value)
        }
    }

    func continueHook(_ id: UInt64) {
        queue.async { [self] in
            guard let handle else { return }
            mpv_hook_continue(handle, id)
        }
    }

    /// EDR：图层允许超过 SDR 白点的亮度（iOS 16+）。像素格式和色彩空间由 MoltenVK 按交换链格式设置
    private static func configureHDR(_ layer: CAMetalLayer, enabled: Bool) {
        if #available(iOS 16.0, *) {
            layer.wantsExtendedDynamicRangeContent = enabled
        }
    }

    /// 主线程上的信息（图层状态等）也记进日志
    func note(_ line: String) {
        queue.async { [self] in appendLog(line) }
    }

    func readStats(_ completion: @escaping @Sendable (MPVStats) -> Void) {
        queue.async { [self] in
            guard handle != nil else { return }
            completion(currentStats())
        }
    }

    func noteStall(at position: Double) {
        queue.async { [self] in
            guard handle != nil else { return }
            appendLog(String(format: "卡顿（%.0f 秒处）：", position) + currentStats().summary)
        }
    }

    private func currentStats() -> MPVStats {
        var stats = MPVStats()
        stats.speed = Double(string("cache-speed") ?? "") ?? 0
        stats.buffered = Double(string("demuxer-cache-duration") ?? "") ?? 0
        let size = Double(string("file-size") ?? "") ?? 0
        let duration = Double(string("duration") ?? "") ?? 0
        if size > 0, duration > 0 { stats.bitrate = size * 8 / duration }
        stats.hwdec = string("hwdec-current") ?? ""
        stats.codec = string("video-format") ?? ""
        stats.width = Int(string("video-params/w") ?? "") ?? 0
        stats.height = Int(string("video-params/h") ?? "") ?? 0
        stats.dropped = Int(string("frame-drop-count") ?? "") ?? 0
        stats.decoderDropped = Int(string("decoder-frame-drop-count") ?? "") ?? 0
        stats.fps = Double(string("estimated-vf-fps") ?? "") ?? 0
        stats.displayFPS = Double(string("display-fps") ?? "") ?? 0
        stats.avsync = Double(string("avsync") ?? "") ?? 0
        stats.gamma = string("video-params/gamma") ?? ""
        stats.pixelFormat = string("video-params/hw-pixelformat") ?? string("video-params/pixelformat") ?? ""
        stats.targetGamma = string("video-target-params/gamma") ?? ""
        stats.targetPrimaries = string("video-target-params/primaries") ?? ""
        return stats
    }

    func destroy() {
        queue.async { [self] in
            guard let handle else { return }
            mpv_set_wakeup_callback(handle, nil, nil)
            self.handle = nil
            mpv_terminate_destroy(handle)
        }
    }

    private func run(_ args: [String]) {
        guard let handle else { return }
        var pointers: [UnsafePointer<CChar>?] = args.map { arg -> UnsafePointer<CChar>? in
            guard let copy = strdup(arg) else { return nil }
            return UnsafePointer(copy)
        }
        pointers.append(nil)
        defer {
            for pointer in pointers {
                if let pointer { free(UnsafeMutablePointer(mutating: pointer)) }
            }
        }
        let status = pointers.withUnsafeMutableBufferPointer { buffer in
            mpv_command(handle, buffer.baseAddress)
        }
        if status < 0 {
            appendLog("命令 \(args.first ?? "") 失败：\(String(cString: mpv_error_string(status)))")
        }
    }

    private func string(_ name: String) -> String? {
        guard let handle, let value = mpv_get_property_string(handle, name) else { return nil }
        defer { mpv_free(value) }
        return String(cString: value)
    }

    // MARK: 事件

    private func wake() {
        queue.async { [self] in drain() }
    }

    private func drain() {
        while let handle {
            guard let event = mpv_wait_event(handle, 0) else { break }
            if event.pointee.event_id == MPV_EVENT_NONE { break }
            process(event.pointee)
        }
    }

    private func process(_ event: mpv_event) {
        switch event.event_id {
        case MPV_EVENT_PROPERTY_CHANGE:
            guard let data = event.data else { return }
            property(event.reply_userdata, data.assumingMemoryBound(to: mpv_event_property.self).pointee)
        case MPV_EVENT_HOOK:
            guard let data = event.data else { return }
            let hook = data.assumingMemoryBound(to: mpv_event_hook.self).pointee
            sink(.preloaded(videoAspect(), hook.id))
        case MPV_EVENT_FILE_LOADED:
            sink(.loaded)
            sendTracks()
            loadedAt = Date()
            // 开播 10 秒时记一次播放信息
            let current = generation
            queue.asyncAfter(deadline: .now() + 10) { [self] in
                guard handle != nil, generation == current else { return }
                appendLog("播放 10 秒：" + currentStats().summary)
            }
        case MPV_EVENT_PLAYBACK_RESTART:
            sink(.playbackRestart)
        case MPV_EVENT_SEEK:
            sink(.seeking)
        case MPV_EVENT_END_FILE:
            guard let data = event.data else { return }
            let end = data.assumingMemoryBound(to: mpv_event_end_file.self).pointee
            if end.reason == MPV_END_FILE_REASON_EOF {
                sink(.ended)
            } else if end.reason == MPV_END_FILE_REASON_ERROR {
                let reason = String(cString: mpv_error_string(end.error))
                sink(.failed(lastError.isEmpty ? "mpv：\(reason)" : "mpv：\(reason)（\(lastError)）"))
            }
        case MPV_EVENT_LOG_MESSAGE:
            guard let data = event.data else { return }
            let message = data.assumingMemoryBound(to: mpv_event_log_message.self).pointee
            let prefix = message.prefix.map { String(cString: $0) } ?? ""
            let text = (message.text.map { String(cString: $0) } ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return }
            if message.log_level.rawValue <= MPV_LOG_LEVEL_ERROR.rawValue { lastError = String(text.prefix(160)) }
            appendLog("[\(prefix)] \(text)")
            if text.contains("underrun") { audioUnderrun() }
        default:
            break
        }
    }

    private func property(_ id: UInt64, _ property: mpv_event_property) {
        func double() -> Double? {
            guard property.format == MPV_FORMAT_DOUBLE, let data = property.data else { return nil }
            return data.assumingMemoryBound(to: Double.self).pointee
        }
        func flag() -> Bool? {
            guard property.format == MPV_FORMAT_FLAG, let data = property.data else { return nil }
            return data.assumingMemoryBound(to: Int32.self).pointee != 0
        }
        guard let key = Observed(rawValue: id) else { return }
        switch key {
        case .time:
            // 每帧都会变，0.25 秒以上才往主线程发
            if let value = double(), abs(value - lastTime) >= 0.25 {
                lastTime = value
                sink(.time(value))
            }
        case .duration:
            sink(.duration(double() ?? 0))
        case .pause:
            if let value = flag() { sink(.paused(value)) }
        case .pausedForCache:
            sink(.waitingForCache(flag() ?? false))
        case .cacheTime:
            if let value = double(), abs(value - lastCache) >= 1 {
                lastCache = value
                sink(.cache(value))
            }
        case .speed:
            if let value = double() { sink(.speed(value)) }
        case .aspect:
            if let value = double() { sink(.aspect(value)) }
        case .trackCount, .audio, .subtitle:
            sendTracks()
        case .targetPrimaries, .targetGamma:
            let primaries = string("video-target-params/primaries") ?? ""
            let gamma = string("video-target-params/gamma") ?? ""
            guard "\(primaries)/\(gamma)" != lastOutputColor else { return }
            lastOutputColor = "\(primaries)/\(gamma)"
            sink(.outputColor(primaries, gamma))
        }
    }

    private func sendTracks() {
        let count = Int(string("track-list/count") ?? "") ?? 0
        var audio: [MPVPlayback.Track] = []
        var subtitles: [MPVPlayback.Track] = []
        var subtitleSelected = false
        for index in 0..<count {
            let prefix = "track-list/\(index)/"
            let type = string(prefix + "type") ?? ""
            guard type == "audio" || type == "sub", let id = Int(string(prefix + "id") ?? "") else { continue }
            let isAudio = type == "audio"
            let selected = string(prefix + "selected") == "yes"
            let title = Self.trackName(
                title: string(prefix + "title"), language: string(prefix + "lang"),
                codec: isAudio ? string(prefix + "codec") : nil,
                fallback: (isAudio ? "音轨 " : "字幕 ") + String((isAudio ? audio.count : subtitles.count) + 1)
            )
            let track = MPVPlayback.Track(id: id, title: title, selected: selected)
            if isAudio {
                audio.append(track)
            } else {
                subtitles.append(track)
                if selected { subtitleSelected = true }
            }
        }
        sink(.tracks(audio, subtitles, !subtitleSelected))
    }

    private static func trackName(title: String?, language: String?, codec: String?, fallback: String) -> String {
        let languageName = language.flatMap(Self.languageName)
        var name = (title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty {
            name = languageName ?? (language ?? "")
        } else if let languageName, !name.contains(languageName) {
            name += " · \(languageName)"
        }
        if name.isEmpty || name == "und" { name = fallback }
        if let codec, !codec.isEmpty { name += "（\(codec.uppercased())）" }
        return name
    }

    private static func languageName(_ code: String) -> String? {
        switch code.lowercased() {
        case "chi", "zho", "zh": return "中文"
        case "chs", "sc", "zh-hans", "zh-cn", "zh-sg": return "简体中文"
        case "cht", "tc", "zh-hant", "zh-tw", "zh-hk": return "繁体中文"
        case "cmn": return "国语"
        case "yue", "can": return "粤语"
        case "eng", "en": return "英语"
        case "jpn", "ja": return "日语"
        case "kor", "ko": return "韩语"
        case "fre", "fra", "fr": return "法语"
        case "ger", "deu", "de": return "德语"
        case "spa", "es": return "西班牙语"
        case "rus", "ru": return "俄语"
        case "tha", "th": return "泰语"
        default: return nil
        }
    }

    /// 音频断续：记下当时的播放信息；开头断续太多就从当前位置精确跳一下，重新同步音画
    private func audioUnderrun() {
        underruns += 1
        if Date().timeIntervalSince(lastUnderrunNote) > 20 {
            lastUnderrunNote = Date()
            appendLog("音频断续：" + currentStats().summary)
        }
        guard !resynced, underruns >= 6, let loadedAt, Date().timeIntervalSince(loadedAt) < 90,
              let position = Double(string("time-pos") ?? "") else { return }
        resynced = true
        appendLog("开头一直断续，自动重新同步一次")
        run(["seek", String(format: "%.3f", position), "absolute+exact"])
    }

    /// 视频轨的宽高比（打开文件后、选轨之前，用分离器读到的尺寸）
    private func videoAspect() -> Double {
        let count = Int(string("track-list/count") ?? "") ?? 0
        for index in 0..<count {
            let prefix = "track-list/\(index)/"
            guard string(prefix + "type") == "video", string(prefix + "albumart") != "yes",
                  let width = Double(string(prefix + "demux-w") ?? ""), let height = Double(string(prefix + "demux-h") ?? ""),
                  width > 0, height > 0 else { continue }
            let par = Double(string(prefix + "demux-par") ?? "") ?? 1
            return width / height * (par > 0 ? par : 1)
        }
        return 16.0 / 9.0
    }

    private func appendLog(_ line: String) {
        logLock.lock()
        defer { logLock.unlock() }
        // 连续重复的日志合成一行
        if line == lastLogText, !logLines.isEmpty {
            repeatCount += 1
            logLines[logLines.count - 1] = "\(line)（×\(repeatCount + 1)）"
            return
        }
        lastLogText = line
        repeatCount = 0
        logLines.append(line)
        if logLines.count > 80 { logLines.removeFirst(logLines.count - 80) }
    }
}
