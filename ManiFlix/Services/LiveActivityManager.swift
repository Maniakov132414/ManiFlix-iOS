import Foundation
import UIKit

#if canImport(ActivityKit)
import ActivityKit
#endif

@MainActor
final class LiveActivityManager {
    static let shared = LiveActivityManager()
    private static let appGroupSuite = "group.bond.maniakov.maniflix"
    private static let posterFileName = "now_playing_poster.jpg"

    #if canImport(ActivityKit)
    private var activeActivityId: String?
    #endif

    private init() {}

    func saveSharedPosterIfPossible(_ image: UIImage?) -> String? {
        guard let image = image,
              let container = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: Self.appGroupSuite),
              let data = image.jpegData(compressionQuality: 0.78) else {
            return nil
        }
        let dst = container.appendingPathComponent(Self.posterFileName)
        do {
            try data.write(to: dst, options: [.atomic])
            return Self.posterFileName
        } catch {
            return nil
        }
    }

    func startOrUpdate(
        movieTitle: String,
        episodeName: String,
        currentTime: Double,
        duration: Double,
        isPlaying: Bool,
        posterImage: UIImage?
    ) {
        #if canImport(ActivityKit)
        guard #available(iOS 16.2, *) else { return }
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }

        let safeCur = currentTime.isFinite ? max(0, currentTime) : 0
        let safeDur = duration.isFinite ? max(0, duration) : 0
        let state = ManiFlixNowPlayingAttributes.ContentState(
            episodeName: episodeName,
            currentTime: safeCur,
            duration: safeDur,
            isPlaying: isPlaying,
            updatedAt: Date()
        )

        if let curId = activeActivityId,
           let existing = Activity<ManiFlixNowPlayingAttributes>.activities.first(where: { $0.id == curId }) {
            let content = ActivityContent(state: state, staleDate: Date().addingTimeInterval(3600))
            Task {
                await existing.update(content)
            }
            return
        }

        // End stale activities from previous sessions cleanly
        for old in Activity<ManiFlixNowPlayingAttributes>.activities {
            Task { await old.end(nil, dismissalPolicy: .immediate) }
        }

        let posterFile = saveSharedPosterIfPossible(posterImage)
        let attrs = ManiFlixNowPlayingAttributes(movieTitle: movieTitle, posterFileName: posterFile)
        let content = ActivityContent(state: state, staleDate: Date().addingTimeInterval(3600))
        if let created = try? Activity<ManiFlixNowPlayingAttributes>.request(
            attributes: attrs,
            content: content,
            pushType: nil
        ) {
            activeActivityId = created.id
        }
        #endif
    }

    func endAll() {
        #if canImport(ActivityKit)
        guard #available(iOS 16.2, *) else { return }
        activeActivityId = nil
        for act in Activity<ManiFlixNowPlayingAttributes>.activities {
            Task { await act.end(nil, dismissalPolicy: .immediate) }
        }
        #endif
    }
}
