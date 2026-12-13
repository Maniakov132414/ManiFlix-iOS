import Foundation
import SwiftUI
import Combine
import UIKit

enum ThemeMode: String, CaseIterable, Identifiable {
    case system
    case light
    case dark
    case oled
    case custom

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: return "Tự động"
        case .light: return "Sáng"
        case .dark: return "Tối"
        case .oled: return "Đen OLED"
        case .custom: return "Tuỳ chỉnh"
        }
    }

    var colorSchemeOverride: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark, .oled, .custom: return .dark
        }
    }
}

struct ThemePalette: Hashable {
    let accentHex: String
    let accent2Hex: String
    let bgHex: String
    let surfaceHex: String
}

struct ThemePreset: Identifiable, Hashable {
    let id: String
    let name: String
    let dark: ThemePalette
    let light: ThemePalette

    var accentHex: String { dark.accentHex }
    var accent2Hex: String { dark.accent2Hex }
    var bgHex: String { dark.bgHex }
    var surfaceHex: String { dark.surfaceHex }

    func palette(isLight: Bool) -> ThemePalette {
        isLight ? light : dark
    }

    static let presets: [ThemePreset] = [
        ThemePreset(
            id: "noir_obsidian",
            name: "Editorial Noir",
            dark: ThemePalette(accentHex: "#e5482e", accent2Hex: "#f25a40", bgHex: "#0a0a0c", surfaceHex: "#121216"),
            light: ThemePalette(accentHex: "#d9381e", accent2Hex: "#b91c1c", bgHex: "#f5f2eb", surfaceHex: "#ffffff")
        ),
        ThemePreset(
            id: "noir_crimson",
            name: "Noir Crimson",
            dark: ThemePalette(accentHex: "#f43f5e", accent2Hex: "#fb7185", bgHex: "#0b080b", surfaceHex: "#151015"),
            light: ThemePalette(accentHex: "#e11d48", accent2Hex: "#be123c", bgHex: "#fdf2f4", surfaceHex: "#ffffff")
        ),
        ThemePreset(
            id: "noir_oled",
            name: "Cinema OLED",
            dark: ThemePalette(accentHex: "#f97316", accent2Hex: "#fb923c", bgHex: "#000000", surfaceHex: "#0a0a0c"),
            light: ThemePalette(accentHex: "#ea580c", accent2Hex: "#c2410c", bgHex: "#fafaf9", surfaceHex: "#ffffff")
        ),
        ThemePreset(
            id: "noir_matcha",
            name: "Matcha Noir",
            dark: ThemePalette(accentHex: "#34d399", accent2Hex: "#10b981", bgHex: "#090e0b", surfaceHex: "#111a14"),
            light: ThemePalette(accentHex: "#059669", accent2Hex: "#047857", bgHex: "#f0f7f2", surfaceHex: "#ffffff")
        ),
        ThemePreset(
            id: "noir_indigo",
            name: "Midnight Noir",
            dark: ThemePalette(accentHex: "#6366f1", accent2Hex: "#818cf8", bgHex: "#090b12", surfaceHex: "#111522"),
            light: ThemePalette(accentHex: "#4f46e5", accent2Hex: "#4338ca", bgHex: "#f3f5fc", surfaceHex: "#ffffff")
        ),
        ThemePreset(
            id: "noir_backrooms",
            name: "Backrooms (Level 0)",
            dark: ThemePalette(accentHex: "#d4b84a", accent2Hex: "#a1862a", bgHex: "#15130b", surfaceHex: "#1f1c11"),
            light: ThemePalette(accentHex: "#9e7614", accent2Hex: "#7a5a0d", bgHex: "#e6dcad", surfaceHex: "#efe7c2")
        )
    ]

    static func canonicalPresetId(from rawId: String?) -> (presetId: String, forceLight: Bool?) {
        guard let raw = rawId?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), !raw.isEmpty else {
            return ("noir_obsidian", nil)
        }
        switch raw {
        case "noir_obsidian", "crimson_violet", "apple-dark", "system":
            return ("noir_obsidian", nil)
        case "pure_light", "pure-light":
            return ("noir_obsidian", true)
        case "noir_crimson", "cyber_rose":
            return ("noir_crimson", nil)
        case "noir_oled", "netflix_oled", "oled":
            return ("noir_oled", nil)
        case "noir_matcha", "emerald_aurora":
            return ("noir_matcha", nil)
        case "noir_indigo", "midnight_indigo":
            return ("noir_indigo", nil)
        case "noir_backrooms", "backrooms":
            return ("noir_backrooms", nil)
        default:
            return (raw, nil)
        }
    }

    static func find(_ id: String?) -> ThemePreset? {
        let mapped = canonicalPresetId(from: id).presetId
        return presets.first(where: { $0.id == mapped })
    }
}

