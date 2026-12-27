import SwiftUI
import UIKit
import UserNotifications

final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        Task { @MainActor in
            MusicLiveLyrics.shared.end()
            CustomFontManager.shared.registerAllOnLaunch()
        }
        return true
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        if #available(iOS 14.0, *) {
            completionHandler([.banner, .sound])
        } else {
            completionHandler([.alert, .sound])
        }
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let userInfo = response.notification.request.content.userInfo
        if let slug = userInfo["slug"] as? String, !slug.isEmpty {
            Task { @MainActor in
                AppState.shared.deepLinkSlug = slug
            }
        }
        completionHandler()
    }

    func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        OrientationController.allowedMask
    }
}

@main
struct ManiFlixApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @StateObject private var appState = AppState.shared
    @StateObject private var prefs = AppPreferences.shared
    @StateObject private var updates = UpdateManager.shared
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootTabScaffold()
                .preferredColorScheme(prefs.resolvedColorScheme)
                .tint(prefs.currentAccentColor)
                .task {
                    async let sessionTask: Void = appState.bootstrapSession()
                    async let noticeTask: Void = appState.refreshActiveAnnouncement()
                    async let updateTask: Void = updates.checkForUpdates(manual: false)
                    async let seasonalTask: Void = SeasonalThemeManager.shared.syncIfNeeded()
                    async let remindersTask: Void = UpcomingReminderManager.shared.checkRemindersIfNeeded()
                    _ = await (sessionTask, noticeTask, updateTask, seasonalTask, remindersTask)
                }
                .task(id: scenePhase) {
                    guard scenePhase == .active else { return }
                    await SeasonalThemeManager.shared.syncIfNeeded()
                    // Follow the server's Vietnam date while the app stays open.
                    var calendar = Calendar(identifier: .gregorian)
                    calendar.timeZone = TimeZone(identifier: "Asia/Ho_Chi_Minh") ?? .current
                    while !Task.isCancelled {
                        guard let midnight = calendar.dateInterval(of: .day, for: Date())?.end else { return }
                        let delay = max(1, midnight.timeIntervalSinceNow + 1)
                        do { try await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000)) }
                        catch { return }
                        await SeasonalThemeManager.shared.syncIfNeeded(force: true)
                    }
                }
                .onChange(of: scenePhase) { phase in
                    if phase == .active {
                        Task {
                            await appState.refreshActiveAnnouncement()
                            await UpcomingReminderManager.shared.checkRemindersIfNeeded()
                        }
                    }
                }
                .onOpenURL { url in
                    handleIncomingURL(url)
                }
                .fullScreenCover(isPresented: $appState.isPlayerPresented, onDismiss: {
                    OrientationController.forcePortrait()
                    appState.dismissPlayerKeepPiPIfNeeded()
                }) {
                    if let engine = appState.activeEngine {
                        ManiFlixPlayerView(engine: engine)
                    }
                }
                .sheet(isPresented: $appState.showAuthSheet) {
                    AuthSheetView()
                }
                .sheet(isPresented: Binding(
                    get: { !prefs.hasCompletedLanguageSetup },
                    set: { if !$0 { prefs.hasCompletedLanguageSetup = true } }
                )) {
                    LanguageOnboardingSheet()
                }
                .sheet(isPresented: $updates.showSoftPrompt) {
                    UpdatePromptView(isForced: false)
                }
                .fullScreenCover(isPresented: $updates.showForceBlocker) {
                    UpdatePromptView(isForced: true)
                }
        }
    }

    private func handleIncomingURL(_ url: URL) {
        if url.scheme == "maniflix" && url.host == "movie" {
            let slug = url.lastPathComponent
            if !slug.isEmpty && slug != "movie" {
                appState.deepLinkSlug = slug
                let comps = URLComponents(url: url, resolvingAgainstBaseURL: false)
                if comps?.queryItems?.contains(where: { $0.name == "resume" && $0.value == "1" }) == true {
                    if let engine = appState.activeEngine, engine.movie.slug == slug {
                        appState.isPlayerPresented = true
                        if !engine.isPlaying {
                            engine.togglePlayPause()
                        }
                    } else {
                        Task {
                            await appState.quickWatch(slug: slug)
                        }
                    }
                }
            }
        }
    }
}

