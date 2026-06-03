import AVFoundation
import ScreenCaptureKit

actor AudioCaptureEngine {
    private var stream: SCStream?
    private var delegate: AudioStreamDelegate?
    private let sampleRate: Double = 16000
    private var silenceThresholdMs: Int = 500
    private var noiseGate: Float = 0.01
    private var paddingSeconds: Double = 0.3

    var onAudioChunk: ((AudioChunk) -> Void)?
    var onLevelChange: ((Float) -> Void)?

    func setCallbacks(onLevel: @escaping (Float) -> Void, onChunk: @escaping (AudioChunk) -> Void) {
        self.onLevelChange = onLevel
        self.onAudioChunk = onChunk
    }

    func configure(silenceMs: Int, noiseGate: Float, padding: Double = 0.3) {
        self.silenceThresholdMs = silenceMs
        self.noiseGate = noiseGate
        self.paddingSeconds = padding
    }

    func startAppCapture(pid: pid_t, bundleID: String? = nil) async throws {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)

        let resolvedBundleID: String
        if let bundleID {
            resolvedBundleID = bundleID
        } else if let mainApp = content.applications.first(where: { $0.processID == pid }) {
            resolvedBundleID = mainApp.bundleIdentifier
        } else {
            throw CaptureError.appNotFound
        }

        let allApps = content.applications.filter { $0.bundleIdentifier == resolvedBundleID }
        guard !allApps.isEmpty else { throw CaptureError.appNotFound }
        Log.info("Capturing \(allApps.count) process(es) for bundle \(resolvedBundleID)")

        guard let display = content.displays.first else { throw CaptureError.noDisplay }
        let appFilter = SCContentFilter(display: display, including: allApps, exceptingWindows: [])

        let config = SCStreamConfiguration()
        config.capturesAudio = true
        config.excludesCurrentProcessAudio = true
        config.sampleRate = Int(sampleRate)
        config.channelCount = 1

        let chunkHandler = onAudioChunk
        let levelHandler = onLevelChange

        delegate = AudioStreamDelegate(
            sampleRate: sampleRate,
            silenceThresholdMs: silenceThresholdMs,
            noiseGate: noiseGate,
            paddingSeconds: paddingSeconds,
            onChunk: { chunk in chunkHandler?(chunk) },
            onLevel: { level in levelHandler?(level) }
        )

        stream = SCStream(filter: appFilter, configuration: config, delegate: nil)
        try stream?.addStreamOutput(delegate!, type: .audio, sampleHandlerQueue: .global(qos: .userInteractive))
        try await stream?.startCapture()
    }

    func startSystemCaptureExcluding(allExcept bundleID: String) async throws {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
        guard let display = content.displays.first else { throw CaptureError.noDisplay }

        let excludeApps = content.applications.filter { !$0.bundleIdentifier.hasPrefix(bundleID) }
        Log.info("System audio capture: excluding \(excludeApps.count) apps, keeping \(bundleID)*")

        let filter = SCContentFilter(display: display, excludingApplications: excludeApps, exceptingWindows: [])
        let config = SCStreamConfiguration()
        config.capturesAudio = true
        config.excludesCurrentProcessAudio = true
        config.sampleRate = Int(sampleRate)
        config.channelCount = 1

        let chunkHandler = onAudioChunk
        let levelHandler = onLevelChange

        delegate = AudioStreamDelegate(
            sampleRate: sampleRate,
            silenceThresholdMs: silenceThresholdMs,
            noiseGate: noiseGate,
            paddingSeconds: paddingSeconds,
            onChunk: { chunk in chunkHandler?(chunk) },
            onLevel: { level in levelHandler?(level) }
        )

        stream = SCStream(filter: filter, configuration: config, delegate: nil)
        try stream?.addStreamOutput(delegate!, type: .audio, sampleHandlerQueue: .global(qos: .userInteractive))
        try await stream?.startCapture()
    }

    func flushBuffer() {
        delegate?.flush()
    }

    func stop() async {
        try? await stream?.stopCapture()
        stream = nil
        delegate = nil
    }
}

enum CaptureError: LocalizedError {
    case appNotFound
    case noDisplay
    case permissionDenied

    var errorDescription: String? {
        switch self {
        case .appNotFound: "Application not found"
        case .noDisplay: "No display available"
        case .permissionDenied: "Screen recording permission required"
        }
    }
}