enum SpatialAudioMode: String, CaseIterable, Identifiable {
    case automatic
    case fixed
    case headTracked
    case off

    var id: String { rawValue }

    var title: String {
        switch self {
        case .automatic: return "Tự động"
        case .fixed: return "Không gian cố định"
        case .headTracked: return "Theo chuyển động đầu"
        case .off: return "Tắt (Stereo)"
        }
    }

    var badge: String {
        switch self {
        case .automatic: return "Spatial"
        case .fixed: return "Fixed"
        case .headTracked: return "Head Tracked"
        case .off: return "Stereo"
        }
    }
}

enum SoundProfileMode: String, CaseIterable, Identifiable {
    case cinema
    case dialogue
    case standard

    var id: String { rawValue }

    var title: String {
        switch self {
        case .cinema: return "Điện ảnh"
        case .dialogue: return "Rõ lời thoại"
        case .standard: return "Mặc định"
        }
    }
}

enum AudioPitchAlgorithmMode: String, CaseIterable, Identifiable {
    case spectral
    case timeDomain

    var id: String { rawValue }

    var title: String {
        switch self {
        case .spectral: return "Giữ chi tiết âm (Spectral)"
        case .timeDomain: return "Nhẹ CPU (Time Domain)"
        }
    }
}

enum IntroSkipBehavior: String, CaseIterable, Identifiable {
    case button
    case auto
    case off

    var id: String { rawValue }

    var title: String {
        switch self {
        case .button: return "Hiện nút bỏ qua"
        case .auto: return "Tự động bỏ qua"
        case .off: return "Tắt"
        }
    }
}

enum ExternalPlayerOption: String, CaseIterable, Identifiable {
    case internalPlayer = "internal"
    case vlc = "vlc"
    case outplayer = "outplayer"
    case infuse = "infuse"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .internalPlayer: return "Trình phát tích hợp"
        case .vlc: return "VLC"
        case .outplayer: return "Outplayer"
        case .infuse: return "Infuse"
        }
    }
}

enum WidgetFeedMode: String, CaseIterable, Identifiable {
    case smart
    case continueWatching
    case forYou
    case latest

    var id: String { rawValue }

    var title: String {
        switch self {
        case .smart: return "Thông minh (Xem tiếp + Đề xuất)"
        case .continueWatching: return "Đang xem gần đây"
        case .forYou: return "Đề xuất cho bạn"
        case .latest: return "Phim mới cập nhật"
        }
    }
}

enum SubtitleStyleMode: String, CaseIterable, Identifiable {
    case outline
    case shadow
    case box55
    case box85

    var id: String { rawValue }

    func title(_ uiLang: String) -> String {
        let isEn = uiLang == "en"
        switch self {
        case .outline: return isEn ? "Outline" : "Viền chữ"
        case .shadow: return isEn ? "Drop Shadow" : "Đổ bóng"
        case .box55: return isEn ? "Box 55%" : "Nền 55%"
        case .box85: return isEn ? "Box 85%" : "Nền 85%"
        }
    }
}

enum SubtitlePositionMode: String, CaseIterable, Identifiable {
    case low
    case mid
    case high

    var id: String { rawValue }

    func title(_ uiLang: String) -> String {
        let isEn = uiLang == "en"
        switch self {
        case .low: return isEn ? "Low" : "Thấp"
        case .mid: return isEn ? "Mid" : "Giữa"
        case .high: return isEn ? "High" : "Cao"
        }
    }
}

final class AppPreferences: ObservableObject {
    static let shared = AppPreferences()
    private let defaults = UserDefaults.standard
    private var isSyncingTheme = false
    let baseURL = "https://phim.maniakov.bond"

