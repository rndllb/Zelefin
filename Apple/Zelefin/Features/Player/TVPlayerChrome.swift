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

    @FocusState private var focused: FocusTarget?
    @StateObject private var scrubDpad = TVScrubDpadMonitor()
    @State private var controlsVisible = true
    @State private var panel: Panel = .none
    @State private var isScrubbing = false
    @State private var scrubTime: TimeInterval = 0
    @State private var hideGeneration = 0
    /// First Menu hides chrome; second leaves playback (when chrome is already hidden).
    @State private var menuWantsExit = false
    /// -1 left / +1 right while held; 0 when released.
    @State private var scrubHoldSign = 0
    @State private var scrubHoldTask: Task<Void, Never>?
    @State private var scrubHoldGeneration = 0
    /// Soft hold fallback when the dpad does not stream held values.
    @State private var scrubHoldHeartbeat: TimeInterval = 0
    @State private var scrubHoldUsesDpad = false

    private let hideDelay: Duration = .seconds(4)
    private let scrubStep: TimeInterval = 10
    private let scrubHoldInitialDelay: Duration = .milliseconds(280)
    private let scrubHoldTick: Duration = .milliseconds(90)
    /// Soft-hold only: keep repeating while move-command heartbeats stay fresh.
    /// Dpad / clickpad `isPressed` is polled live and does not use this timeout.
    private let scrubHoldDeadMan: TimeInterval = 0.75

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

            if controlsVisible {
                // No box: the picture darkens at the top and bottom edges, full width, so the controls float on it.
                VStack(spacing: 0) {
                    LinearGradient(colors: [.black.opacity(0.78), .black.opacity(0.4), .clear], startPoint: .top, endPoint: .bottom)
                        .frame(height: 300)
                    Spacer(minLength: 0)
                    LinearGradient(colors: [.clear, .black.opacity(0.55), .black.opacity(0.88)], startPoint: .top, endPoint: .bottom)
                        .frame(height: 420)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .ignoresSafeArea()
                .allowsHitTesting(false)
                .transition(.opacity)

                VStack(spacing: 0) {
                    titleHeader
                    Spacer(minLength: 0)
                    controlDock
                }
                .padding(.horizontal, 20)
                .transition(.opacity)
            }

            if let skipTitle = skipCTATitle {
                skipCTA(skipTitle)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                    .padding(.trailing, 60)
                    .padding(.bottom, controlsVisible ? 250 : 60)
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
            if !controlsVisible, panel == .none {
                revealControls()
                return
            }
            // Only trap directions while actively scrubbing (Select on the timeline).
            // When the scrubber is merely focused, left/right must move to neighboring buttons.
            guard panel == .none, isScrubbing else { return }
            switch direction {
            case .left, .right:
                handleScrubMove(direction)
            case .up, .down:
                // Escape hatch — leave scrub mode so dock focus works again.
                cancelScrubbing()
                focused = .playPause
            @unknown default:
                break
            }
        }
        .onChange(of: model.isPaused) { _, paused in
            if paused { revealControls() }
        }
        .onChange(of: model.skipPrompt?.title) { _, title in
            if title != nil, !isScrubbing {
                revealControls()
                focused = .skipCTA
            }
        }
        .onChange(of: focused) { _, new in
            // While scrubbing, keep the timeline selected; never steal focus otherwise.
            if isScrubbing, new != .scrubber {
                focused = .scrubber
            }
            if controlsVisible { bumpHideTimer() }
        }
        .onChange(of: controlsVisible) { _, visible in
            if !visible { model.setControlsTop(nil) }
        }
        .onChange(of: isScrubbing) { _, scrubbing in
            if !scrubbing { stopScrubHold() }
        }
        .onChange(of: scrubDpad.x) { _, x in
            handleScrubDpad(xValue: x)
        }
        .task(id: hideTaskID) {
            await hideControlsIfPlaying()
        }
        .onAppear {
            focused = .playPause
            revealControls()
            scrubDpad.start()
        }
        .onDisappear {
            stopScrubHold()
            scrubDpad.stop()
            model.setControlsTop(nil)
        }
    }

    // MARK: - Title (read-only; actions live in the dock)

    private var titleHeader: some View {
        HStack(alignment: .top, spacing: 40) {
            VStack(alignment: .leading, spacing: 10) {
                Text(title)
                    .font(.system(size: 50, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .shadow(color: .black.opacity(0.5), radius: 12, y: 3)
                if let episodeLine, !episodeLine.isEmpty {
                    HStack(spacing: 12) {
                        Capsule()
                            .fill(accent)
                            .frame(width: 6, height: 28)
                        Text(episodeLine)
                            .font(.system(size: 28, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.85))
                            .lineLimit(1)
                    }
                }
            }
            Spacer(minLength: 24)
            if let endsAt {
                VStack(alignment: .trailing, spacing: 2) {
                    Text(AppLanguage.string("player.ends_at", default: "Ends at"))
                        .font(.system(size: 20, weight: .medium))
                        .foregroundStyle(.white.opacity(0.6))
                    Text(endsAt)
                        .font(.system(size: 34, weight: .semibold).monospacedDigit())
                        .foregroundStyle(.white)
                }
                .shadow(color: .black.opacity(0.5), radius: 10, y: 2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 40)
        .padding(.top, 28)
        .padding(.bottom, 90)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var accent: Color { AccentPreferences.current }

    /// The clock time the title finishes at, if it keeps playing from here.
    private var endsAt: String? {
        guard model.duration > 0 else { return nil }
        let left = max(0, model.duration - (isScrubbing ? scrubTime : model.currentTime))
        return Date().addingTimeInterval(left).formatted(date: .omitted, time: .shortened)
    }

    // MARK: - Control dock (transport + scrubber + menus on one short row)

    private var controlDock: some View {
        VStack(spacing: 30) {
            scrubberRow
            HStack(spacing: 0) {
                transportCluster
                Spacer(minLength: 24)
                actionCluster
            }
        }
        .padding(.horizontal, 40)
        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { top in
            model.setControlsTop(top)
        }
        .padding(.top, 120)
        .padding(.bottom, 40)
        .focusSection()
    }

    private var scrubberRow: some View {
        let shown = isScrubbing ? scrubTime : model.currentTime
        let duration = max(model.duration, 0.001)
        let progress = min(1, max(0, shown / duration))
        let buffered = min(1, max(progress, (shown + max(0, model.bufferedAheadSeconds)) / duration))

        return Button {
            if isScrubbing {
                stopScrubHold()
                model.seek(to: scrubTime)
                isScrubbing = false
                bumpHideTimer()
            } else {
                scrubTime = model.currentTime
                isScrubbing = true
                revealControls()
            }
        } label: {
            TVPlayerScrubberLabel(
                shown: shown,
                duration: model.duration,
                progress: progress,
                buffered: buffered,
                isScrubbing: isScrubbing,
                origin: model.currentTime
            )
        }
        .buttonStyle(TVPlainButtonStyle())
        .focused($focused, equals: .scrubber)
        .accessibilityLabel(AppLanguage.string("player.timeline", default: "Timeline"))
        .accessibilityValue(PlaybackTimeFormatting.elapsed(shown))
    }

    private var transportCluster: some View {
        HStack(spacing: 26) {
            dockIconButton(
                systemImage: PlaybackSkipInterval.resolved(Int(PlaybackPreferences.skipBackward)).backwardSymbol,
                focus: .skipBack,
                filled: false,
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
                            .tint(.white)
                            .scaleEffect(1.3)
                    } else {
                        Image(systemName: model.isPaused ? "play.fill" : "pause.fill")
                            .font(.system(size: 40, weight: .bold))
                            .foregroundStyle(.white)
                            .offset(x: model.isPaused ? 3 : 0)
                    }
                }
                .frame(width: 96, height: 96)
                .modifier(TVPlayerFocusLook(shape: Circle(), idle: AnyShapeStyle(accent.gradient), accent: accent, isPrimary: true))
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

            dockIconButton(
                systemImage: PlaybackSkipInterval.resolved(Int(PlaybackPreferences.skipForward)).forwardSymbol,
                focus: .skipForward,
                filled: false,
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
        HStack(spacing: 20) {
            if onNext != nil {
                dockIconButton(
                    systemImage: "forward.end.fill",
                    focus: .nextEpisode,
                    filled: false,
                    label: AppLanguage.string("player.next_episode", default: "Next Episode")
                ) {
                    onNext?()
                }
            }
            // A way out that doesn't depend on the remote's Back button.
            dockIconButton(
                systemImage: "xmark",
                focus: .close,
                filled: false,
                label: AppLanguage.string("common.close", default: "Close")
            ) {
                onClose()
            }
            dockIconButton(
                systemImage: "ear",
                focus: .audio,
                filled: false,
                label: AppLanguage.string("player.audio", default: "Audio")
            ) {
                openPanel(.audio)
            }
            dockIconButton(
                systemImage: "captions.bubble",
                focus: .subtitles,
                filled: false,
                label: AppLanguage.string("player.subtitles", default: "Subtitles")
            ) {
                openPanel(.subtitles)
            }
            dockIconButton(
                systemImage: "ellipsis",
                focus: .more,
                filled: false,
                label: AppLanguage.string("common.more", default: "More")
            ) {
                openPanel(.more)
            }
        }
    }

    private func dockIconButton(
        systemImage: String,
        focus: FocusTarget,
        filled: Bool,
        label: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 30, weight: .semibold))
                .frame(width: 72, height: 72)
                .modifier(TVPlayerFocusLook(shape: Circle(), idle: AnyShapeStyle(Color.white.opacity(0.16)), accent: accent, isPrimary: false))
        }
        .buttonStyle(TVPlainButtonStyle())
        .focused($focused, equals: focus)
        .accessibilityLabel(label)
    }

    private func cancelScrubbing() {
        guard isScrubbing else { return }
        stopScrubHold()
        isScrubbing = false
        scrubTime = model.currentTime
        bumpHideTimer()
    }

    private func handleScrubMove(_ direction: MoveCommandDirection) {
        guard isScrubbing else { return }
        focused = .scrubber
        let sign = direction == .left ? -1 : 1
        scrubHoldHeartbeat = ProcessInfo.processInfo.systemUptime
        // Already repeating in this direction — heartbeat keeps soft-hold alive.
        if scrubHoldSign == sign {
            return
        }
        nudgeScrub(direction)
        // Prefer live clickpad/dpad ownership when the edge is already depressed.
        let live = Self.liveDpadSign()
        startScrubHold(sign: sign, usesDpad: live == sign)
    }

    private func nudgeScrub(_ direction: MoveCommandDirection, steps: Int = 1) {
        let stepCount = max(1, steps)
        let delta: TimeInterval
        switch direction {
        case .left: delta = -scrubStep * Double(stepCount)
        case .right: delta = scrubStep * Double(stepCount)
        default: return
        }
        let duration = max(model.duration, 0)
        scrubTime = min(duration, max(0, scrubTime + delta))
        bumpHideTimer()
    }

    private func startScrubHold(sign: Int, usesDpad: Bool) {
        guard sign == -1 || sign == 1 else {
            stopScrubHold()
            return
        }
        scrubHoldSign = sign
        scrubHoldUsesDpad = usesDpad
        scrubHoldGeneration &+= 1
        let generation = scrubHoldGeneration
        let startedAt = ProcessInfo.processInfo.systemUptime
        scrubHoldHeartbeat = startedAt
        scrubHoldTask?.cancel()
        let direction: MoveCommandDirection = sign < 0 ? .left : .right
        scrubHoldTask = Task { @MainActor in
            try? await Task.sleep(for: scrubHoldInitialDelay)
            guard !Task.isCancelled, generation == scrubHoldGeneration, isScrubbing else { return }

            // Tap vs hold: enter the repeat loop only if the edge is still down or
            // a move-command key-repeat refreshed the heartbeat during the delay.
            let live = Self.liveDpadSign()
            if live == sign {
                scrubHoldUsesDpad = true
                scrubHoldHeartbeat = ProcessInfo.processInfo.systemUptime
            } else if scrubHoldUsesDpad {
                return
            } else if scrubHoldHeartbeat <= startedAt + 0.05 {
                return
            }

            var ticks = 0
            while !Task.isCancelled, generation == scrubHoldGeneration, isScrubbing, scrubHoldSign == sign {
                let held = Self.liveDpadSign()
                if held == sign {
                    // Finger / click still down on that edge — ignore soft deadman.
                    scrubHoldUsesDpad = true
                    scrubHoldHeartbeat = ProcessInfo.processInfo.systemUptime
                } else if scrubHoldUsesDpad {
                    // Live poll says released; valueChanged can miss clickpad holds.
                    break
                } else {
                    // Soft hold: key-repeat refreshes the heartbeat via onMoveCommand.
                    let age = ProcessInfo.processInfo.systemUptime - scrubHoldHeartbeat
                    if age > scrubHoldDeadMan { break }
                }
                // Accelerate while held: 10s → 20s → 40s → 80s steps.
                let steps = min(8, 1 << min(ticks / 4, 3))
                nudgeScrub(direction, steps: steps)
                ticks += 1
                try? await Task.sleep(for: scrubHoldTick)
            }
            if generation == scrubHoldGeneration, scrubHoldSign == sign {
                scrubHoldSign = 0
                scrubHoldUsesDpad = false
            }
        }
    }

    private func stopScrubHold() {
        scrubHoldGeneration &+= 1
        scrubHoldSign = 0
        scrubHoldUsesDpad = false
        scrubHoldTask?.cancel()
        scrubHoldTask = nil
    }

    /// Reads Siri Remote / gamepad state directly. Clickpad edge holds often show up on
    /// `left`/`right.isPressed` even when the analog axis briefly returns toward center.
    private static func liveDpadSign() -> Int {
        TVPlayerChromeLiveDpad.sign()
    }

    private func handleScrubDpad(xValue: Float) {
        // Dpad hold only while scrubbing — never enter scrub mode from a casual focus.
        guard panel == .none, isScrubbing else {
            if scrubHoldSign != 0, abs(xValue) < 0.5, Self.liveDpadSign() == 0 {
                stopScrubHold()
            }
            return
        }
        // Prefer pressed buttons over a single axis sample — clickpad pulses can lie.
        let live = Self.liveDpadSign()
        let sign: Int
        if live != 0 {
            sign = live
        } else if xValue < -0.5 {
            sign = -1
        } else if xValue > 0.5 {
            sign = 1
        } else {
            sign = 0
        }
        scrubHoldHeartbeat = ProcessInfo.processInfo.systemUptime
        if sign == 0 {
            // Only stop when the live poll agrees the edge was released. A soft hold
            // started from onMoveCommand must not die on a brief axis pulse to center.
            if scrubHoldSign != 0, scrubHoldUsesDpad, Self.liveDpadSign() == 0 {
                stopScrubHold()
            }
            return
        }
        focused = .scrubber
        if scrubHoldSign != sign {
            nudgeScrub(sign < 0 ? .left : .right)
            startScrubHold(sign: sign, usesDpad: true)
        } else {
            scrubHoldUsesDpad = true
        }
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
            .modifier(TVPlayerFocusLook(shape: Capsule(), idle: AnyShapeStyle(accent.gradient), accent: accent, isPrimary: true))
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
                    .overlay { shape.fill(Color.black.opacity(0.55)) }
                    .overlay { shape.strokeBorder(accent.opacity(0.45), lineWidth: 1.5) }
                    .shadow(color: .black.opacity(0.5), radius: 40, y: 12)
            }
            .padding(.trailing, 20)
            .padding(.top, 48)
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
        "\(hideGeneration)-\(controlsVisible)-\(model.isPaused)-\(isScrubbing)-\(panel)-\(isWaiting)"
    }

    private func revealControls() {
        controlsVisible = true
        menuWantsExit = false
        // Only claim focus when nothing usable is selected (e.g. chrome was hidden).
        if focused == nil || focused == .surface {
            focused = .playPause
        }
        bumpHideTimer()
    }

    private func hideControls() {
        guard panel == .none, !isScrubbing, !model.isPaused else { return }
        controlsVisible = false
        focused = .surface
        menuWantsExit = true
    }

    private func bumpHideTimer() {
        hideGeneration &+= 1
    }

    private func hideControlsIfPlaying() async {
        guard controlsVisible, !model.isPaused, !isScrubbing, panel == .none, !isWaiting else { return }
        try? await Task.sleep(for: hideDelay)
        guard !Task.isCancelled else { return }
        guard controlsVisible, !model.isPaused, !isScrubbing, panel == .none, !isWaiting else { return }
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
        ZelefinLog.info("Player", "Menu pressed: panel \(panel), scrubbing \(isScrubbing), controls \(controlsVisible), paused \(model.isPaused), waiting \(isWaiting)")
        if panel != .none {
            closePanel()
            return
        }
        if isScrubbing {
            cancelScrubbing()
            return
        }
        if controlsVisible, !model.isPaused, !isWaiting {
            hideControls()
            return
        }
        onClose()
    }
}

/// Compact single-row scrubber for the dock: elapsed · bar · remaining.
/// Track layers match iOS/Mac: dim base, buffered-ahead grey, then played white.
private struct TVPlayerScrubberLabel: View {
    let shown: TimeInterval
    let duration: TimeInterval
    let progress: CGFloat
    var buffered: CGFloat = 0
    let isScrubbing: Bool
    /// Where playback is right now, so a scrub can show how far it has moved.
    var origin: TimeInterval = 0
    @Environment(\.isFocused) private var isFocused

    private var accent: Color { AccentPreferences.current }
    private var active: Bool { isScrubbing || isFocused }

    private var delta: String? {
        guard isScrubbing else { return nil }
        let diff = Int((shown - origin).rounded())
        guard diff != 0 else { return nil }
        let magnitude = abs(diff)
        let text = magnitude >= 60
            ? String(format: "%d:%02d", magnitude / 60, magnitude % 60)
            : "\(magnitude)s"
        return (diff > 0 ? "+" : "−") + text
    }

    var body: some View {
        VStack(spacing: 12) {
            GeometryReader { geo in
                let trackHeight: CGFloat = active ? 16 : 10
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
                        .fill(accent.gradient)
                        .frame(width: max(trackHeight, x), height: trackHeight)
                        .shadow(color: accent.opacity(active ? 0.7 : 0), radius: 14)
                    Circle()
                        .fill(Color.white)
                        .frame(width: active ? 34 : 0, height: active ? 34 : 0)
                        .overlay { Circle().strokeBorder(accent, lineWidth: 6) }
                        .shadow(color: .black.opacity(0.4), radius: 6, y: 2)
                        .offset(x: max(0, x - 17))
                    if isScrubbing {
                        VStack(spacing: 2) {
                            Text(PlaybackTimeFormatting.elapsed(shown))
                                .font(.system(size: 34, weight: .bold).monospacedDigit())
                            if let delta {
                                Text(delta)
                                    .font(.system(size: 22, weight: .semibold).monospacedDigit())
                                    .foregroundStyle(accent)
                            }
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 22)
                        .padding(.vertical, 10)
                        .background(.black.opacity(0.7), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .fixedSize()
                        .offset(x: min(max(0, x - 70), max(0, geo.size.width - 140)), y: -76)
                    }
                }
                .frame(maxHeight: .infinity, alignment: .center)
            }
            .frame(height: 40)

            HStack {
                Text(PlaybackTimeFormatting.elapsed(shown))
                    .foregroundStyle(.white)
                Spacer()
                Text(PlaybackTimeFormatting.remaining(shown, duration: duration))
                    .foregroundStyle(.white.opacity(0.7))
            }
            .font(.system(size: 26, weight: .semibold).monospacedDigit())
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 8)
        .contentShape(Rectangle())
        .scaleEffect(active ? 1.01 : 1, anchor: .center)
        .animation(.easeOut(duration: 0.16), value: active)
        .accessibilityHint(
            AppLanguage.string(
                "player.scrub_hint",
                default: "Select to scrub · Hold Left / Right · Select to seek · Menu to cancel"
            )
        )
    }
}

/// One look for every control in the player: soft glass when idle; on focus it fills white (or glows in the accent for
/// the main buttons), lifts and throws a soft shadow, so the selection reads from across the room without a ring.
private struct TVPlayerFocusLook<S: InsettableShape>: ViewModifier {
    let shape: S
    let idle: AnyShapeStyle
    let accent: Color
    let isPrimary: Bool
    @Environment(\.isFocused) private var isFocused

    func body(content: Content) -> some View {
        content
            .foregroundStyle(isFocused && !isPrimary ? Color.black : Color.white)
            .background {
                shape.fill(isFocused && !isPrimary ? AnyShapeStyle(Color.white) : idle)
            }
            .overlay {
                shape.strokeBorder(Color.white, lineWidth: isFocused && isPrimary ? 5 : 0)
            }
            .shadow(color: (isPrimary ? accent : Color.white).opacity(isFocused ? 0.55 : 0), radius: isFocused ? 26 : 0, y: 4)
            .scaleEffect(isFocused ? 1.14 : 1)
            .animation(.spring(response: 0.28, dampingFraction: 0.72), value: isFocused)
    }
}

/// Publishes Siri Remote / game controller dpad X so hold-to-scrub can see press and release.
@MainActor
private final class TVScrubDpadMonitor: ObservableObject {
    @Published private(set) var x: Float = 0

    private var connectObserver: NSObjectProtocol?
    private var disconnectObserver: NSObjectProtocol?

    func start() {
        stop()
        wireControllers()
        connectObserver = NotificationCenter.default.addObserver(
            forName: .GCControllerDidConnect,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.wireControllers()
            }
        }
        disconnectObserver = NotificationCenter.default.addObserver(
            forName: .GCControllerDidDisconnect,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.wireControllers()
                self?.publishLive()
            }
        }
    }

    func stop() {
        if let connectObserver {
            NotificationCenter.default.removeObserver(connectObserver)
            self.connectObserver = nil
        }
        if let disconnectObserver {
            NotificationCenter.default.removeObserver(disconnectObserver)
            self.disconnectObserver = nil
        }
        for controller in GCController.controllers() {
            clearHandlers(controller)
        }
        x = 0
    }

    private func wireControllers() {
        for controller in GCController.controllers() {
            clearHandlers(controller)
            if let micro = controller.microGamepad {
                micro.reportsAbsoluteDpadValues = true
                wireDpad(micro.dpad)
            }
            if let extended = controller.extendedGamepad {
                wireDpad(extended.dpad)
            }
        }
        publishLive()
    }

    private func wireDpad(_ dpad: GCControllerDirectionPad) {
        // Always re-read buttons + axis. Clickpad holds can keep `left`/`right`
        // pressed after the analog axis settles near center.
        let publish: () -> Void = { [weak self] in
            Task { @MainActor in
                self?.publishLive()
            }
        }
        dpad.valueChangedHandler = { _, _, _ in publish() }
        dpad.left.pressedChangedHandler = { _, _, _ in publish() }
        dpad.right.pressedChangedHandler = { _, _, _ in publish() }
    }

    private func clearHandlers(_ controller: GCController) {
        if let dpad = controller.microGamepad?.dpad {
            dpad.valueChangedHandler = nil
            dpad.left.pressedChangedHandler = nil
            dpad.right.pressedChangedHandler = nil
        }
        if let dpad = controller.extendedGamepad?.dpad {
            dpad.valueChangedHandler = nil
            dpad.left.pressedChangedHandler = nil
            dpad.right.pressedChangedHandler = nil
        }
    }

    private func publishLive() {
        let live = TVPlayerChromeLiveDpad.sign()
        publish(xValue: Float(live))
    }

    private func publish(xValue: Float) {
        // Collapse near-center noise so onChange is meaningful for press/release.
        let normalized: Float
        if xValue < -0.5 {
            normalized = -1
        } else if xValue > 0.5 {
            normalized = 1
        } else {
            normalized = 0
        }
        if x != normalized {
            x = normalized
        }
    }
}

/// Tiny bridge so the monitor can poll the same live sign helper without capturing the view.
@MainActor
private enum TVPlayerChromeLiveDpad {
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
