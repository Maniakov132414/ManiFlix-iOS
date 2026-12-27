import Foundation
import SwiftUI
import Combine
import UIKit

private struct LossyDecodableArray<Element: Decodable>: Decodable {
    let elements: [Element]

    private struct DummyDecodable: Decodable {}

    init(from decoder: Decoder) throws {
        var container = try decoder.unkeyedContainer()
        var decoded: [Element] = []
        while !container.isAtEnd {
            if let item = try? container.decode(Element.self) {
                decoded.append(item)
            } else {
                _ = try? container.decode(DummyDecodable.self)
            }
        }
        self.elements = decoded
    }
}

struct SeasonalGreetingPayload: Decodable, Equatable {
    let title: String?
    let subtitle: String?
    let message: String?

    enum CodingKeys: String, CodingKey {
        case title, headline, name, label
        case subtitle, subtext, description
        case message, text, body
    }

    init(title: String? = nil, subtitle: String? = nil, message: String? = nil) {
        self.title = title
        self.subtitle = subtitle
        self.message = message
    }

    init(from decoder: Decoder) throws {
        if let single = try? decoder.singleValueContainer(),
           let str = try? single.decode(String.self) {
            let trimmed = str.trimmingCharacters(in: .whitespacesAndNewlines)
            self.title = nil
            self.subtitle = nil
            self.message = trimmed.isEmpty ? nil : trimmed
            return
        }

        let container = try decoder.container(keyedBy: CodingKeys.self)
        func firstNonEmpty(_ keys: [CodingKeys]) -> String? {
            for key in keys {
                if let val = try? container.decodeIfPresent(String.self, forKey: key) {
                    let trimmed = val.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty { return trimmed }
                }
            }
            return nil
        }

        self.title = firstNonEmpty([.title, .headline, .name, .label])
        self.subtitle = firstNonEmpty([.subtitle, .subtext, .description])
        self.message = firstNonEmpty([.message, .text, .body])
    }

    var primaryText: String? {
        message ?? title ?? subtitle
    }
}

private struct SeasonalThemeResponse: Decodable {
    let ok: Bool?
    let activeSeason: String?
    let effectiveIconPack: String?
    let customIconUrl: String?
    let iconUrl: String?
    let greeting: SeasonalGreetingPayload?
    let movies: LossyDecodableArray<MovieItem>?

    enum CodingKeys: String, CodingKey {
        case ok, activeSeason, effectiveIconPack, customIconUrl, iconUrl, greeting, movies
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ok = try? c.decodeIfPresent(Bool.self, forKey: .ok)
        activeSeason = try? c.decodeIfPresent(String.self, forKey: .activeSeason)
        effectiveIconPack = try? c.decodeIfPresent(String.self, forKey: .effectiveIconPack)
        customIconUrl = try? c.decodeIfPresent(String.self, forKey: .customIconUrl)
        iconUrl = try? c.decodeIfPresent(String.self, forKey: .iconUrl)
        greeting = try? c.decodeIfPresent(SeasonalGreetingPayload.self, forKey: .greeting)
        movies = try? c.decodeIfPresent(LossyDecodableArray<MovieItem>.self, forKey: .movies)
    }
}

@MainActor
final class SeasonalThemeManager: ObservableObject {
    static let shared = SeasonalThemeManager()

    static let validEventPacks: Set<String> = [
        "newyear",
        "tet",
        "valentine",
        "hungkings",
        "reunification",
        "nationalday",
        "midautumn",
        "halloween",
        "christmas"
    ]

    @Published private(set) var activeSeason: String = "none"
    @Published private(set) var effectiveIconPack: String = "default"
    @Published private(set) var customIconUrl: String = ""
    @Published private(set) var iconUrl: String = ""
    @Published private(set) var greeting: String?
    @Published private(set) var greetingTitle: String?
    @Published private(set) var greetingSubtitle: String?
    @Published private(set) var movies: [MovieItem] = []
    @Published private(set) var isLoading: Bool = false

