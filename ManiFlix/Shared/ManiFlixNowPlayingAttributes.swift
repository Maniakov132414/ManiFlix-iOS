#if canImport(ActivityKit)
import ActivityKit
import Foundation

@available(iOS 16.1, *)
public struct ManiFlixNowPlayingAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable {
        public var episodeName: String
        public var currentTime: Double
        public var duration: Double
        public var isPlaying: Bool
        public var updatedAt: Date
        public var posterFileName: String?
        public var thumbnailJPEG: Data?
        public var isLiveFrame: Bool

        public init(
            episodeName: String,
            currentTime: Double,
            duration: Double,
            isPlaying: Bool,
            updatedAt: Date = Date(),
            posterFileName: String? = nil,
            thumbnailJPEG: Data? = nil,
            isLiveFrame: Bool = false
        ) {
            self.episodeName = episodeName
            self.currentTime = currentTime
            self.duration = duration
            self.isPlaying = isPlaying
            self.updatedAt = updatedAt
            self.posterFileName = posterFileName
            self.thumbnailJPEG = thumbnailJPEG
            self.isLiveFrame = isLiveFrame
        }
    }

    public var movieTitle: String
    public var movieSlug: String
    public var posterFileName: String?

    public init(movieTitle: String, movieSlug: String = "", posterFileName: String? = nil) {
        self.movieTitle = movieTitle
        self.movieSlug = movieSlug
        self.posterFileName = posterFileName
    }
}
#endif