    @Published var glassStyle: GlassUIStyle {
        didSet { defaults.set(glassStyle.rawValue, forKey: "pref.glassStyle") }
    }
    @Published var themeMode: ThemeMode {
        didSet {
            defaults.set(themeMode.rawValue, forKey: "pref.themeMode")
            guard !isSyncingTheme else { return }
            isSyncingTheme = true
            oledBlackEnabled = (themeMode == .oled)
            if themeMode == .custom {
                activeThemePresetId = "custom"
            } else {
                let preset = ThemePreset.find(activeThemePresetId) ?? ThemePreset.presets[0]
                activeThemePresetId = preset.id
                let useLight = (themeMode == .light) || (themeMode == .system && UITraitCollection.current.userInterfaceStyle == .light)
                let pal = preset.palette(isLight: useLight)
                customAccentHex = pal.accentHex
                customAccent2Hex = pal.accent2Hex
                if themeMode == .oled {
                    customBgHex = "#000000"
                    customSurfaceHex = "#0a0a0c"
                } else {
                    customBgHex = pal.bgHex
                    customSurfaceHex = pal.surfaceHex
                }
            }
            isSyncingTheme = false
        }
    }
    @Published var oledBlackEnabled: Bool {
        didSet {
            defaults.set(oledBlackEnabled, forKey: "pref.oledBlack")
            guard !isSyncingTheme else { return }
            isSyncingTheme = true
            if oledBlackEnabled {
                themeMode = .oled
                let preset = ThemePreset.find(activeThemePresetId) ?? ThemePreset.presets[0]
                let pal = preset.dark
                customAccentHex = pal.accentHex
                customAccent2Hex = pal.accent2Hex
                customBgHex = "#000000"
                customSurfaceHex = "#0a0a0c"
                activeThemePresetId = preset.id
            } else if themeMode == .oled {
                themeMode = .dark
                let preset = ThemePreset.find(activeThemePresetId) ?? ThemePreset.presets[0]
                let pal = preset.dark
                customAccentHex = pal.accentHex
                customAccent2Hex = pal.accent2Hex
                customBgHex = pal.bgHex
                customSurfaceHex = pal.surfaceHex
                activeThemePresetId = preset.id
            }
            isSyncingTheme = false
        }
    }
    @Published var customAccentHex: String {
        didSet {
            defaults.set(customAccentHex, forKey: "pref.customAccentHex")
            guard !isSyncingTheme else { return }
            if let matched = AccentPreset.allCases.first(where: { $0.hexString.caseInsensitiveCompare(customAccentHex) == .orderedSame }) {
                isSyncingTheme = true
                accentPreset = matched
                isSyncingTheme = false
            }
        }
    }
    @Published var customAccent2Hex: String {
        didSet { defaults.set(customAccent2Hex, forKey: "pref.customAccent2Hex") }
    }
    @Published var customBgHex: String {
        didSet { defaults.set(customBgHex, forKey: "pref.customBgHex") }
    }
    @Published var customSurfaceHex: String {
        didSet { defaults.set(customSurfaceHex, forKey: "pref.customSurfaceHex") }
    }
    @Published var activeThemePresetId: String {
        didSet { defaults.set(activeThemePresetId, forKey: "pref.activeThemePresetId") }
    }
    @Published var ambientArtworkEnabled: Bool {
        didSet { defaults.set(ambientArtworkEnabled, forKey: "pref.ambientArtwork") }
    }
    @Published var accentPreset: AccentPreset {
        didSet {
            defaults.set(accentPreset.rawValue, forKey: "pref.accentPreset")
            guard !isSyncingTheme else { return }
            isSyncingTheme = true
            customAccentHex = accentPreset.hexString
            customAccent2Hex = accentPreset.hexString
            isSyncingTheme = false
        }
    }
    @Published var gridColumnsPhone: Int {
        didSet { defaults.set(gridColumnsPhone, forKey: "pref.gridColumnsPhone") }
    }
    @Published var hapticsEnabled: Bool {
        didSet { defaults.set(hapticsEnabled, forKey: "pref.hapticsEnabled") }
    }

