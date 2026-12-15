import Foundation
import SwiftUI
import Combine
import UserNotifications

struct RemindedUpcomingItem: Codable, Identifiable, Hashable {
    let id: String
    var title: String
    var originTitle: String?
    var enTitle: String?
    var category: String?
    var releaseDate: String?
    var poster: String?
    var backdrop: String?
    var overview: String?
    var genres: [String]?
    var trailerKey: String?
    var trailerUrl: String?
    var trailerKeys: [String]?
    var trailerChecked: Bool?
    var daysUntil: Int?
    var hypeScore: Int?
    var lifecycle: String?
    var availableSlug: String?
    var savedAt: Double
    var notifiedAvailable: Bool
    var notifiedReleaseDay: Bool

    init(from item: UpcomingItem, savedAt: Double = Date().timeIntervalSince1970) {
        self.id = item.id
        self.title = item.title
        self.originTitle = item.originTitle
        self.enTitle = item.enTitle
        self.category = item.category
        self.releaseDate = item.releaseDate
        self.poster = item.poster
        self.backdrop = item.backdrop
        self.overview = item.overview
        self.genres = item.genres
        self.trailerKey = item.trailerKey
        self.trailerUrl = item.trailerUrl
        self.trailerKeys = item.trailerKeys
        self.trailerChecked = item.trailerChecked
        self.daysUntil = item.daysUntil
        self.hypeScore = item.hypeScore
        self.lifecycle = item.lifecycle
        self.availableSlug = item.availableSlug
        self.savedAt = savedAt
        self.notifiedAvailable = item.isAvailable
        self.notifiedReleaseDay = false
    }

    var asUpcomingItem: UpcomingItem {
        UpcomingItem(
            id: id,
            title: title,
            originTitle: originTitle,
            enTitle: enTitle,
            category: category,
            releaseDate: releaseDate,
            poster: poster,
            backdrop: backdrop,
            overview: overview,
            genres: genres,
            trailerKey: trailerKey,
            trailerUrl: trailerUrl,
            trailerKeys: trailerKeys,
            trailerChecked: trailerChecked,
            pinned: false,
            daysUntil: daysUntil,
            hypeScore: hypeScore,
            lifecycle: lifecycle,
            availableSlug: availableSlug,
            inVnTheaters: nil
        )
    }

    var asCheckItem: UpcomingReminderCheckItem {
        UpcomingReminderCheckItem(
            id: id,
            title: title,
            poster: poster ?? "",
            releaseDate: releaseDate ?? "",
            category: category ?? "movie"
        )
    }
}

@MainActor
final class UpcomingReminderManager: ObservableObject {
    static let shared = UpcomingReminderManager()

    @Published private(set) var reminders: [RemindedUpcomingItem] = []

    private let storageKey = "mf_upcoming_reminders_v1"
    private let throttleInterval: TimeInterval = 5 * 60
    private var lastCheckedAt: Date?
    private var isChecking = false

    private init() {
        loadFromDefaults()
    }

    func isReminded(id: String) -> Bool {
        reminders.contains(where: { $0.id == id })
    }

    func toggleReminder(for item: UpcomingItem) {
        if let idx = reminders.firstIndex(where: { $0.id == item.id }) {
            reminders.remove(at: idx)
            persistToDefaults()
            cancelNotifications(for: item.id)
            Haptics.impact(.light)
            AppState.shared.showBanner(
                AppPreferences.shared.tr("Đã huỷ nhắc lịch", "Reminder removed")
            )
            return
        }

        let record = RemindedUpcomingItem(from: item)
        reminders.insert(record, at: 0)
        persistToDefaults()
        Haptics.notify(.success)
        AppState.shared.showBanner(
            AppPreferences.shared.tr("Đã đặt nhắc khi phim ra mắt", "We'll notify you when it's out")
        )

        Task {
            _ = try? await UNUserNotificationCenter.current().requestAuthorization(
                options: [.alert, .sound, .badge]
            )
        }
    }

    func removeReminder(id: String) {
        reminders.removeAll(where: { $0.id == id })
        persistToDefaults()
        cancelNotifications(for: id)
    }

    func syncMetadata(from items: [UpcomingItem]) {
        guard !reminders.isEmpty, !items.isEmpty else { return }
        let byId = Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var changed = false

        for idx in reminders.indices {
            let id = reminders[idx].id
            guard let fresh = byId[id] else { continue }
            reminders[idx].title = fresh.title
            reminders[idx].originTitle = fresh.originTitle ?? reminders[idx].originTitle
            reminders[idx].enTitle = fresh.enTitle ?? reminders[idx].enTitle
            reminders[idx].category = fresh.category ?? reminders[idx].category
            reminders[idx].releaseDate = fresh.releaseDate ?? reminders[idx].releaseDate
            reminders[idx].poster = fresh.poster ?? reminders[idx].poster
            reminders[idx].backdrop = fresh.backdrop ?? reminders[idx].backdrop
            if let ov = fresh.overview, !ov.isEmpty {
                reminders[idx].overview = ov
            }
            if let g = fresh.genres, !g.isEmpty {
                reminders[idx].genres = g
            }
            // An unchecked schedule entry must not restore a removed trailer.
            if fresh.trailerChecked == true || (reminders[idx].trailerChecked != true &&
                (fresh.trailerKeys?.isEmpty == false || fresh.trailerKey?.isEmpty == false || fresh.trailerUrl?.isEmpty == false)) {
                reminders[idx].trailerKeys = fresh.trailerKeys
                reminders[idx].trailerChecked = fresh.trailerChecked
                reminders[idx].trailerKey = fresh.trailerKey
                reminders[idx].trailerUrl = fresh.trailerUrl
            }
            reminders[idx].daysUntil = fresh.daysUntil ?? reminders[idx].daysUntil
            reminders[idx].hypeScore = fresh.hypeScore ?? reminders[idx].hypeScore
            reminders[idx].lifecycle = fresh.lifecycle ?? reminders[idx].lifecycle
            reminders[idx].availableSlug = fresh.availableSlug ?? reminders[idx].availableSlug
            changed = true
        }

        if changed {
            persistToDefaults()
        }
    }

