import SwiftUI

struct SyncedLyricsView: View {
    let lines: [LRCLine]
    let currentTime: TimeInterval
    let onSeek: (TimeInterval) -> Void

    @Environment(\.locale) private var locale
    @Environment(\.accessibilityReduceMotion) private var reducedMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    private var english: Bool { locale.languageCode == "en" }

    var body: some View {
        let index = LRCParser.activeIndex(in: lines, at: currentTime)
        let activeStart = index.map { lines[$0].start }
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 8) {
                    ForEach(lines) { line in
                        if !line.text.isEmpty {
                            lyricRow(line, active: line.start == activeStart)
                                .id(line.id)
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 30)
            }
            .onAppear { center(index, proxy: proxy, animated: false) }
            .onChange(of: index) { value in
                if !voiceOver { center(value, proxy: proxy, animated: !reducedMotion) }
            }
        }
    }

    private func center(_ index: Int?, proxy: ScrollViewProxy, animated: Bool) {
        guard let i = index, lines.indices.contains(i), !lines[i].text.isEmpty else { return }
        withAnimation(animated ? .easeOut(duration: 0.22) : nil) {
            proxy.scrollTo(lines[i].id, anchor: .center)
        }
    }

    private func lyricRow(_ line: LRCLine, active: Bool) -> some View {
        let total = Int(line.start)
        let timestamp = String(format: "%02d:%02d", total / 60, total % 60)
        return Button(action: { onSeek(line.start) }) {
            VStack(alignment: .leading, spacing: 5) {
                Text(verbatim: timestamp)
                    .font(.caption.monospacedDigit())
                    .foregroundColor(active ? .accentColor : .secondary)
                lyricText(line, active: active)
                    .font(.title2.weight(active ? .bold : .medium))
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .padding(.vertical, 7)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: "\(timestamp), \(line.text)"))
        .accessibilityHint(Text(english ? "Seek to this line" : "Tua tới dòng này"))
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    private func lyricText(_ line: LRCLine, active: Bool) -> Text {
        guard active, !line.words.isEmpty, let current = line.activeWord(at: currentTime) else {
            return Text(verbatim: line.text).foregroundColor(active ? .primary : .secondary)
        }
        let before = line.words.prefix(current).map(\.text).joined()
        let after = line.words.dropFirst(current + 1).map(\.text).joined()
        return Text(verbatim: before).foregroundColor(.primary)
            + Text(verbatim: line.words[current].text).foregroundColor(.accentColor).underline()
            + Text(verbatim: after).foregroundColor(.secondary)
    }
}
