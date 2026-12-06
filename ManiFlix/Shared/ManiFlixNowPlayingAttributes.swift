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

        public init(
            episodeName: String,
            currentTime: Double,
            duration: Double,
            isPlaying: Bool,
            updatedAt: Date = Date()
        ) {
            self.episodeName = episodeName
            self.currentTime = currentTime
            self.duration = duration
            self.isPlaying = isPlaying
            self.updatedAt = updatedAt
        }
    }

    public var movieTitle: String
    public var posterFileName: String?

    public init(movieTitle: String, posterFileName: String? = nil) {
        self.movieTitle = movieTitle
        self.posterFileName = posterFileName
    }
}
#endif
