import SwiftUI

struct SettingsView: View {
    @ObservedObject private var prefs = AppPreferences.shared
    @ObservedObject private var spatial = AudioSpatialEngine.shared
    @ObservedObject private var appState = AppState.shared
    @ObservedObject private var updates = UpdateManager.shared
    @Environment(\.colorScheme) private var colorScheme

    @State private var secretStep = 0
    @State private var showSecretPrompt = false
    private let secretSteps = [
        ("Một góc riêng của ManiFlix", "Danh mục này có nội dung dành cho người trưởng thành.", "Tiếp tục"),
        ("Hiện trên thiết bị này?", "Phim từ danh mục này có thể xuất hiện trong Tiếp tục xem khi Bí mật đang bật.", "Mình hiểu"),
        ("Mở cửa nhé?", "Bạn có thể đóng lại bất cứ lúc nào trong Cài đặt.", "Mở Bí mật")
    ]

    var body: some View {
        Form {
            if appState.secretSettingsOpens >= 5 {
            Toggle(prefs.tr("Bí mật", "Secret"), isOn: Binding(
                get: { appState.secretMode },
                set: { enabled in
                    if enabled { secretStep = 0; showSecretPrompt = true }
                    else { appState.secretMode = false }
                }
            ))
            .sheet(isPresented: $showSecretPrompt) {
                let step = secretSteps[secretStep]
                VStack(alignment: .leading, spacing: 18) {
                    Text(step.0).font(.title2.bold())
                    Text(step.1).foregroundStyle(.secondary)
                    HStack {
                        Button("Để sau") { showSecretPrompt = false }
                            .keyboardShortcut(.cancelAction)
                        Spacer()
                        Button(step.2) {
                            if secretStep == secretSteps.count - 1 {
                                appState.secretMode = true
                                showSecretPrompt = false
                            } else {
                                secretStep += 1
                            }
                        }
                        .buttonStyle(.borderedProminent)
                    }
                }
                .padding(28)
                .frame(maxWidth: 460)
            }
            }
            Section(prefs.tr("Ngôn ngữ & Phụ đề", "Language & Subtitles")) {
                Picker(prefs.tr("Ngôn ngữ ứng dụng", "App Language"), selection: $prefs.uiLanguage) {
                    Text("Tiếng Việt").tag("vi")
                    Text("English").tag("en")
                }
                Picker(prefs.tr("Phụ đề mặc định", "Default Subtitle"), selection: $prefs.defaultSubtitleLang) {
                    Text("Tiếng Việt").tag("vi")
                    Text("English").tag("en")
                    Text(prefs.tr("Tắt phụ đề", "Off")).tag("off")
                }
            }

            Section(prefs.tr("Tài khoản", "Account")) {
                if appState.isLoggedIn, let user = appState.currentUser {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(user.displayName ?? user.username)
                                .font(.subheadline.weight(.semibold))
                            Text("@\(user.username)")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                        Spacer()
                        Button("Đăng xuất", role: .destructive) {
                            appState.logout()
                        }
                        .font(.caption)
                    }
                } else {
                    Button {
                        appState.showAuthSheet = true
                    } label: {
                        Text("Đăng nhập hoặc tạo tài khoản")
                    }
                }
            }

            if appState.secretMode {
                Section {
                    NavigationLink(destination: SecretCatalogView()) {
                        Label(prefs.tr("Bí mật", "Private"), systemImage: "lock")
                    }
                }
            }

            if appState.isAdmin {
                Section("Quản trị") {
                    NavigationLink {
                        AdminPanelView()
                    } label: {
                        HStack {
                            Label("Admin Panel", systemImage: "shield.lefthalf.filled")
                            Spacer()
                            if appState.isSuperAdmin {
                                Text("Super Admin")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundColor(prefs.currentAccentColor)
                            }
                        }
                    }
                }
            }

            Section("Giao diện & Chẩn đoán") {
                NavigationLink {
                    ThemeSettingsView()
                } label: {
                    HStack {
                        Label("Giao diện & Chủ đề", systemImage: "paintpalette")
                        Spacer()
                        Text(prefs.themeMode.title)
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }

                NavigationLink {
                    DeviceMonitorView()
                } label: {
                    HStack {
                        Label("Kiểm tra mạng & Thiết bị", systemImage: "waveform.path.ecg")
                        Spacer()
                        Text(spatial.outputRouteName)
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                    }
                }
            }

            Section("Widget màn hình chính") {
                Picker("Nội dung ưu tiên", selection: $prefs.widgetFeedMode) {
                    ForEach(WidgetFeedMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }

                Button {
                    WidgetSyncBridge.shared.syncFromCurrentState(force: true)
                    appState.showBanner("Đã làm mới dữ liệu Widget")
                    Haptics.notify(.success)
                } label: {
                    Label("Làm mới Widget ngay", systemImage: "arrow.clockwise")
                }
            }

            Section {
                HStack {
                    Text("Đầu ra âm thanh")
                    Spacer()
                    Text(spatial.outputRouteName)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }

                HStack {
                    Text("Theo dõi chuyển động đầu")
                    Spacer()
                    Text(spatial.isHeadTrackingHardwareReady ? "Hỗ trợ" : "Không hoạt động")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }

                Picker("Âm thanh không gian", selection: $prefs.spatialAudioMode) {
                    ForEach(SpatialAudioMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }

                Picker("Cấu hình âm", selection: $prefs.soundProfile) {
                    ForEach(SoundProfileMode.allCases) { prof in
                        Text(prof.title).tag(prof)
                    }
                }

                Picker("Xử lý cao độ khi tua", selection: $prefs.pitchAlgorithm) {
                    ForEach(AudioPitchAlgorithmMode.allCases) { alg in
                        Text(alg.title).tag(alg)
                    }
                }

                VStack(alignment: .leading) {
                    HStack {
                        Text("Âm lượng nội bộ")
                        Spacer()
                        Text("\(Int(prefs.comfortGain * 100))%")
                            .foregroundColor(.secondary)
                    }
                    Slider(value: $prefs.comfortGain, in: 0.35...1.0, step: 0.05)
                }
            } header: {
                Text("Âm thanh")
            }

            Section("Trình phát") {
                Toggle("Tự mở Picture in Picture", isOn: $prefs.autoPiP)
                Toggle("Phát tiếp khi khóa màn hình", isOn: $prefs.lockScreenBackgroundPlayback)
                Toggle("Tự xoay ngang khi xem", isOn: $prefs.autoRotateLandscape)
                Toggle("Tự cắt đoạn quảng cáo", isOn: $prefs.autoCutAds)
                Toggle("Tự chuyển tập tiếp theo", isOn: $prefs.autoNextEpisode)

                Picker("Mở đầu & kết thúc", selection: $prefs.introSkipBehavior) {
                    ForEach(IntroSkipBehavior.allCases) { m in
                        Text(m.title).tag(m)
                    }
                }

                Picker("Chạm đúp để tua", selection: $prefs.doubleTapSeekSeconds) {
                    Text("5 giây").tag(5)
                    Text("10 giây").tag(10)
                    Text("15 giây").tag(15)
                    Text("30 giây").tag(30)
                }

                Picker("Nhấn giữ để tăng tốc", selection: $prefs.longPressSpeed) {
                    Text("1.5x").tag(1.5)
                    Text("2.0x").tag(2.0)
                    Text("2.5x").tag(2.5)
                    Text("3.0x").tag(3.0)
                }

                Picker("Bộ đệm tải trước", selection: $prefs.forwardBufferSeconds) {
                    Text("15 giây").tag(15.0)
                    Text("45 giây").tag(45.0)
                    Text("90 giây").tag(90.0)
                    Text("120 giây").tag(120.0)
                }

                Picker("Trình phát mặc định", selection: $prefs.externalPlayer) {
                    ForEach(ExternalPlayerOption.allCases) { opt in
                        Text(opt.title).tag(opt)
                    }
                }
            }

            Section("Ứng dụng") {
                HStack {
                    Text("Phiên bản")
                    Spacer()
                    Text(updates.displayVersion)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }

                Button {
                    Task { await updates.checkForUpdates(manual: true) }
                } label: {
                    HStack {
                        Text("Kiểm tra cập nhật")
                        Spacer()
                        if updates.isChecking {
                            ProgressView().scaleEffect(0.8)
                        }
                    }
                }

                if !updates.lastCheckNote.isEmpty {
                    Text(updates.lastCheckNote)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }

                Button("Đặt lại mặc định", role: .destructive) {
                    prefs.resetToDefaults()
                    Haptics.notify(.warning)
                }
            }
        }
        .adaptiveHiddenScrollBackground()
        .background(ManiFlixTheme.background(scheme: colorScheme).ignoresSafeArea())
        .navigationTitle("Cài đặt")
        .onAppear { appState.secretSettingsOpens = min(5, appState.secretSettingsOpens + 1) }
        .adaptiveSoftScrollEdge()
    }
}
