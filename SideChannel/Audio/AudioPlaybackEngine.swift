import AVFoundation
import Foundation

@Observable
final class AudioPlaybackEngine {
    enum State { case stopped, playing, paused }

    var state: State = .stopped
    var currentTime: TimeInterval = 0
    var duration: TimeInterval = 0

    private var player: AVAudioPlayer?
    private var timer: Timer?

    init?(fileURL: URL) {
        guard FileManager.default.fileExists(atPath: fileURL.path),
              let player = try? AVAudioPlayer(contentsOf: fileURL) else { return nil }
        self.player = player
        self.duration = player.duration
    }

    func play() {
        player?.play()
        state = .playing
        startTimer()
    }

    func pause() {
        player?.pause()
        state = .paused
        stopTimer()
    }

    func togglePlayPause() {
        if state == .playing { pause() } else { play() }
    }

    func stop() {
        player?.stop()
        player?.currentTime = 0
        currentTime = 0
        state = .stopped
        stopTimer()
    }

    func seek(to time: TimeInterval) {
        let clamped = max(0, min(time, duration))
        player?.currentTime = clamped
        currentTime = clamped
    }

    func seekToEntry(_ entry: SavedEntry, segments: [RecordingSegment]) {
        guard let segment = segments.last(where: { entry.timestamp >= $0.wallClockStart }) else { return }
        let offsetInSegment = entry.timestamp.timeIntervalSince(segment.wallClockStart)
        let segmentAudioStart = Double(segment.audioByteOffset) / 32000.0
        seek(to: segmentAudioStart + offsetInSegment)
    }

    func currentDate(segments: [RecordingSegment]) -> Date? {
        guard !segments.isEmpty else { return nil }
        let currentBytes = Int(currentTime * 32000.0)
        guard let segment = segments.last(where: { $0.audioByteOffset <= currentBytes }) else { return nil }
        let secondsIntoSegment = currentTime - Double(segment.audioByteOffset) / 32000.0
        return segment.wallClockStart.addingTimeInterval(secondsIntoSegment)
    }

    private func startTimer() {
        timer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in
            guard let self, let player = self.player else { return }
            self.currentTime = player.currentTime
            if !player.isPlaying && self.state == .playing {
                self.state = .stopped
                self.stopTimer()
            }
        }
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    deinit {
        timer?.invalidate()
    }
}
