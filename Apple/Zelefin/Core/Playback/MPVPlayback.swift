/// Marks the layer that scales the current frame while the window is dragged.
/// The Metal layer itself stays put so MoltenVK is not involved in the drag.
let LayerHostScaleName = "zelefin.picture-scale"

import Metal
import AVFoundation
import UIKit
import Foundation
import ZelefinMPV

#if targetEnvironment(macCatalyst)
/// ZelefinMPV's Mac Catalyst slice (upstream MPVKit) has no `vo_avfoundation`; it draws with
/// `gpu-next` through Vulkan on MoltenVK into this layer.
typealias MPVVideoLayer = MPVMetalLayer

final class MPVMetalLayer: CAMetalLayer {
    /// Once the picture has a real drawable, later writes are ignored. MoltenVK pokes this during
    /// a window resize (including its 1×1 startup size). Accepting that shows the old frame in
    /// the corner until the video output is built again.
    private var lockedDrawableSize: CGSize?

    /// MoltenVK briefly asks for a 1×1 drawable while the swapchain starts. Accepting that leaves
    /// the layer stuck at 1×1. Until the size is locked, a 1×1 write falls back to the layer bounds.
    override var drawableSize: CGSize {
        get { super.drawableSize }
        set {
            if let lockedDrawableSize {
                if super.drawableSize != lockedDrawableSize {
                    super.drawableSize = lockedDrawableSize
                }
                return
            }
            let accepted: CGSize
            if newValue.width > 1, newValue.height > 1 {
                accepted = newValue
            } else {
                let fallback = pixelSizeMatchingBounds
                guard fallback.width > 1, fallback.height > 1 else { return }
                accepted = fallback
            }
            super.drawableSize = accepted
            let expected = pixelSizeMatchingBounds
            if abs(accepted.width - expected.width) < 2, abs(accepted.height - expected.height) < 2 {
                lockedDrawableSize = accepted
            }
        }
    }

    /// `drawableSize` stops following `bounds` once anything sets it explicitly (MoltenVK does).
    /// Call this from layout so window resizes update the Metal swapchain.
    func syncDrawableToBounds() {
        forceDrawableSize(pixelSizeMatchingBounds)
    }

    func forceDrawableSize(_ size: CGSize) {
        guard size.width > 1, size.height > 1 else { return }
        lockedDrawableSize = size
        if super.drawableSize != size {
            super.drawableSize = size
        }
    }

    private var pixelSizeMatchingBounds: CGSize {
        let scale = max(contentsScale, 1)
        return CGSize(width: bounds.width * scale, height: bounds.height * scale)
    }
}
#else
typealias MPVVideoLayer = AVSampleBufferDisplayLayer
#endif

/// libmpv playing into an `AVSampleBufferDisplayLayer` through `vo_avfoundation` (a Metal layer on
/// Mac Catalyst). mpv demuxes and decodes (VideoToolbox), renders subtitles with libass, and switches
/// audio and subtitle tracks in-process, so every track in the file is choosable without a server round trip.
@MainActor
final class MPVPlayback {
    struct Track: Equatable, Sendable {
        enum Kind: Equatable, Sendable {
            case audio
            case subtitle
        }

        let id: Int
        let kind: Kind
        /// FFmpeg stream index inside the file. Jellyfin's `MediaStream.Index` also counts sidecar
        /// subtitles, so map it with `MPVTrackMatch.serverIndex`; nil for external subtitles.
        let streamIndex: Int?
        let language: String?
        let title: String?
        let codec: String?
        let channels: Int?
        let isExternal: Bool
        let isDefault: Bool
        let isForced: Bool
    }

    enum Event: Sendable {
        case time(Double)
        case duration(Double)
        case paused(Bool)
        case buffering(Bool)
        case firstFrame
        case tracks([Track])
        case audioSelected(Int?)
        case subtitleSelected(Int?)
        case videoSize(CGSize)
        case ended
        case failed(String)
    }

    struct Source {
        var url: URL
        var headers: [String: String]
        var startPosition: TimeInterval?
        var externalSubtitles: [ExternalSubtitleSidecar]
    }

    let displayLayer = MPVVideoLayer()
    var onEvent: (Event) -> Void = { _ in }

    private let core: MPVCore
    /// Window size the current video output was built for. The view scales that frame while the
    /// window is moving and calls `noteSurfaceSize` once the size has stopped changing.
    private var fittedSurface: CGSize = .zero

    init() throws {
        #if !targetEnvironment(macCatalyst)
        displayLayer.videoGravity = .resizeAspect
        #endif
        displayLayer.backgroundColor = UIColor.black.cgColor
        core = try MPVCore(layer: displayLayer)
        core.onEvent = { [weak self] event in
            Task { @MainActor in self?.onEvent(event) }
        }
    }

    func load(_ source: Source) {
        core.load(source)
    }

