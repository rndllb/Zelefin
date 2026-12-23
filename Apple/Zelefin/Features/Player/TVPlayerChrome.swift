#if os(tvOS)
import GameController
import SwiftUI

/// Focus-first Apple TV playback chrome for MPV and native. Living-room transport,
/// scrubber, skip CTA, and track panels — not the phone overlay.
struct TVPlayerChrome: View {
    @AppStorage(AudioAdjustments.delayKey) private var audioDelay = 0.0
    @AppStorage(AudioAdjustments.reduceLoudKey) private var reduceLoud = false
    @AppStorage(AudioAdjustments.boostVoicesKey) private var boostVoices = false
    var model: PlayerModel
    let title: String
    var episodeLine: String? = nil
    var quality: PlaybackQuality
    var versions: [MediaVersion] = []
    var selectedVersionID: String? = nil
    var onClose: () -> Void
    var onQualityChange: (PlaybackQuality) -> Void
    var onVersionChange: (String) -> Void
    var onAudioChange: (Int) -> Void
    var onSubtitleChange: (Int?) -> Void
    var onSkipCinema: (() -> Void)? = nil
    var onNext: (() -> Void)? = nil

    private enum FocusTarget: Hashable {
        case surface
        case skipBack
        case playPause
        case skipForward
        case scrubber
        case audio
        case subtitles
        case more
        case fill
        case nextEpisode
        case close
        case skipCTA
        case panelRow(Int)
    }

    private enum Panel: Equatable {
        case none
        case audio
        case subtitles
        case more
        case speed
        case chapters
        case version
        case quality
        case audioAdjust
    }

    @Environment(SessionStore.self) private var session
    @FocusState private var focused: FocusTarget?
    @State private var controlsVisible = true
    @State private var panel: Panel = .none
    /// Where the latest presses have asked to be. Shown while they are fresh, then playback takes over.
    @State private var seekTarget: TimeInterval?
    /// Where playback was when this run of presses began, for the +/- readout.
    @State private var seekOrigin: TimeInterval = 0
    /// Left or right with the controls hidden brings up the timeline alone.
    @State private var seekBarOnly = false
    @State private var seekGeneration = 0
    @State private var holdSign = 0
    @State private var holdTask: Task<Void, Never>?
    @State private var hideGeneration = 0
    /// First Menu hides chrome; second leaves playback (when chrome is already hidden).
    @State private var menuWantsExit = false
    private let hideDelay: Duration = .seconds(4)
    private let tapStep: TimeInterval = 10
    private let holdStep: TimeInterval = 30
    private let holdDelay: Duration = .milliseconds(500)
    private let holdTick: Duration = .milliseconds(300)
    private let holdAcceleration = 1.2
    private let holdMaxAcceleration = 4.0

