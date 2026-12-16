#if !LEGACY_UI_DEFAULT && canImport(ActivityKit)
import ActivityKit

@available(iOS 17.0, *)
struct ManiFlixLyricsAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        let line: String
        let isPlaying: Bool
    }

    let title: String
    let artist: String
    let english: Bool
}
#endif