    @Published var spatialAudioMode: SpatialAudioMode {
        didSet { defaults.set(spatialAudioMode.rawValue, forKey: "pref.spatialAudioMode") }
    }
    @Published var soundProfile: SoundProfileMode {
        didSet { defaults.set(soundProfile.rawValue, forKey: "pref.soundProfile") }
    }
    @Published var pitchAlgorithm: AudioPitchAlgorithmMode {
        didSet { defaults.set(pitchAlgorithm.rawValue, forKey: "pref.pitchAlgorithm") }
    }
    @Published var comfortGain: Double {
        didSet { defaults.set(comfortGain, forKey: "pref.comfortGain") }
    }

    @Published var autoRotateLandscape: Bool {
        didSet { defaults.set(autoRotateLandscape, forKey: "pref.autoRotateLandscape") }
    }
    @Published var autoPiP: Bool {
        didSet { defaults.set(autoPiP, forKey: "pref.autoPiP") }
    }
    @Published var doubleTapSeekSeconds: Int {
        didSet { defaults.set(doubleTapSeekSeconds, forKey: "pref.doubleTapSeekSeconds") }
    }
    @Published var longPressSpeed: Double {
        didSet { defaults.set(longPressSpeed, forKey: "pref.longPressSpeed") }
    }
    @Published var forwardBufferSeconds: Double {
        didSet { defaults.set(forwardBufferSeconds, forKey: "pref.forwardBufferSeconds") }
    }
    @Published var autoCutAds: Bool {
        didSet { defaults.set(autoCutAds, forKey: "pref.autoCutAds") }
    }
    @Published var introSkipBehavior: IntroSkipBehavior {
        didSet { defaults.set(introSkipBehavior.rawValue, forKey: "pref.introSkipBehavior") }
    }
    @Published var autoNextEpisode: Bool {
        didSet { defaults.set(autoNextEpisode, forKey: "pref.autoNextEpisode") }
    }
    @Published var externalPlayer: ExternalPlayerOption {
        didSet { defaults.set(externalPlayer.rawValue, forKey: "pref.externalPlayer") }
    }
    @Published var widgetFeedMode: WidgetFeedMode {
        didSet {
            defaults.set(widgetFeedMode.rawValue, forKey: "pref.widgetFeedMode")
            Task { @MainActor in
                WidgetSyncBridge.shared.syncFromCurrentState(force: true)
            }
        }
    }
    @Published var uiLanguage: String {
        didSet { defaults.set(uiLanguage, forKey: "pref.uiLanguage") }
    }
    static let subtitleColorHexPresets: [String] = [
        "#FFFFFF", "#F8FAFC", "#FEF08A", "#FFE066", "#FBBF24", "#FB923C",
        "#F87171", "#FDA4AF", "#F472B6", "#E879F9", "#C084FC", "#A78BFA",
        "#7DD3FC", "#60A5FA", "#34D399", "#A3E635", "#CBD5E1", "#94A3B8"
    ]

    @Published var defaultSubtitleLang: String {
        didSet { defaults.set(defaultSubtitleLang, forKey: "pref.defaultSubtitleLang") }
    }
    @Published var subtitleScale: Int {
        didSet {
            let clamped = min(max(subtitleScale, 60), 200)
            if clamped != subtitleScale { subtitleScale = clamped; return }
            defaults.set(clamped, forKey: "pref.subtitleScale")
        }
    }
    @Published var subtitleColorHex: String {
        didSet { defaults.set(subtitleColorHex, forKey: "pref.subtitleColorHex") }
    }
    @Published var subtitleFontFamily: String {
        didSet { defaults.set(subtitleFontFamily, forKey: "pref.subtitleFontFamily") }
    }
    @Published var lockScreenBackgroundPlayback: Bool {
        didSet { defaults.set(lockScreenBackgroundPlayback, forKey: "pref.lockScreenBackgroundPlayback") }
    }
    @Published var subtitleStyle: SubtitleStyleMode {
        didSet { defaults.set(subtitleStyle.rawValue, forKey: "pref.subtitleStyle") }
    }
    @Published var subtitleBold: Bool {
        didSet { defaults.set(subtitleBold, forKey: "pref.subtitleBold") }
    }
    @Published var subtitlePosition: SubtitlePositionMode {
        didSet { defaults.set(subtitlePosition.rawValue, forKey: "pref.subtitlePosition") }
    }
    @Published var volumeBoostPct: Int {
        didSet {
            let stepped = ((min(max(volumeBoostPct, 100), 300) + 12) / 25) * 25
            if stepped != volumeBoostPct { volumeBoostPct = stepped; return }
            defaults.set(stepped, forKey: "pref.volumeBoostPct")
        }
    }
    @Published var hasCompletedLanguageSetup: Bool {
        didSet { defaults.set(hasCompletedLanguageSetup, forKey: "pref.hasCompletedLanguageSetup") }
    }
    @Published var dismissedNoticeId: String {
        didSet { defaults.set(dismissedNoticeId, forKey: "pref.dismissedNoticeId") }
    }
    @AppStorage("pref.seasonalThemeEnabled") var seasonalThemeEnabled: Bool = true
    @AppStorage("pref.autoSeasonalIconEnabled") var autoSeasonalIconEnabled: Bool = true