    func play() { core.setFlag("pause", false) }
    func pause() { core.setFlag("pause", true) }
    func seek(to seconds: TimeInterval) { core.command(["seek", String(format: "%.3f", seconds), "absolute"]) }
    func setRate(_ rate: Float) { core.setString("speed", String(format: "%.3f", rate)) }
    /// 0–1, as mpv's 0–100 volume.
    func setVolume(_ level: Float) { core.setString("volume", String(format: "%.0f", level * 100)) }
    func selectAudio(_ id: Int) { core.setString("aid", String(id)) }
    /// Current values of `names`, leaving out any mpv has nothing for yet.
    func values(of names: [String]) async -> [String: String] { await core.values(of: names) }
    func setProperties(_ properties: [(String, String)]) {
        for (name, value) in properties { core.setString(name, value) }
    }
    func selectSubtitle(_ id: Int?) { core.selectSubtitle(id) }
    func reloadSubtitle(at url: URL) { core.reloadSubtitle(at: url) }
    func addSubtitle(_ sidecar: ExternalSubtitleSidecar) { core.addSubtitle(sidecar) }

    func setSubtitleStyle(_ properties: [(name: String, value: String)]) {
        for property in properties {
            core.setString(property.name, property.value)
        }
    }

    func setSubtitlePosition(_ position: Int) {
        core.setString("sub-pos", String(position))
    }

    func setSubtitleScale(_ scale: CGFloat) {
        core.setString("sub-scale", String(format: "%.2f", scale))
    }

    func setFillsScreen(_ fills: Bool) {
        #if targetEnvironment(macCatalyst)
        core.setString("panscan", fills ? "1.0" : "0.0")
        #elseif os(tvOS)
        // Apple TV zooms the hosting layer itself (see `LayerHostView.applyFillZoom`): the display layer's own
        // gravity never changed the picture there.
        displayLayer.videoGravity = .resizeAspect
        #else
        displayLayer.videoGravity = fills ? .resizeAspectFill : .resizeAspect
        #endif
    }

    /// Rebuilds the video output for a window size that has already stopped changing.
    /// Called once the drag is over. Doing this while the window is still moving stalls the drag.
    func noteSurfaceSize(_ size: CGSize) {
        #if targetEnvironment(macCatalyst)
        guard size.width > 1, size.height > 1 else { return }
        if fittedSurface == .zero {
            fittedSurface = size
            return
        }
        guard abs(size.width - fittedSurface.width) > 4 || abs(size.height - fittedSurface.height) > 4 else { return }
        commitSurfaceSize(size)
        #endif
    }

    private func commitSurfaceSize(_ size: CGSize) {
        #if targetEnvironment(macCatalyst)
        fittedSurface = size
        core.beginRefit { [weak self] in
            self?.applyDrawableSize(size)
        }
        #endif
    }

    private func applyDrawableSize(_ size: CGSize) {
        #if targetEnvironment(macCatalyst)
        let metal = displayLayer
        let scale = max(metal.contentsScale, 1)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        // The drag scales a wrapper around this layer. Drop that scale in the same transaction
        // as the new drawable so the stretched picture and the rebuilt one occupy the same rect.
        if metal.superlayer?.name == LayerHostScaleName {
            metal.superlayer?.transform = CATransform3DIdentity
            metal.superlayer?.anchorPoint = .zero
            metal.superlayer?.frame = CGRect(origin: .zero, size: size)
        }
        metal.transform = CATransform3DIdentity
        metal.anchorPoint = .zero
        metal.frame = CGRect(origin: .zero, size: size)
        metal.forceDrawableSize(CGSize(width: size.width * scale, height: size.height * scale))
        CATransaction.commit()
        #endif
    }

    /// mpv's own view of the session, for the stats overlay.
    func stats() -> MPVStats {
        core.stats()
    }

    func stop() {
        core.shutdown()
    }
}

/// Owns the mpv handle off the main actor. mpv's client API is thread-safe; events are drained on
/// one serial queue and handed out through `onEvent`.
private final class MPVCore: @unchecked Sendable {
    var onEvent: @Sendable (MPVPlayback.Event) -> Void = { _ in }

    private let queue = DispatchQueue(label: "app.zelefin.mpv", qos: .userInitiated)
    private var handle: OpaquePointer?
    /// mpv keeps a raw pointer to the layer (`wid`), so the layer must outlive the core.
    private let layer: MPVVideoLayer
    private var pendingSubtitles: [ExternalSubtitleSidecar] = []
    /// Rewritten subtitle files that weren't showing at the time.
    private var staleSubtitles: Set<String> = []
    private var sawFirstFrame = false
    private var lastReportedTime: Double = -1
    private var isShutDown = false
    /// A resize landed before the first frame. Rebuild once that frame exists, against the drawable
    /// size already applied on the main thread.
    private var refitAfterFirstFrame = false

    private static var isTV: Bool {
        #if os(tvOS)
        true
        #else
        false
        #endif
    }

    private static var isSimulator: Bool {
        #if targetEnvironment(simulator)
        true
        #else
        false
        #endif
    }

    /// The third-party RDNA4 driver for Hackintosh Macs never puts an HDR swapchain on screen: the
    /// sound plays over a black window. There the layer stays SDR and mpv tone-maps into it.
    private static var showsHDR: Bool {
        #if targetEnvironment(macCatalyst)
        guard let device = MTLCreateSystemDefaultDevice() else { return true }
        return !NSStringFromClass(type(of: device as AnyObject)).contains("RDNA4")
        #else
        true
        #endif
    }