    private var lastSyncAt: Date?
    private let throttleInterval: TimeInterval = 15 * 60
    private var isSyncing: Bool = false
    private var changingIcon = false
    private var vietnamCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Ho_Chi_Minh") ?? .current
        return calendar
    }

    private init() {}

    var hasActiveSeason: Bool {
        let normalized = activeSeason.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return !normalized.isEmpty && normalized != "none" && normalized != "default"
    }

    var headerIconURL: URL? {
        let base = AppPreferences.shared.normalizedBaseURL
        let trimmedCustom = customIconUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedCustom.isEmpty {
            return resolveIconURL(trimmedCustom, base: base)
        }
        let trimmedIcon = iconUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedIcon.isEmpty {
            return resolveIconURL(trimmedIcon, base: base)
        }
        return nil
    }

    func localizedSeasonTitle(uiLanguage: String) -> String {
        if let greetingTitle, !greetingTitle.isEmpty {
            return greetingTitle
        }
        let isEn = uiLanguage == "en"
        switch activeSeason.lowercased() {
        case "newyear":
            return isEn ? "Happy New Year" : "Chúc Mừng Năm Mới"
        case "tet":
            return isEn ? "Lunar New Year" : "Tết Nguyên Đán Sum Vầy"
        case "valentine":
            return isEn ? "Valentine's Day" : "Mùa Yêu Valentine"
        case "hungkings":
            return isEn ? "Hung Kings' Commemoration" : "Giỗ Tổ Hùng Vương"
        case "reunification":
            return isEn ? "Reunification Holiday" : "Đại Lễ 30/04 – 01/05"
        case "nationalday":
            return isEn ? "Vietnam National Day" : "Quốc Khánh 02/09"
        case "midautumn":
            return isEn ? "Mid-Autumn Festival" : "Tết Trung Thu Đoàn Viên"
        case "halloween":
            return isEn ? "Halloween Night" : "Đêm Hội Halloween"
        case "christmas":
            return isEn ? "Merry Christmas" : "Giáng Sinh An Lành"
        default:
            return isEn ? "Seasonal Picks" : "Tuyển Tập Theo Mùa"
        }
    }

    func localizedGreetingText(uiLanguage: String) -> String {
        if let greeting, !greeting.isEmpty {
            return greeting
        }
        if let greetingSubtitle, !greetingSubtitle.isEmpty {
            return greetingSubtitle
        }
        let isEn = uiLanguage == "en"
        switch activeSeason.lowercased() {
        case "newyear":
            return isEn ? "Fresh cinema picks to kick off the year." : "Khởi đầu năm mới cùng những bộ phim đáng xem nhất."
        case "tet":
            return isEn ? "Festive favorites for family movie nights." : "Tuyển chọn phim Tết rộn ràng cho những ngày sum họp."
        case "valentine":
            return isEn ? "Romantic stories curated for two." : "Những câu chuyện ngọt ngào dành riêng cho mùa yêu."
        case "hungkings":
            return isEn ? "Epic history & heritage picks." : "Hào khí cội nguồn cùng những tác phẩm lịch sử hào hùng."
        case "reunification":
            return isEn ? "Holiday marathon highlights." : "Nghỉ lễ thảnh thơi cùng danh sách phim tuyển chọn."
        case "nationalday":
            return isEn ? "Celebratory cinema highlights." : "Đón kỳ nghỉ lễ cùng tuyển tập phim đặc sắc."
        case "midautumn":
            return isEn ? "Lantern-lit animation & family tales." : "Phim gia đình và hoạt hình ấm áp mùa trăng rằm."
        case "halloween":
            return isEn ? "Chills, thrills & spooky classics." : "Những tựa phim rùng rợn và kịch tính cho đêm hội ma."
        case "christmas":
            return isEn ? "Cozy holiday classics & winter stories." : "Ấm áp mùa lễ hội cùng tuyển tập phim Giáng Sinh."
        default:
            return isEn ? "Curated movies for the season." : "Danh sách phim tuyển chọn dành riêng cho dịp đặc biệt."
        }
    }

    var seasonSymbolName: String {
        switch activeSeason.lowercased() {
        case "newyear": return "sparkles"
        case "tet": return "flame.fill"
        case "valentine": return "heart.fill"
        case "hungkings": return "crown.fill"
        case "reunification": return "star.fill"
        case "nationalday": return "flag.fill"
        case "midautumn": return "moon.stars.fill"
        case "halloween": return "moon.fill"
        case "christmas": return "snowflake"
        default: return "sparkles"
        }
    }

    var seasonTintColor: Color {
        switch activeSeason.lowercased() {
        case "newyear": return Color(hex: "#F59E0B")
        case "tet": return Color(hex: "#EF4444")
        case "valentine": return Color(hex: "#EC4899")
        case "hungkings": return Color(hex: "#D97706")
        case "reunification": return Color(hex: "#DC2626")
        case "nationalday": return Color(hex: "#E11D48")
        case "midautumn": return Color(hex: "#FBBF24")
        case "halloween": return Color(hex: "#F97316")
        case "christmas": return Color(hex: "#10B981")
        default: return AppPreferences.shared.currentAccentColor
        }
    }

    func syncIfNeeded(force: Bool = false) async {
        if isSyncing { return }
        if !force, let last = lastSyncAt, vietnamCalendar.isDateInToday(last),
           Date().timeIntervalSince(last) < throttleInterval {
            applyAlternateIconIfAllowed()
            return
        }

        let base = AppPreferences.shared.normalizedBaseURL
        guard let url = URL(string: "\(base)/api/theme/seasonal?limit=36") else { return }

        isSyncing = true
        isLoading = true
        defer {
            isSyncing = false
            isLoading = false
        }

        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.timeoutInterval = 12
        req.cachePolicy = .reloadIgnoringLocalCacheData
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("ManiFlix/3.6.10", forHTTPHeaderField: "User-Agent")

        do {
            let (data, response) = try await URLSession.shared.data(for: req)
            if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                return
            }
            let decoded = try JSONDecoder().decode(SeasonalThemeResponse.self, from: data)
            if decoded.ok == false {
                return
            }

            guard decoded.effectiveIconPack != nil || decoded.activeSeason != nil else { return }
            lastSyncAt = Date()
            activeSeason = (decoded.activeSeason ?? "none").trimmingCharacters(in: .whitespacesAndNewlines)
            effectiveIconPack = (decoded.effectiveIconPack ?? "default").trimmingCharacters(in: .whitespacesAndNewlines)
            customIconUrl = (decoded.customIconUrl ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            iconUrl = (decoded.iconUrl ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            greetingTitle = decoded.greeting?.title
            greetingSubtitle = decoded.greeting?.subtitle
            greeting = decoded.greeting?.primaryText
            movies = decoded.movies?.elements ?? []

            applyAlternateIconIfAllowed()
        } catch {
            // Keep cached/previous state on transient network errors
        }
    }

    func applyAlternateIconIfAllowed(retry: Bool = true) {
        let app = UIApplication.shared
        guard app.applicationState == .active, app.supportsAlternateIcons, !changingIcon else { return }
        let auto = AppPreferences.shared.autoSeasonalIconEnabled
        guard !auto || lastSyncAt != nil else { return }
        let pack = effectiveIconPack.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let targetName: String? = auto && Self.validEventPacks.contains(pack) ? "AppIcon-\(pack)" : nil
        guard app.alternateIconName != targetName else { return }
        changingIcon = true
        app.setAlternateIconName(targetName) { [weak self] error in
            Task { @MainActor in
                guard let self else { return }
                self.changingIcon = false
                if let error {
                    NSLog("ManiFlix icon change failed: %@", error.localizedDescription)
                    guard retry else { return }
                    try? await Task.sleep(nanoseconds: 1_000_000_000)
                }
                if retry { self.applyAlternateIconIfAllowed(retry: false) }
            }
        }
    }

    func resetToDefaultIconIfNeeded() {
        applyAlternateIconIfAllowed()
    }

    private func resolveIconURL(_ raw: String, base: String) -> URL? {
        if raw.hasPrefix("http://") || raw.hasPrefix("https://") {
            return URL(string: raw)
        }
        let path = raw.hasPrefix("/") ? raw : "/\(raw)"
        return URL(string: "\(base)\(path)")
    }
}