    func tr(_ vi: String, _ en: String) -> String {
        uiLanguage == "en" ? en : vi
    }

    private init() {
        let ud = UserDefaults.standard
        #if LEGACY_UI_DEFAULT
        let defaultGlass: GlassUIStyle = .legacy
        let defaultThemeMode: ThemeMode = .oled
        #else
        let defaultGlass: GlassUIStyle = .adaptive
        let defaultThemeMode: ThemeMode = .system
        #endif

        var resolvedMode: ThemeMode
        if let savedMode = ud.string(forKey: "pref.themeMode"),
           let parsed = ThemeMode(rawValue: savedMode) {
            resolvedMode = parsed
        } else if ud.object(forKey: "pref.oledBlack") != nil {
            resolvedMode = ud.bool(forKey: "pref.oledBlack") ? .oled : .dark
        } else {
            resolvedMode = defaultThemeMode
        }

        let rawPresetId = ud.string(forKey: "pref.activeThemePresetId")
        let mappedPreset = ThemePreset.canonicalPresetId(from: rawPresetId)
        if mappedPreset.forceLight == true {
            resolvedMode = .light
        }
        let resolvedPresetId: String
        if resolvedMode == .custom && (rawPresetId == "custom" || rawPresetId == nil) {
            resolvedPresetId = "custom"
        } else if let matchedPreset = ThemePreset.find(mappedPreset.presetId) {
            resolvedPresetId = matchedPreset.id
        } else {
            resolvedPresetId = (resolvedMode == .oled) ? "noir_oled" : "noir_obsidian"
        }

        let activePresetObj = ThemePreset.find(resolvedPresetId) ?? ThemePreset.presets[0]
        let useLightDefault = (resolvedMode == .light) || (resolvedMode == .system && UITraitCollection.current.userInterfaceStyle == .light)
        let basePalette = activePresetObj.palette(isLight: useLightDefault)

        let savedAccentPreset = AccentPreset(rawValue: ud.string(forKey: "pref.accentPreset") ?? "") ?? .crimson
        let hasLegacyOnlyDefaults = rawPresetId != nil && ThemePreset.presets.allSatisfy { $0.id != rawPresetId } && rawPresetId != "custom"
        let savedAccentHex = hasLegacyOnlyDefaults ? basePalette.accentHex : (ud.string(forKey: "pref.customAccentHex") ?? basePalette.accentHex)
        let savedAccent2Hex = hasLegacyOnlyDefaults ? basePalette.accent2Hex : (ud.string(forKey: "pref.customAccent2Hex") ?? basePalette.accent2Hex)
        let defaultBg = resolvedMode == .oled ? "#000000" : basePalette.bgHex
        let defaultSurface = resolvedMode == .oled ? "#0a0a0c" : basePalette.surfaceHex
        let savedBgHex = hasLegacyOnlyDefaults ? defaultBg : (ud.string(forKey: "pref.customBgHex") ?? defaultBg)
        let savedSurfaceHex = hasLegacyOnlyDefaults ? defaultSurface : (ud.string(forKey: "pref.customSurfaceHex") ?? defaultSurface)

        self.glassStyle = GlassUIStyle(rawValue: ud.string(forKey: "pref.glassStyle") ?? "") ?? defaultGlass
        self.themeMode = resolvedMode
        self.oledBlackEnabled = (resolvedMode == .oled)
        self.customAccentHex = savedAccentHex
        self.customAccent2Hex = savedAccent2Hex
        self.customBgHex = savedBgHex
        self.customSurfaceHex = savedSurfaceHex
        self.activeThemePresetId = resolvedPresetId
        self.ambientArtworkEnabled = ud.object(forKey: "pref.ambientArtwork") as? Bool ?? true
        self.accentPreset = AccentPreset.allCases.first(where: { $0.hexString.caseInsensitiveCompare(savedAccentHex) == .orderedSame }) ?? savedAccentPreset
        let cols = ud.integer(forKey: "pref.gridColumnsPhone")
        self.gridColumnsPhone = (cols == 2 || cols == 3) ? cols : 3
        self.hapticsEnabled = ud.object(forKey: "pref.hapticsEnabled") as? Bool ?? true

        self.spatialAudioMode = SpatialAudioMode(rawValue: ud.string(forKey: "pref.spatialAudioMode") ?? "") ?? .automatic
        self.soundProfile = SoundProfileMode(rawValue: ud.string(forKey: "pref.soundProfile") ?? "") ?? .cinema
        self.pitchAlgorithm = AudioPitchAlgorithmMode(rawValue: ud.string(forKey: "pref.pitchAlgorithm") ?? "") ?? .spectral
        let gain = ud.double(forKey: "pref.comfortGain")
        self.comfortGain = gain > 0.1 ? gain : 1.0

        self.autoRotateLandscape = ud.object(forKey: "pref.autoRotateLandscape") as? Bool ?? false
        self.autoPiP = ud.object(forKey: "pref.autoPiP") as? Bool ?? true
        let seek = ud.integer(forKey: "pref.doubleTapSeekSeconds")
        self.doubleTapSeekSeconds = [5, 10, 15, 30].contains(seek) ? seek : 10
        let speed = ud.double(forKey: "pref.longPressSpeed")
        self.longPressSpeed = speed >= 1.25 ? speed : 2.0
        let buf = ud.double(forKey: "pref.forwardBufferSeconds")
        self.forwardBufferSeconds = buf >= 5 ? buf : 45
        self.autoCutAds = ud.object(forKey: "pref.autoCutAds") as? Bool ?? true
        self.introSkipBehavior = IntroSkipBehavior(rawValue: ud.string(forKey: "pref.introSkipBehavior") ?? "") ?? .button
        self.autoNextEpisode = ud.object(forKey: "pref.autoNextEpisode") as? Bool ?? true
        self.externalPlayer = ExternalPlayerOption(rawValue: ud.string(forKey: "pref.externalPlayer") ?? "") ?? .internalPlayer
        self.widgetFeedMode = WidgetFeedMode(rawValue: ud.string(forKey: "pref.widgetFeedMode") ?? "") ?? .smart
        let savedLang = ud.string(forKey: "pref.uiLanguage") ?? "vi"
        self.uiLanguage = savedLang == "en" ? "en" : "vi"
        let savedSub = ud.string(forKey: "pref.defaultSubtitleLang") ?? "vi"
        self.defaultSubtitleLang = (savedSub == "en" || savedSub == "off") ? savedSub : "vi"
        let savedSubScale = ud.object(forKey: "pref.subtitleScale") as? Int ?? 100
        self.subtitleScale = min(max(savedSubScale, 60), 200)
        let savedSubColor = (ud.string(forKey: "pref.subtitleColorHex") ?? "#FFFFFF").trimmingCharacters(in: .whitespacesAndNewlines)
        let validHex = savedSubColor.range(of: "^#[0-9A-Fa-f]{6}$", options: .regularExpression) != nil
        self.subtitleColorHex = validHex ? savedSubColor.uppercased() : "#FFFFFF"
        self.subtitleFontFamily = ud.string(forKey: "pref.subtitleFontFamily") ?? ""
        self.lockScreenBackgroundPlayback = ud.object(forKey: "pref.lockScreenBackgroundPlayback") as? Bool ?? true
        self.subtitleStyle = SubtitleStyleMode(rawValue: ud.string(forKey: "pref.subtitleStyle") ?? "") ?? .outline
        self.subtitleBold = ud.object(forKey: "pref.subtitleBold") as? Bool ?? true
        self.subtitlePosition = SubtitlePositionMode(rawValue: ud.string(forKey: "pref.subtitlePosition") ?? "") ?? .mid
        let savedBoost = ud.object(forKey: "pref.volumeBoostPct") as? Int ?? 100
        self.volumeBoostPct = ((min(max(savedBoost, 100), 300) + 12) / 25) * 25
        self.hasCompletedLanguageSetup = ud.bool(forKey: "pref.hasCompletedLanguageSetup")
        self.dismissedNoticeId = ud.string(forKey: "pref.dismissedNoticeId") ?? ""
    }

