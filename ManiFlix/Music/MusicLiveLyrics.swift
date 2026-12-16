import Foundation
#if !LEGACY_UI_DEFAULT && canImport(ActivityKit)
import ActivityKit
import UIKit
#endif

/// App target only. An explicit tap authorizes one track, never the queue.
@MainActor
final class MusicLiveLyrics {
    static let shared = MusicLiveLyrics()
    private init() {}

    private static let hasWidget: Bool = {
        guard let plugins = Bundle.main.builtInPlugInsURL,
              let names = try? FileManager.default.contentsOfDirectory(atPath: plugins.path) else { return false }
        return names.contains("ManiFlixWidgets.appex")
    }()

    var isAvailable: Bool {
        #if !LEGACY_UI_DEFAULT && canImport(ActivityKit)
        if #available(iOS 17.0, *) {
            guard Self.hasWidget else { return false }
            return ActivityAuthorizationInfo().areActivitiesEnabled
        }
        #endif
        return false
    }

    func isActive(trackID: String) -> Bool {
        #if !LEGACY_UI_DEFAULT && canImport(ActivityKit)
        if #available(iOS 17.0, *), isAvailable, currentID == trackID {
            return activity != nil
        }
        #endif
        return false
    }

    /// Supply only the selected line. Before the first cue, pass an empty line
    /// and set hasUserLyrics from the listener's actual per-track cue list.
    @discardableResult
    func begin(trackID: String, title: String, artist: String, userLyrics: String,
               isPlaying: Bool, optedIn: Bool, hasUserLyrics: Bool = false) -> Bool {
        #if !LEGACY_UI_DEFAULT && canImport(ActivityKit)
        guard #available(iOS 17.0, *), optedIn, !trackID.isEmpty, isAvailable,
              UIApplication.shared.applicationState == .active else {
            end()
            return false
        }
        let line = clipped(userLyrics, bytes: 600)
        guard !line.isEmpty || hasUserLyrics else {
            end()
            return false
        }
        if isActive(trackID: trackID) {
            update(trackID: trackID, userLyrics: line, isPlaying: isPlaying)
            return true
        }
        end()
        let attributes = ManiFlixLyricsAttributes(
            title: clipped(title, bytes: 256), artist: clipped(artist, bytes: 192),
            english: AppPreferences.shared.uiLanguage == "en"
        )
        do {
            let created = try Activity<ManiFlixLyricsAttributes>.request(
                attributes: attributes, content: content(line, isPlaying), pushType: nil
            )
            activityID = created.id
            currentID = trackID
            lastLine = line
            lastPlaying = isPlaying
            sentAt = ProcessInfo.processInfo.systemUptime
            return true
        } catch {
            return false
        }
        #else
        return false
        #endif
    }

    func update(trackID: String, userLyrics: String, isPlaying: Bool) {
        #if !LEGACY_UI_DEFAULT && canImport(ActivityKit)
        guard #available(iOS 17.0, *), currentID == trackID else { return }
        guard isAvailable, let active = activity else {
            end()
            return
        }
        wantedLine = clipped(userLyrics, bytes: 600)
        wantedPlaying = isPlaying
        guard worker == nil, wantedLine != lastLine || wantedPlaying != lastPlaying else { return }
        // One pending task per song. During a seek, only the latest line survives.
        worker = Task { @MainActor in
            defer {
                if self.activityID == active.id { self.worker = nil }
            }
            while self.activityID == active.id && !Task.isCancelled {
                let delay = self.sentAt + 4 - ProcessInfo.processInfo.systemUptime
                if delay > 0 {
                    do { try await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000)) }
                    catch { return }
                }
                guard !Task.isCancelled, self.activityID == active.id,
                      self.isActive(trackID: trackID),
                      self.wantedLine != self.lastLine || self.wantedPlaying != self.lastPlaying else { return }
                self.lastLine = self.wantedLine
                self.lastPlaying = self.wantedPlaying
                self.sentAt = ProcessInfo.processInfo.systemUptime
                await active.update(self.content(self.lastLine, self.lastPlaying))
                if self.wantedLine == self.lastLine && self.wantedPlaying == self.lastPlaying { return }
            }
        }
        #endif
    }

    func end() {
        #if !LEGACY_UI_DEFAULT && canImport(ActivityKit)
        guard #available(iOS 17.0, *) else { return }
        worker?.cancel()
        worker = nil
        currentID = nil
        activityID = nil
        lastLine = ""
        wantedLine = ""
        // Snapshot now so a newly started track cannot be ended by an older task.
        for item in Activity<ManiFlixLyricsAttributes>.activities {
            Task { await item.end(nil, dismissalPolicy: .immediate) }
        }
        #endif
    }

    #if !LEGACY_UI_DEFAULT && canImport(ActivityKit)
    private var activityID: String?
    private var currentID: String?
    private var worker: Task<Void, Never>?
    private var lastLine = ""
    private var wantedLine = ""
    private var lastPlaying = false
    private var wantedPlaying = false
    private var sentAt: TimeInterval = 0

    @available(iOS 17.0, *)
    private var activity: Activity<ManiFlixLyricsAttributes>? {
        guard let id = activityID else { return nil }
        return Activity<ManiFlixLyricsAttributes>.activities.first {
            $0.id == id && ($0.activityState == .active || $0.activityState == .stale)
        }
    }

    @available(iOS 17.0, *)
    private func content(_ line: String, _ playing: Bool) -> ActivityContent<ManiFlixLyricsAttributes.ContentState> {
        ActivityContent(
            state: .init(line: line, isPlaying: playing),
            staleDate: Date().addingTimeInterval(playing ? 45 : 180)
        )
    }

    // Limit UTF-8 bytes, keeping each extended grapheme cluster intact.
    private func clipped(_ raw: String, bytes: Int) -> String {
        var result = ""
        var remaining = bytes
        for character in raw {
            if character.isNewline { break }
            let piece = String(character)
            if piece.unicodeScalars.contains(where: { $0.properties.generalCategory == .control }) { continue }
            guard piece.utf8.count <= remaining else { break }
            result.append(character)
            remaining -= piece.utf8.count
        }
        return result.trimmingCharacters(in: .whitespaces)
    }
    #endif
}
