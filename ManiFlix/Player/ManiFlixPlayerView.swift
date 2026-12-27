import SwiftUI
import AVFoundation
import AVKit
import MediaPlayer
import UniformTypeIdentifiers

enum OrientationController {
    static var supportsAdaptiveOrientation: Bool {
        // A compact window can expand to the inner display or enter Split View
        // without restarting the app. Keep the orientation mask flexible.
        if #available(iOS 27.0, *) { return true }
        return UIDevice.current.userInterfaceIdiom == .pad
    }

    static var allowedMask: UIInterfaceOrientationMask = supportsAdaptiveOrientation ? .all : .portrait

    @available(iOS 16.0, *)
    private static func notifyAllControllers(in windowScene: UIWindowScene) {
        for window in windowScene.windows {
            var vc = window.rootViewController
            while let current = vc {
                current.setNeedsUpdateOfSupportedInterfaceOrientations()
                vc = current.presentedViewController
            }
        }
    }

    static func setPlayerLandscape(_ landscape: Bool) {
        if !landscape && supportsAdaptiveOrientation {
            allowedMask = .all
            if #available(iOS 16.0, *) {
                for scene in UIApplication.shared.connectedScenes {
                    guard let windowScene = scene as? UIWindowScene else { continue }
                    notifyAllControllers(in: windowScene)
                }
            }
            UIViewController.attemptRotationToDeviceOrientation()
            return
        }

        allowedMask = landscape ? .landscape : .portrait
        let targetMask: UIInterfaceOrientationMask = landscape ? .landscapeRight : .portrait

        if #available(iOS 16.0, *) {
            for scene in UIApplication.shared.connectedScenes {
                guard let windowScene = scene as? UIWindowScene else { continue }
                notifyAllControllers(in: windowScene)
                windowScene.requestGeometryUpdate(.iOS(interfaceOrientations: targetMask)) { _ in }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                for scene in UIApplication.shared.connectedScenes {
                    guard let windowScene = scene as? UIWindowScene else { continue }
                    notifyAllControllers(in: windowScene)
                }
                UIViewController.attemptRotationToDeviceOrientation()
            }
        } else {
            let orient: UIInterfaceOrientation = landscape ? .landscapeRight : .portrait
            UIDevice.current.setValue(orient.rawValue, forKey: "orientation")
            UIViewController.attemptRotationToDeviceOrientation()
        }
    }

    static func forcePortrait() {
        if supportsAdaptiveOrientation {
            allowedMask = .all
            if #available(iOS 16.0, *) {
                for scene in UIApplication.shared.connectedScenes {
                    guard let windowScene = scene as? UIWindowScene else { continue }
                    notifyAllControllers(in: windowScene)
                }
            }
            UIViewController.attemptRotationToDeviceOrientation()
            return
        }

        setPlayerLandscape(false)
        for delay in [0.15, 0.35] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                guard !AppState.shared.isPlayerPresented else { return }
                allowedMask = .portrait
                if #available(iOS 16.0, *) {
                    for scene in UIApplication.shared.connectedScenes {
                        guard let windowScene = scene as? UIWindowScene else { continue }
                        notifyAllControllers(in: windowScene)
                        windowScene.requestGeometryUpdate(.iOS(interfaceOrientations: .portrait)) { _ in }
                    }
                } else {
                    UIDevice.current.setValue(UIInterfaceOrientation.portrait.rawValue, forKey: "orientation")
                }
                UIViewController.attemptRotationToDeviceOrientation()
            }
        }
    }
}

struct SharedPlayerLayerHost: UIViewRepresentable {
    let engine: PlayerEngine

    func makeUIView(context: Context) -> PlayerLayerHostUIView {
        let view = PlayerLayerHostUIView()
        view.backgroundColor = .black
        view.attach(layer: engine.playerLayer)
        return view
    }

    func updateUIView(_ uiView: PlayerLayerHostUIView, context: Context) {
        uiView.attach(layer: engine.playerLayer)
        engine.playerLayer.videoGravity = engine.videoGravity
    }
}

final class PlayerLayerHostUIView: UIView {
    private weak var hostedLayer: AVPlayerLayer?

    func attach(layer: AVPlayerLayer) {
        if hostedLayer !== layer || layer.superlayer !== self.layer {
            layer.removeFromSuperlayer()
            self.layer.addSublayer(layer)
            hostedLayer = layer
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.frame = bounds
        CATransaction.commit()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        hostedLayer?.frame = bounds
        CATransaction.commit()
    }
}

struct AirPlayPickerButton: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let picker = AVRoutePickerView()
        picker.activeTintColor = UIColor(AppPreferences.shared.currentAccentColor)
        picker.tintColor = .white
        picker.prioritizesVideoDevices = true
        return picker
    }

    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {}
}

final class SystemVolumeController {
    static let shared = SystemVolumeController()
    private let volumeView = MPVolumeView(frame: CGRect(x: -9999, y: -9999, width: 1, height: 1))

    var currentVolume: Float {
        AVAudioSession.sharedInstance().outputVolume
    }

    func setVolume(_ value: Float) {
        let clamped = max(0, min(1, value))
        if let slider = volumeView.subviews.first(where: { $0 is UISlider }) as? UISlider {
            DispatchQueue.main.async {
                slider.value = clamped
            }
        }
    }
}

struct ManiFlixPlayerView: View {
    @ObservedObject var engine: PlayerEngine
    @ObservedObject private var prefs = AppPreferences.shared
    @ObservedObject private var spatial = AudioSpatialEngine.shared
    @ObservedObject private var appState = AppState.shared
    @Environment(\.dismiss) private var dismiss

    @State private var showControls = true
    @State private var isLocked = false
    @State private var isLandscape = false
    @State private var showEpisodeDrawer = false
    @State private var showAudioDrawer = false
    @State private var showSubtitleSheet = false
    @State private var showAspectSheet = false
    @State private var showCommunitySheet = false
    @State private var autoHideTask: Task<Void, Never>?

    @State private var isLongPressBoosting = false
    @State private var pinchStartZoom: Double? = nil
    @State private var seekPulseText: String?
    @State private var gestureHUDIcon: String?
    @State private var gestureHUDValue: Double = 0
    @State private var dragStartValue: Double?
    @State private var isDraggingScrubber = false
    @State private var scrubPreviewTime: Double = 0

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            // Video layer respects Safe Area (Dynamic Island) unless Tràn viền is selected
            let scaleX = (engine.flipHorizontal ? -1.0 : 1.0) * (engine.aspectMode == .freeCustom ? engine.customZoom * engine.customScaleX : 1)
            let scaleY = (engine.flipVertical ? -1.0 : 1.0) * (engine.aspectMode == .freeCustom ? engine.customZoom * engine.customScaleY : 1)
            videoSurface
                .scaleEffect(x: scaleX, y: scaleY)
                .clipped()
                .ignoresSafeArea(edges: engine.aspectMode == .edgeFill ? .all : [])

            ShiftedCaption(clock: engine.subtitleClock, color: Color(hex: prefs.subtitleColorHex),
                           size: 18 * CGFloat(prefs.subtitleScale) / 100,
                           bottom: prefs.subtitlePosition == .low ? 12 : (prefs.subtitlePosition == .high ? 74 : 40))
            GeometryReader { geo in
                let actualLandscape = geo.size.width > geo.size.height
                gestureLayer(in: geo.size)
                    .onAppear {
                        isLandscape = actualLandscape
                    }
                    .onChange(of: actualLandscape) { newVal in
                        isLandscape = newVal
                    }
            }

            centerStatusOverlay