    var normalizedBaseURL: String {
        baseURL
    }

    var isCurrentlyLightAppearance: Bool {
        switch themeMode {
        case .light: return true
        case .dark, .oled: return false
        case .system: return UITraitCollection.current.userInterfaceStyle == .light
        case .custom: return Color(hex: customBgHex).luminance > 0.55
        }
    }

    func effectivePalette(isLight: Bool) -> ThemePalette {
        if themeMode == .custom {
            return ThemePalette(
                accentHex: customAccentHex,
                accent2Hex: customAccent2Hex,
                bgHex: customBgHex,
                surfaceHex: customSurfaceHex
            )
        }
        let preset = ThemePreset.find(activeThemePresetId) ?? ThemePreset.presets[0]
        if themeMode == .oled && !isLight {
            let dark = preset.dark
            return ThemePalette(
                accentHex: dark.accentHex,
                accent2Hex: dark.accent2Hex,
                bgHex: "#000000",
                surfaceHex: "#0a0a0c"
            )
        }
        return preset.palette(isLight: isLight)
    }

    var currentAccentColor: Color {
        if themeMode == .system {
            let preset = ThemePreset.find(activeThemePresetId) ?? ThemePreset.presets[0]
            return Color(UIColor { traits in
                let pal = preset.palette(isLight: traits.userInterfaceStyle == .light)
                return UIColor(Color(hex: pal.accentHex))
            })
        }
        return Color(hex: customAccentHex)
    }

