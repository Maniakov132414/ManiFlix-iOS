import SwiftUI
import AVFoundation

/// AVFoundation can deliver a caption before its presentation time. Keep changes
/// (including empty cues) on the player's media clock so pause and seek work.
final class SubtitleClock: NSObject, ObservableObject, AVPlayerItemLegibleOutputPushDelegate {
    @Published private(set) var delay = 0.0
    @Published private(set) var text = ""
    private weak var item: AVPlayerItem?
    private var output: AVPlayerItemLegibleOutput?
    private var timer: Timer?
    private var changes = [(time: Double, text: String)]()
    var label: String { String(format: "%+.1f s", delay) }

    func attach(_ next: AVPlayerItem?) {
        timer?.invalidate()
        timer = nil
        if let item, let output {
            output.suppressesPlayerRendering = false
            item.remove(output)
        }
        item = next
        output = nil
        changes.removeAll()
        delay = 0
        text = ""
        guard let next else { return }
        let source = AVPlayerItemLegibleOutput()
        source.advanceIntervalForDelegateInvocation = 10
        source.setDelegate(self, queue: .main)
        next.add(source)
        output = source
    }

    func set(_ seconds: Double) {
        delay = max(-10, min(10, seconds))
        output?.suppressesPlayerRendering = delay != 0
        timer?.invalidate()
        timer = nil
        if delay == 0 { text = ""; return }
        tick()
        timer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] timer in
            guard let self else { timer.invalidate(); return }
            self.tick()
        }
    }

    func outputSequenceWasFlushed(_ output: AVPlayerItemOutput) {
        guard output === self.output else { return }
        changes.removeAll()
        text = ""
    }

    func legibleOutput(_ output: AVPlayerItemLegibleOutput,
                       didOutputAttributedStrings strings: [NSAttributedString],
                       nativeSampleBuffers nativeSamples: [Any], forItemTime time: CMTime) {
        guard output === self.output, time.seconds.isFinite else { return }
        let value = strings.map(\.string).joined(separator: "\n")
        changes.removeAll { $0.time == time.seconds }
        changes.append((time.seconds, value))
        changes.sort { $0.time < $1.time }
        if changes.count > 256 { changes.removeFirst(changes.count - 256) }
        if delay != 0 { tick() }
    }

    private func tick() {
        guard let item else { return }
        let now = item.currentTime().seconds - delay
        let value = changes.last { $0.time <= now }?.text ?? ""
        if text != value { text = value }
    }
}

#if !os(tvOS)
struct SubtitleTimingControls: View {
    @ObservedObject var clock: SubtitleClock
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Độ trễ phụ đề")
                Spacer()
                Text(clock.label).monospacedDigit()
            }
            HStack {
                Button("−0.5 s") { clock.set(clock.delay - 0.5) }
                Slider(value: Binding(get: { clock.delay }, set: { clock.set($0) }),
                       in: -10...10, step: 0.1).accessibilityLabel("Độ trễ phụ đề")
                Button("+0.5 s") { clock.set(clock.delay + 0.5) }
            }
            HStack {
                Text("Sớm hơn")
                Spacer()
                Button("Đặt lại") { clock.set(0) }
                Spacer()
                Text("Trễ hơn")
            }.font(.caption)
        }.buttonStyle(.borderless)
    }
}

struct ShiftedCaption: View {
    @ObservedObject var clock: SubtitleClock
    var color: Color
    var size: CGFloat
    var bottom: CGFloat
    var body: some View {
        if !clock.text.isEmpty {
            Text(clock.text)
                .font(.system(size: size, weight: .medium))
                .foregroundStyle(color)
                .multilineTextAlignment(.center)
                .shadow(color: .black, radius: 2)
                .padding(.horizontal, 8).padding(.vertical, 3)
                .background(.black.opacity(0.58), in: RoundedRectangle(cornerRadius: 5))
                .padding(.horizontal, 20).padding(.bottom, bottom)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                .allowsHitTesting(false)
        }
    }
}
#endif
