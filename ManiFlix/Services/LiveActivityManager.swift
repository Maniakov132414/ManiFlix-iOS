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
    private static let liveFrameFileName = "now_playing_frame.jpg"

    #if canImport(ActivityKit)
    private var activeActivityId: String?
    private var activeMovieSlug: String?
    private var cachedPosterSlug: String?
    private var cachedPosterMicroJPEG: Data?
    #endif

    private init() {}

    func saveSharedVisualIfPossible(_ image: UIImage?, fileName: String, maxLongSide: CGFloat = 480) -> String? {
        guard let image = image,
              let container = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: Self.appGroupSuite) else {
            return nil
        }
        let imgSize = image.size
        guard imgSize.width > 0, imgSize.height > 0 else { return nil }
        let ratio = min(1.0, maxLongSide / max(imgSize.width, imgSize.height))
        let dstSize = CGSize(width: max(60, round(imgSize.width * ratio)), height: max(60, round(imgSize.height * ratio)))
        let fmt = UIGraphicsImageRendererFormat.default()
        fmt.scale = 1.0
        fmt.opaque = true
        let scaled = UIGraphicsImageRenderer(size: dstSize, format: fmt).image { _ in
            image.draw(in: CGRect(origin: .zero, size: dstSize))
        }
        guard let data = scaled.jpegData(compressionQuality: 0.72) else { return nil }
        let dst = container.appendingPathComponent(fileName)
        do {
            try data.write(to: dst, options: [.atomic])
            return fileName
        } catch {
            return nil
        }
    }

    private func compressMicroJPEG(_ image: UIImage, targetSize: CGSize, maxBytes: Int = 1800) -> Data? {
        let src = image.size
        guard src.width > 0, src.height > 0 else { return nil }

        func render(_ size: CGSize) -> UIImage {
            let fmt = UIGraphicsImageRendererFormat.default()
            fmt.scale = 1.0
            fmt.opaque = true
            return UIGraphicsImageRenderer(size: size, format: fmt).image { ctx in
                UIColor.black.setFill()
                ctx.fill(CGRect(origin: .zero, size: size))
                let scale = max(size.width / src.width, size.height / src.height)
                let drawW = src.width * scale
                let drawH = src.height * scale
                let drawX = (size.width - drawW) * 0.5
                let drawY = (size.height - drawH) * 0.5
                image.draw(in: CGRect(x: drawX, y: drawY, width: drawW, height: drawH))
            }
        }

        let first = render(targetSize)
        for q in [0.46, 0.34, 0.24, 0.16, 0.10] as [CGFloat] {
            if let data = first.jpegData(compressionQuality: q), data.count <= maxBytes {
                return data
            }
        }

        let smallerSize = CGSize(width: max(72, round(targetSize.width * 0.72)), height: max(48, round(targetSize.height * 0.72)))
        let second = render(smallerSize)
        if let data = second.jpegData(compressionQuality: 0.14), data.count <= maxBytes {
            return data
        }
        return second.jpegData(compressionQuality: 0.08)
    }

    func startOrUpdate(
        movieSlug: String,
        movieTitle: String,
        episodeName: String,
        currentTime: Double,
        duration: Double,
        isPlaying: Bool,
        liveFrameImage: UIImage?,
        posterImage: UIImage?
    ) {
        #if canImport(ActivityKit)
        guard #available(iOS 16.2, *) else { return }
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }

        let safeCur = currentTime.isFinite ? max(0, currentTime) : 0
        let safeDur = duration.isFinite ? max(0, duration) : 0

        let hasLiveFrame = (liveFrameImage != nil)
        let savedFileName: String?
        let microJPEG: Data?

        if let frame = liveFrameImage {
            savedFileName = saveSharedVisualIfPossible(frame, fileName: Self.liveFrameFileName, maxLongSide: 480)
            microJPEG = compressMicroJPEG(frame, targetSize: CGSize(width: 160, height: 90), maxBytes: 1800)
        } else if let poster = posterImage {
            savedFileName = saveSharedVisualIfPossible(poster, fileName: Self.posterFileName, maxLongSide: 420)
            if cachedPosterSlug == movieSlug, let cached = cachedPosterMicroJPEG {
                microJPEG = cached
            } else {
                let encoded = compressMicroJPEG(poster, targetSize: CGSize(width: 96, height: 136), maxBytes: 1800)
                cachedPosterSlug = movieSlug
                cachedPosterMicroJPEG = encoded
                microJPEG = encoded
            }
        } else {
            savedFileName = nil
            microJPEG = nil
        }

        let state = ManiFlixNowPlayingAttributes.ContentState(
            episodeName: episodeName,
            currentTime: safeCur,
            duration: safeDur,
            isPlaying: isPlaying,
            updatedAt: Date(),
            posterFileName: savedFileName,
            thumbnailJPEG: microJPEG,
            isLiveFrame: hasLiveFrame
        )

        if let curId = activeActivityId,
           activeMovieSlug == movieSlug,
           let existing = Activity<ManiFlixNowPlayingAttributes>.activities.first(where: { $0.id == curId }) {
            let content = ActivityContent(state: state, staleDate: Date().addingTimeInterval(3600))
            Task {
                await existing.update(content)
            }
            return
        }

        for old in Activity<ManiFlixNowPlayingAttributes>.activities {
            Task { await old.end(nil, dismissalPolicy: .immediate) }
        }

        let attrs = ManiFlixNowPlayingAttributes(
            movieTitle: movieTitle,
            movieSlug: movieSlug,
            posterFileName: savedFileName
        )
        let content = ActivityContent(state: state, staleDate: Date().addingTimeInterval(3600))
        if let created = try? Activity<ManiFlixNowPlayingAttributes>.request(
            attributes: attrs,
            content: content,
            pushType: nil
        ) {
            activeActivityId = created.id
            activeMovieSlug = movieSlug
        }
        #endif
    }

    func endAll() {
        #if canImport(ActivityKit)
        guard #available(iOS 16.2, *) else { return }
        activeActivityId = nil
        activeMovieSlug = nil
        cachedPosterSlug = nil
        cachedPosterMicroJPEG = nil
        for act in Activity<ManiFlixNowPlayingAttributes>.activities {
            Task { await act.end(nil, dismissalPolicy: .immediate) }
        }
        #endif
    }
}