    private enum Observed: UInt64 {
        case timePos = 1, duration, pause, pausedForCache, seeking, eofReached, trackCount, aid, sid, width, height
    }

    init(layer: MPVVideoLayer) throws {
        self.layer = layer
        guard let handle = mpv_create() else { throw ZelefinError.playbackEngineUnavailable }
        self.handle = handle

        var wid = Int64(Int(bitPattern: Unmanaged.passUnretained(layer).toOpaque()))
        mpv_set_option(handle, "wid", MPV_FORMAT_INT64, &wid)
        #if targetEnvironment(macCatalyst)
        let output: [(String, String)] = [
            ("vo", "gpu-next"),
            ("gpu-api", "vulkan"),
            ("gpu-context", "moltenvk"),
            ("hwdec", "videotoolbox"),
        ]
        #else
        let output: [(String, String)] = [
            ("vo", "avfoundation"),
            // On a device, subtitles are drawn into the frames so they also show in Picture in
            // Picture. Core Image can't composite the simulator's software-decoded frames, so the
            // simulator keeps mpv's separate subtitle overlay and decodes in software.
            //
            // Not on Apple TV: compositing runs every frame that carries a subtitle through Core Image, which
            // re-renders it in another colour space than the untouched frames, so on an HDR title the whole
            // picture changed brightness each time a subtitle came and went. Apple TV has no Picture in Picture to
            // need it, so the subtitles stay a separate overlay and the video frames are never touched.
            ("avfoundation-composite-osd", Self.isSimulator || Self.isTV ? "no" : "yes"),
            ("hwdec", Self.isSimulator ? "no" : "videotoolbox"),
        ]
        #endif
        let options: [(String, String)] = output + [
            ("hwdec-codecs", "all"),
            ("hwdec-software-fallback", "yes"),
            ("target-colorspace-hint", Self.showsHDR ? "yes" : "no"),
            ("ao", "audiounit"),
            // Without it the audiounit output re-sets the session with mixWithOthers, and iOS never
            // lists a mixable app as Now Playing: no Lock Screen or Control Center controls.
            ("audio-exclusive", "yes"),
            ("keep-open", "yes"),
            ("idle", "yes"),
            ("input-default-bindings", "no"),
            ("input-vo-keyboard", "no"),
            ("ytdl", "no"),
            ("terminal", "no"),
            ("msg-level", "all=warn"),
            ("cache", "yes"),
            ("demuxer-max-bytes", "150MiB"),
            ("demuxer-max-back-bytes", "50MiB"),
            ("sub-auto", "no"),
            ("subs-fallback", "yes"),
            ("sub-scale-with-window", "no"),
            ("sub-use-margins", "no"),
            ("embeddedfonts", "yes"),
        ]
        for (name, value) in options {
            mpv_set_option_string(handle, name, value)
        }
        guard mpv_initialize(handle) >= 0 else {
            mpv_terminate_destroy(handle)
            self.handle = nil
            throw ZelefinError.playbackEngineUnavailable
        }

        observe("time-pos", MPV_FORMAT_DOUBLE, .timePos)
        observe("duration", MPV_FORMAT_DOUBLE, .duration)
        observe("pause", MPV_FORMAT_FLAG, .pause)
        observe("paused-for-cache", MPV_FORMAT_FLAG, .pausedForCache)
        observe("seeking", MPV_FORMAT_FLAG, .seeking)
        observe("eof-reached", MPV_FORMAT_FLAG, .eofReached)
        observe("track-list/count", MPV_FORMAT_INT64, .trackCount)
        observe("aid", MPV_FORMAT_STRING, .aid)
        observe("sid", MPV_FORMAT_STRING, .sid)
        observe("video-params/dw", MPV_FORMAT_INT64, .width)
        observe("video-params/dh", MPV_FORMAT_INT64, .height)

        mpv_set_wakeup_callback(handle, { context in
            guard let context else { return }
            Unmanaged<MPVCore>.fromOpaque(context).takeUnretainedValue().drainSoon()
        }, Unmanaged.passUnretained(self).toOpaque())
    }

    deinit {
        if let handle {
            mpv_set_wakeup_callback(handle, nil, nil)
            mpv_terminate_destroy(handle)
        }
    }

    func load(_ source: MPVPlayback.Source) {
        queue.async { [self] in
            guard let handle, !isShutDown else { return }
            pendingSubtitles = source.externalSubtitles
            sawFirstFrame = false
            mpv_set_option_string(handle, "http-header-fields", Self.headerList(source.headers))
            if let start = source.startPosition, start > 0 {
                mpv_set_option_string(handle, "start", String(format: "%.3f", start))
            } else {
                mpv_set_option_string(handle, "start", "none")
            }
            let target = source.url.isFileURL ? source.url.path : source.url.absoluteString
            runCommand(handle, ["loadfile", target, "replace"])
        }
    }

    func command(_ args: [String]) {
        queue.async { [self] in
            guard let handle, !isShutDown else { return }
            runCommand(handle, args)
        }
    }

