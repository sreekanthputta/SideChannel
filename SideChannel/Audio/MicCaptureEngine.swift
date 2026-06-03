import AVFoundation

actor MicCaptureEngine {
    private var engine: AVAudioEngine?
    private let sampleRate: Double = 16000
    private var silenceThresholdMs: Int = 500
    private var noiseGate: Float = 0.01
    private var paddingSeconds: Double = 0.3

    private var nativeSampleRate: Double = 48000
    private var buffer = Data()
    private var bufferStartTime: Date?
    private var lastSoundTime = Date()
    private var isSilent = true
    private var preBuffer = Data()
    private var preBufferMaxBytes: Int = 9600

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
        self.preBufferMaxBytes = Int(sampleRate * padding) * 2
    }

    func start(deviceID: String? = nil) throws {
        let engine = AVAudioEngine()
        self.engine = engine

        if let deviceID = deviceID {
            setInputDevice(engine: engine, uid: deviceID)
        }

        let inputNode = engine.inputNode
        let nativeFormat = inputNode.outputFormat(forBus: 0)
        nativeSampleRate = nativeFormat.sampleRate

        inputNode.installTap(onBus: 0, bufferSize: 4096, format: nativeFormat) { [weak self] buffer, _ in
            guard let self else { return }
            Task { await self.processBuffer(buffer) }
        }

        try engine.start()
    }

    func flushBuffer() {
        guard !buffer.isEmpty else { return }
        let wav = wrapInWAV(pcmData: buffer)
        onAudioChunk?(AudioChunk(data: wav, startTime: bufferStartTime ?? Date()))
        buffer = Data()
        bufferStartTime = nil
        isSilent = true
    }

    func stop() {
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        engine = nil
    }

    private func processBuffer(_ audioBuffer: AVAudioPCMBuffer) {
        guard let channelData = audioBuffer.floatChannelData?[0] else { return }
        let frameCount = Int(audioBuffer.frameLength)

        var sum: Float = 0
        for i in 0..<frameCount {
            sum += channelData[i] * channelData[i]
        }
        let rms = sqrt(sum / Float(frameCount))
        onLevelChange?(rms)

        // Downsample from native rate to 16kHz, convert to Int16 PCM
        let ratio = nativeSampleRate / sampleRate
        let outputFrames = Int(Double(frameCount) / ratio)
        var pcmData = Data(capacity: outputFrames * 2)
        for i in 0..<outputFrames {
            let srcIndex = Int(Double(i) * ratio)
            guard srcIndex < frameCount else { break }
            var sample = Int16(max(-1, min(1, channelData[srcIndex])) * Float(Int16.max))
            pcmData.append(withUnsafeBytes(of: &sample) { Data($0) })
        }

        let now = Date()

        if rms > noiseGate {
            if buffer.isEmpty {
                buffer.append(preBuffer)
                bufferStartTime = now.addingTimeInterval(-Double(preBuffer.count / 2) / sampleRate)
            }
            buffer.append(pcmData)
            lastSoundTime = now
            isSilent = false
            preBuffer = Data()
        } else if !isSilent {
            buffer.append(pcmData)
            let silenceDuration = now.timeIntervalSince(lastSoundTime) * 1000
            let paddingMs = paddingSeconds * 1000
            if silenceDuration >= Double(silenceThresholdMs) + paddingMs && !buffer.isEmpty {
                let wav = wrapInWAV(pcmData: buffer)
                onAudioChunk?(AudioChunk(data: wav, startTime: bufferStartTime ?? now))
                buffer = Data()
                bufferStartTime = nil
                isSilent = true
            }
        } else {
            preBuffer.append(pcmData)
            if preBuffer.count > preBufferMaxBytes {
                preBuffer = preBuffer.suffix(preBufferMaxBytes)
            }
        }
    }

    private func setInputDevice(engine: AVAudioEngine, uid: String) {
        var deviceID = AudioDeviceID()
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )

        var size: UInt32 = 0
        AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size)
        let count = Int(size) / MemoryLayout<AudioDeviceID>.size
        var devices = [AudioDeviceID](repeating: 0, count: count)
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &devices)

        for device in devices {
            var uidCF: CFString = "" as CFString
            var propSize = UInt32(MemoryLayout<CFString>.size)
            var uidAddress = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyDeviceUID,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            AudioObjectGetPropertyData(device, &uidAddress, 0, nil, &propSize, &uidCF)
            if (uidCF as String) == uid {
                deviceID = device
                break
            }
        }

        guard deviceID != 0 else { return }
        var id = deviceID
        var inputAddress = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultInputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        AudioObjectSetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &inputAddress, 0, nil,
            UInt32(MemoryLayout<AudioDeviceID>.size), &id
        )
    }

    private func wrapInWAV(pcmData: Data) -> Data {
        let channels: UInt16 = 1
        let bitsPerSample: UInt16 = 16
        let byteRate = UInt32(sampleRate) * UInt32(channels) * UInt32(bitsPerSample / 8)
        let blockAlign = channels * (bitsPerSample / 8)
        let dataSize = UInt32(pcmData.count)
        let fileSize = 36 + dataSize

        var header = Data()
        header.append(contentsOf: "RIFF".utf8)
        header.append(withUnsafeBytes(of: fileSize.littleEndian) { Data($0) })
        header.append(contentsOf: "WAVE".utf8)
        header.append(contentsOf: "fmt ".utf8)
        header.append(withUnsafeBytes(of: UInt32(16).littleEndian) { Data($0) })
        header.append(withUnsafeBytes(of: UInt16(1).littleEndian) { Data($0) })
        header.append(withUnsafeBytes(of: channels.littleEndian) { Data($0) })
        header.append(withUnsafeBytes(of: UInt32(sampleRate).littleEndian) { Data($0) })
        header.append(withUnsafeBytes(of: byteRate.littleEndian) { Data($0) })
        header.append(withUnsafeBytes(of: blockAlign.littleEndian) { Data($0) })
        header.append(withUnsafeBytes(of: bitsPerSample.littleEndian) { Data($0) })
        header.append(contentsOf: "data".utf8)
        header.append(withUnsafeBytes(of: dataSize.littleEndian) { Data($0) })
        header.append(pcmData)

        return header
    }
}