            if let icon = gestureHUDIcon {
                HStack(spacing: 10) {
                    Image(systemName: icon)
                        .font(.subheadline)
                        .foregroundColor(.white)
                    ProgressView(value: gestureHUDValue)
                        .tint(.white)
                        .frame(width: 110)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .adaptiveGlassCapsule(interactive: false)
                .frame(maxHeight: .infinity, alignment: .top)
                .padding(.top, 16)
            }

            if isLongPressBoosting {
                HStack(spacing: 5) {
                    Image(systemName: "forward.fill")
                        .font(.caption2)
                    Text("\(String(format: "%.2g", prefs.longPressSpeed))x")
                        .font(.caption.weight(.semibold))
                }
                .foregroundColor(.white)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .adaptiveGlassCapsule(interactive: false)
                .frame(maxHeight: .infinity, alignment: .top)
                .padding(.top, 16)
            }

            if let marker = engine.activeSkipPrompt, !isLocked {
                let skipTitle: String = {
                    if marker.type == "recap" { return "Bỏ qua tóm tắt" }
                    if marker.type == "intro" { return "Bỏ qua phần giới thiệu" }
                    return "Bỏ qua phân đoạn"
                }()
                VStack {
                    Spacer()
                    HStack {
                        Spacer()
                        HStack(spacing: 10) {
                            Button {
                                engine.skipActiveMarker()
                            } label: {
                                Text(skipTitle)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundColor(.white)
                            }
                            Button {
                                engine.dismissSkipPrompt()
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.caption)
                                    .foregroundColor(Color(white: 0.7))
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .adaptiveGlassCapsule(interactive: true)
                        .padding(.trailing, 20)
                        .padding(.bottom, showControls ? 96 : 24)
                    }
                }
                .zIndex(35)
            } else if engine.activeOutroPrompt != nil, !isLocked {
                VStack {
                    Spacer()
                    HStack {
                        Spacer()
                        HStack(spacing: 10) {
                            Button {
                                engine.handleOutroAction()
                            } label: {
                                Text(engine.hasNextEpisode ? "Tập tiếp theo" : "Bỏ qua kết thúc")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundColor(.white)
                            }
                            Button {
                                engine.dismissOutroPrompt()
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.caption)
                                    .foregroundColor(Color(white: 0.7))
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .adaptiveGlassCapsule(interactive: true)
                        .padding(.trailing, 20)
                        .padding(.bottom, showControls ? 96 : 24)
                    }
                }
                .zIndex(35)
            }

            if engine.undoSkipTime != nil, !isLocked {
                VStack {
                    Spacer()
                    HStack {
                        Button {
                            engine.undoLastSkip()
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "arrow.uturn.backward")
                                    .font(.caption)
                                Text("Hoàn tác")
                                    .font(.caption.weight(.semibold))
                            }
                            .foregroundColor(.white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                        }
                        .adaptiveGlassCapsule(interactive: true)
                        Spacer()
                    }
                    .padding(.leading, 20)
                    .padding(.bottom, showControls ? 96 : 24)
                }
                .zIndex(35)
            }

            if let toast = engine.statusToast {
                Text(toast)
                    .font(.caption.weight(.medium))
                    .foregroundColor(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .adaptiveGlassCapsule(interactive: false)
                    .frame(maxHeight: .infinity, alignment: .top)
                    .padding(.top, 52)
            }

            if showControls {
                if isLocked {
                    lockedControlsOverlay
                        .zIndex(30)
                } else {
                    fullControlsOverlay
                        .zIndex(30)
                }
            }
        }
        .statusBarHidden(true)
        .onAppear {
            engine.closingExplicitly = false
            engine.syncAutoPiPPreference()
            let wantLandscape = prefs.autoRotateLandscape
            isLandscape = wantLandscape
            OrientationController.setPlayerLandscape(wantLandscape)
            scheduleAutoHide()
        }
        .onDisappear {
            OrientationController.forcePortrait()
        }
        .sheet(isPresented: $showEpisodeDrawer) {
            episodeDrawerSheet
        }
        .sheet(isPresented: $showAudioDrawer) {
            playerSettingsSheet
        }
        .sheet(isPresented: $showSubtitleSheet) {
            subtitleSheet
        }
        .sheet(isPresented: $showAspectSheet) {
            aspectSheet
        }
        .sheet(isPresented: $showCommunitySheet) {
            communitySheet
        }
    }

    @ViewBuilder
    private var videoSurface: some View {
        let resolvedRatio: CGFloat? = {
            if engine.aspectMode == .freeCustom {
                return engine.customAspectRatio > 0 ? CGFloat(engine.customAspectRatio) : nil
            }
            return engine.aspectMode.explicitRatio
        }()
        if let ratio = resolvedRatio {
            SharedPlayerLayerHost(engine: engine)
                .aspectRatio(ratio, contentMode: .fit)
                .clipped()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            SharedPlayerLayerHost(engine: engine)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func closePlayerTapped() {
        OrientationController.forcePortrait()
        engine.markClosingExplicitly()
        appState.isPlayerPresented = false
        dismiss()
    }

    private func gestureLayer(in size: CGSize) -> some View {
        HStack(spacing: 0) {
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture(count: 2) {
                    guard !isLocked else { return }
                    let sec = Double(prefs.doubleTapSeekSeconds)
                    engine.seekRelative(-sec)
                    triggerSeekPulse("-\(Int(sec))s")
                }
                .onTapGesture(count: 1) {
                    toggleControls()
                }
                .gesture(
                    DragGesture(minimumDistance: 18)
                        .onChanged { value in
                            guard !isLocked else { return }
                            if abs(value.translation.height) > abs(value.translation.width) {
                                if !isLandscape && value.startLocation.y < 120 && value.translation.height > 95 {
                                    closePlayerTapped()
                                    return
                                }
                                let start = dragStartValue ?? currentBrightness()
                                if dragStartValue == nil { dragStartValue = start }
                                let delta = Double(-value.translation.height / max(size.height * 0.55, 160))
                                let next = min(max(start + delta, 0.05), 1.0)
                                setBrightness(next)
                                gestureHUDIcon = "sun.max.fill"
                                gestureHUDValue = next
                            }
                        }
                        .onEnded { _ in
                            dragStartValue = nil
                            gestureHUDIcon = nil
                        }
                )

            Color.clear
                .contentShape(Rectangle())
                .onTapGesture(count: 2) {
                    guard !isLocked else { return }
                    let sec = Double(prefs.doubleTapSeekSeconds)
                    engine.seekRelative(sec)
                    triggerSeekPulse("+\(Int(sec))s")
                }
                .onTapGesture(count: 1) {
                    toggleControls()
                }
                .gesture(
                    DragGesture(minimumDistance: 18)
                        .onChanged { value in
                            guard !isLocked else { return }
                            if abs(value.translation.height) > abs(value.translation.width) {
                                if !isLandscape && value.startLocation.y < 120 && value.translation.height > 95 {
                                    closePlayerTapped()
                                    return
                                }
                                let start = dragStartValue ?? Double(SystemVolumeController.shared.currentVolume)
                                if dragStartValue == nil { dragStartValue = start }
                                let delta = Double(-value.translation.height / max(size.height * 0.55, 160))
                                let next = min(max(start + delta, 0), 1.0)
                                SystemVolumeController.shared.setVolume(Float(next))
                                gestureHUDIcon = "speaker.wave.2.fill"
                                gestureHUDValue = next
                            }
                        }
                        .onEnded { _ in
                            dragStartValue = nil
                            gestureHUDIcon = nil
                        }
                )
        }
        .simultaneousGesture(
            LongPressGesture(minimumDuration: 0.35)
                .onEnded { _ in
                    guard !isLocked else { return }
                    isLongPressBoosting = true
                    engine.player.rate = Float(prefs.longPressSpeed)
                    Haptics.impact(.medium)
                }
                .sequenced(before: DragGesture(minimumDistance: 0))
                .onEnded { _ in
                    if isLongPressBoosting {
                        isLongPressBoosting = false
                        if engine.isPlaying {
                            engine.player.rate = engine.playbackRate
                        }
                    }
                }
        )
        .simultaneousGesture(
            MagnificationGesture()
                .onChanged { value in
                    guard !isLocked, engine.aspectMode == .freeCustom else { return }
                    let base = pinchStartZoom ?? engine.customZoom
                    if pinchStartZoom == nil {
                        pinchStartZoom = base
                    }
                    engine.customZoom = min(max(base * Double(value), 0.5), 2.0)
                }
                .onEnded { _ in
                    guard pinchStartZoom != nil else { return }
                    pinchStartZoom = nil
                    if !isLocked && engine.aspectMode == .freeCustom {
                        engine.showToast("Thu phóng: \(Int(round(engine.customZoom * 100)))%")
                    }
                }
        )
    }

    private var centerStatusOverlay: some View {
        VStack(spacing: 12) {
            if let pulse = seekPulseText {
                Text(pulse)
                    .font(.title3.weight(.semibold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .adaptiveGlassCapsule(interactive: false)
            } else if engine.isFailed {
                VStack(spacing: 10) {
                    Image(systemName: "exclamationmark.circle")
                        .font(.title2)
                        .foregroundColor(Color(white: 0.8))
                    Text("Không thể phát tập này")
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(.white)
                    Text(engine.errorMessage)
                        .font(.caption)
                        .foregroundColor(Color(white: 0.6))
                        .multilineTextAlignment(.center)
                    Button {
                        engine.loadCurrentEpisode()
                    } label: {
                        Text("Thử lại")
                            .font(.subheadline.weight(.medium))
                            .foregroundColor(.white)
                            .padding(.horizontal, 18)
                            .padding(.vertical, 8)
                    }
                    .adaptiveGlassCapsule(interactive: true)
                }
                .padding(20)
                .adaptiveGlassCard(cornerRadius: 16)
                .padding(.horizontal, 36)
            } else if engine.isBuffering {
                ProgressView()
                    .progressViewStyle(.circular)
                    .tint(.white)
                    .scaleEffect(1.2)
            }
        }
    }

    private var lockedControlsOverlay: some View {
        VStack {
            HStack {
                Spacer()
                Button {
                    isLocked = false
                    scheduleAutoHide()
                    Haptics.impact(.light)
                } label: {
                    Image(systemName: "lock.open")
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(.white)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .adaptiveGlassCapsule()
                .padding(.trailing, 16)
                .padding(.top, 12)
            }
            Spacer()
        }
    }

    private var fullControlsOverlay: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Button {
                    closePlayerTapped()
                } label: {
                    Image(systemName: "xmark")
                        .font(.subheadline.weight(.bold))
                        .foregroundColor(.white)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .adaptiveGlassCapsule()

                Button {
                    showCommunitySheet = true
                    scheduleAutoHide()
                    Haptics.impact(.light)
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(engine.movie.localizedPrimaryTitle(prefs.uiLanguage))
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(.white)
                            .lineLimit(1)
                        HStack(spacing: 5) {
                            Text(engine.currentEpisode?.name ?? "Tập 1")
                            Image(systemName: "bubble.left.and.bubble.right")
                                .font(.system(size: 10, weight: .semibold))
                        }
                        .font(.caption2)
                        .foregroundColor(Color(white: 0.78))
                        .lineLimit(1)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Spacer()

                WatchmakerSpatialButton(
                    isHeadphoneOutput: spatial.isHeadphoneOutput,
                    accentColor: prefs.currentAccentColor
                ) {
                    showAudioDrawer = true
                    scheduleAutoHide()
                    Haptics.impact(.light)
                }

                AirPlayPickerButton()
                    .frame(width: 34, height: 34)
                    .adaptiveGlassCapsule()

                if AVPictureInPictureController.isPictureInPictureSupported() {
                    Button {
                        if !engine.isPiPActive {
                            OrientationController.forcePortrait()
                            engine.togglePiP()
                            Task {
                                try? await Task.sleep(nanoseconds: 250_000_000)
                                appState.isPlayerPresented = false
                            }
                        } else {
                            engine.togglePiP()
                        }
                    } label: {
                        Image(systemName: engine.isPiPActive ? "pip.exit" : "pip.enter")
                            .font(.caption.weight(.semibold))
                            .foregroundColor(.white)
                            .frame(width: 34, height: 34)
                    }
                    .adaptiveGlassCapsule()
                }

                Button {
                    isLocked = true
                    Haptics.impact(.light)
                } label: {
                    Image(systemName: "lock")
                        .font(.caption.weight(.semibold))
                        .foregroundColor(.white)
                        .frame(width: 34, height: 34)
                }
                .adaptiveGlassCapsule()
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)

            Spacer()

            HStack(spacing: 38) {
                Button {
                    engine.seekRelative(-Double(prefs.doubleTapSeekSeconds))
                    scheduleAutoHide()
                } label: {
                    Image(systemName: "gobackward.\(prefs.doubleTapSeekSeconds)")
                        .font(.title2)
                        .foregroundColor(.white)
                        .frame(width: 50, height: 50)
                }
                .adaptiveGlassCapsule()

                Button {
                    engine.togglePlayPause()
                    scheduleAutoHide()
                } label: {
                    Image(systemName: engine.isPlaying ? "pause.fill" : "play.fill")
                        .font(.title.weight(.semibold))
                        .foregroundColor(.white)
                        .frame(width: 64, height: 64)
                }
                .adaptiveGlassCapsule()

                Button {
                    engine.seekRelative(Double(prefs.doubleTapSeekSeconds))
                    scheduleAutoHide()
                } label: {
                    Image(systemName: "goforward.\(prefs.doubleTapSeekSeconds)")
                        .font(.title2)
                        .foregroundColor(.white)
                        .frame(width: 50, height: 50)
                }
                .adaptiveGlassCapsule()
            }

            Spacer()

            VStack(spacing: 10) {
                HStack(spacing: 10) {
                    Text(PlayerEngine.formatTime(isDraggingScrubber ? scrubPreviewTime : engine.currentTime))
                        .font(.caption.monospacedDigit())
                        .foregroundColor(.white)

                    ZStack(alignment: .center) {
                        if engine.duration > 1 && !engine.filteredTimelineMarkers.isEmpty {
                            GeometryReader { barGeo in
                                let dur = max(engine.duration, 1)
                                ForEach(engine.filteredTimelineMarkers) { mk in
                                    let st = min(max(mk.start / dur, 0), 1)
                                    let en = min(max(engine.effectiveEnd(for: mk) / dur, st), 1)
                                    let w = max(3, barGeo.size.width * CGFloat(en - st))
                                    let x = barGeo.size.width * CGFloat(st)
                                    Rectangle()
                                        .fill(markerSegmentColor(type: mk.type))
                                        .frame(width: w, height: 3.5)
                                        .cornerRadius(1.5)
                                        .offset(x: x, y: (barGeo.size.height - 3.5) / 2)
                                }
                            }
                            .frame(height: 28)
                            .allowsHitTesting(false)
                        }

                        Slider(
                            value: Binding(
                                get: { isDraggingScrubber ? scrubPreviewTime : engine.currentTime },
                                set: { newVal in
                                    isDraggingScrubber = true
                                    scrubPreviewTime = newVal
                                }
                            ),
                            in: 0...max(engine.duration, 1),
                            onEditingChanged: { editing in
                                if !editing {
                                    isDraggingScrubber = false
                                    engine.seek(to: scrubPreviewTime)
                                    scheduleAutoHide()
                                }
                            }
                        )
                        .tint(prefs.currentAccentColor)
                    }

                    Text(PlayerEngine.formatTime(engine.duration))
                        .font(.caption.monospacedDigit())
                        .foregroundColor(Color(white: 0.72))
                }

                HStack(spacing: 8) {
                    if engine.hasPreviousEpisode {
                        Button {
                            engine.previousEpisode()
                        } label: {
                            Image(systemName: "backward.end.fill")
                                .font(.caption)
                                .foregroundColor(.white)
                                .frame(width: 34, height: 32)
                        }
                        .adaptiveGlassCapsule()
                    }

                    Button {
                        showEpisodeDrawer = true
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "square.grid.2x2")
                            Text("Tập & nguồn")
                        }
                        .font(.caption.weight(.medium))
                        .foregroundColor(.white)
                        .padding(.horizontal, 12)
                        .frame(height: 32)
                    }
                    .adaptiveGlassCapsule()

                    if engine.hasNextEpisode {
                        Button {
                            engine.nextEpisode()
                        } label: {
                            Image(systemName: "forward.end.fill")
                                .font(.caption)
                                .foregroundColor(.white)
                                .frame(width: 34, height: 32)
                        }
                        .adaptiveGlassCapsule()
                    }

                    Spacer()

                    Button {
                        showSubtitleSheet = true
                        scheduleAutoHide()
                        Haptics.impact(.light)
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: engine.selectedSubtitleId == "off" ? "captions.bubble" : "captions.bubble.fill")
                            Text(engine.currentSubtitleShortLabel)
                        }
                        .font(.caption.weight(.medium))
                        .foregroundColor(.white)
                        .padding(.horizontal, 10)
                        .frame(height: 32)
                    }
                    .adaptiveGlassCapsule()
                    .accessibilityLabel("Âm thanh và phụ đề")

                    Button {
                        showAspectSheet = true
                        scheduleAutoHide()
                        Haptics.impact(.light)
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "aspectratio")
                            Text(engine.aspectMode.title)
                        }
                        .font(.caption.weight(.medium))
                        .foregroundColor(.white)
                        .padding(.horizontal, 10)
                        .frame(height: 32)
                    }
                    .adaptiveGlassCapsule()

                    Button {
                        let nextLandscape = !isLandscape
                        isLandscape = nextLandscape
                        OrientationController.setPlayerLandscape(nextLandscape)
                        scheduleAutoHide()
                        Haptics.impact(.light)
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: isLandscape ? "rectangle.portrait.rotate" : "rectangle.landscape.rotate")
                            Text(isLandscape ? "Dọc" : "Ngang")
                        }
                        .font(.caption.weight(.medium))
                        .foregroundColor(.white)
                        .padding(.horizontal, 11)
                        .frame(height: 32)
                    }
                    .adaptiveGlassCapsule()
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 12)
        }
        .background(
            LinearGradient(
                colors: [Color.black.opacity(0.62), .clear, .clear, Color.black.opacity(0.74)],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()
            .allowsHitTesting(false)
        )
    }

    private var episodeDrawerSheet: some View {
        NavigationView {
            List {
                Section("Máy chủ") {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(Array(engine.servers.enumerated()), id: \.offset) { idx, srv in
                                Button {
                                    engine.selectEpisode(serverIdx: idx, epIdx: min(engine.episodeIndex, max(0, srv.server_data.count - 1)))
                                } label: {
                                    Text(srv.server_name)
                                        .font(.caption.weight(.medium))
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 7)
                                        .foregroundColor(.white)
                                }
                                .adaptiveGlassCapsule(tint: idx == engine.serverIndex ? prefs.currentAccentColor : nil)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }

                if let currentSrv = engine.servers[safe: engine.serverIndex] {
                    Section("Danh sách tập (\(currentSrv.server_data.count))") {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 74), spacing: 8)], spacing: 8) {
                            ForEach(Array(currentSrv.server_data.enumerated()), id: \.offset) { epIdx, ep in
                                Button {
                                    engine.selectEpisode(serverIdx: engine.serverIndex, epIdx: epIdx)
                                    showEpisodeDrawer = false
                                } label: {
                                    Text(ep.name)
                                        .font(.caption.weight(.medium))
                                        .lineLimit(1)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 9)
                                        .foregroundColor(.white)
                                }
                                .adaptiveGlassCard(
                                    cornerRadius: 9,
                                    interactive: true,
                                    tint: epIdx == engine.episodeIndex ? prefs.currentAccentColor : nil
                                )
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
            }
            .navigationTitle("Tập & nguồn phát")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Xong") { showEpisodeDrawer = false }
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private var playerSettingsSheet: some View {
        NavigationView {
            Form {
                Section("Tốc độ phát") {
                    HStack(spacing: 6) {
                        ForEach([Float(0.5), 0.75, 1.0, 1.25, 1.5, 2.0], id: \.self) { rate in
                            let selected = abs(engine.playbackRate - rate) < 0.01
                            Button {
                                engine.setRate(rate)
                                Haptics.impact(.light)
                            } label: {
                                Text("\(String(format: "%.2g", rate))x")
                                    .font(.caption.weight(.semibold))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.8)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 8)
                                    .foregroundColor(selected ? ManiFlixTheme.accentInkColor : .white)
                                    .background(
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .fill(selected ? prefs.currentAccentColor : Color.white.opacity(0.08))
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 2)
                }

                Section("Phụ đề & Hiển thị") {
                    subtitleLanguageControls
                    subtitlePreviewCard
                    subtitleCustomizationControls
                }

                Section("Tỉ lệ khung hình") {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 74), spacing: 8)], spacing: 8) {
                        ForEach(PlayerAspectMode.allCases, id: \.self) { mode in
                            let selected = (engine.aspectMode == mode)
                            Button {
                                engine.updateAspectMode(mode)
                                Haptics.impact(.light)
                            } label: {
                                Text(mode.title)
                                    .font(.caption.weight(.semibold))
                                    .lineLimit(1)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 8)
                                    .foregroundColor(selected ? ManiFlixTheme.accentInkColor : .white)
                                    .background(
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .fill(selected ? prefs.currentAccentColor : Color.white.opacity(0.08))
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 4)

                    NavigationLink {
                        Form {
                            Section("Chỉnh tỉ lệ màn hình tự do") {
                                freeAspectControls
                            }
                        }
                        .navigationTitle("Tỉ lệ tự do")
                        .navigationBarTitleDisplayMode(.inline)
                    } label: {
                        HStack {
                            Label("Chỉnh tỉ lệ tự do", systemImage: "viewfinder")
                            Spacer()
                            Text(engine.customAspectRatio <= 0 ? "\(Int(round(engine.customZoom * 100)))%" : String(format: "%.2f:1", engine.customAspectRatio))
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                }

                Section("Khuếch đại âm lượng (100% – 300%)") {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Mức khuếch đại")
                            Spacer()
                            Text("\(prefs.volumeBoostPct)%")
                                .font(.subheadline.weight(.semibold))
                                .foregroundColor(prefs.volumeBoostPct > 100 ? prefs.currentAccentColor : .secondary)
                                .monospacedDigit()
                        }

                        Slider(
                            value: Binding(
                                get: { Double(prefs.volumeBoostPct) },
                                set: { next in
                                    prefs.volumeBoostPct = Int(next.rounded())
                                    engine.refreshVolumeBoost()
                                }
                            ),
                            in: 100...300,
                            step: 25
                        )
                        .tint(prefs.currentAccentColor)

                        HStack(spacing: 6) {
                            ForEach([100, 150, 200, 250, 300], id: \.self) { pct in
                                let selected = prefs.volumeBoostPct == pct
                                Button {
                                    prefs.volumeBoostPct = pct
                                    engine.refreshVolumeBoost()
                                    Haptics.impact(.light)
                                } label: {
                                    Text("\(pct)%")
                                        .font(.caption.weight(.semibold))
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 7)
                                        .foregroundColor(selected ? ManiFlixTheme.accentInkColor : .white)
                                        .background(
                                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                                .fill(selected ? prefs.currentAccentColor : Color.white.opacity(0.08))
                                        )
                                }
                                .buttonStyle(.plain)
                            }
                        }

                        if spatial.isAirPlayOutput {
                            Text("Đang phát qua AirPlay — âm lượng giữ nguyên 100%.")
                                .font(.caption2)
                                .foregroundColor(.secondary)
                        } else if prefs.volumeBoostPct > 100 {
                            Text("Đang bật khuếch đại +\(prefs.volumeBoostPct - 100)%.")
                                .font(.caption2)
                                .foregroundColor(.secondary)
                        } else {
                            Text("100% mặc định.")
                                .font(.caption2)
                                .foregroundColor(.secondary)
                        }
                    }
                    .padding(.vertical, 2)

                    if prefs.volumeBoostPct <= 100 {
                        VStack(alignment: .leading) {
                            HStack {
                                Text("Mức âm lượng nội bộ")
                                Spacer()
                                Text("\(Int(prefs.comfortGain * 100))%")
                                    .foregroundColor(.secondary)
                            }
                            Slider(value: $prefs.comfortGain, in: 0.35...1.0, step: 0.05) { _ in
                                engine.refreshSpatialAudio()
                            }
                            .tint(prefs.currentAccentColor)
                        }
                    }
                }

                Section("Âm thanh không gian (Spatial Audio)") {
                    HStack {
                        Label(
                            "Thiết bị đầu ra",
                            systemImage: spatial.isHeadphoneOutput ? "airpodspro" : (spatial.isAirPlayOutput ? "airplayaudio" : "speaker.wave.2.fill")
                        )
                        Spacer()
                        Text(spatial.outputRouteName)
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                    }
                    HStack {
                        Text("Cảm biến chuyển động đầu")
                        Spacer()
                        Text(spatial.isHeadTrackingHardwareReady ? "Đang hoạt động" : "Không hoạt động")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }

                    Picker("Chế độ không gian", selection: $prefs.spatialAudioMode) {
                        ForEach(SpatialAudioMode.allCases) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                    .onChange(of: prefs.spatialAudioMode) { _ in engine.refreshSpatialAudio() }

                    Picker("Cấu hình âm", selection: $prefs.soundProfile) {
                        ForEach(SoundProfileMode.allCases) { p in
                            Text(p.title).tag(p)
                        }
                    }
                    .onChange(of: prefs.soundProfile) { _ in engine.refreshSpatialAudio() }

                    Picker("Xử lý cao độ khi tua", selection: $prefs.pitchAlgorithm) {
                        ForEach(AudioPitchAlgorithmMode.allCases) { a in
                            Text(a.title).tag(a)
                        }
                    }
                    .onChange(of: prefs.pitchAlgorithm) { _ in engine.refreshSpatialAudio() }
                }

                Section("Cộng đồng & Chi tiết") {
                    NavigationLink {
                        ScrollView {
                            MovieCommunitySection(slug: engine.movie.slug)
                                .padding(16)
                        }
                        .background(Color.black.ignoresSafeArea())
                        .navigationTitle("Thích & Bình luận")
                        .navigationBarTitleDisplayMode(.inline)
                    } label: {
                        Label("Thích & Bình luận phim", systemImage: "bubble.left.and.bubble.right")
                    }
                }

                Section("Liên kết & mở ngoài") {
                    Button {
                        if let ep = engine.currentEpisode, let raw = ep.link_m3u8 {
                            UIPasteboard.general.string = engine.activeStreamURL.isEmpty ? raw : engine.activeStreamURL
                            engine.showToast("Đã sao chép liên kết HLS")
                            showAudioDrawer = false
                        }
                    } label: {
                        Label("Sao chép liên kết .m3u8", systemImage: "doc.on.doc")
                    }

                    ForEach([ExternalPlayerOption.vlc, .outplayer, .infuse]) { ext in
                        Button {
                            let target = engine.activeStreamURL.isEmpty ? (engine.currentEpisode?.link_m3u8 ?? "") : engine.activeStreamURL
                            if !ExternalPlayerLauncher.open(url: target, option: ext) {
                                engine.showToast("Thiết bị chưa cài \(ext.title)")
                            }
                        } label: {
                            Label("Mở bằng \(ext.title)", systemImage: "arrow.up.forward.app")
                        }
                    }
                }
            }
            .navigationTitle("Cài đặt trình phát")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Xong") { showAudioDrawer = false }
                }
            }
        }
        .preferredColorScheme(.dark)
        .tint(prefs.currentAccentColor)
    }

    private var subtitleSheet: some View {
        NavigationView {
            Form {
                Section("Xem trước") {
                    subtitlePreviewCard
                }

                Section("Âm thanh") {
                    if engine.audioChoices.isEmpty {
                        Text("Nguồn này không có đường tiếng khác để chọn.")
                            .foregroundColor(.secondary)
                    } else {
                        ForEach(engine.audioChoices.indices, id: \.self) { index in
                            Button {
                                engine.selectAudio(at: index)
                            } label: {
                                HStack {
                                    Text(engine.audioChoices[index])
                                    Spacer()
                                    if engine.audioIndex == index { Image(systemName: "checkmark") }
                                }
                            }
                        }
                    }
                }

                Section("Ngôn ngữ phụ đề") {
                    subtitleLanguageControls
                }

                Section("Tuỳ chỉnh hiển thị") {
                    subtitleCustomizationControls
                }
            }
            .navigationTitle("Âm thanh và phụ đề")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Xong") { showSubtitleSheet = false }
                }
            }
        }
        .preferredColorScheme(.dark)
        .tint(prefs.currentAccentColor)
    }

    @ViewBuilder
    private var subtitleLanguageControls: some View {
        if !engine.availableSubtitles.isEmpty {
            SubtitleTimingControls(clock: engine.subtitleClock)
        }
        if engine.availableSubtitles.isEmpty {
            Text("Tập này sử dụng phụ đề nhúng sẵn hoặc chưa có track phụ đề rời.")
                .font(.caption)
                .foregroundColor(.secondary)
        } else {
            HStack(spacing: 8) {
                Button {
                    engine.selectSubtitle(id: "off")
                    Haptics.impact(.light)
                } label: {
                    Text("Tắt")
                        .font(.caption.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .foregroundColor(engine.selectedSubtitleId == "off" ? ManiFlixTheme.accentInkColor : .white)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(engine.selectedSubtitleId == "off" ? prefs.currentAccentColor : Color.white.opacity(0.08))
                        )
                }
                .buttonStyle(.plain)

                ForEach(engine.availableSubtitles) { sub in
                    let selected = (engine.selectedSubtitleId == sub.id)
                    Button {
                        engine.selectSubtitle(id: sub.id)
                        Haptics.impact(.light)
                    } label: {
                        Text(sub.name)
                            .font(.caption.weight(.semibold))
                            .lineLimit(1)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .foregroundColor(selected ? ManiFlixTheme.accentInkColor : .white)
                            .background(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(selected ? prefs.currentAccentColor : Color.white.opacity(0.08))
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.vertical, 2)
        }
    }

    private var subtitlePreviewCard: some View {
        let fontSize = CGFloat(15.0 * Double(prefs.subtitleScale) / 100.0)
        let textColor = Color(hex: prefs.subtitleColorHex)
        let boxOpacity: Double = {
            switch prefs.subtitleStyle {
            case .box55: return 0.55
            case .box85: return 0.85
            case .outline, .shadow: return 0.0
            }
        }()
        let alignment: Alignment = {
            switch prefs.subtitlePosition {
            case .low: return .bottom
            case .mid: return .center
            case .high: return .top
            }
        }()

        return ZStack(alignment: alignment) {
            LinearGradient(
                colors: [Color(white: 0.08), Color(white: 0.14), Color(white: 0.06)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            Text("ManiFlix — Xem phim mượt mà")
                .font(
                    prefs.subtitleFontFamily.isEmpty
                        ? .system(size: min(max(fontSize, 10), 26), weight: prefs.subtitleBold ? .bold : .regular)
                        : .custom(prefs.subtitleFontFamily, size: min(max(fontSize, 10), 26))
                )
                .fontWeight(prefs.subtitleBold ? .bold : .regular)
                .foregroundColor(textColor)
                .shadow(
                    color: prefs.subtitleStyle == .outline ? .black : (prefs.subtitleStyle == .shadow ? .black.opacity(0.9) : .clear),
                    radius: prefs.subtitleStyle == .outline ? 1.5 : (prefs.subtitleStyle == .shadow ? 4 : 0),
                    x: prefs.subtitleStyle == .shadow ? 1.5 : 0,
                    y: prefs.subtitleStyle == .shadow ? 2.0 : 0
                )
                .padding(.horizontal, boxOpacity > 0 ? 10 : 4)
                .padding(.vertical, boxOpacity > 0 ? 4 : 2)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(Color.black.opacity(boxOpacity))
                )
                .padding(.vertical, 10)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 82)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    @ViewBuilder
    private var subtitleCustomizationControls: some View {
        SubtitleCustomizationSectionView(engine: engine)
    }

    private struct SubtitleCustomizationSectionView: View {
        @ObservedObject var engine: PlayerEngine
        @ObservedObject private var prefs = AppPreferences.shared
        @ObservedObject private var fontManager = CustomFontManager.shared

        @State private var showFontImportChoice = false
        @State private var showFontUrlSheet = false
        @State private var showFontFileImporter = false
        @State private var fontUrlInput = ""
        @State private var fontStatusMessage: String?

        var body: some View {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Cỡ chữ phụ đề")
                    Spacer()
                    Text("\(prefs.subtitleScale)%")
                        .foregroundColor(.secondary)
                        .monospacedDigit()
                }
                Slider(
                    value: Binding(
                        get: { Double(prefs.subtitleScale) },
                        set: { next in
                            prefs.subtitleScale = Int(next.rounded())
                            engine.applySubtitleStyle()
                        }
                    ),
                    in: 60...200,
                    step: 5
                )
                .tint(prefs.currentAccentColor)
            }

            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Màu chữ")
                        .font(.subheadline)
                    Spacer()
                    ColorPicker(
                        "",
                        selection: Binding(
                            get: { Color(hex: prefs.subtitleColorHex) },
                            set: { newCol in
                                prefs.subtitleColorHex = newCol.toHexString()
                                engine.applySubtitleStyle()
                            }
                        ),
                        supportsOpacity: false
                    )
                    .labelsHidden()
                }
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 6), spacing: 10) {
                    ForEach(AppPreferences.subtitleColorHexPresets, id: \.self) { hex in
                        let selected = prefs.subtitleColorHex.caseInsensitiveCompare(hex) == .orderedSame
                        Button {
                            prefs.subtitleColorHex = hex
                            engine.applySubtitleStyle()
                            Haptics.impact(.light)
                        } label: {
                            ZStack {
                                Circle()
                                    .fill(Color(hex: hex))
                                    .frame(width: 26, height: 26)
                                    .overlay(
                                        Circle()
                                            .strokeBorder(Color.white.opacity(0.28), lineWidth: 1)
                                    )
                                if selected {
                                    Circle()
                                        .strokeBorder(prefs.currentAccentColor, lineWidth: 2.5)
                                        .frame(width: 33, height: 33)
                                }
                            }
                            .frame(height: 34)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Phông chữ")
                        .font(.subheadline)
                    Spacer()
                    if fontManager.isImporting {
                        ProgressView().scaleEffect(0.75)
                    }
                    Button {
                        showFontImportChoice = true
                        Haptics.impact(.light)
                    } label: {
                        Image(systemName: "link")
                            .font(.caption.weight(.bold))
                            .foregroundColor(.white)
                            .frame(width: 28, height: 28)
                            .background(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(Color.white.opacity(0.12))
                            )
                    }
                    .buttonStyle(.plain)
                }

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(CustomFontManager.builtInFonts, id: \.family) { item in
                            let selected = prefs.subtitleFontFamily == item.family
                            Button {
                                prefs.subtitleFontFamily = item.family
                                engine.applySubtitleStyle()
                                Haptics.impact(.light)
                            } label: {
                                Text(item.title)
                                    .font(item.family.isEmpty ? .caption.weight(.semibold) : .custom(item.family, size: 12))
                                    .foregroundColor(selected ? ManiFlixTheme.accentInkColor : .white)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 7)
                                    .background(
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .fill(selected ? prefs.currentAccentColor : Color.white.opacity(0.08))
                                    )
                            }
                            .buttonStyle(.plain)
                        }

                        ForEach(fontManager.customFonts) { cf in
                            let selected = prefs.subtitleFontFamily == cf.familyName
                            Button {
                                prefs.subtitleFontFamily = cf.familyName
                                engine.applySubtitleStyle()
                                Haptics.impact(.light)
                            } label: {
                                HStack(spacing: 5) {
                                    Text(cf.displayName)
                                        .font(.custom(cf.familyName, size: 12))
                                }
                                .foregroundColor(selected ? ManiFlixTheme.accentInkColor : .white)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 7)
                                .background(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(selected ? prefs.currentAccentColor : Color.white.opacity(0.12))
                                )
                            }
                            .buttonStyle(.plain)
                            .contextMenu {
                                Button(role: .destructive) {
                                    fontManager.deleteFont(cf)
                                    engine.applySubtitleStyle()
                                } label: {
                                    Label("Xóa phông chữ này", systemImage: "trash")
                                }
                            }
                        }
                    }
                    .padding(.vertical, 2)
                }

                if let msg = fontStatusMessage, !msg.isEmpty {
                    Text(msg)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
            .confirmationDialog("Thêm phông chữ phụ đề", isPresented: $showFontImportChoice, titleVisibility: .visible) {
                Button("Dán link font (URL)") {
                    fontUrlInput = ""
                    showFontUrlSheet = true
                }
                Button("Tải file font lên") {
                    showFontFileImporter = true
                }
                Button("Hủy", role: .cancel) {}
            }
            .sheet(isPresented: $showFontUrlSheet) {
                NavigationView {
                    Form {
                        Section(footer: Text("Hỗ trợ link Google Fonts, tệp .ttf / .otf / .woff / .woff2, CSS, GitHub, Dropbox hoặc Google Drive.")) {
                            TextField("https://fonts.google.com/specimen/...", text: $fontUrlInput)
                                .keyboardType(.URL)
                                .autocapitalization(.none)
                                .disableAutocorrection(true)
                        }
                        Section {
                            Button {
                                let target = fontUrlInput.trimmingCharacters(in: .whitespacesAndNewlines)
                                showFontUrlSheet = false
                                Task {
                                    do {
                                        let added = try await fontManager.importFont(fromRemoteURL: target)
                                        engine.applySubtitleStyle()
                                        fontStatusMessage = "Đã nạp font: \(added.displayName)"
                                        engine.showToast("Đã áp dụng font \(added.displayName)")
                                    } catch {
                                        fontStatusMessage = error.localizedDescription
                                        engine.showToast(error.localizedDescription)
                                    }
                                }
                            } label: {
                                Text("Tải và áp dụng")
                                    .font(.body.weight(.semibold))
                                    .frame(maxWidth: .infinity, alignment: .center)
                            }
                            .disabled(fontUrlInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }
                    }
                    .navigationTitle("Nhập link font")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Đóng") { showFontUrlSheet = false }
                        }
                    }
                }
                .preferredColorScheme(.dark)
            }
            .fileImporter(
                isPresented: $showFontFileImporter,
                allowedContentTypes: [.font, .item],
                allowsMultipleSelection: false
            ) { result in
                switch result {
                case .success(let urls):
                    guard let fileUrl = urls.first else { return }
                    Task {
                        do {
                            let added = try await fontManager.importFont(fromFileURL: fileUrl)
                            engine.applySubtitleStyle()
                            fontStatusMessage = "Đã nạp font: \(added.displayName)"
                            engine.showToast("Đã áp dụng font \(added.displayName)")
                        } catch {
                            fontStatusMessage = error.localizedDescription
                            engine.showToast(error.localizedDescription)
                        }
                    }
                case .failure(let err):
                    fontStatusMessage = err.localizedDescription
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("Kiểu nền & viền")
                    .font(.subheadline)
                HStack(spacing: 6) {
                    ForEach(SubtitleStyleMode.allCases) { styleMode in
                        let selected = (prefs.subtitleStyle == styleMode)
                        Button {
                            prefs.subtitleStyle = styleMode
                            engine.applySubtitleStyle()
                            Haptics.impact(.light)
                        } label: {
                            Text(styleMode.title(prefs.uiLanguage))
                                .font(.caption.weight(.semibold))
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 8)
                                .foregroundColor(selected ? ManiFlixTheme.accentInkColor : .white)
                                .background(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(selected ? prefs.currentAccentColor : Color.white.opacity(0.08))
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            Toggle("Chữ đậm (Bold)", isOn: Binding(
                get: { prefs.subtitleBold },
                set: { next in
                    prefs.subtitleBold = next
                    engine.applySubtitleStyle()
                    Haptics.impact(.light)
                }
            ))

            VStack(alignment: .leading, spacing: 8) {
                Text("Vị trí dọc")
                    .font(.subheadline)
                HStack(spacing: 6) {
                    ForEach(SubtitlePositionMode.allCases) { pos in
                        let selected = (prefs.subtitlePosition == pos)
                        Button {
                            prefs.subtitlePosition = pos
                            engine.applySubtitleStyle()
                            Haptics.impact(.light)
                        } label: {
                            Text(pos.title(prefs.uiLanguage))
                                .font(.caption.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 8)
                                .foregroundColor(selected ? ManiFlixTheme.accentInkColor : .white)
                                .background(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(selected ? prefs.currentAccentColor : Color.white.opacity(0.08))
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            Button(role: .destructive) {
                prefs.resetSubtitleDefaults()
                engine.applySubtitleStyle()
                Haptics.impact(.light)
            } label: {
                Label("Đặt lại phụ đề mặc định", systemImage: "arrow.counterclockwise")
            }
        }
    }

    @ViewBuilder
    private var freeAspectControls: some View {
        Toggle("Tự động tỉ lệ gốc", isOn: Binding(
            get: { engine.customAspectRatio <= 0 },
            set: { auto in
                engine.customAspectRatio = auto ? 0.0 : 1.78
                if !auto && engine.aspectMode != .freeCustom {
                    engine.updateAspectMode(.freeCustom)
                } else {
                    engine.syncVideoGravity()
                }
            }
        ))

        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Tỉ lệ khung tự do")
                Spacer()
                Text(engine.customAspectRatio <= 0 ? "Tự động" : String(format: "%.2f:1", engine.customAspectRatio))
                    .foregroundColor(.secondary)
                    .monospacedDigit()
            }
            Slider(
                value: Binding(
                    get: { engine.customAspectRatio > 0 ? engine.customAspectRatio : 1.78 },
                    set: { next in
                        engine.customAspectRatio = next
                        if engine.aspectMode != .freeCustom {
                            engine.updateAspectMode(.freeCustom)
                        } else {
                            engine.syncVideoGravity()
                        }
                    }
                ),
                in: 1.0...2.6,
                step: 0.02
            )
            .tint(prefs.currentAccentColor)
        }

        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Thu phóng (Zoom)")
                Spacer()
                Text("\(Int(round(engine.customZoom * 100)))%")
                    .foregroundColor(.secondary)
                    .monospacedDigit()
            }
            Slider(value: Binding(
                get: { engine.customZoom },
                set: { value in
                    if engine.aspectMode != .freeCustom { engine.updateAspectMode(.freeCustom) }
                    engine.customZoom = value
                }
            ), in: 0.5...2.0, step: 0.02)
                .tint(prefs.currentAccentColor)
        }

        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Co giãn ngang (X)")
                Spacer()
                Text("\(Int(round(engine.customScaleX * 100)))%")
                    .foregroundColor(.secondary)
                    .monospacedDigit()
            }
            Slider(value: Binding(
                get: { engine.customScaleX },
                set: { value in
                    if engine.aspectMode != .freeCustom { engine.updateAspectMode(.freeCustom) }
                    engine.customScaleX = value
                }
            ), in: 0.5...2.0, step: 0.02)
                .tint(prefs.currentAccentColor)
        }

        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Co giãn dọc (Y)")
                Spacer()
                Text("\(Int(round(engine.customScaleY * 100)))%")
                    .foregroundColor(.secondary)
                    .monospacedDigit()
            }
            Slider(value: Binding(
                get: { engine.customScaleY },
                set: { value in
                    if engine.aspectMode != .freeCustom { engine.updateAspectMode(.freeCustom) }
                    engine.customScaleY = value
                }
            ), in: 0.5...2.0, step: 0.02)
                .tint(prefs.currentAccentColor)
        }

        Toggle("Lật ngang khung hình", isOn: $engine.flipHorizontal)
        Toggle("Lật dọc khung hình", isOn: $engine.flipVertical)

        Button(role: .destructive) {
            engine.resetCustomAspect()
            Haptics.impact(.light)
        } label: {
            Label("Đặt lại tỉ lệ tự do", systemImage: "arrow.counterclockwise")
        }
    }

    private var aspectSheet: some View {
        NavigationView {
            Form {
                Section("Chế độ tỉ lệ") {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 84), spacing: 8)], spacing: 8) {
                        ForEach(PlayerAspectMode.allCases, id: \.self) { mode in
                            let selected = (engine.aspectMode == mode)
                            Button {
                                engine.updateAspectMode(mode)
                                Haptics.impact(.light)
                            } label: {
                                Text(mode.title)
                                    .font(.caption.weight(.semibold))
                                    .lineLimit(1)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 9)
                                    .foregroundColor(selected ? ManiFlixTheme.accentInkColor : .white)
                                    .background(
                                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                                            .fill(selected ? prefs.currentAccentColor : Color.white.opacity(0.08))
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 4)
                }

                Section("Chỉnh tỉ lệ màn hình tự do") {
                    freeAspectControls
                }
            }
            .navigationTitle("Tỉ lệ màn hình")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Xong") { showAspectSheet = false }
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private var communitySheet: some View {
        NavigationView {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 12) {
                        CachedPosterImage(
                            url: engine.movie.displayPosterURL,
                            fallbackURL: engine.movie.displayThumbURL,
                            maxPixelSize: 200
                        )
                        .frame(width: 58, height: 84)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                        VStack(alignment: .leading, spacing: 4) {
                            Text(engine.movie.localizedPrimaryTitle(prefs.uiLanguage))
                                .font(.headline)
                                .foregroundColor(.white)
                                .lineLimit(2)
                            if let epName = engine.currentEpisode?.name, !epName.isEmpty {
                                Text(epName)
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                            if !engine.movie.plainSynopsis.isEmpty {
                                Text(engine.movie.plainSynopsis)
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                                    .lineLimit(2)
                            }
                        }
                        Spacer()
                    }
                    .padding(12)
                    .adaptiveGlassCard(cornerRadius: 16)

                    MovieCommunitySection(slug: engine.movie.slug)
                }
                .padding(16)
            }
            .background(Color.black.ignoresSafeArea())
            .navigationTitle("Cộng đồng phim")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Xong") { showCommunitySheet = false }
                }
            }
        }
        .preferredColorScheme(.dark)
        .tint(prefs.currentAccentColor)
    }

    private func toggleControls() {
        withAnimation(.easeInOut(duration: 0.18)) {
            showControls.toggle()
        }
        if showControls {
            scheduleAutoHide()
        }
    }

    private func scheduleAutoHide() {
        autoHideTask?.cancel()
        autoHideTask = Task {
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            guard !Task.isCancelled else { return }
            if engine.isPlaying && !isDraggingScrubber {
                withAnimation(.easeOut(duration: 0.22)) {
                    showControls = false
                }
            }
        }
    }

    private func triggerSeekPulse(_ text: String) {
        seekPulseText = text
        Haptics.impact(.light)
        Task {
            try? await Task.sleep(nanoseconds: 600_000_000)
            if seekPulseText == text {
                seekPulseText = nil
            }
        }
    }

    private func currentBrightness() -> Double {
        let screen = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.screen }.first ?? UIScreen.main
        return Double(screen.brightness)
    }

    private func setBrightness(_ val: Double) {
        let screen = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.screen }.first ?? UIScreen.main
        screen.brightness = CGFloat(val)
    }

    private func markerSegmentColor(type: String?) -> Color {
        switch type {
        case "ad": return Color(red: 0.13, green: 0.77, blue: 0.37)
        case "recap": return Color(red: 0.93, green: 0.28, blue: 0.60)
        case "credit": return Color(red: 0.96, green: 0.62, blue: 0.04)
        default: return Color(red: 0.03, green: 0.57, blue: 0.70)
        }
    }
}