    func values(of names: [String]) async -> [String: String] {
        await withCheckedContinuation { continuation in
            queue.async { [self] in
                var found: [String: String] = [:]
                if let handle, !isShutDown {
                    for name in names {
                        guard let value = mpv_get_property_string(handle, name) else { continue }
                        found[name] = String(cString: value)
                        mpv_free(value)
                    }
                }
                continuation.resume(returning: found)
            }
        }
    }

    func setString(_ name: String, _ value: String) {
        queue.async { [self] in
            guard let handle, !isShutDown else { return }
            mpv_set_property_string(handle, name, value)
        }
    }

    func setFlag(_ name: String, _ value: Bool) {
        setString(name, value ? "yes" : "no")
    }

    /// Read on the core's queue so a read can never race `mpv_terminate_destroy`.
    func stats() -> MPVStats {
        queue.sync { [self] in
            guard let handle, !isShutDown else { return MPVStats() }
            func text(_ name: String) -> String? { stringProperty(handle, name) }
            func number(_ name: String) -> Double? {
                var value: Double = 0
                return mpv_get_property(handle, name, MPV_FORMAT_DOUBLE, &value) >= 0 ? value : nil
            }
            return MPVStats(
                videoCodec: text("video-format"),
                videoCodecDescription: text("video-codec"),
                width: intProperty(handle, "video-params/w"),
                height: intProperty(handle, "video-params/h"),
                displayWidth: intProperty(handle, "dwidth"),
                displayHeight: intProperty(handle, "dheight"),
                frameRate: number("container-fps"),
                estimatedFrameRate: number("estimated-vf-fps"),
                videoBitrate: number("video-bitrate"),
                pixelFormat: text("video-params/pixelformat"),
                hardwarePixelFormat: text("video-params/hw-pixelformat"),
                primaries: text("video-params/primaries"),
                transfer: text("video-params/gamma"),
                colorMatrix: text("video-params/colormatrix"),
                container: text("file-format"),
                hardwareDecoder: text("hwdec-current"),
                videoOutput: text("current-vo"),
                audioOutput: text("current-ao"),
                audioCodec: text("audio-codec-name"),
                audioCodecDescription: text("audio-codec"),
                audioChannels: text("audio-params/channels"),
                audioSampleRate: intProperty(handle, "audio-params/samplerate"),
                audioBitrate: number("audio-bitrate"),
                audioLanguage: text("current-tracks/audio/lang"),
                audioTitle: text("current-tracks/audio/title"),
                subtitleCodec: text("current-tracks/sub/codec"),
                subtitleLanguage: text("current-tracks/sub/lang"),
                subtitleTitle: text("current-tracks/sub/title"),
                cacheSeconds: number("demuxer-cache-duration"),
                cacheSpeed: number("cache-speed"),
                droppedFrames: intProperty(handle, "frame-drop-count"),
                decoderDroppedFrames: intProperty(handle, "decoder-frame-drop-count"),
                avSync: number("avsync"),
                isBuffering: text("paused-for-cache") == "yes",
                isSeeking: text("seeking") == "yes"
            )
        }
    }

    /// Turns the picture off, lets the caller set the drawable on the main thread, then builds the
    /// output again. Doing that on every drag frame is what made resizing stall.
    func beginRefit(then applyDrawable: @escaping @MainActor () -> Void) {
        queue.async { [self] in
            guard !isShutDown else { return }
            let rebuildNow = sawFirstFrame
            if rebuildNow, let handle {
                mpv_set_property_string(handle, "vid", "no")
            } else {
                refitAfterFirstFrame = true
            }
            Task { @MainActor in
                applyDrawable()
                if rebuildNow {
                    self.finishRefit()
                }
            }
        }
    }

    func finishRefit() {
        queue.async { [self] in
            guard let handle, !isShutDown, sawFirstFrame else { return }
            mpv_set_property_string(handle, "vid", "auto")
        }
    }

    func shutdown() {
        queue.async { [self] in
            guard let handle, !isShutDown else { return }
            isShutDown = true
            mpv_set_wakeup_callback(handle, nil, nil)
            runCommand(handle, ["stop"])
            mpv_terminate_destroy(handle)
            self.handle = nil
        }
    }

    // MARK: - Events

    private func drainSoon() {
        queue.async { [self] in drain() }
    }

    private func drain() {
        guard let handle, !isShutDown else { return }
        while let event = mpv_wait_event(handle, 0), event.pointee.event_id != MPV_EVENT_NONE {
            process(event.pointee, on: handle)
            if isShutDown { return }
        }
    }

    private func process(_ event: mpv_event, on handle: OpaquePointer) {
        switch event.event_id {
        case MPV_EVENT_PROPERTY_CHANGE:
            guard let data = event.data else { return }
            propertyChanged(data.assumingMemoryBound(to: mpv_event_property.self).pointee,
                            id: event.reply_userdata, on: handle)
        case MPV_EVENT_FILE_LOADED:
            addPendingSubtitles(on: handle)
            publishTracks(on: handle)
        case MPV_EVENT_PLAYBACK_RESTART:
            if !sawFirstFrame {
                sawFirstFrame = true
                onEvent(.firstFrame)
                if refitAfterFirstFrame {
                    refitAfterFirstFrame = false
                    mpv_set_property_string(handle, "vid", "no")
                    mpv_set_property_string(handle, "vid", "auto")
                }
            }
            onEvent(.buffering(false))
        case MPV_EVENT_END_FILE:
            guard let data = event.data else { return }
            let end = data.assumingMemoryBound(to: mpv_event_end_file.self).pointee
            if end.reason == MPV_END_FILE_REASON_ERROR {
                let message = String(cString: mpv_error_string(end.error))
                onEvent(.failed("mpv could not play this stream (\(message))."))
            }
        default:
            break
        }
    }