    var body: some View {
        ZStack {
            // Full-screen focus target while chrome is hidden — Select reveals controls.
            if !controlsVisible, panel == .none {
                Button {
                    revealControls()
                } label: {
                    Color.clear
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .contentShape(Rectangle())
                }
                .buttonStyle(TVPlainButtonStyle())
                .focused($focused, equals: .surface)
                .accessibilityLabel(AppLanguage.string("player.show_controls", default: "Show Controls"))
            }

            if isWaiting && !controlsVisible {
                ProgressView()
                    .tint(.white)
                    .scaleEffect(1.4)
                    .allowsHitTesting(false)
            }

            if controlsVisible || seekBarOnly {
                // The iPhone player's layout; the picture only darkens enough to read from across the room.
                VStack(spacing: 0) {
                    LinearGradient(colors: [.black.opacity(0.55), .clear], startPoint: .top, endPoint: .bottom)
                        .frame(height: 260)
                    Spacer(minLength: 0)
                    LinearGradient(colors: [.clear, .black.opacity(0.65)], startPoint: .top, endPoint: .bottom)
                        .frame(height: 300)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .ignoresSafeArea()
                .allowsHitTesting(false)
                .transition(.opacity)

                VStack(spacing: 0) {
                    if controlsVisible { topBar }
                    Spacer(minLength: 0)
                    timeline
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
                .transition(.opacity)

                // Centered on the screen rather than between the bars, as on iPhone.
                if controlsVisible {
                    transportCluster
                        .frame(maxWidth: .infinity)
                        .focusSection()
                        .transition(.opacity)
                }
            }

            if let skipTitle = skipCTATitle {
                skipCTA(skipTitle)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                    .padding(.trailing, 60)
                    .padding(.bottom, controlsVisible ? 170 : 60)
            }

            if panel != .none {
                panelChrome
            }
        }
        .focusSection()
        .defaultFocus($focused, .playPause)
        .animation(.easeInOut(duration: 0.22), value: controlsVisible)
        .animation(.easeInOut(duration: 0.2), value: panel)
        .onPlayPauseCommand {
            guard NowPlayingControls.shared.acceptPlayPause(fromSiriRemote: true) else { return }
            model.togglePlayPause()
            if model.isPaused {
                revealControls()
            } else {
                bumpHideTimer()
            }
        }
        .onExitCommand {
            handleMenu()
        }
        .onMoveCommand { direction in
            guard panel == .none else { return }
            switch direction {
            case .left, .right:
                // Left and right seek on the timeline and on a bare picture; among buttons they move focus.
                guard !controlsVisible || focused == .scrubber else { return }
                pressSeek(sign: direction == .left ? -1 : 1)
            case .up, .down:
                if !controlsVisible { revealControls() }
            @unknown default:
                break
            }
        }
        .onChange(of: model.isPaused) { _, paused in
            if paused { revealControls() }
        }
        .onChange(of: model.skipPrompt?.title) { _, title in
            if title != nil, seekTarget == nil {
                revealControls()
                focused = .skipCTA
            }
        }
        .onChange(of: focused) { _, _ in
            if controlsVisible { bumpHideTimer() }
        }
        .onChange(of: controlsVisible) { _, visible in
            if !visible { model.setControlsTop(nil) }
        }
        .task(id: seekGeneration) {
            guard seekTarget != nil, holdSign == 0 else { return }
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled, holdSign == 0 else { return }
            endSeek()
        }
        .task(id: hideTaskID) {
            await hideControlsIfPlaying()
        }
        .onAppear {
            focused = .playPause
            revealControls()
            TVRemotePad.prepare()
        }
        .onDisappear {
            stopHold()
            model.setControlsTop(nil)
        }
    }

    // MARK: - Top bar (close · title · options)

    private var topBar: some View {
        ZStack {
            titleBlock
                .padding(.horizontal, 440)
            HStack(spacing: 24) {
                // A way out that doesn't depend on the remote's Back button.
                circleButton("xmark", focus: .close, label: AppLanguage.string("common.close", default: "Close")) {
                    onClose()
                }
                Spacer(minLength: 24)
                actionCluster
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 40)
        .padding(.top, 20)
        .padding(.bottom, 24)
        .focusSection()
    }

    private var titleBlock: some View {
        VStack(spacing: 6) {
            Text(title)
                .font(.system(size: 32, weight: .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            if !detailLine.isEmpty {
                Text(detailLine)
                    .font(.system(size: 22, weight: .medium))
                    .foregroundStyle(.white.opacity(0.7))
                    .lineLimit(1)
            }
        }
        .foregroundStyle(.white)
        .shadow(color: .black.opacity(0.45), radius: 10, y: 2)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var detailLine: String {
        var parts: [String] = []
        if let episodeLine, !episodeLine.isEmpty { parts.append(episodeLine) }
        if let endsAt { parts.append("\(AppLanguage.string("player.ends_at", default: "Ends at")) \(endsAt)") }
        return parts.joined(separator: "  ·  ")
    }

    /// The clock time the title finishes at, if it keeps playing from here.
    private var endsAt: String? {
        guard model.duration > 0 else { return nil }
        let left = max(0, model.duration - (seekTarget ?? model.currentTime))
        return Date().addingTimeInterval(left).formatted(date: .omitted, time: .shortened)
    }

    // MARK: - Timeline

    private var timeline: some View {
        scrubberRow
            .overlay { seekBubble }
            .padding(.horizontal, 40)
            .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { top in
                model.setControlsTop(top)
            }
            .padding(.top, 24)
            .padding(.bottom, 24)
            .focusSection()
    }

    @ViewBuilder
    private var scrubberRow: some View {
        let shown = seekTarget ?? model.currentTime
        let duration = max(model.duration, 0.001)
        let progress = min(1, max(0, shown / duration))
        let buffered = min(1, max(progress, (shown + max(0, model.bufferedAheadSeconds)) / duration))
        let label = TVPlayerScrubberLabel(
            shown: shown,
            duration: model.duration,
            progress: progress,
            buffered: buffered,
            isSeeking: seekTarget != nil
        )

        if controlsVisible {
            Button {
                model.togglePlayPause()
                bumpHideTimer()
            } label: {
                label
            }
            .buttonStyle(TVPlainButtonStyle())
            .focused($focused, equals: .scrubber)
            .accessibilityLabel(AppLanguage.string("player.timeline", default: "Timeline"))
            .accessibilityValue(PlaybackTimeFormatting.elapsed(shown))
        } else {
            // With the controls hidden this is only a readout; the remote stays on the picture.
            label
        }
    }

    /// The preview picture and time over the handle, centered on it and kept on screen at either end.
    private var seekBubble: some View {
        GeometryReader { geo in
            if let target = seekTarget, model.duration > 0 {
                // Where the track sits inside the pill: past the elapsed label, short of the remaining one.
                let trackStart: CGFloat = 168
                let trackWidth = max(0, geo.size.width - trackStart - 188)
                let x = trackStart + trackWidth * min(1, max(0, target / model.duration))
                VStack(spacing: 10) {
                    seekPreview(at: target)
                    HStack(spacing: 12) {
                        Text(PlaybackTimeFormatting.elapsed(target))
                        if let delta = seekDelta(to: target) {
                            Text(delta).foregroundStyle(.white.opacity(0.7))
                        }
                    }
                    .font(.system(size: 30, weight: .bold).monospacedDigit())
                    .padding(.horizontal, 18)
                    .padding(.vertical, 8)
                    .background(.black.opacity(0.7), in: Capsule())
                }
                .foregroundStyle(.white)
                .frame(width: 420)
                .fixedSize(horizontal: false, vertical: true)
                .frame(height: geo.size.height, alignment: .bottom)
                .offset(x: min(max(0, x - 210), geo.size.width - 420), y: -geo.size.height - 12)
            }
        }
        .allowsHitTesting(false)
    }

    private func seekDelta(to target: TimeInterval) -> String? {
        let diff = Int((target - seekOrigin).rounded())
        guard diff != 0 else { return nil }
        let magnitude = abs(diff)
        let text = magnitude >= 60
            ? String(format: "%d:%02d", magnitude / 60, magnitude % 60)
            : "\(magnitude)s"
        return (diff > 0 ? "+" : "−") + text
    }

    @ViewBuilder
    private func seekPreview(at time: TimeInterval) -> some View {
        if let info = model.plan.trickplay,
           let url = session.library?.trickplayTileURL(itemID: model.plan.item.id, info: info, time: time) {
            TrickplayTilePreview(url: url, info: info, time: time, width: 400)
        } else if model.plan.trickplay == nil, let url = model.plan.bifPreviewURL {
            BIFFramePreview(url: url, time: time, width: 400)
        }
    }

    private var transportCluster: some View {
        HStack(spacing: 110) {
            circleButton(
                PlaybackSkipInterval.resolved(Int(PlaybackPreferences.skipBackward)).backwardSymbol,
                focus: .skipBack,
                size: 112,
                symbol: 46,
                label: String(
                    format: AppLanguage.string("player.skip_back_seconds", default: "Skip back %d seconds"),
                    Int(PlaybackPreferences.skipBackward)
                )
            ) {
                model.skip(by: -PlaybackPreferences.skipBackward)
                bumpHideTimer()
            }

            Button {
                model.togglePlayPause()
                bumpHideTimer()
            } label: {
                ZStack {
                    if model.isBuffering {
                        ProgressView()
                            .scaleEffect(1.3)
                    } else {
                        Image(systemName: model.isPaused ? "play.fill" : "pause.fill")
                            .font(.system(size: 56, weight: .regular))
                    }
                }
                .frame(width: 144, height: 144)
                .modifier(TVPlayerGlassLook(shape: Circle()))
            }
            .buttonStyle(TVPlainButtonStyle())
            .focused($focused, equals: .playPause)
            .accessibilityLabel(
                model.isBuffering
                    ? AppLanguage.string("common.loading", default: "Loading")
                    : (model.isPaused
                        ? AppLanguage.string("common.play", default: "Play")
                        : AppLanguage.string("common.pause", default: "Pause"))
            )

            circleButton(
                PlaybackSkipInterval.resolved(Int(PlaybackPreferences.skipForward)).forwardSymbol,
                focus: .skipForward,
                size: 112,
                symbol: 46,
                label: String(
                    format: AppLanguage.string("player.skip_forward_seconds", default: "Skip forward %d seconds"),
                    Int(PlaybackPreferences.skipForward)
                )
            ) {
                model.skip(by: PlaybackPreferences.skipForward)
                bumpHideTimer()
            }
        }
    }

    private var actionCluster: some View {
        HStack(spacing: 24) {
            if onNext != nil {
                circleButton("forward.end.fill", focus: .nextEpisode, label: AppLanguage.string("player.next_episode", default: "Next Episode")) {
                    onNext?()
                }
            }
            circleButton("ear", focus: .audio, label: AppLanguage.string("player.audio", default: "Audio")) {
                openPanel(.audio)
            }
            circleButton("captions.bubble", focus: .subtitles, label: AppLanguage.string("player.subtitles", default: "Subtitles")) {
                openPanel(.subtitles)
            }
            circleButton(
                model.fillsScreen ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
                focus: .fill,
                label: model.fillsScreen ? "Fit to screen" : "Fill screen"
            ) {
                model.toggleFillScreen()
                bumpHideTimer()
            }
            circleButton("ellipsis", focus: .more, label: AppLanguage.string("common.more", default: "More")) {
                openPanel(.more)
            }
        }
    }

    private func circleButton(
        _ systemImage: String,
        focus: FocusTarget,
        size: CGFloat = 72,
        symbol: CGFloat = 30,
        label: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: symbol, weight: .semibold))
                .frame(width: size, height: size)
                .modifier(TVPlayerGlassLook(shape: Circle()))
        }
        .buttonStyle(TVPlainButtonStyle())
        .focused($focused, equals: focus)
        .accessibilityLabel(label)
    }

    /// One press moves 10 seconds. Keeping it down moves in growing jumps until it is let go.
    private func pressSeek(sign: Int) {
        // A repeat from a press that is still down belongs to the hold already running.
        if holdSign == sign, TVRemotePad.sign() == sign { return }
        stopHold()
        seek(by: Double(sign) * tapStep)
        holdSign = sign
        holdTask = Task { @MainActor in
            try? await Task.sleep(for: holdDelay)
            var speed = 1.0
            while !Task.isCancelled, panel == .none, TVRemotePad.sign() == sign {
                seek(by: Double(sign) * holdStep * speed)
                speed = min(speed * holdAcceleration, holdMaxAcceleration)
                try? await Task.sleep(for: holdTick)
            }
            guard !Task.isCancelled else { return }
            holdSign = 0
            // Start the countdown that puts the preview away.
            seekGeneration &+= 1
        }
    }

    private func seek(by seconds: TimeInterval) {
        guard model.duration > 0 else { return }
        if seekTarget == nil { seekOrigin = model.currentTime }
        let target = min(model.duration, max(0, (seekTarget ?? model.currentTime) + seconds))
        seekTarget = target
        model.seek(to: target)
        if !controlsVisible { seekBarOnly = true }
        seekGeneration &+= 1
        bumpHideTimer()
    }

    private func endSeek() {
        seekTarget = nil
        seekBarOnly = false
    }

    private func stopHold() {
        holdTask?.cancel()
        holdTask = nil
        holdSign = 0
    }

    // MARK: - Skip CTA

    private var skipCTATitle: String? {
        if onSkipCinema != nil {
            return AppLanguage.string("common.skip", default: "Skip")
        }
        return model.skipPrompt?.title
    }

    private func skipCTA(_ title: String) -> some View {
        Button {
            if let onSkipCinema {
                onSkipCinema()
            } else {
                model.skipCurrentSegment()
            }
            revealControls()
        } label: {
            HStack(spacing: 12) {
                Text(title)
                    .font(.system(size: 30, weight: .bold))
                Image(systemName: "forward.fill")
                    .font(.system(size: 24, weight: .bold))
            }
            .padding(.horizontal, 40)
            .padding(.vertical, 20)
            .modifier(TVPlayerGlassLook(shape: Capsule()))
        }
        .buttonStyle(TVPlainButtonStyle())
        .focused($focused, equals: .skipCTA)
        .accessibilityLabel(title)
    }

    // MARK: - Panels

    private var panelChrome: some View {
        ZStack(alignment: .trailing) {
            Color.black.opacity(0.45)
                .ignoresSafeArea()
                .onTapGesture { closePanel() }

            VStack(alignment: .leading, spacing: 0) {
                Text(panelTitle)
                    .font(.system(size: 36, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 28)
                    .padding(.top, 28)
                    .padding(.bottom, 18)

                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        panelRows
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 28)
                }
            }
            .frame(width: 520)
            .frame(maxHeight: 720, alignment: .top)
            .background {
                let shape = RoundedRectangle(cornerRadius: 34, style: .continuous)
                shape
                    .fill(.ultraThinMaterial)
                    .overlay { shape.fill(Color.black.opacity(0.3)) }
                    .overlay { shape.strokeBorder(.white.opacity(0.22), lineWidth: 1) }
                    .shadow(color: .black.opacity(0.4), radius: 40, y: 12)
            }
            .padding(.trailing, 60)
            .padding(.top, 120)
            .focusSection()
        }
    }

    private var panelTitle: String {
        switch panel {
        case .none: ""
        case .audio: AppLanguage.string("player.audio", default: "Audio")
        case .subtitles: AppLanguage.string("player.subtitles", default: "Subtitles")
        case .more: AppLanguage.string("common.more", default: "More")
        case .speed: AppLanguage.string("player.playback_speed", default: "Playback Speed")
        case .chapters: AppLanguage.string("player.chapters", default: "Chapters")
        case .version: AppLanguage.string("player.version", default: "Version")
        case .quality: AppLanguage.string("player.quality", default: "Quality")
        case .audioAdjust: "Audio Adjustments"
        }
    }

    @ViewBuilder
    private var panelRows: some View {
        switch panel {
        case .none:
            EmptyView()
        case .audio:
            ForEach(Array(model.audioOptions.enumerated()), id: \.element.id) { index, option in
                panelChoice(
                    option.title,
                    selected: model.selectedAudioID == option.id,
                    focusIndex: index
                ) {
                    onAudioChange(option.id)
                    closePanel()
                }
            }
        case .subtitles:
            panelChoice(
                AppLanguage.string("player.subtitles_off", default: "Off"),
                selected: model.selectedSubtitleID == nil,
                focusIndex: 0
            ) {
                onSubtitleChange(nil)
                closePanel()
            }
            ForEach(Array(model.subtitleOptions.enumerated()), id: \.element.id) { index, option in
                panelChoice(
                    option.title,
                    selected: model.selectedSubtitleID == option.id,
                    focusIndex: index + 1
                ) {
                    onSubtitleChange(option.id)
                    closePanel()
                }
            }
        case .more:
            moreRows
        case .audioAdjust:
            panelChoice("Sound Earlier", selected: false, focusIndex: 0) { setAudioDelay(AudioAdjustments.delay - AudioAdjustments.delayStep) }
            panelChoice("Sound Later", selected: false, focusIndex: 1) { setAudioDelay(AudioAdjustments.delay + AudioAdjustments.delayStep) }
            panelChoice("Delay: \(AudioAdjustments.delayTitle(audioDelay)) · Reset", selected: false, focusIndex: 2) { setAudioDelay(0) }
            panelChoice("Reduce Loud Sounds (Dolby audio)", selected: reduceLoud, focusIndex: 3) {
                reduceLoud.toggle()
                model.applyAudioAdjustments(reopenAudio: true)
            }
            panelChoice("Boost Voices", selected: boostVoices, focusIndex: 4) {
                boostVoices.toggle()
                model.applyAudioAdjustments()
            }
        case .speed:
            ForEach(Array(AVKitPlaybackSpeed.options.enumerated()), id: \.offset) { index, rate in
                panelChoice(
                    AVKitPlaybackSpeed.title(rate),
                    selected: abs(model.playbackRate - rate) < 0.01,
                    focusIndex: index
                ) {
                    model.setPlaybackRate(rate)
                    closePanel()
                }
            }
        case .chapters:
            ForEach(Array(model.plan.chapters.enumerated()), id: \.element.id) { index, chapter in
                panelChoice(
                    "\(PlaybackTimeFormatting.elapsed(chapter.startTime))  \(chapter.name)",
                    selected: false,
                    focusIndex: index
                ) {
                    model.seek(to: chapter.startTime)
                    closePanel()
                }
            }
        case .version:
            ForEach(Array(versions.enumerated()), id: \.element.id) { index, version in
                panelChoice(
                    version.title,
                    selected: version.id == selectedVersionID,
                    focusIndex: index
                ) {
                    onVersionChange(version.id)
                    closePanel()
                }
            }
        case .quality:
            ForEach(Array(PlaybackQuality.allCases.enumerated()), id: \.element.id) { index, option in
                panelChoice(
                    option.title,
                    selected: option == quality,
                    focusIndex: index
                ) {
                    onQualityChange(option)
                    closePanel()
                }
            }
        }
    }

    @ViewBuilder
    private var moreRows: some View {
        panelNav(
            AppLanguage.string("player.playback_speed", default: "Playback Speed"),
            value: AVKitPlaybackSpeed.title(model.playbackRate),
            focusIndex: 0
        ) {
            panel = .speed
            focused = .panelRow(0)
        }
        if !model.plan.chapters.isEmpty {
            panelNav(
                AppLanguage.string("player.chapters", default: "Chapters"),
                value: "\(model.plan.chapters.count)",
                focusIndex: 1
            ) {
                panel = .chapters
                focused = .panelRow(0)
            }
        }
        if versions.count > 1 {
            panelNav(
                AppLanguage.string("player.version", default: "Version"),
                value: versions.first(where: { $0.id == selectedVersionID })?.title ?? "",
                focusIndex: 2
            ) {
                panel = .version
                focused = .panelRow(0)
            }
        }
        panelNav(
            AppLanguage.string("player.quality", default: "Quality"),
            value: quality.title,
            focusIndex: 3
        ) {
            panel = .quality
            focused = .panelRow(0)
        }
        panelChoice(
            model.fillsScreen
                ? AppLanguage.string("player.fit_screen", default: "Fit to Screen")
                : AppLanguage.string("player.fillcreen", default: "Fill Screen"),
            selected: false,
            focusIndex: 4
        ) {
            model.toggleFillScreen()
            closePanel()
        }
        panelChoice(
            model.showsPlaybackStats
                ? AppLanguage.string("player.hide_stats", default: "Hide Stats")
                : AppLanguage.string("player.show_stats", default: "Show Stats"),
            selected: model.showsPlaybackStats,
            focusIndex: 5
        ) {
            model.togglePlaybackStats()
            closePanel()
        }
        if model.mpv != nil {
            panelNav("Audio Adjustments", value: AudioAdjustments.delayTitle(audioDelay), focusIndex: 7) {
                panel = .audioAdjust
                focused = .panelRow(0)
            }
        }
        if let onNext {
            panelChoice(
                AppLanguage.string("player.next_episode", default: "Next Episode"),
                selected: false,
                focusIndex: 6
            ) {
                onNext()
                closePanel()
            }
        }
    }

    private func setAudioDelay(_ seconds: Double) {
        audioDelay = AudioAdjustments.snapped(seconds)
        model.applyAudioAdjustments()
    }

    private func panelChoice(
        _ title: String,
        selected: Bool,
        focusIndex: Int,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            TVPlayerPanelRow(title: title, value: nil, selected: selected, showsChevron: false)
        }
        .buttonStyle(TVPlainButtonStyle())
        .focused($focused, equals: .panelRow(focusIndex))
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func panelNav(
        _ title: String,
        value: String,
        focusIndex: Int,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            TVPlayerPanelRow(title: title, value: value, selected: false, showsChevron: true)
        }
        .buttonStyle(TVPlainButtonStyle())
        .focused($focused, equals: .panelRow(focusIndex))
        .accessibilityLabel(title)
        .accessibilityValue(value)
    }

    // MARK: - Visibility / Menu

    private var isWaiting: Bool {
        model.isBuffering || !model.hasFirstFrame
    }

    private var hideTaskID: String {
        "\(hideGeneration)-\(controlsVisible)-\(model.isPaused)-\(seekTarget != nil)-\(panel)-\(isWaiting)"
    }

    private func revealControls() {
        let wasHidden = !controlsVisible
        controlsVisible = true
        seekBarOnly = false
        menuWantsExit = false
        // Only claim focus when nothing usable is selected (e.g. chrome was hidden).
        if focused == nil || focused == .surface {
            focused = .playPause
        }
        if wasHidden {
            // The buttons don't exist until the next frame, so the claim above can fall on nothing.
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(60))
                guard controlsVisible, panel == .none, focused == nil || focused == .surface else { return }
                focused = .playPause
            }
        }
        bumpHideTimer()
    }

    private func hideControls() {
        guard panel == .none, holdSign == 0, !model.isPaused else { return }
        controlsVisible = false
        focused = .surface
        menuWantsExit = true
    }

    private func bumpHideTimer() {
        hideGeneration &+= 1
    }

    private func hideControlsIfPlaying() async {
        guard controlsVisible, !model.isPaused, holdSign == 0, panel == .none, !isWaiting else { return }
        try? await Task.sleep(for: hideDelay)
        guard !Task.isCancelled else { return }
        guard controlsVisible, !model.isPaused, holdSign == 0, panel == .none, !isWaiting else { return }
        hideControls()
    }

    private func openPanel(_ next: Panel) {
        panel = next
        revealControls()
        focused = .panelRow(0)
    }

    private func closePanel() {
        if panel == .speed || panel == .chapters || panel == .version || panel == .quality {
            panel = .more
            focused = .panelRow(0)
            return
        }
        panel = .none
        focused = .playPause
        bumpHideTimer()
    }

    /// Every state leads out: each press closes one layer, and a press with nothing left to close
    /// leaves the player. Controls that stay up (paused, or still loading) don't count as a layer.
    private func handleMenu() {
        ZelefinLog.info("Player", "Menu pressed: panel \(panel), seeking \(seekTarget != nil), controls \(controlsVisible), paused \(model.isPaused), waiting \(isWaiting)")
        if panel != .none {
            closePanel()
            return
        }
        if seekBarOnly {
            stopHold()
            endSeek()
            return
        }
        if controlsVisible, !model.isPaused, !isWaiting {
            hideControls()
            return
        }
        onClose()
    }
}