struct WatchmakerSpatialButton: View {
    let isHeadphoneOutput: Bool
    let accentColor: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            WatchmakerSpatialMorphCanvas(
                morphProgress: isHeadphoneOutput ? 1.0 : 0.0,
                isHeadphoneOutput: isHeadphoneOutput,
                accentColor: accentColor
            )
            .animation(.spring(response: 0.72, dampingFraction: 0.80, blendDuration: 0.12), value: isHeadphoneOutput)
        }
        .buttonStyle(.plain)
        .adaptiveGlassCapsule()
        .accessibilityLabel(isHeadphoneOutput ? "Spatial Audio & Cài đặt phát" : "Cài đặt trình phát")
    }
}

private struct WatchmakerSpatialMorphCanvas: View, Animatable {
    var morphProgress: CGFloat
    let isHeadphoneOutput: Bool
    let accentColor: Color

    var animatableData: CGFloat {
        get { morphProgress }
        set { morphProgress = newValue }
    }

    private static let spatialLetters: [String] = ["S", "p", "a", "t", "i", "a", "l"]

    private func clamp01(_ v: CGFloat) -> CGFloat {
        min(max(v, 0.0), 1.0)
    }

    private func smoothstep(_ edge0: CGFloat, _ edge1: CGFloat, _ x: CGFloat) -> CGFloat {
        let t = clamp01((x - edge0) / max(edge1 - edge0, 0.0001))
        return t * t * (3.0 - 2.0 * t)
    }