    private func propertyChanged(_ property: mpv_event_property, id: UInt64, on handle: OpaquePointer) {
        guard let observed = Observed(rawValue: id) else { return }
        switch observed {
        case .timePos:
            guard let seconds = double(property), seconds.isFinite else { return }
            // time-pos moves every frame; the player only needs a few updates a second.
            guard abs(seconds - lastReportedTime) >= 0.2 else { return }
            lastReportedTime = seconds
            onEvent(.time(seconds))
        case .duration:
            if let seconds = double(property), seconds.isFinite, seconds > 0 { onEvent(.duration(seconds)) }
        case .pause:
            onEvent(.paused(flag(property) ?? false))
        case .pausedForCache, .seeking:
            onEvent(.buffering(flag(property) ?? false))
        case .eofReached:
            if flag(property) == true { onEvent(.ended) }
        case .trackCount:
            publishTracks(on: handle)
        case .aid:
            onEvent(.audioSelected(string(property).flatMap(Int.init)))
        case .sid:
            onEvent(.subtitleSelected(string(property).flatMap(Int.init)))
        case .width, .height:
            let width = intProperty(handle, "video-params/dw") ?? 0
            let height = intProperty(handle, "video-params/dh") ?? 0
            if width > 0, height > 0 { onEvent(.videoSize(CGSize(width: width, height: height))) }
        }
    }

    /// Adds a file while the title is playing, and switches to it.
    func addSubtitle(_ sidecar: ExternalSubtitleSidecar) {
        queue.async { [self] in
            guard let handle else { return }
            runCommand(handle, ["sub-add", Self.address(sidecar.url), "select", sidecar.name, sidecar.language ?? ""])
        }
    }

    func selectSubtitle(_ id: Int?) {
        queue.async { [self] in
            guard let handle, !isShutDown else { return }
            mpv_set_property_string(handle, "sid", id.map(String.init) ?? "no")
            if let id { reloadIfStale(id, on: handle) }
        }
    }

    /// Reads a rewritten subtitle file again. `sub-reload` also switches to the track, so one that
    /// isn't showing waits until it is picked.
    func reloadSubtitle(at url: URL) {
        queue.async { [self] in
            guard let handle, !isShutDown else { return }
            staleSubtitles.insert(Self.address(url))
            if let id = intProperty(handle, "sid") { reloadIfStale(id, on: handle) }
        }
    }

    private func reloadIfStale(_ id: Int, on handle: OpaquePointer) {
        guard !staleSubtitles.isEmpty,
              let file = stringProperty(handle, "current-tracks/sub/external-filename"),
              staleSubtitles.remove(file) != nil else { return }
        runCommand(handle, ["sub-reload", String(id)])
    }

    static func decodeAudio(url: URL, headers: [String: String], track: Int?, starts: [Double]) -> [SubtitleTiming.SpeechWindow] {
        MPVAudioSampler.windows(address: address(url), headers: headerList(headers), track: track, starts: starts)
    }

    /// A file on this device goes in as a plain path, spaces and all.
    private static func address(_ url: URL) -> String {
        url.isFileURL ? url.path(percentEncoded: false) : url.absoluteString
    }

    private func addPendingSubtitles(on handle: OpaquePointer) {
        let sidecars = pendingSubtitles
        pendingSubtitles = []
        for sidecar in sidecars {
            // "auto" adds the track without switching to it; Zelefin picks the track afterwards.
            let result = runCommand(handle, ["sub-add", Self.address(sidecar.url), "auto", sidecar.name, sidecar.language ?? ""])
            ZelefinLog.info("Subtitle", "Added \"\(sidecar.name)\": \(result < 0 ? String(cString: mpv_error_string(result)) : "ok")")
        }
    }

    private func publishTracks(on handle: OpaquePointer) {
        let count = intProperty(handle, "track-list/count") ?? 0
        var tracks: [MPVPlayback.Track] = []
        for index in 0..<max(0, count) {
            let prefix = "track-list/\(index)/"
            let kind: MPVPlayback.Track.Kind
            switch stringProperty(handle, prefix + "type") {
            case "audio": kind = .audio
            case "sub": kind = .subtitle
            default: continue
            }
            guard let id = intProperty(handle, prefix + "id") else { continue }
            tracks.append(MPVPlayback.Track(
                id: id,
                kind: kind,
                streamIndex: intProperty(handle, prefix + "ff-index"),
                language: stringProperty(handle, prefix + "lang"),
                title: stringProperty(handle, prefix + "title"),
                codec: stringProperty(handle, prefix + "codec"),
                channels: intProperty(handle, prefix + "demux-channel-count"),
                isExternal: stringProperty(handle, prefix + "external") == "yes",
                isDefault: stringProperty(handle, prefix + "default") == "yes",
                isForced: stringProperty(handle, prefix + "forced") == "yes"
            ))
        }
        onEvent(.tracks(tracks))
    }