/// The iPhone timeline at TV size: elapsed · bar · remaining in one glass pill.
/// Track layers match iOS/Mac: dim base, buffered-ahead grey, then played white.
private struct TVPlayerScrubberLabel: View {
    let shown: TimeInterval
    let duration: TimeInterval
    let progress: CGFloat
    var buffered: CGFloat = 0
    let isSeeking: Bool
    @Environment(\.isFocused) private var isFocused

    private var active: Bool { isSeeking || isFocused }

    var body: some View {
        HStack(spacing: 24) {
            Text(PlaybackTimeFormatting.elapsed(shown))
                .frame(minWidth: 110, alignment: .leading)
            GeometryReader { geo in
                let trackHeight: CGFloat = active ? 14 : 8
                let x = geo.size.width * progress
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.white.opacity(0.22))
                        .frame(height: trackHeight)
                    // Cached stream ahead of (and under) the playhead.
                    Capsule()
                        .fill(Color.white.opacity(0.36))
                        .frame(width: max(trackHeight, geo.size.width * buffered), height: trackHeight)
                    Capsule()
                        .fill(Color.white)
                        .frame(width: max(trackHeight, x), height: trackHeight)
                    Circle()
                        .fill(Color.white)
                        .frame(width: active ? 32 : 0, height: active ? 32 : 0)
                        .shadow(color: .black.opacity(0.4), radius: 6, y: 2)
                        .offset(x: max(0, x - 16))
                }
                .frame(height: geo.size.height)
            }
            .frame(height: 40)
            Text(PlaybackTimeFormatting.remaining(shown, duration: duration))
                .frame(minWidth: 130, alignment: .trailing)
        }
        .font(.system(size: 26, weight: .semibold).monospacedDigit())
        .foregroundStyle(.white)
        .padding(.horizontal, 34)
        .padding(.vertical, 14)
        .modifier(TVPlayerGlass(shape: Capsule()))
        .overlay { Capsule().strokeBorder(Color.white, lineWidth: active ? 3 : 0) }
        .contentShape(Capsule())
        .scaleEffect(active ? 1.01 : 1, anchor: .center)
        .animation(.easeOut(duration: 0.16), value: active)
        .accessibilityHint(
            AppLanguage.string(
                "player.scrub_hint",
                default: "Left or Right to seek · Hold to go faster"
            )
        )
    }
}