    var currentAccent2Color: Color {
        if themeMode == .system {
            let preset = ThemePreset.find(activeThemePresetId) ?? ThemePreset.presets[0]
            return Color(UIColor { traits in
                let pal = preset.palette(isLight: traits.userInterfaceStyle == .light)
                return UIColor(Color(hex: pal.accent2Hex))
            })
        }
        return Color(hex: customAccent2Hex)
    }

    var resolvedColorScheme: ColorScheme? {
        switch themeMode {
        case .system: return nil
        case .light: return .light
        case .dark, .oled: return .dark
        case .custom:
            return Color(hex: customBgHex).luminance > 0.55 ? .light : .dark
        }
    }

    var effectivePresetIdForSync: String {
        if themeMode == .custom { return "custom" }
        return ThemePreset.find(activeThemePresetId)?.id ?? "noir_obsidian"
    }

    var effectiveAccentHexForSync: String {
        effectivePalette(isLight: isCurrentlyLightAppearance).accentHex
    }

    var effectiveAccent2HexForSync: String {
        effectivePalette(isLight: isCurrentlyLightAppearance).accent2Hex
    }

    var effectiveBgHexForSync: String {
        effectivePalette(isLight: isCurrentlyLightAppearance).bgHex
    }

    var effectiveSurfaceHexForSync: String {
        effectivePalette(isLight: isCurrentlyLightAppearance).surfaceHex
    }

    func applyPreset(_ preset: ThemePreset, isLight: Bool? = nil) {
        isSyncingTheme = true
        let useLight = isLight ?? isCurrentlyLightAppearance
        let pal = preset.palette(isLight: useLight)
        if useLight {
            themeMode = .light
            oledBlackEnabled = false
        } else if preset.id == "noir_oled" {
            themeMode = .oled
            oledBlackEnabled = true
        } else {
            themeMode = .dark
            oledBlackEnabled = false
        }
        customAccentHex = pal.accentHex
        customAccent2Hex = pal.accent2Hex
        customBgHex = pal.bgHex
        customSurfaceHex = pal.surfaceHex
        activeThemePresetId = preset.id
        if let matched = AccentPreset.allCases.first(where: { $0.hexString.caseInsensitiveCompare(pal.accentHex) == .orderedSame }) {
            accentPreset = matched
        }
        isSyncingTheme = false
    }