    // MARK: - mpv helpers

    private func observe(_ name: String, _ format: mpv_format, _ id: Observed) {
        guard let handle else { return }
        mpv_observe_property(handle, id.rawValue, name, format)
    }

    @discardableResult
    private func runCommand(_ handle: OpaquePointer, _ args: [String]) -> Int32 {
        var cStrings = args.map { strdup($0) }
        cStrings.append(nil)
        defer { cStrings.forEach { free($0) } }
        return cStrings.withUnsafeMutableBufferPointer { buffer in
            buffer.baseAddress?.withMemoryRebound(to: UnsafePointer<CChar>?.self, capacity: buffer.count) {
                mpv_command(handle, $0)
            } ?? -1
        }
    }

    private func stringProperty(_ handle: OpaquePointer, _ name: String) -> String? {
        guard let raw = mpv_get_property_string(handle, name) else { return nil }
        defer { mpv_free(raw) }
        let value = String(cString: raw)
        return value.isEmpty ? nil : value
    }

    private func intProperty(_ handle: OpaquePointer, _ name: String) -> Int? {
        var value: Int64 = 0
        guard mpv_get_property(handle, name, MPV_FORMAT_INT64, &value) >= 0 else { return nil }
        return Int(value)
    }

    private func double(_ property: mpv_event_property) -> Double? {
        guard property.format == MPV_FORMAT_DOUBLE, let data = property.data else { return nil }
        return data.assumingMemoryBound(to: Double.self).pointee
    }

    private func flag(_ property: mpv_event_property) -> Bool? {
        guard property.format == MPV_FORMAT_FLAG, let data = property.data else { return nil }
        return data.assumingMemoryBound(to: Int32.self).pointee != 0
    }

    private func string(_ property: mpv_event_property) -> String? {
        guard property.format == MPV_FORMAT_STRING, let data = property.data,
              let pointer = data.assumingMemoryBound(to: UnsafePointer<CChar>?.self).pointee else { return nil }
        return String(cString: pointer)
    }

    /// mpv's list syntax: entries separated by commas, so a comma inside a value is escaped.
    static func headerList(_ headers: [String: String]) -> String {
        headers
            .sorted { $0.key < $1.key }
            .map { "\($0.key): \($0.value)".replacingOccurrences(of: ",", with: "\\,") }
            .joined(separator: ",")
    }
}

extension MPVPlayback {
    /// Listens to stretches of a file's audio away from the player. `track` is mpv's own audio number.
    nonisolated static func listen(url: URL, headers: [String: String], track: Int?, starts: [Double]) async -> [SubtitleTiming.SpeechWindow] {
        let work = Task.detached(priority: .utility) {
            MPVCore.decodeAudio(url: url, headers: headers, track: track, starts: starts)
        }
        return await withTaskCancellationHandler { await work.value } onCancel: { work.cancel() }
    }
}

/// A second mpv with no picture that writes audio out as fast as it decodes.
private enum MPVAudioSampler {
    static func windows(address: String, headers: String, track: Int?, starts: [Double]) -> [SubtitleTiming.SpeechWindow] {
        guard let handle = mpv_create() else { return [] }
        let file = URL.temporaryDirectory.appending(path: "speech-\(UUID().uuidString).pcm")
        defer {
            mpv_terminate_destroy(handle)
            try? FileManager.default.removeItem(at: file)
        }
        // Never let this one reach the speakers.
        guard mpv_set_option_string(handle, "ao", "pcm") >= 0,
              mpv_set_option_string(handle, "ao-pcm-file", file.path(percentEncoded: false)) >= 0 else { return [] }
        let options: [(String, String)] = [
            ("vo", "null"), ("vid", "no"), ("sid", "no"), ("sub-auto", "no"), ("audio-file-auto", "no"),
            ("cover-art-auto", "no"), ("aid", track.map(String.init) ?? "auto"),
            ("ao-pcm-waveheader", "no"),
            ("audio-format", "s16"), ("audio-samplerate", String(SubtitleTiming.sampleRate)), ("audio-channels", "mono"),
            ("idle", "yes"), ("keep-open", "no"), ("hr-seek", "yes"), ("terminal", "no"), ("msg-level", "all=no"),
            // Only as much of the file as each stretch needs.
            ("cache", "no"), ("demuxer-readahead-secs", "0.5"), ("demuxer-max-bytes", "8MiB"),
            ("demuxer-max-back-bytes", "0"), ("network-timeout", "10"), ("http-header-fields", headers),
        ]
        for (name, value) in options { mpv_set_option_string(handle, name, value) }
        guard mpv_initialize(handle) >= 0 else { return [] }

        var windows: [SubtitleTiming.SpeechWindow] = []
        let giveUp = Date.now.addingTimeInterval(150)
        for start in starts {
            guard !Task.isCancelled, Date.now < giveUp else { break }
            try? FileManager.default.removeItem(at: file)
            // Each stretch is opened afresh, since audio seeks in one sitting drift a little every time.
            mpv_set_property_string(handle, "start", String(format: "%.3f", start))
            mpv_set_property_string(handle, "end", String(format: "%.3f", start + SubtitleTiming.windowLength))
            let command = strdup("loadfile"), target = strdup(address)
            var arguments: [UnsafePointer<CChar>?] = [UnsafePointer(command), UnsafePointer(target), nil]
            let loaded = mpv_command(handle, &arguments)
            free(command)
            free(target)
            guard loaded >= 0,
                  waitForEnd(handle, until: min(giveUp, Date.now.addingTimeInterval(25))) else { break }
            guard let data = try? Data(contentsOf: file), data.count >= SubtitleTiming.sampleRate * 30 else { continue }
            let samples = data.withUnsafeBytes { raw in
                (0..<raw.count / 2).map { Int16(littleEndian: raw.loadUnaligned(fromByteOffset: $0 * 2, as: Int16.self)) }
            }
            windows.append(.init(start: start, envelope: SubtitleTiming.envelope(samples)))
        }
        return windows
    }