/// The clear glass the iPhone player uses.
private struct TVPlayerGlass<S: InsettableShape>: ViewModifier {
    let shape: S

    func body(content: Content) -> some View {
        if #available(tvOS 26, *) {
            content.glassEffect(.clear, in: shape)
        } else {
            content
                .background(.ultraThinMaterial, in: shape)
                .overlay { shape.strokeBorder(.white.opacity(0.28), lineWidth: 1) }
        }
    }
}

/// Glass until the remote lands on it, then solid white and lifted, so the selection reads from across the room.
private struct TVPlayerGlassLook<S: InsettableShape>: ViewModifier {
    let shape: S
    @Environment(\.isFocused) private var isFocused

    func body(content: Content) -> some View {
        content
            .foregroundStyle(isFocused ? Color.black : Color.white)
            .tint(isFocused ? .black : .white)
            .background {
                if isFocused {
                    shape.fill(Color.white)
                } else {
                    Color.clear.modifier(TVPlayerGlass(shape: shape))
                }
            }
            .shadow(color: .black.opacity(isFocused ? 0.45 : 0), radius: isFocused ? 24 : 0, y: 8)
            .scaleEffect(isFocused ? 1.14 : 1)
            .animation(.spring(response: 0.28, dampingFraction: 0.72), value: isFocused)
    }
}