struct LanguageOnboardingSheet: View {
    @ObservedObject private var prefs = AppPreferences.shared
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Chọn ngôn ngữ / Choose Language")
                    .font(.title2.weight(.bold))
                Text("Lựa chọn sẽ tự động thiết lập ngôn ngữ giao diện và phụ đề mặc định khi phát phim.")
                    .font(.subheadline)
                    .foregroundColor(.secondary)

                Button {
                    prefs.uiLanguage = "vi"
                    prefs.defaultSubtitleLang = "vi"
                    prefs.hasCompletedLanguageSetup = true
                    dismiss()
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Tiếng Việt").font(.headline)
                            Text("Giao diện Tiếng Việt • Phụ đề mặc định: Tiếng Việt").font(.caption).foregroundColor(.secondary)
                        }
                        Spacer()
                        Image(systemName: "checkmark.circle.fill").foregroundColor(prefs.currentAccentColor)
                    }
                    .padding(14)
                    .background(Color.secondary.opacity(0.12))
                    .cornerRadius(14)
                }
                .buttonStyle(.plain)

                Button {
                    prefs.uiLanguage = "en"
                    prefs.defaultSubtitleLang = "en"
                    prefs.hasCompletedLanguageSetup = true
                    dismiss()
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("English").font(.headline)
                            Text("English Interface • Default Subtitle: English").font(.caption).foregroundColor(.secondary)
                        }
                        Spacer()
                        Image(systemName: "globe").foregroundColor(prefs.currentAccentColor)
                    }
                    .padding(14)
                    .background(Color.secondary.opacity(0.12))
                    .cornerRadius(14)
                }
                .buttonStyle(.plain)

                Spacer()
            }
            .padding(22)
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}

struct RootTabScaffold: View {
    @ObservedObject private var prefs = AppPreferences.shared
    @ObservedObject private var appState = AppState.shared
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var activeTab = "home"
    @State private var previousTab = "home"
    private var tabSelection: Binding<String> {
        Binding(get: { activeTab }, set: { next in
            if activeTab == "music" && next == "search" {
                NotificationCenter.default.post(name: .focusMusicSearch, object: nil)
                return
            }
            if next == "music" && activeTab != next { previousTab = activeTab }
            activeTab = next
        })
    }

    private var musicTab: some View {
        navWrapper { ManiFlixMusicView(onCancel: { activeTab = previousTab }) }
    }

    @State private var noticeDragOffsetY: CGFloat = 0