    private static func waitForEnd(_ handle: OpaquePointer, until deadline: Date) -> Bool {
        while !Task.isCancelled, Date.now < deadline {
            guard let event = mpv_wait_event(handle, 0.25)?.pointee else { return false }
            guard event.event_id == MPV_EVENT_END_FILE, let data = event.data else { continue }
            switch data.assumingMemoryBound(to: mpv_event_end_file.self).pointee.reason {
            case MPV_END_FILE_REASON_REDIRECT: continue
            case MPV_END_FILE_REASON_EOF: return true
            default: return false
            }
        }
        return false
    }
}

/// A snapshot of mpv properties; nil where mpv has no value yet (before the first frame, audio-only).
struct MPVStats: Equatable, Sendable {
    var videoCodec: String?
    var videoCodecDescription: String?
    var width: Int?
    var height: Int?
    var displayWidth: Int?
    var displayHeight: Int?
    var frameRate: Double?
    var estimatedFrameRate: Double?
    var videoBitrate: Double?
    var pixelFormat: String?
    var hardwarePixelFormat: String?
    var primaries: String?
    var transfer: String?
    var colorMatrix: String?
    var container: String?
    var hardwareDecoder: String?
    var videoOutput: String?
    var audioOutput: String?
    var audioCodec: String?
    var audioCodecDescription: String?
    var audioChannels: String?
    var audioSampleRate: Int?
    var audioBitrate: Double?
    var audioLanguage: String?
    var audioTitle: String?
    var subtitleCodec: String?
    var subtitleLanguage: String?
    var subtitleTitle: String?
    var cacheSeconds: Double?
    var cacheSpeed: Double?
    var droppedFrames: Int?
    var decoderDroppedFrames: Int?
    var avSync: Double?
    var isBuffering = false
    var isSeeking = false

    /// "HDR10", "HLG" or "SDR" from the transfer function mpv reports, with the primaries.
    var rangeLabel: String {
        guard let transfer else { return "—" }
        let range: String
        switch transfer.lowercased() {
        case "pq": range = "HDR10 (PQ)"
        case "hlg": range = "HLG"
        default: range = "SDR"
        }
        guard let primaries else { return range }
        return "\(range) · \(primaries.uppercased())"
    }

    /// mpv reports channel layouts like "5.1(side)"; the side/back detail means nothing to a viewer.
    var channelLabel: String? {
        guard let audioChannels else { return nil }
        let layout = audioChannels.components(separatedBy: "(").first ?? audioChannels
        switch layout {
        case "mono": return "Mono"
        case "stereo": return "Stereo"
        default: return layout
        }
    }
}

/// Maps between Jellyfin's stream numbers and mpv's per-type track ids.
enum MPVTrackMatch {
    /// The mpv track for Jellyfin's pick: by stream index for a file played as-is, else by language.
    static func track(
        for jellyfinIndex: Int?,
        language: String?,
        in tracks: [MPVPlayback.Track],
        kind: MPVPlayback.Track.Kind,
        externalSubtitles: [ExternalSubtitleSidecar] = [],
        embeddedStreamIndices: [Int] = []
    ) -> MPVPlayback.Track? {
        let candidates = tracks.filter { $0.kind == kind }
        if let jellyfinIndex,
           let exact = candidates.first(where: {
               !$0.isExternal && serverIndex(forFileStream: $0.streamIndex, embeddedStreamIndices: embeddedStreamIndices) == jellyfinIndex
           }) {
            return exact
        }
        if kind == .subtitle, let jellyfinIndex,
           let ordinal = externalSubtitles.firstIndex(where: { $0.streamIndex == jellyfinIndex }) {
            let externals = candidates.filter(\.isExternal).sorted { $0.id < $1.id }
            if externals.indices.contains(ordinal) {
                return externals[ordinal]
            }
        }
        guard let wanted = NativeLanguage.alpha2(language) else { return nil }
        return candidates.first { NativeLanguage.alpha2($0.language) == wanted }
    }

