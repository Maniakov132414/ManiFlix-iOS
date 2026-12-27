import Foundation

struct FlexibleString: Codable, Hashable {
    let value: String

    init(_ value: String) {
        self.value = value
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let str = try? container.decode(String.self) {
            self.value = str
        } else if let intVal = try? container.decode(Int.self) {
            self.value = String(intVal)
        } else if let dblVal = try? container.decode(Double.self) {
            self.value = String(Int(dblVal))
        } else if container.decodeNil() {
            self.value = ""
        } else {
            self.value = ""
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(value)
    }
}

struct FlexibleInt: Codable, Hashable {
    let value: Int

    init(_ value: Int) {
        self.value = value
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let intVal = try? container.decode(Int.self) {
            self.value = intVal
        } else if let strVal = try? container.decode(String.self), let parsed = Int(strVal.trimmingCharacters(in: .whitespacesAndNewlines)) {
            self.value = parsed
        } else if let dblVal = try? container.decode(Double.self) {
            self.value = Int(dblVal)
        } else {
            self.value = 0
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(value)
    }
}

struct MoviesPageResponse: Codable {
    let status: Bool?
    let msg: String?
    let items: [MovieItem]?
    let pagination: PaginationInfo?
}

struct BootstrapDiscoverResponse: Codable {
    let status: Bool?
    let heroMovies: [MovieItem]?
    let seriesMovies: [MovieItem]?
    let singleMovies: [MovieItem]?
    let animeMovies: [MovieItem]?
    let user: UserInfo?
    let history: [HistoryEntry]?
    let favorites: [FavoriteEntry]?
    let ts: Double?
}

struct CategoryPageResponse: Codable {
    let status: Bool?
    let titlePage: String?
    let items: [MovieItem]?
    let APP_DOMAIN_CDN_IMAGE: String?
}

struct SearchResponse: Codable {
    let items: [MovieItem]?
    let totalItems: Int?
    let hasMore: Bool?

    // One malformed upstream entry must not discard the other providers' results.
    private struct Row: Decodable {
        let movie: MovieItem?
        init(from decoder: Decoder) throws {
            movie = try? MovieItem(from: decoder)
        }
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let rows = try container.decode([Row].self, forKey: .items)
        let valid = rows.compactMap(\.movie).filter {
            !$0.slug.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
            !$0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        guard rows.isEmpty || !valid.isEmpty else {
            throw DecodingError.dataCorruptedError(forKey: .items, in: container,
                                                   debugDescription: "No usable catalog rows")
        }
        items = valid
        totalItems = (try? container.decode(FlexibleInt.self, forKey: .totalItems))?.value
        hasMore = try? container.decode(Bool.self, forKey: .hasMore)
    }
}

struct PaginationInfo: Codable {
    let totalItems: Int?
    let totalItemsPerPage: Int?
    let currentPage: Int?
    let totalPages: Int?
}

struct MovieTag: Codable, Hashable, Identifiable {
    var id: String { slug ?? name ?? UUID().uuidString }
    let idRaw: FlexibleString?
    let name: String?
    let slug: String?

    enum CodingKeys: String, CodingKey {
        case idRaw = "id"
        case name, slug
    }
}

struct MovieItem: Codable, Identifiable, Hashable {
    var id: String { slug }
    let _id: FlexibleString?
    let name: String
    let slug: String
    let origin_name: String?
    let poster_url: String?
    let thumb_url: String?
    let year: FlexibleInt?
    let type: String?
    let quality: String?
    let lang: String?
    var sub_langs: [String]? = nil
    var vi_name: String? = nil
    var en_name: String? = nil
    var romaji_name: String? = nil
    let episode_current: String?
    let time: String?
    let category: [MovieTag]?
    let country: [MovieTag]?

    var displayPosterURL: URL? {
        ImageURLResolver.resolve(poster_url ?? thumb_url)
    }

    var displayThumbURL: URL? {
        ImageURLResolver.resolve(thumb_url ?? poster_url)
    }

    func localizedPrimaryTitle(_ uiLang: String) -> String {
        TitleLocalizer.resolve(
            uiLang: uiLang,
            name: name,
            originName: origin_name,
            viName: vi_name,
            enName: en_name,
            romajiName: romaji_name,
            slug: slug
        ).primary
    }

    func localizedSecondaryTitle(_ uiLang: String) -> String? {
        let sec = TitleLocalizer.resolve(
            uiLang: uiLang,
            name: name,
            originName: origin_name,
            viName: vi_name,
            enName: en_name,
            romajiName: romaji_name,
            slug: slug
        ).secondary
        return sec.isEmpty ? nil : sec
    }
}

struct MovieDetailResponse: Codable {
    let status: Bool?
    let msg: String?
    let movie: MovieDetail?
    let episodes: [EpisodeServer]?
}

struct MovieDetail: Codable, Hashable {
    let _id: FlexibleString?
    let name: String
    let slug: String
    let origin_name: String?
    let content: String?
    let type: String?
    let status: String?
    let poster_url: String?
    let thumb_url: String?
    let trailer_url: String?
    let time: String?
    let episode_current: String?
    let episode_total: FlexibleString?
    let quality: String?
    let lang: String?
    var sub_langs: [String]? = nil
    var vi_name: String? = nil
    var en_name: String? = nil
    var romaji_name: String? = nil
    let year: FlexibleInt?
    let actor: [String]?
    let director: [String]?
    let category: [MovieTag]?
    let country: [MovieTag]?