/// Whether the Siri Remote or a game controller is being held left or right right now.
@MainActor
private enum TVRemotePad {
    static func prepare() {
        for controller in GCController.controllers() {
            controller.microGamepad?.reportsAbsoluteDpadValues = true
        }
    }

    static func sign() -> Int {
        for controller in GCController.controllers() {
            if let micro = controller.microGamepad {
                if micro.dpad.left.isPressed || micro.dpad.xAxis.value < -0.5 { return -1 }
                if micro.dpad.right.isPressed || micro.dpad.xAxis.value > 0.5 { return 1 }
            }
            if let extended = controller.extendedGamepad {
                if extended.dpad.left.isPressed || extended.dpad.xAxis.value < -0.5 { return -1 }
                if extended.dpad.right.isPressed || extended.dpad.xAxis.value > 0.5 { return 1 }
            }
        }
        return 0
    }
}

/// Still-watching prompt sized for the living room; Continue is the default focus, Menu stops.
struct TVStillWatchingOverlay: View {
    let episodeCount: Int
    var onStop: () -> Void
    var onContinue: () -> Void

    private enum Focus: Hashable {
        case stop
        case continuePlaying
    }

    @FocusState private var focused: Focus?

    var body: some View {
        ZStack {
            Color.black.opacity(0.78).ignoresSafeArea()
            VStack(spacing: 28) {
                Text(AppLanguage.string("player.still_watching", default: "Are you still watching?"))
                    .font(.system(size: 44, weight: .semibold))
                    .foregroundStyle(.white)
                Text(
                    String(
                        format: AppLanguage.string(
                            "player.still_watching_body",
                            default: "You’ve auto-played %d episodes."
                        ),
                        episodeCount
                    )
                )
                .font(.system(size: 26))
                .foregroundStyle(.white.opacity(0.72))
                .multilineTextAlignment(.center)
                .frame(maxWidth: 720)

                HStack(spacing: 28) {
                    Button(action: onStop) {
                        Text(AppLanguage.string("player.stop", default: "Stop"))
                            .font(.system(size: 28, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 48)
                            .padding(.vertical, 20)
                            .background(Color.white.opacity(0.18), in: Capsule())
                            .modifier(TVLoginFocus(cornerRadius: 50))
                    }
                    .buttonStyle(TVPlainButtonStyle())
                    .focused($focused, equals: .stop)
                    .accessibilityLabel(AppLanguage.string("player.stop", default: "Stop"))

                    Button(action: onContinue) {
                        Text(AppLanguage.string("common.continue", default: "Continue"))
                            .font(.system(size: 28, weight: .semibold))
                            .foregroundStyle(.black)
                            .padding(.horizontal, 48)
                            .padding(.vertical, 20)
                            .background(Color.white, in: Capsule())
                            .modifier(TVLoginFocus(cornerRadius: 50))
                    }
                    .buttonStyle(TVPlainButtonStyle())
                    .focused($focused, equals: .continuePlaying)
                    .accessibilityLabel(AppLanguage.string("common.continue", default: "Continue"))
                }
            }
            .padding(48)
        }
        .focusSection()
        .defaultFocus($focused, .continuePlaying)
        .onExitCommand(perform: onStop)
        .onAppear { focused = .continuePlaying }
        .allowsHitTesting(true)
    }
}

/// One row in the side panel; focus paints the accent fill and flips text to black.
private struct TVPlayerPanelRow: View {
    let title: String
    var value: String?
    var selected: Bool
    var showsChevron: Bool
    @Environment(\.isFocused) private var isFocused

    var body: some View {
        HStack(spacing: 16) {
            Text(title)
                .font(.system(size: 24, weight: .semibold))
                .lineLimit(2)
            Spacer(minLength: 8)
            if let value, !value.isEmpty {
                Text(value)
                    .font(.system(size: 22, weight: .medium))
                    .opacity(0.75)
            }
            if selected {
                Image(systemName: "checkmark")
                    .font(.system(size: 22, weight: .bold))
            }
            if showsChevron {
                Image(systemName: "chevron.right")
                    .font(.system(size: 20, weight: .semibold))
                    .opacity(0.7)
            }
        }
        .foregroundStyle(isFocused ? Color.black : Color.white)
        .padding(.horizontal, 22)
        .padding(.vertical, 18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            if isFocused {
                PosterMetrics.shape
                    .fill(LinearGradient.zelefinAccentFocus)
            } else if selected {
                PosterMetrics.shape
                    .fill(Color.white.opacity(0.12))
            }
        }
    }
}
#endif