    /// The server's stream index for a stream inside the file. mpv counts only the file's own
    /// streams, but the server also numbers sidecar subtitles, usually ahead of them, so the nth
    /// stream in the file is the nth embedded entry of the server's list. Without that list the
    /// numbers are taken as equal.
    static func serverIndex(forFileStream fileIndex: Int?, embeddedStreamIndices: [Int]) -> Int? {
        guard let fileIndex else { return nil }
        guard !embeddedStreamIndices.isEmpty else { return fileIndex }
        return embeddedStreamIndices.indices.contains(fileIndex) ? embeddedStreamIndices[fileIndex] : fileIndex
    }

    /// Maps an mpv subtitle (including sidecars from `sub-add`) back to Jellyfin's stream index.
    static func jellyfinSubtitleIndex(
        for track: MPVPlayback.Track,
        in plan: PlaybackPlan,
        mpvTracks: [MPVPlayback.Track],
        embeddedStreamIndices: [Int] = []
    ) -> Int? {
        // A file kept on this device has no number on the server.
        if track.isExternal, track.title?.hasPrefix("On Device: ") == true { return nil }
        if !track.isExternal, let index = serverIndex(forFileStream: track.streamIndex, embeddedStreamIndices: embeddedStreamIndices) {
            return index
        }
        if track.isExternal {
            let externals = mpvTracks
                .filter { $0.kind == .subtitle && $0.isExternal }
                .sorted { $0.id < $1.id }
            if let ordinal = externals.firstIndex(where: { $0.id == track.id }),
               plan.externalSubtitles.indices.contains(ordinal) {
                return plan.externalSubtitles[ordinal].streamIndex
            }
        }
        if let match = plan.subtitleTracks.first(where: {
            NativeLanguage.alpha2($0.language) == NativeLanguage.alpha2(track.language)
                && ($0.title == (track.title ?? $0.title) || (track.title?.isEmpty ?? true))
        }) {
            return match.id
        }
        return plan.subtitleTracks.first {
            NativeLanguage.alpha2($0.language) == NativeLanguage.alpha2(track.language)
        }?.id
    }

    static func title(for track: MPVPlayback.Track) -> String {
        var parts: [String] = []
        if let name = NativeLanguage.displayName(track.language) {
            parts.append(name)
        }
        if let title = track.title?.trimmingCharacters(in: .whitespaces), !title.isEmpty,
           !parts.contains(where: { $0.caseInsensitiveCompare(title) == .orderedSame }),
           !(track.isForced && title.caseInsensitiveCompare("Forced") == .orderedSame) {
            parts.append(title)
        }
        if parts.isEmpty { parts.append(track.kind == .audio ? "Track \(track.id)" : "Subtitle \(track.id)") }
        var detail: [String] = []
        if let codec = track.codec { detail.append(codecLabel(codec)) }
        if let channels = track.channels, track.kind == .audio { detail.append(channelLabel(channels)) }
        if track.isForced { detail.append("Forced") }
        if track.isExternal { detail.append("External") }
        return ([parts.joined(separator: " · ")] + (detail.isEmpty ? [] : [detail.joined(separator: " ")]))
            .joined(separator: " — ")
    }

    private static func codecLabel(_ codec: String) -> String {
        switch codec.lowercased() {
        case "subrip", "srt": "SRT"
        case "ass", "ssa": "ASS"
        case "hdmv_pgs_subtitle", "pgssub": "PGS"
        case "dvd_subtitle", "dvdsub": "VobSub"
        case "webvtt": "WebVTT"
        case "mov_text": "Text"
        case "eac3": "E-AC-3"
        case "ac3": "AC-3"
        case "truehd": "TrueHD"
        case "dts": "DTS"
        default: codec.uppercased()
        }
    }

    private static func channelLabel(_ channels: Int) -> String {
        switch channels {
        case 1: "Mono"
        case 2: "Stereo"
        case 6: "5.1"
        case 8: "7.1"
        default: "\(channels)ch"
        }
    }
}

/// Jellyfin tags tracks with ISO 639-2 codes ("jpn"); mpv and AVFoundation use BCP 47 ("ja").
enum NativeLanguage {
    static func alpha2(_ code: String?) -> String? {
        guard let code, !code.isEmpty, code.lowercased() != "und" else { return nil }
        let base = (code.split(whereSeparator: { $0 == "-" || $0 == "_" }).first.map(String.init) ?? code).lowercased()
        let terminology = bibliographic[base] ?? base
        return Locale.LanguageCode(terminology).identifier(.alpha2) ?? (base.count == 2 ? base : nil)
    }

    /// ISO 639-2/B codes Jellyfin and Emby still write ("ger"), which `Locale` only knows in their
    /// terminology form ("deu").
    private static let bibliographic: [String: String] = [
        "alb": "sqi", "arm": "hye", "baq": "eus", "bur": "mya", "chi": "zho", "cze": "ces", "dut": "nld",
        "fre": "fra", "geo": "kat", "ger": "deu", "gre": "ell", "ice": "isl", "mac": "mkd", "mao": "mri",
        "may": "msa", "per": "fas", "rum": "ron", "slo": "slk", "tib": "bod", "wel": "cym",
    ]

    static func displayName(_ code: String?) -> String? {
        guard let alpha2 = alpha2(code) else { return nil }
        return Locale.current.localizedString(forLanguageCode: alpha2)
    }
}