    private func lerp(_ a: CGFloat, _ b: CGFloat, _ t: CGFloat) -> CGFloat {
        a + (b - a) * t
    }

    var body: some View {
        let clampedP = min(max(morphProgress, -0.02), 1.05)
        let pillWidth = 36.0 + (108.0 - 36.0) * clamp01(clampedP)
        let pauseIdle = isHeadphoneOutput && morphProgress > 0.996

        TimelineView(.animation(minimumInterval: 1.0 / 120.0, paused: pauseIdle)) { timeline in
            Canvas { context, size in
                let p = clamp01(morphProgress)
                let centerY = size.height * 0.5
                let hubCenter = CGPoint(x: lerp(size.width * 0.5, 19.5, smoothstep(0.0, 0.35, p)), y: centerY)
                let elapsed = CGFloat(timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 3600.0))

                // 1. Watchmaker gear (18 fine micro-teeth, double precision rim, 3 radial 120° spokes, center axle ring)
                let gearAlpha = 1.0 - smoothstep(0.24, 0.56, p)
                let baseIdleAngle = elapsed * 0.32
                let spinAcceleration = pow(p, 1.55) * .pi * 3.2
                let gearAngle = baseIdleAngle + spinAcceleration

                if gearAlpha > 0.005 {
                    let gearScale = 1.0 - 0.14 * smoothstep(0.18, 0.56, p)
                    context.drawLayer { layerCtx in
                        layerCtx.opacity = Double(gearAlpha)
                        layerCtx.translateBy(x: hubCenter.x, y: hubCenter.y)
                        layerCtx.rotate(by: .radians(Double(gearAngle)))
                        layerCtx.scaleBy(x: gearScale, y: gearScale)

                        let rOuter: CGFloat = 9.3
                        let rToothTip: CGFloat = 11.45
                        let rInnerRim: CGFloat = 7.1
                        let rAxle: CGFloat = 2.65

                        // 18 precision trapezoidal micro-teeth
                        let toothCount = 18
                        let stepAngle = (2.0 * .pi) / CGFloat(toothCount)
                        var teethPath = Path()
                        for i in 0..<toothCount {
                            let mid = CGFloat(i) * stepAngle
                            let halfBase: CGFloat = stepAngle * 0.25
                            let halfTip: CGFloat = stepAngle * 0.14

                            let p0 = CGPoint(x: cos(mid - halfBase) * (rOuter - 0.25), y: sin(mid - halfBase) * (rOuter - 0.25))
                            let p1 = CGPoint(x: cos(mid - halfTip) * rToothTip, y: sin(mid - halfTip) * rToothTip)
                            let p2 = CGPoint(x: cos(mid + halfTip) * rToothTip, y: sin(mid + halfTip) * rToothTip)
                            let p3 = CGPoint(x: cos(mid + halfBase) * (rOuter - 0.25), y: sin(mid + halfBase) * (rOuter - 0.25))

                            teethPath.move(to: p0)
                            teethPath.addLine(to: p1)
                            teethPath.addLine(to: p2)
                            teethPath.addLine(to: p3)
                            teethPath.closeSubpath()
                        }
                        layerCtx.fill(teethPath, with: .color(.white))

                        // Double precision rim
                        let outerRim = Path(ellipseIn: CGRect(x: -rOuter, y: -rOuter, width: rOuter * 2.0, height: rOuter * 2.0))
                        layerCtx.stroke(outerRim, with: .color(.white), lineWidth: 1.25)

                        let innerRim = Path(ellipseIn: CGRect(x: -rInnerRim, y: -rInnerRim, width: rInnerRim * 2.0, height: rInnerRim * 2.0))
                        layerCtx.stroke(innerRim, with: .color(.white.opacity(0.88)), lineWidth: 0.9)

                        // 3 slender 120° radial spokes
                        var spokesPath = Path()
                        for s in 0..<3 {
                            let a = CGFloat(s) * (2.0 * .pi / 3.0) - (.pi * 0.5)
                            spokesPath.move(to: CGPoint(x: cos(a) * rAxle, y: sin(a) * rAxle))
                            spokesPath.addLine(to: CGPoint(x: cos(a) * rInnerRim, y: sin(a) * rInnerRim))
                        }
                        layerCtx.stroke(spokesPath, with: .color(.white), style: StrokeStyle(lineWidth: 1.15, lineCap: .round))

                        // Center axle ring + hub jewel dot
                        let axleRing = Path(ellipseIn: CGRect(x: -rAxle, y: -rAxle, width: rAxle * 2.0, height: rAxle * 2.0))
                        layerCtx.stroke(axleRing, with: .color(.white), lineWidth: 1.15)

                        let jewelDot = Path(ellipseIn: CGRect(x: -0.9, y: -0.9, width: 1.8, height: 1.8))
                        layerCtx.fill(jewelDot, with: .color(.white.opacity(0.9)))
                    }
                }

                // 2. Luminous fan-out trails from micro-teeth & 3 spokes during transition
                let trailEnvelope = sin(smoothstep(0.04, 0.72, p) * .pi)
                if trailEnvelope > 0.01 {
                    let spread = smoothstep(0.06, 0.72, p)
                    let trailCount = 18
                    for i in 0..<trailCount {
                        let baseA = gearAngle + CGFloat(i) * (2.0 * .pi / CGFloat(trailCount))
                        let isSpokeAligned = (i % 6 == 0)
                        let rStart = lerp(8.5, 16.0, spread)
                        let rEnd = rStart + (isSpokeAligned ? 7.5 : 4.2) * trailEnvelope
                        let sweep = baseA + 0.35 * spread
                        let driftX = spread * 14.0 * (0.25 + 0.75 * max(0, cos(baseA)))

                        var trail = Path()
                        trail.move(to: CGPoint(x: hubCenter.x + cos(baseA) * rStart + driftX * 0.25, y: hubCenter.y + sin(baseA) * rStart))
                        trail.addQuadCurve(
                            to: CGPoint(x: hubCenter.x + cos(sweep) * rEnd + driftX, y: hubCenter.y + sin(sweep) * rEnd),
                            control: CGPoint(x: hubCenter.x + cos(baseA + 0.16) * ((rStart + rEnd) * 0.55) + driftX * 0.55, y: hubCenter.y + sin(baseA + 0.16) * ((rStart + rEnd) * 0.55))
                        )
                        let strokeColor = isSpokeAligned
                            ? accentColor.opacity(Double(0.85 * trailEnvelope))
                            : Color.white.opacity(Double(0.55 * trailEnvelope))
                        context.stroke(
                            trail,
                            with: .color(strokeColor),
                            style: StrokeStyle(lineWidth: isSpokeAligned ? 1.5 : 0.9, lineCap: .round)
                        )
                    }
                }

                // 3. AirPods Pro symbol + subtle acoustic wave arc
                let podsT = smoothstep(0.28, 0.68, p)
                if podsT > 0.005 {
                    let podsCenter = CGPoint(x: lerp(hubCenter.x, 21.0, podsT), y: centerY)
                    let podsScale = lerp(0.32, 1.0, podsT)
                    let podsRot = lerp(-0.34, 0.0, podsT)
                    let resolvedPods = context.resolve(
                        Text(Image(systemName: "airpodspro"))
                            .font(.system(size: 13.0, weight: .semibold))
                            .foregroundColor(.white)
                    )
                    context.drawLayer { ctx in
                        ctx.opacity = Double(smoothstep(0.0, 0.55, podsT))
                        ctx.translateBy(x: podsCenter.x, y: podsCenter.y)
                        ctx.rotate(by: .radians(Double(podsRot)))
                        ctx.scaleBy(x: podsScale, y: podsScale)
                        ctx.draw(resolvedPods, at: .zero, anchor: .center)
                    }

                    let waveT = smoothstep(0.45, 0.88, p)
                    if waveT > 0.01 {
                        for idx in 0..<2 {
                            let radius: CGFloat = idx == 0 ? 11.2 : 14.0
                            let waveAlpha = (idx == 0 ? 0.65 : 0.36) * waveT
                            var arc = Path()
                            arc.addArc(
                                center: CGPoint(x: podsCenter.x + 1.5, y: podsCenter.y),
                                radius: radius,
                                startAngle: .degrees(-28),
                                endAngle: .degrees(28),
                                clockwise: false
                            )
                            context.stroke(
                                arc,
                                with: .color(idx == 0 ? Color.white.opacity(Double(waveAlpha)) : accentColor.opacity(Double(waveAlpha))),
                                style: StrokeStyle(lineWidth: 1.15, lineCap: .round)
                            )
                        }
                    }
                }

                // 4. "S p a t i a l" 7-letter spiral uncoil (0->1) and reverse "l a i t a p S" peel (1->0)
                let resolvedLetters = Self.spatialLetters.map { ch in
                    context.resolve(
                        Text(ch)
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundColor(.white)
                    )
                }
                let letterWidths = resolvedLetters.map { $0.measure(in: CGSize(width: 60, height: 30)).width }
                let kerning: CGFloat = 0.5
                var cursorX: CGFloat = 41.0
                var targetCenters: [CGFloat] = []
                for w in letterWidths {
                    targetCenters.append(cursorX + w * 0.5)
                    cursorX += w + kerning
                }

                for i in 0..<resolvedLetters.count {
                    let start = 0.18 + CGFloat(i) * 0.068
                    let end = start + 0.36
                    let t = smoothstep(start, end, p)
                    guard t > 0.004 else { continue }

                    let inv = 1.0 - t
                    let spiralAngle = inv * (.pi * 1.45 + CGFloat(i) * 0.34)
                    let spiralRadius = inv * (9.5 + CGFloat(i) * 1.15)
                    let curX = lerp(hubCenter.x, targetCenters[i], t) + cos(spiralAngle) * spiralRadius * 0.36
                    let curY = centerY + sin(spiralAngle) * spiralRadius * 0.68
                    let letterRot = inv * (i % 2 == 0 ? -0.92 : 0.92)
                    let letterScale = 0.28 + 0.72 * t
                    let letterAlpha = smoothstep(0.0, 0.42, t)

                    context.drawLayer { ctx in
                        ctx.opacity = Double(letterAlpha)
                        ctx.translateBy(x: curX, y: curY)
                        ctx.rotate(by: .radians(Double(letterRot)))
                        ctx.scaleBy(x: letterScale, y: letterScale)
                        ctx.draw(resolvedLetters[i], at: .zero, anchor: .center)
                    }
                }
            }
        }
        .frame(width: pillWidth, height: 36)
        .contentShape(Capsule())
    }
}