    func checkRemindersIfNeeded(force: Bool = false) async {
        guard !reminders.isEmpty, !isChecking else { return }
        if !force, let last = lastCheckedAt, Date().timeIntervalSince(last) < throttleInterval {
            return
        }

        isChecking = true
        defer { isChecking = false }

        let checkItems = reminders.map(\.asCheckItem)
        do {
            let res = try await ManiFlixAPI.shared.checkUpcomingReminders(items: checkItems)
            lastCheckedAt = Date()
            guard let statuses = res.statuses, !statuses.isEmpty else { return }

            let today = (res.today ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            var changed = false

            for idx in reminders.indices {
                let id = reminders[idx].id
                guard let status = statuses[id] else { continue }

                if let newTitle = status.title?.trimmingCharacters(in: .whitespacesAndNewlines), !newTitle.isEmpty {
                    reminders[idx].title = newTitle
                }
                if let newPoster = status.poster?.trimmingCharacters(in: .whitespacesAndNewlines), !newPoster.isEmpty {
                    reminders[idx].poster = newPoster
                }
                if let newRelease = status.releaseDate?.trimmingCharacters(in: .whitespacesAndNewlines), !newRelease.isEmpty {
                    reminders[idx].releaseDate = newRelease
                }
                if let newDays = status.daysUntil {
                    reminders[idx].daysUntil = newDays
                }
                if let newLifecycle = status.lifecycle?.trimmingCharacters(in: .whitespacesAndNewlines), !newLifecycle.isEmpty {
                    reminders[idx].lifecycle = newLifecycle
                }
                if let newSlug = status.availableSlug?.trimmingCharacters(in: .whitespacesAndNewlines) {
                    reminders[idx].availableSlug = newSlug
                }

                let lifecycle = (status.lifecycle ?? reminders[idx].lifecycle ?? "").lowercased()
                let slug = (status.availableSlug ?? reminders[idx].availableSlug ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let releaseDate = (status.releaseDate ?? reminders[idx].releaseDate ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let isReleaseToday = (!today.isEmpty && releaseDate == today) || (status.daysUntil == 0)
                let displayTitle = reminders[idx].asUpcomingItem.localizedPrimaryTitle(AppPreferences.shared.uiLanguage)

                if lifecycle == "available" && !reminders[idx].notifiedAvailable {
                    reminders[idx].notifiedAvailable = true
                    await fireLocalNotification(
                        identifier: "mf-upcoming-avail-\(id)",
                        title: AppPreferences.shared.tr("\(displayTitle) đã có bản xem", "\(displayTitle) is ready to watch"),
                        body: AppPreferences.shared.tr("Mở ManiFlix để xem phim ngay.", "Open ManiFlix to start watching."),
                        userInfo: [
                            "upcomingId": id,
                            "slug": slug
                        ]
                    )
                } else if isReleaseToday && !reminders[idx].notifiedReleaseDay {
                    reminders[idx].notifiedReleaseDay = true
                    await fireLocalNotification(
                        identifier: "mf-upcoming-today-\(id)",
                        title: AppPreferences.shared.tr("\(displayTitle) ra mắt hôm nay", "\(displayTitle) releases today"),
                        body: AppPreferences.shared.tr("Chúng tôi sẽ báo thêm ngay khi có bản xem trên ManiFlix.", "We'll let you know as soon as it's available to stream."),
                        userInfo: [
                            "upcomingId": id
                        ]
                    )
                }

                changed = true
            }

            if changed {
                persistToDefaults()
            }
        } catch {
            // Keep silent on transient background reminder check errors
        }
    }

    private func fireLocalNotification(identifier: String, title: String, body: String, userInfo: [AnyHashable: Any]) async {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else {
            return
        }

        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        content.userInfo = userInfo

        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 1, repeats: false)
        let request = UNNotificationRequest(identifier: identifier, content: content, trigger: trigger)
        try? await center.add(request)
    }

    private func cancelNotifications(for id: String) {
        let ids = ["mf-upcoming-avail-\(id)", "mf-upcoming-today-\(id)"]
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: ids)
        center.removeDeliveredNotifications(withIdentifiers: ids)
    }

    private func loadFromDefaults() {
        guard let data = UserDefaults.standard.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode([RemindedUpcomingItem].self, from: data) else {
            return
        }
        reminders = decoded
    }

    private func persistToDefaults() {
        if let data = try? JSONEncoder().encode(reminders) {
            UserDefaults.standard.set(data, forKey: storageKey)
        }
    }
}