    func setAppearance(light: Bool) {
        let preset = ThemePreset.find(activeThemePresetId) ?? ThemePreset.presets[0]
        applyPreset(preset, isLight: light)
    }

    func applyServerTheme(_ config: UserThemeConfig) {
        isSyncingTheme = true
        defer { isSyncingTheme = false }

        let mapped = ThemePreset.canonicalPresetId(from: config.presetId)
        let bgLooksLight = (config.bg?.isEmpty == false) ? (Color(hex: config.bg!).luminance > 0.55) : false
        let useLight = mapped.forceLight ?? bgLooksLight

        if let preset = ThemePreset.find(mapped.presetId), mapped.presetId != "custom" {
            let base = preset.palette(isLight: useLight)
            activeThemePresetId = preset.id
            customAccentHex = (config.accent?.isEmpty == false) ? config.accent! : base.accentHex
            customAccent2Hex = (config.accent2?.isEmpty == false) ? config.accent2! : base.accent2Hex
            customBgHex = (config.bg?.isEmpty == false) ? config.bg! : base.bgHex
            customSurfaceHex = (config.surface?.isEmpty == false) ? config.surface! : base.surfaceHex
            if useLight {
                themeMode = .light
                oledBlackEnabled = false
            } else if preset.id == "noir_oled" || customBgHex == "#000000" {
                themeMode = .oled
                oledBlackEnabled = true
            } else {
                themeMode = .dark
                oledBlackEnabled = false
            }
        } else {
            if let accent = config.accent, !accent.isEmpty {
                customAccentHex = accent
            }
            if let accent2 = config.accent2, !accent2.isEmpty {
                customAccent2Hex = accent2
            } else if let accent = config.accent, !accent.isEmpty {
                customAccent2Hex = accent
            }
            if let bg = config.bg, !bg.isEmpty {
                customBgHex = bg
            }
            if let surface = config.surface, !surface.isEmpty {
                customSurfaceHex = surface
            }
            activeThemePresetId = "custom"
            themeMode = .custom
            oledBlackEnabled = false
        }

        if let matched = AccentPreset.allCases.first(where: { $0.hexString.caseInsensitiveCompare(customAccentHex) == .orderedSame }) {
            accentPreset = matched
        }
    }

    func resetToDefaults() {
        isSyncingTheme = true
        let defaultPreset = ThemePreset.presets[0]
        #if LEGACY_UI_DEFAULT
        glassStyle = .legacy
        themeMode = .oled
        oledBlackEnabled = true
        activeThemePresetId = defaultPreset.id
        customAccentHex = defaultPreset.dark.accentHex
        customAccent2Hex = defaultPreset.dark.accent2Hex
        customBgHex = "#000000"
        customSurfaceHex = "#0a0a0c"
        #else
        glassStyle = .adaptive
        themeMode = .system
        oledBlackEnabled = false
        activeThemePresetId = defaultPreset.id
        let pal = defaultPreset.palette(isLight: UITraitCollection.current.userInterfaceStyle == .light)
        customAccentHex = pal.accentHex
        customAccent2Hex = pal.accent2Hex
        customBgHex = pal.bgHex
        customSurfaceHex = pal.surfaceHex
        #endif
        ambientArtworkEnabled = true
        accentPreset = .crimson
        isSyncingTheme = false

        gridColumnsPhone = 3
        hapticsEnabled = true
        spatialAudioMode = .automatic
        soundProfile = .cinema
        pitchAlgorithm = .spectral
        comfortGain = 1.0
        autoRotateLandscape = false
        autoPiP = true
        doubleTapSeekSeconds = 10
        longPressSpeed = 2.0
        forwardBufferSeconds = 45
        autoCutAds = true
        introSkipBehavior = .button
        autoNextEpisode = true
        externalPlayer = .internalPlayer
        widgetFeedMode = .smart
        lockScreenBackgroundPlayback = true
        volumeBoostPct = 100
        seasonalThemeEnabled = true
        autoSeasonalIconEnabled = true
        resetSubtitleDefaults()
    }

    func resetSubtitleDefaults() {
        subtitleScale = 100
        subtitleColorHex = "#FFFFFF"
        subtitleFontFamily = ""
        subtitleStyle = .outline
        subtitleBold = true
        subtitlePosition = .mid
    }
}