    var displayPosterURL: URL? {
        ImageURLResolver.resolve(poster_url ?? thumb_url)
    }

    var displayThumbURL: URL? {
        ImageURLResolver.resolve(thumb_url ?? poster_url)
    }

    func localizedPrimaryTitle(_ uiLang: String) -> String {
        TitleLocalizer.resolve(
            uiLang: uiLang,
            name: name,
            originName: origin_name,
            viName: vi_name,
            enName: en_name,
            romajiName: romaji_name,
            slug: slug
        ).primary
    }

    func localizedSecondaryTitle(_ uiLang: String) -> String? {
        let sec = TitleLocalizer.resolve(
            uiLang: uiLang,
            name: name,
            originName: origin_name,
            viName: vi_name,
            enName: en_name,
            romajiName: romaji_name,
            slug: slug
        ).secondary
        return sec.isEmpty ? nil : sec
    }

    var plainSynopsis: String {
        guard let raw = content else { return "" }
        return raw
            .replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

struct EpisodeServer: Codable, Identifiable, Hashable {
    var id: String { server_name }
    let server_name: String
    let is_ai: Bool?
    let server_data: [EpisodeItem]
}

struct EpisodeItem: Codable, Identifiable, Hashable {
    var id: String { "\(slug)-\(name)" }
    let name: String
    let slug: String
    let filename: String?
    let link_embed: String?
    let link_m3u8: String?
}

struct FranchiseResponse: Codable {
    let status: Bool?
    let baseTitle: String?
    let baseTitleVi: String?
    let baseTitleEn: String?
    let baseTitleRomaji: String?
    let seasons: [FranchiseSeason]?
    let canonicalSlug: String?

    // Only follow an explicit, playable replacement from this same response.
    func replacementSlug(for slug: String) -> String? {
        guard status == true, let key = canonicalSlug, key != slug,
              !key.hasPrefix("bm-"),
              key.range(of: "^[a-z0-9]+(?:-[a-z0-9]+)*$", options: .regularExpression) != nil,
              seasons?.contains(where: { $0.slug == key && $0.playable == true }) == true
        else { return nil }
        return key
    }

    func parts(including current: String) -> [FranchiseSeason] {
        guard status != false else { return [] }
        var seen = Set<String>()
        let parts = (seasons ?? []).filter {
            !$0.slug.isEmpty && !$0.slug.lowercased().hasPrefix("bm-") &&
            ($0.slug == current || $0.playable != false) && seen.insert($0.slug).inserted
        }
        guard parts.count > 1, seen.contains(current) else { return [] }
        return TitleLocalizer.sortFranchiseSeasons(parts, baseTitle: baseTitle)
    }

    func localizedHeader(uiLang: String, count: Int) -> String {
        let isEn = uiLang == "en"
        let rawBase = isEn
            ? ((baseTitleEn ?? "").isEmpty ? (baseTitle ?? "") : (baseTitleEn ?? ""))
            : ((baseTitleVi ?? "").isEmpty ? (baseTitle ?? "") : (baseTitleVi ?? ""))
        let cleanBase = TitleLocalizer.cleanFranchiseTitle(rawBase)
        if cleanBase.isEmpty {
            return isEn ? "Franchise (\(count) parts)" : "Các phần phim (\(count))"
        }
        return isEn ? "Franchise: \(cleanBase) • \(count) parts" : "Các phần phim: \(cleanBase) • \(count) phần"
    }
}

struct FranchiseSeason: Codable, Identifiable, Hashable {
    var id: String { slug }
    let sortIndex: FlexibleInt?
    let name: String?
    let nameVi: String?
    let nameEn: String?
    let vi_name: String?
    let en_name: String?
    let romaji_name: String?
    let isRecap: Bool?
    let isLiveAction: Bool?
    let fullTitle: String?
    let originName: String?
    let slug: String
    let year: FlexibleInt?
    let seasonNumber: FlexibleInt?
    let movieNumber: FlexibleInt?
    let poster: String?
    let quality: String?
    let lang: String?
    let episodeCurrent: String?
    let playable: Bool?

    var displayFullTitle: String {
        let short = (name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !short.isEmpty { return short }
        let full = (fullTitle ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return full.isEmpty ? slug : full
    }

    func localizedLabel(uiLang: String, meta: FranchiseResponse? = nil, allSeasons: [FranchiseSeason] = []) -> String {
        let isEn = uiLang == "en"
        let explicit = (isEn ? (nameEn ?? name) : (nameVi ?? name))?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let fallbackRaw = explicit.isEmpty ? ((fullTitle ?? slug).trimmingCharacters(in: .whitespacesAndNewlines)) : explicit
        let hasSeason2 = allSeasons.contains { ($0.seasonNumber?.value ?? 0) >= 2 }
        return TitleLocalizer.stripFranchisePrefix(
            label: fallbackRaw,
            uiLang: uiLang,
            prefixes: [meta?.baseTitleVi, meta?.baseTitleEn, meta?.baseTitleRomaji, meta?.baseTitle].compactMap { $0 },
            hasSeason2: hasSeason2,
            isLiveAction: isLiveAction == true
        )
    }
}

enum TitleLocalizer {
    private static let viDiacriticsPattern = "[àáạảãâầấậẩẫăằắặẳẵèéẹẻẽêềếệểễìíịỉĩòóọỏõôồốộổỗơờớợởỡùúụủũưừứựửữỳýỵỷỹđ]"
    private static let cjkCharPattern = "[\\u3040-\\u30ff\\u3400-\\u9fff\\uac00-\\ud7af]"
    private static let pureCJKPattern = "^[\\u3040-\\u30ff\\u3400-\\u9fff\\uac00-\\ud7af\\s\\d:!\\-–·.,'()]+$"
    private static let romajiTokenPattern = "\\b(no|wa|ga|wo|ni|kara|made|tachi|monogatari|kyoukai|kanata|shoujo|shounen|sekai|kimi|boku|ore|mahou|tensei|isekai|kuromukuro|shinonome|gekijou|saiban|kako|mirai|yaiba|kimetsu|shingeki|kyojin|jujutsu|kaisen|shippuuden|sousou|frieren|kusuriya|hitorigoto|dandadan)\\b"

    static func hasViDiacritics(_ text: String) -> Bool {
        text.range(of: viDiacriticsPattern, options: [.regularExpression, .caseInsensitive]) != nil
    }

    static func isPureCJK(_ text: String) -> Bool {
        let s = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return false }
        return s.range(of: cjkCharPattern, options: .regularExpression) != nil &&
               s.range(of: pureCJKPattern, options: .regularExpression) != nil
    }

    static func looksRomaji(_ text: String) -> Bool {
        let s = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty, !hasViDiacritics(s), !isPureCJK(s) else { return false }
        return s.range(of: romajiTokenPattern, options: [.regularExpression, .caseInsensitive]) != nil
    }

    static func splitCandidates(_ raw: String?) -> [String] {
        guard let raw = raw, !raw.isEmpty else { return [] }
        let normalized = raw
            .replacingOccurrences(of: " • ", with: "\n")
            .replacingOccurrences(of: " / ", with: "\n")
            .replacingOccurrences(of: " | ", with: "\n")
            .replacingOccurrences(of: "; ", with: "\n")
        return normalized
            .components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    static func normKey(_ text: String) -> String {
        let folded = text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            .replacingOccurrences(of: "đ", with: "d")
            .replacingOccurrences(of: "Đ", with: "d")
        return folded.replacingOccurrences(of: "[^a-zA-Z0-9]+", with: "", options: .regularExpression).lowercased()
    }

    static func resolve(
        uiLang: String,
        name: String?,
        originName: String?,
        viName: String? = nil,
        enName: String? = nil,
        romajiName: String? = nil,
        slug: String = ""
    ) -> (primary: String, secondary: String) {
        let rawName = (name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let origParts = splitCandidates(originName)
        let explicitVi = (viName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let explicitEn = (enName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let explicitRomaji = (romajiName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)

        let viTitle: String = {
            if !explicitVi.isEmpty { return explicitVi }
            if hasViDiacritics(rawName) { return rawName }
            if let found = origParts.first(where: { hasViDiacritics($0) }) { return found }
            return ""
        }()

        let romajiTitle: String = {
            if !explicitRomaji.isEmpty { return explicitRomaji }
            if looksRomaji(rawName) { return rawName }
            if let found = origParts.first(where: { looksRomaji($0) }) { return found }
            return ""
        }()

        let enTitle: String = {
            if !explicitEn.isEmpty && !isPureCJK(explicitEn) { return explicitEn }
            let allCands = ([rawName] + origParts).filter { !$0.isEmpty }
            if let cleanEn = allCands.first(where: { !hasViDiacritics($0) && !isPureCJK($0) && !looksRomaji($0) }) {
                return cleanEn
            }
            if !romajiTitle.isEmpty { return romajiTitle }
            return ""
        }()

        let safeFallback: String = {
            for cand in [enTitle, romajiTitle, viTitle, isPureCJK(rawName) ? "" : rawName] + origParts.filter({ !isPureCJK($0) }) + [rawName, slug] {
                if !cand.isEmpty { return cand }
            }
            return slug
        }()

        let isEn = (uiLang == "en")
        let primary: String
        let secCandidates: [String]

        if isEn {
            primary = !enTitle.isEmpty ? enTitle : (!romajiTitle.isEmpty ? romajiTitle : safeFallback)
            secCandidates = [romajiTitle, viTitle] + origParts + [rawName]
        } else {
            if !viTitle.isEmpty {
                primary = viTitle
                secCandidates = [enTitle, romajiTitle] + origParts + [rawName]
            } else {
                primary = !enTitle.isEmpty ? enTitle : (!romajiTitle.isEmpty ? romajiTitle : safeFallback)
                secCandidates = [romajiTitle] + origParts + [rawName]
            }
        }

        let pKey = normKey(primary)
        var seen = Set<String>([pKey])
        var picked: [String] = []
        for cand in secCandidates {
            let trimmed = cand.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, !isPureCJK(trimmed) else { continue }
            let k = normKey(trimmed)
            guard !k.isEmpty, !seen.contains(k) else { continue }
            seen.insert(k)
            picked.append(trimmed)
            if picked.count >= 2 { break }
        }
        return (primary, picked.joined(separator: " • "))
    }

    static func cleanFranchiseTitle(_ raw: String) -> String {
        return raw
            .replacingOccurrences(of: "^[\\s:\\-–—•|·/.,]+|[\\s:\\-–—•|·/]+$", with: "", options: .regularExpression)
            .replacingOccurrences(of: "\\s{2,}", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func buildOrthoPattern(_ prefix: String) -> String {
        let clean = cleanFranchiseTitle(prefix)
        guard clean.count >= 3 else { return "" }
        return NSRegularExpression.escapedPattern(for: clean)
            .replacingOccurrences(of: "['’‘`]", with: "['’‘`]?", options: .regularExpression)
            .replacingOccurrences(of: "[ìỳÌỲ]", with: "[ìỳÌỲ]", options: .regularExpression)
            .replacingOccurrences(of: "[íýÍÝ]", with: "[íýÍÝ]", options: .regularExpression)
            .replacingOccurrences(of: "[ỉỷỈỶ]", with: "[ỉỷỈỶ]", options: .regularExpression)
            .replacingOccurrences(of: "[ĩỹĨỸ]", with: "[ĩỹĨỸ]", options: .regularExpression)
            .replacingOccurrences(of: "[ịỵỊỴ]", with: "[ịỵỊỴ]", options: .regularExpression)
            .replacingOccurrences(of: "\\s+", with: "[\\s:\\-–—•|·]+", options: .regularExpression)
    }

    static func stripFranchisePrefix(label: String, uiLang: String, prefixes: [String], hasSeason2: Bool, isLiveAction: Bool = false) -> String {
        var cur = label.trimmingCharacters(in: .whitespacesAndNewlines)
        let rawPicked = cur
        if !cur.isEmpty {
            let sortedPats = prefixes
                .map { cleanFranchiseTitle($0) }
                .filter { $0.count >= 3 }
                .sorted { $0.count > $1.count }
                .map { buildOrthoPattern($0) }
                .filter { !$0.isEmpty }

            for pat in sortedPats {
                if cur.range(of: "^\(pat)[\\s:!\\-–—.]*$", options: [.regularExpression, .caseInsensitive]) != nil {
                    cur = ""
                    break
                }
                let leadPattern = "^\(pat)(?:\\s*[:\\-–—!|•/]+\\s*|\\s+(?=(?:Movie|Phần|Phan|Season|SS|Mùa|OVA|ONA|Special|SP|Mini|Idol|Shinonome|Chapter|Part|Arc|Episode|Tập|\\d+|II|III|IV|V|VI)\\b))"
                if let r = cur.range(of: leadPattern, options: [.regularExpression, .caseInsensitive]) {
                    cur.removeSubrange(r)
                    cur = cur.trimmingCharacters(in: .whitespacesAndNewlines)
                    break
                }
                let trailPattern = "(?:\\s*[:\\-–—|•]+\\s*)\(pat)(\\s*\\((?:Live-Action|Movie|OVA|ONA|Special|TV)\\))?[\\s.!]*$"
                if cur.range(of: trailPattern, options: [.regularExpression, .caseInsensitive]) != nil {
                    let cand = cur.replacingOccurrences(of: trailPattern, with: "$1", options: [.regularExpression, .caseInsensitive]).trimmingCharacters(in: .whitespacesAndNewlines)
                    if cand.count >= 2 {
                        cur = cand
                        break
                    }
                }
            }
        }
        cur = cur.replacingOccurrences(of: "^[:\\-–—•|\\s]+|[:\\-–—•|\\s]+$", with: "", options: .regularExpression)
        if cur.isEmpty || cur.range(of: "^tv\\s*series$", options: [.regularExpression, .caseInsensitive]) != nil {
            if rawPicked.range(of: "^tv\\s*series$", options: [.regularExpression, .caseInsensitive]) != nil {
                cur = "TV Series"
            } else {
                cur = hasSeason2 ? (uiLang == "en" ? "Season 1" : "Phần 1") : "TV Series"
            }
        } else if uiLang == "en" {
            cur = cur.replacingOccurrences(of: "^Phần\\s+(\\d+)\\b", with: "Season $1", options: [.regularExpression, .caseInsensitive])
        }
        if isLiveAction {
            cur = cur.replacingOccurrences(of: "\\s*\\((?:Movie|Phim\\s*Lẻ)\\)\\s*", with: " ", options: [.regularExpression, .caseInsensitive])
                .replacingOccurrences(of: "\\s{2,}", with: " ", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if cur.range(of: "\\(\\s*live[\\s\\-]*action\\s*\\)", options: [.regularExpression, .caseInsensitive]) == nil {
                cur = "\(cur) (Live-Action)"
            }
        }
        return cur
    }

    static func sortFranchiseSeasons(_ seasons: [FranchiseSeason], baseTitle: String?) -> [FranchiseSeason] {
        guard seasons.count > 1 else { return seasons }
        if seasons.contains(where: { $0.sortIndex != nil }) {
            return seasons.enumerated().sorted { lhs, rhs in
                let la = lhs.element.isLiveAction == true
                let lb = rhs.element.isLiveAction == true
                if la != lb { return !la }
                let li = lhs.element.sortIndex?.value ?? (1000 + lhs.offset)
                let ri = rhs.element.sortIndex?.value ?? (1000 + rhs.offset)
                return li != ri ? li < ri : lhs.offset < rhs.offset
            }.map(\.element)
        }
        let baseNorm = normKey(baseTitle ?? "")
        return seasons.enumerated().sorted { lhs, rhs in
            let a = lhs.element
            let b = rhs.element
            let la = a.isLiveAction == true
            let lb = b.isLiveAction == true
            if la != lb { return !la }
            let aRoot = !baseNorm.isEmpty && (normKey(a.fullTitle ?? "") == baseNorm || (a.name ?? "") == "TV Series")
            let bRoot = !baseNorm.isEmpty && (normKey(b.fullTitle ?? "") == baseNorm || (b.name ?? "") == "TV Series")
            let ay = a.year?.value ?? 9999
            let by = b.year?.value ?? 9999
            if ay != by { return ay < by }
            if aRoot != bRoot { return aRoot }
            return lhs.offset < rhs.offset
        }.map(\.element)
    }
}

struct AdsResponse: Codable {
    let success: Bool?
    let slug: String?
    let ep: String?
    let markers: [AdMarker]?
}

struct AdMarker: Codable, Identifiable, Hashable {
    var id: String { idRaw ?? "\(type ?? "mark")-\(start)-\(end)" }
    let idRaw: String?
    let type: String?
    let mode: String? // "cut", "skip", "mark"
    let start: Double
    let end: Double
    let openEnd: Bool?
    let label: String?
    let source: String?

    enum CodingKeys: String, CodingKey {
        case idRaw = "id"
        case type, mode, start, end, openEnd, label, source
    }
}

struct UserThemeConfig: Codable, Hashable {
    let presetId: String?
    let accent: String?
    let accent2: String?
    let bg: String?
    let surface: String?
}

struct UserInfo: Codable, Hashable {
    let username: String
    let displayName: String?
    let favoritesCount: Int?
    let historyCount: Int?
    let themeConfig: UserThemeConfig?
    let secretMode: Bool?
    let isAdmin: Bool?
    let isSuperAdmin: Bool?
    let commentBanned: Bool?

    var resolvedIsSuperAdmin: Bool {
        isSuperAdmin == true || username.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "maniakov"
    }

    var resolvedIsAdmin: Bool {
        resolvedIsSuperAdmin || isAdmin == true
    }

    func mergingMissingPermissions(from previous: UserInfo?) -> UserInfo {
        guard let previous = previous,
              previous.username.caseInsensitiveCompare(username) == .orderedSame else {
            return self
        }
        return UserInfo(
            username: username,
            displayName: displayName ?? previous.displayName,
            favoritesCount: favoritesCount ?? previous.favoritesCount,
            historyCount: historyCount ?? previous.historyCount,
            themeConfig: themeConfig ?? previous.themeConfig,
            secretMode: secretMode ?? previous.secretMode,
            isAdmin: isAdmin ?? previous.isAdmin,
            isSuperAdmin: isSuperAdmin ?? previous.isSuperAdmin,
            commentBanned: commentBanned ?? previous.commentBanned
        )
    }
}

struct MovieComment: Codable, Identifiable, Hashable {
    let id: String
    let author: String
    let username: String?
    let isAdmin: Bool?
    let isMember: Bool?
    let text: String
    let createdAt: Double?
}

struct MovieCommunityResponse: Codable {
    let likes: Int?
    let userLiked: Bool?
    let comments: [MovieComment]?
}

struct MovieLikeResponse: Codable {
    let success: Bool?
    let likes: Int?
    let userLiked: Bool?
    let error: String?
}

struct MovieCommentSubmitResponse: Codable {
    let success: Bool?
    let comments: [MovieComment]?
    let error: String?
}

struct ActiveAnnouncement: Codable, Identifiable, Hashable {
    let id: String
    let title: String?
    let message: String
    let level: String?
    let linkUrl: String?
    let linkLabel: String?
    let active: Bool?
    let createdAt: Double?
    let createdBy: String?
}

struct ActiveAnnouncementResponse: Codable {
    let announcement: ActiveAnnouncement?
    let fundBannerEnabled: Bool?
}

struct AdminActionResponse: Codable {
    let success: Bool?
    let error: String?
}

struct AdminAnnouncementsResponse: Codable {
    let success: Bool?
    let announcements: [ActiveAnnouncement]?
    let fundBannerEnabled: Bool?
    let error: String?
}

struct AdminAnnouncementMutationResponse: Codable {
    let success: Bool?
    let announcement: ActiveAnnouncement?
    let error: String?
}

struct AdminUserRecord: Codable, Identifiable, Hashable {
    var id: String { username }
    let username: String
    let displayName: String?
    let createdAt: Double?
    let isAdmin: Bool?
    let isSuperAdmin: Bool?
    let commentBanned: Bool?
    let banned: Bool?
    let favoritesCount: Int?
    let historyCount: Int?
}

struct AdminUsersResponse: Codable {
    let success: Bool?
    let users: [AdminUserRecord]?
    let error: String?
}

struct AdminUserMutationResponse: Codable {
    let success: Bool?
    let user: UserInfo?
    let error: String?
}

struct AdminCommentRecord: Codable, Identifiable, Hashable {
    let id: String
    let slug: String
    let author: String
    let username: String?
    let isAdmin: Bool?
    let isMember: Bool?
    let text: String
    let createdAt: Double?
}

struct AdminCommentsResponse: Codable {
    let success: Bool?
    let comments: [AdminCommentRecord]?
    let error: String?
}

struct AdminMarkerRecord: Codable, Identifiable, Hashable {
    var id: String { "\(slug)-\(ep)-\(markerId ?? "\(start)-\(end)")" }
    let markerId: String?
    let slug: String
    let ep: String
    let type: String?
    let mode: String?
    let start: Double
    let end: Double
    let label: String?
    let updatedAt: Double?

    enum CodingKeys: String, CodingKey {
        case markerId = "id"
        case slug, ep, type, mode, start, end, label, updatedAt
    }
}

struct AdminMarkersResponse: Codable {
    let success: Bool?
    let markers: [AdminMarkerRecord]?
    let error: String?
}

struct AdminMarkerMutationResponse: Codable {
    let success: Bool?
    let marker: AdMarker?
    let error: String?
}

struct AdminAdReportRecord: Codable, Identifiable, Hashable {
    let id: String
    let slug: String
    let ep: FlexibleString?
    let reportType: String?
    let type: String?
    let start: Double?
    let end: Double?
    let oldStart: Double?
    let oldEnd: Double?
    let markerId: String?
    let label: String?
    let createdAt: Double?
}

struct AdminReportsResponse: Codable {
    let success: Bool?
    let reports: [AdminAdReportRecord]?
    let error: String?
}

struct AdminIntroScanResponse: Codable {
    let success: Bool?
    let scannedCount: Int?
    let foundCount: Int?
    let error: String?
}

struct AdminSystemResponse: Codable {
    let success: Bool?
    let uptimeSec: Int?
    let rssMb: Double?
    let usersCount: Int?
    let commentsCount: Int?
    let reportsCount: Int?
    let fundBannerEnabled: Bool?
    let error: String?
}

struct AdminFundBannerResponse: Codable {
    let success: Bool?
    let fundBannerEnabled: Bool?
    let error: String?
}

struct AdminSeasonalConfigResponse: Codable {
    let ok: Bool?
    let success: Bool?
    let serverDateVn: String?
    let autoSeason: String?
    let activeSeason: String?
    let mode: String?
    let manualSeason: String?
    let christmasPalette: String?
    let effectiveChristmasPalette: String?
    let iconPack: String?
    let effectiveIconPack: String?
    let customIconUrl: String?
    let iconUrl: String?
    let updatedAt: Double?
    let error: String?
}

struct AdminMovieRecord: Codable, Identifiable, Hashable {
    var id: String { slug }
    let slug: String
    let name: String
    let origin_name: String?
    let year: FlexibleInt?
    let quality: String?
    let lang: String?
    let type: String?
    let episode_current: String?
    let poster_url: String?
    let thumb_url: String?

    var displayPosterURL: URL? {
        ImageURLResolver.resolve(poster_url ?? thumb_url)
    }
}

struct AdminMoviesListResponse: Codable {
    let success: Bool?
    let total: Int?
    let page: Int?
    let limit: Int?
    let totalPages: Int?
    let items: [AdminMovieRecord]?
    let error: String?
}

struct AdminMovieMutationResponse: Codable {
    let success: Bool?
    let movie: AdminMovieRecord?
    let deleted: Int?
    let error: String?
}

struct AuthResponse: Codable {
    let success: Bool?
    let error: String?
    let token: String?
    let user: UserInfo?
}

struct MeResponse: Codable {
    let user: UserInfo?
    let themeConfig: UserThemeConfig?
}

struct HistoryEntry: Codable, Identifiable, Hashable {
    var id: String { "\(slug)-\(episodeIndex ?? 0)" }
    let slug: String
    let name: String?
    let poster: String?
    let episodeIndex: Int?
    let episodeName: String?
    let currentTime: Double?
    let duration: Double?
    let updatedAt: Double?

    var displayPosterURL: URL? {
        ImageURLResolver.resolve(poster)
    }

    var progressRatio: Double {
        guard let cur = currentTime, let dur = duration, dur > 1 else { return 0 }
        return min(max(cur / dur, 0), 1)
    }
}

struct HistoryResponse: Codable {
    let history: [HistoryEntry]?
}

struct FavoriteEntry: Codable, Identifiable, Hashable {
    var id: String { slug }
    let slug: String
    let name: String?
    let poster: String?
    let year: FlexibleInt?
    let quality: String?
    let lang: String?
    let addedAt: Double?

    var displayPosterURL: URL? {
        ImageURLResolver.resolve(poster)
    }
}

struct FavoritesResponse: Codable {
    let favorites: [FavoriteEntry]?
}

struct AppVariantInfo: Codable, Identifiable, Hashable {
    var id: String { key }
    let key: String
    let name: String
    let minOS: String?
    let hasPlugins: Bool?
    let downloadUrl: String
}

struct AppVersionResponse: Codable {
    let latestVersion: String
    let minRequiredVersion: String?
    let mode: String?
    let forceUpdate: Bool?
    let title: String?
    let releaseNotes: String?
    let downloadUrl: String?
    let releasePageUrl: String?
    let altStoreSourceUrl: String?
    let variants: [AppVariantInfo]?
    let updatedAt: Double?
}

struct UpcomingCounts: Codable, Hashable {
    let upcoming: Int?
    let updating: Int?
    let available: Int?
    let hidden: Int?
}

struct UpcomingItem: Codable, Identifiable, Hashable {
    let id: String
    let title: String
    let originTitle: String?
    let enTitle: String?
    let category: String?
    let releaseDate: String?
    let poster: String?
    let backdrop: String?
    let overview: String?
    let genres: [String]?
    let trailerKey: String?
    let trailerUrl: String?
    let trailerKeys: [String]?
    let trailerChecked: Bool?
    let pinned: Bool?
    let daysUntil: Int?
    let hypeScore: Int?
    let lifecycle: String?
    let availableSlug: String?
    let inVnTheaters: Bool?

    enum CodingKeys: String, CodingKey {
        case id, title, originTitle, enTitle, category, releaseDate
        case poster, backdrop, overview, genres
        case trailerKey, trailerUrl, trailerKeys, trailerChecked, pinned, daysUntil, hypeScore
        case lifecycle, availableSlug, inVnTheaters
    }

    init(
        id: String,
        title: String,
        originTitle: String? = nil,
        enTitle: String? = nil,
        category: String? = nil,
        releaseDate: String? = nil,
        poster: String? = nil,
        backdrop: String? = nil,
        overview: String? = nil,
        genres: [String]? = nil,
        trailerKey: String? = nil,
        trailerUrl: String? = nil,
        trailerKeys: [String]? = nil,
        trailerChecked: Bool? = nil,
        pinned: Bool? = nil,
        daysUntil: Int? = nil,
        hypeScore: Int? = nil,
        lifecycle: String? = nil,
        availableSlug: String? = nil,
        inVnTheaters: Bool? = nil
    ) {
        self.id = id
        self.title = title
        self.originTitle = originTitle
        self.enTitle = enTitle
        self.category = category
        self.releaseDate = releaseDate
        self.poster = poster
        self.backdrop = backdrop
        self.overview = overview
        self.genres = genres
        self.trailerKey = trailerKey
        self.trailerUrl = trailerUrl
        self.trailerKeys = trailerKeys
        self.trailerChecked = trailerChecked
        self.pinned = pinned
        self.daysUntil = daysUntil
        self.hypeScore = hypeScore
        self.lifecycle = lifecycle
        self.availableSlug = availableSlug
        self.inVnTheaters = inVnTheaters
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let decodedOrigin = (try? c.decodeIfPresent(String.self, forKey: .originTitle))?.trimmingCharacters(in: .whitespacesAndNewlines)
        let decodedTitle = (try? c.decodeIfPresent(String.self, forKey: .title))?.trimmingCharacters(in: .whitespacesAndNewlines)
        let decodedId = (try? c.decodeIfPresent(FlexibleString.self, forKey: .id))?.value.trimmingCharacters(in: .whitespacesAndNewlines)
        let safeId = (decodedId?.isEmpty == false) ? decodedId! : UUID().uuidString
        self.id = safeId
        if let t = decodedTitle, !t.isEmpty {
            self.title = t
        } else if let o = decodedOrigin, !o.isEmpty {
            self.title = o
        } else {
            self.title = safeId
        }
        self.originTitle = (decodedOrigin?.isEmpty == false) ? decodedOrigin : nil
        self.enTitle = try? c.decodeIfPresent(String.self, forKey: .enTitle)
        self.category = try? c.decodeIfPresent(String.self, forKey: .category)
        self.releaseDate = try? c.decodeIfPresent(String.self, forKey: .releaseDate)
        self.poster = try? c.decodeIfPresent(String.self, forKey: .poster)
        self.backdrop = try? c.decodeIfPresent(String.self, forKey: .backdrop)
        self.overview = try? c.decodeIfPresent(String.self, forKey: .overview)
        self.genres = (try? c.decodeIfPresent([String].self, forKey: .genres))?.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        self.trailerKey = try? c.decodeIfPresent(String.self, forKey: .trailerKey)
        self.trailerUrl = try? c.decodeIfPresent(String.self, forKey: .trailerUrl)
        self.trailerKeys = try? c.decodeIfPresent([String].self, forKey: .trailerKeys)
        self.trailerChecked = try? c.decodeIfPresent(Bool.self, forKey: .trailerChecked)
        self.pinned = try? c.decodeIfPresent(Bool.self, forKey: .pinned)
        if let flexDays = try? c.decodeIfPresent(FlexibleInt.self, forKey: .daysUntil) {
            self.daysUntil = flexDays.value
        } else {
            self.daysUntil = nil
        }
        if let flexHype = try? c.decodeIfPresent(FlexibleInt.self, forKey: .hypeScore) {
            self.hypeScore = flexHype.value
        } else {
            self.hypeScore = nil
        }
        self.lifecycle = try? c.decodeIfPresent(String.self, forKey: .lifecycle)
        self.availableSlug = try? c.decodeIfPresent(String.self, forKey: .availableSlug)
        self.inVnTheaters = try? c.decodeIfPresent(Bool.self, forKey: .inVnTheaters)
    }

    var displayPosterURL: URL? {
        ImageURLResolver.resolve(poster ?? backdrop)
    }

    var displayBackdropURL: URL? {
        ImageURLResolver.resolve(backdrop ?? poster)
    }

    var normalizedLifecycle: String {
        let raw = (lifecycle ?? "upcoming").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return raw.isEmpty ? "upcoming" : raw
    }

    var normalizedCategory: String {
        let raw = (category ?? "movie").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return raw.isEmpty ? "movie" : raw
    }

    var cleanAvailableSlug: String? {
        guard let raw = availableSlug?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return nil
        }
        return raw
    }

    var isAvailable: Bool {
        normalizedLifecycle == "available" && cleanAvailableSlug != nil
    }

    var resolvedTrailerURL: URL? {
        if let rawUrl = trailerUrl?.trimmingCharacters(in: .whitespacesAndNewlines),
           !rawUrl.isEmpty,
           (rawUrl.hasPrefix("http://") || rawUrl.hasPrefix("https://")),
           let url = URL(string: rawUrl) {
            return url
        }
        if let key = trailerKey?.trimmingCharacters(in: .whitespacesAndNewlines),
           !key.isEmpty,
           let encoded = key.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) {
            return URL(string: "https://www.youtube.com/watch?v=\(encoded)")
        }
        return nil
    }

    func localizedPrimaryTitle(_ uiLang: String) -> String {
        TitleLocalizer.resolve(
            uiLang: uiLang,
            name: title,
            originName: originTitle,
            enName: enTitle,
            slug: id
        ).primary
    }

    func localizedSecondaryTitle(_ uiLang: String) -> String? {
        let sec = TitleLocalizer.resolve(
            uiLang: uiLang,
            name: title,
            originName: originTitle,
            enName: enTitle,
            slug: id
        ).secondary
        return sec.isEmpty ? nil : sec
    }

    func categoryLabel(uiLang: String) -> String {
        let isEn = uiLang == "en"
        switch normalizedCategory {
        case "anime": return "Anime"
        case "series": return isEn ? "Series" : "Phim bộ"
        default: return isEn ? "Movie" : "Chiếu rạp"
        }
    }

    func asSeedMovie() -> MovieItem {
        MovieItem(
            _id: nil,
            name: title,
            slug: cleanAvailableSlug ?? id,
            origin_name: originTitle,
            poster_url: poster,
            thumb_url: backdrop ?? poster,
            year: nil,
            type: normalizedCategory == "anime" ? "hoathinh" : (normalizedCategory == "series" ? "series" : "single"),
            quality: nil,
            lang: nil,
            episode_current: nil,
            time: nil,
            category: nil,
            country: nil
        )
    }
}

private struct SafeUpcomingArray: Codable {
    let items: [UpcomingItem]

    private struct Dummy: Decodable {}

    init(items: [UpcomingItem] = []) {
        self.items = items
    }

    init(from decoder: Decoder) throws {
        var container = try decoder.unkeyedContainer()
        var decoded: [UpcomingItem] = []
        while !container.isAtEnd {
            if let item = try? container.decode(UpcomingItem.self) {
                decoded.append(item)
            } else {
                _ = try? container.decode(Dummy.self)
            }
        }
        self.items = decoded
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.unkeyedContainer()
        for item in items {
            try container.encode(item)
        }
    }
}

struct UpcomingResponse: Codable {
    let ok: Bool?
    let today: String?
    let updatedAt: Int64?
    let counts: UpcomingCounts?
    let upcoming: [UpcomingItem]?
    let updating: [UpcomingItem]?
    let available: [UpcomingItem]?

    enum CodingKeys: String, CodingKey {
        case ok, today, updatedAt, counts, upcoming, updating, available
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ok = try? c.decodeIfPresent(Bool.self, forKey: .ok)
        today = try? c.decodeIfPresent(String.self, forKey: .today)
        if let i64 = try? c.decodeIfPresent(Int64.self, forKey: .updatedAt) {
            updatedAt = i64
        } else if let dbl = try? c.decodeIfPresent(Double.self, forKey: .updatedAt) {
            updatedAt = Int64(dbl)
        } else {
            updatedAt = nil
        }
        counts = try? c.decodeIfPresent(UpcomingCounts.self, forKey: .counts)
        upcoming = (try? c.decodeIfPresent(SafeUpcomingArray.self, forKey: .upcoming))?.items
        updating = (try? c.decodeIfPresent(SafeUpcomingArray.self, forKey: .updating))?.items
        available = (try? c.decodeIfPresent(SafeUpcomingArray.self, forKey: .available))?.items
    }
}

struct UpcomingDetailResponse: Codable {
    let ok: Bool?
    let item: UpcomingItem?
}

struct UpcomingReminderCheckItem: Codable, Hashable {
    let id: String
    let title: String
    let poster: String
    let releaseDate: String
    let category: String

    func asDictionary() -> [String: Any] {
        [
            "id": id,
            "title": title,
            "poster": poster,
            "releaseDate": releaseDate,
            "category": category
        ]
    }
}

struct UpcomingReminderStatus: Codable, Hashable {
    let lifecycle: String?
    let availableSlug: String?
    let releaseDate: String?
    let daysUntil: Int?
    let title: String?
    let poster: String?

    enum CodingKeys: String, CodingKey {
        case lifecycle, availableSlug, releaseDate, daysUntil, title, poster
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        lifecycle = try? c.decodeIfPresent(String.self, forKey: .lifecycle)
        availableSlug = try? c.decodeIfPresent(String.self, forKey: .availableSlug)
        releaseDate = try? c.decodeIfPresent(String.self, forKey: .releaseDate)
        daysUntil = (try? c.decodeIfPresent(FlexibleInt.self, forKey: .daysUntil))?.value
        title = try? c.decodeIfPresent(String.self, forKey: .title)
        poster = try? c.decodeIfPresent(String.self, forKey: .poster)
    }
}

struct UpcomingReminderCheckResponse: Codable {
    let ok: Bool?
    let today: String?
    let statuses: [String: UpcomingReminderStatus]?
}

enum ImageURLResolver {
    static func resolve(_ raw: String?) -> URL? {
        guard var trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        if trimmed.hasPrefix("http://") || trimmed.hasPrefix("https://") {
            return URL(string: trimmed)
        }
        if trimmed.hasPrefix("//") {
            return URL(string: "https:" + trimmed)
        }
        if trimmed.hasPrefix("/") {
            trimmed = String(trimmed.dropFirst())
        }
        if trimmed.hasPrefix("upload/") || trimmed.hasPrefix("uploads/") || trimmed.contains("/") {
            return URL(string: "https://phimimg.com/" + trimmed)
        }
        return URL(string: "https://phimimg.com/upload/vod/" + trimmed)
    }
}