    var body: some View {
        ZStack(alignment: .bottom) {
            // Keeps AVPlayerLayer anchored in window when PiP is floating while browsing in-app
            if let engine = appState.activeEngine, !appState.isPlayerPresented {
                SharedPlayerLayerHost(engine: engine)
                    .frame(width: 1, height: 1)
                    .opacity(0.01)
                    .allowsHitTesting(false)
            }

            Group {
                #if compiler(>=6.2)
                if #available(iOS 26.0, *), prefs.glassStyle.shouldUseLiquidGlass {
                    TabView(selection: tabSelection) {
                        Tab("Trang chủ", systemImage: "play.square.stack", value: "home") {
                            navWrapper { DiscoverView() }
                        }
                        Tab("Nhạc", systemImage: "music.note", value: "music") {
                            musicTab
                        }
                        Tab("Tủ phim", systemImage: "bookmark", value: "library") {
                            navWrapper { LibraryView() }
                        }
                        if appState.secretMode && horizontalSizeClass == .regular {
                            Tab("Bí mật", systemImage: "lock", value: "secret") {
                                navWrapper { SecretCatalogView() }
                            }
                        }
                        if appState.isAdmin && horizontalSizeClass == .regular {
                            Tab("Admin", systemImage: "shield.lefthalf.filled", value: "admin") {
                                navWrapper { AdminPanelView() }
                            }
                        }
                        Tab("Cài đặt", systemImage: "gearshape", value: "settings") {
                            navWrapper { SettingsView() }
                        }
                        Tab(activeTab == "music" ? "Tìm nhạc" : "Tìm kiếm", systemImage: "magnifyingglass", value: "search", role: .search) {
                            navWrapper { CatalogSearchView() }
                        }
                    }
                    .tabBarMinimizeBehavior(.onScrollDown)
                } else {
                    legacyTabScaffold
                }
                #else
                legacyTabScaffold
                #endif
            }

            if let engine = appState.activeEngine, !appState.isPlayerPresented {
                miniPiPBar(engine: engine)
                    .frame(maxWidth: horizontalSizeClass == .regular ? 520 : .infinity)
                    .padding(.horizontal, 14)
                    .padding(.bottom, 58)
            }

            if let banner = appState.globalBannerMessage {
                VStack {
                    Text(banner)
                        .font(.caption.weight(.semibold))
                        .foregroundColor(ManiFlixTheme.primaryText(colorScheme))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .adaptiveGlassCapsule(interactive: false)
                        .padding(.top, appState.visibleAnnouncement == nil ? 10 : 96)
                    Spacer()
                }
                .allowsHitTesting(false)
                .zIndex(50)
            }

            if let notice = appState.visibleAnnouncement {
                VStack {
                    topAnnouncementBanner(notice)
                        .frame(maxWidth: horizontalSizeClass == .regular ? 540 : .infinity)
                        .padding(.horizontal, 14)
                        .padding(.top, 8)
                    Spacer()
                }
                .transition(.move(edge: .top).combined(with: .opacity))
                .zIndex(45)
            }
        }
        .animation(.spring(response: 0.42, dampingFraction: 0.82), value: appState.visibleAnnouncement?.id)
        .sheet(isPresented: Binding(
            get: { appState.deepLinkSlug != nil },
            set: { if !$0 { appState.deepLinkSlug = nil } }
        )) {
            if let slug = appState.deepLinkSlug {
                navWrapper {
                    MovieDetailView(slug: slug, seedMovie: nil)
                }
            }
        }
    }

    private func miniPiPBar(engine: PlayerEngine) -> some View {
        HStack(spacing: 11) {
            Button {
                appState.isPlayerPresented = true
            } label: {
                HStack(spacing: 11) {
                    CachedPosterImage(url: engine.movie.displayPosterURL, fallbackURL: engine.movie.displayThumbURL, maxPixelSize: 160)
                        .frame(width: 40, height: 40)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .shadow(color: Color.black.opacity(0.35), radius: 4, x: 0, y: 2)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(engine.movie.name)
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(ManiFlixTheme.primaryText(colorScheme))
                            .lineLimit(1)
                        Text(engine.isPiPActive ? "Đang phát thu nhỏ" : (engine.currentEpisode?.name ?? "Đang phát"))
                            .font(.caption2)
                            .foregroundColor(ManiFlixTheme.secondaryText(colorScheme))
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button {
                engine.togglePlayPause()
            } label: {
                Image(systemName: engine.isPlaying ? "pause.fill" : "play.fill")
                    .font(.body.weight(.semibold))
                    .foregroundColor(ManiFlixTheme.primaryText(colorScheme))
                    .frame(width: 34, height: 34)
            }

            Button {
                appState.stopPlaybackCompletely()
            } label: {
                Image(systemName: "xmark")
                    .font(.caption.weight(.semibold))
                    .foregroundColor(ManiFlixTheme.secondaryText(colorScheme))
                    .frame(width: 28, height: 34)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .adaptiveGlassCard(cornerRadius: 16, interactive: true)
    }

    private var legacyTabScaffold: some View {
        TabView(selection: tabSelection) {
            navWrapper { DiscoverView() }
                .tabItem { Label("Trang chủ", systemImage: "play.square.stack") }.tag("home")

            musicTab
                .tabItem { Label("Nhạc", systemImage: "music.note") }
                .tag("music")

            navWrapper { CatalogSearchView() }
                .tabItem { Label(activeTab == "music" ? "Tìm nhạc" : "Tìm kiếm", systemImage: "magnifyingglass") }.tag("search")

            navWrapper { LibraryView() }
                .tabItem { Label("Tủ phim", systemImage: "bookmark") }.tag("library")

            if appState.secretMode && horizontalSizeClass == .regular {
                navWrapper { SecretCatalogView() }
                    .tabItem { Label("Bí mật", systemImage: "lock") }.tag("secret")
            }

            if appState.isAdmin && horizontalSizeClass == .regular {
                navWrapper { AdminPanelView() }
                    .tabItem { Label("Admin", systemImage: "shield.lefthalf.filled") }.tag("admin")
            }

            navWrapper { SettingsView() }
                .tabItem { Label("Cài đặt", systemImage: "gearshape") }.tag("settings")
        }
    }

    private func noticeAccentColor(_ level: String?) -> Color {
        switch (level ?? "info").lowercased() {
        case "maintenance", "warn":
            return Color.orange
        case "important":
            return prefs.currentAccentColor
        default:
            return prefs.currentAccentColor
        }
    }

    private func noticeIconName(_ level: String?) -> String {
        switch (level ?? "info").lowercased() {
        case "maintenance":
            return "wrench.and.screwdriver.fill"
        case "warn":
            return "exclamationmark.triangle.fill"
        case "important":
            return "megaphone.fill"
        default:
            return "bell.badge.fill"
        }
    }

    private func topAnnouncementBanner(_ notice: ActiveAnnouncement) -> some View {
        let tint = noticeAccentColor(notice.level)
        let titleText = (notice.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let linkUrlText = (notice.linkUrl ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let linkLabelText = (notice.linkLabel ?? "").trimmingCharacters(in: .whitespacesAndNewlines)

        return HStack(alignment: .top, spacing: 11) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(tint.opacity(0.18))
                    .frame(width: 34, height: 34)
                Image(systemName: noticeIconName(notice.level))
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(tint)
            }

            VStack(alignment: .leading, spacing: 4) {
                if !titleText.isEmpty {
                    Text(titleText)
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(ManiFlixTheme.primaryText(colorScheme))
                        .lineLimit(1)
                }

                Text(notice.message)
                    .font(.caption)
                    .foregroundColor(ManiFlixTheme.primaryText(colorScheme).opacity(0.9))
                    .fixedSize(horizontal: false, vertical: true)
                    .lineLimit(4)

                if !linkUrlText.isEmpty, let url = URL(string: linkUrlText) {
                    Button {
                        UIApplication.shared.open(url)
                    } label: {
                        HStack(spacing: 4) {
                            Text(linkLabelText.isEmpty ? "Xem chi tiết" : linkLabelText)
                                .font(.caption2.weight(.semibold))
                            Image(systemName: "arrow.up.right")
                                .font(.system(size: 10, weight: .bold))
                        }
                        .foregroundColor(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(tint)
                        )
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 2)
                }
            }

            Spacer(minLength: 4)

            Button {
                Haptics.impact(.light)
                withAnimation(.spring(response: 0.34, dampingFraction: 0.86)) {
                    appState.dismissActiveAnnouncement()
                    noticeDragOffsetY = 0
                }
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(ManiFlixTheme.secondaryText(colorScheme))
                    .frame(width: 26, height: 26)
                    .background(Circle().fill(Color.secondary.opacity(0.16)))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Đóng thông báo")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .adaptiveGlassCard(cornerRadius: 18, interactive: true, tint: tint)
        .shadow(color: Color.black.opacity(0.22), radius: 14, x: 0, y: 6)
        .offset(y: noticeDragOffsetY)
        .gesture(
            DragGesture(minimumDistance: 10)
                .onChanged { value in
                    if value.translation.height < 0 {
                        noticeDragOffsetY = value.translation.height * 0.75
                    }
                }
                .onEnded { value in
                    if value.translation.height < -24 || value.predictedEndTranslation.height < -48 {
                        Haptics.impact(.light)
                        withAnimation(.spring(response: 0.34, dampingFraction: 0.86)) {
                            appState.dismissActiveAnnouncement()
                            noticeDragOffsetY = 0
                        }
                    } else {
                        withAnimation(.spring(response: 0.32, dampingFraction: 0.8)) {
                            noticeDragOffsetY = 0
                        }
                    }
                }
        )
    }

    @ViewBuilder
    private func navWrapper<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        if #available(iOS 16.0, *) {
            NavigationStack {
                content()
            }
        } else {
            NavigationView {
                content()
            }
            .navigationViewStyle(.stack)
        }
    }
}
