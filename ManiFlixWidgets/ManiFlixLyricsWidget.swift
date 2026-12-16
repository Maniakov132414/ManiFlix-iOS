#if !LEGACY_UI_DEFAULT && canImport(ActivityKit)
import ActivityKit
import SwiftUI
import WidgetKit

@available(iOS 17.0, *)
private typealias LyricsContext = ActivityViewContext<ManiFlixLyricsAttributes>

private let lyricRose = Color(red: 1.0, green: 0.39, blue: 0.48)

@available(iOS 17.0, *)
private struct LyricExcerpt: View {
    let context: LyricsContext

    var body: some View {
        let waiting = context.attributes.english ? "Waiting for lyrics" : "Chờ lời bài hát mới"
        let instrumental = context.attributes.english ? "Instrumental" : "Đoạn nhạc"
        let line = context.isStale ? waiting : (context.state.line.isEmpty ? instrumental : context.state.line)
        HStack(spacing: 10) {
            Capsule()
                .fill(LinearGradient(colors: [lyricRose, .pink.opacity(0.48)],
                                     startPoint: .top, endPoint: .bottom))
                .frame(width: 3)
                .accessibilityHidden(true)
            Text(verbatim: line)
                .font(.headline.weight(.semibold))
                .lineLimit(2)
                .minimumScaleFactor(0.8)
                .foregroundStyle(context.isStale ? Color.gray : Color.white)
                .frame(maxWidth: .infinity, alignment: .leading)
                .privacySensitive()
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

@available(iOS 17.0, *)
private struct LyricCard: View {
    let context: LyricsContext
    @Environment(\.dynamicTypeSize) private var fontSize

    private var status: String {
        let english = context.attributes.english
        if context.isStale { return english ? "Waiting for update" : "Chờ cập nhật" }
        if context.state.isPlaying { return english ? "Playing" : "Đang phát" }
        return english ? "Paused" : "Tạm dừng"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: "music.mic")
                    .font(.body.weight(.medium))
                    .foregroundStyle(lyricRose)
                    .frame(width: 34, height: 34)
                    .background(lyricRose.opacity(0.15), in: Circle())
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: context.attributes.title)
                        .font(.subheadline.weight(.bold))
                    if !context.attributes.artist.isEmpty && !fontSize.isAccessibilitySize {
                        Text(verbatim: context.attributes.artist)
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.76))
                    }
                }
                .lineLimit(1)
                .privacySensitive()
                Spacer(minLength: 0)
                Image(systemName: context.isStale ? "clock" :
                    (context.state.isPlaying ? "waveform" : "pause.fill"))
                    .foregroundStyle(lyricRose)
                    .accessibilityLabel(Text(verbatim: status))
            }
            LyricExcerpt(context: context)
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
        .foregroundStyle(.white)
        .background(LinearGradient(colors: [lyricRose.opacity(0.13), .clear],
                                   startPoint: .topLeading, endPoint: .bottomTrailing))
        .accessibilityElement(children: .combine)
    }
}

@available(iOS 17.0, *)
struct ManiFlixLyricsWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: ManiFlixLyricsAttributes.self) { context in
            LyricCard(context: context)
                .activityBackgroundTint(Color(red: 0.075, green: 0.068, blue: 0.088))
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            let symbol = context.isStale ? "clock" : (context.state.isPlaying ? "waveform" : "pause.fill")
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label("ManiFlix", systemImage: "music.mic")
                        .font(.caption.bold())
                        .foregroundStyle(lyricRose)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Image(systemName: symbol).foregroundStyle(lyricRose)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 7) {
                        Text(verbatim: context.attributes.title)
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.78))
                            .lineLimit(1)
                            .privacySensitive()
                        LyricExcerpt(context: context)
                    }
                    .padding(.horizontal, 6)
                }
            } compactLeading: {
                Image(systemName: "music.mic").foregroundStyle(lyricRose)
            } compactTrailing: {
                Image(systemName: symbol).foregroundStyle(.white)
            } minimal: {
                Image(systemName: symbol).foregroundStyle(lyricRose)
            }
            .keylineTint(lyricRose)
        }
    }
}
#endif
