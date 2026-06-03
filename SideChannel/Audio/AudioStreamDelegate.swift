import AVFoundation
import ScreenCaptureKit

struct AudioChunk {
    let data: Data
    let startTime: Date
}

final class AudioStreamDelegate: NSObject, SCStreamOutput {
    private let sampleRate: Double
    private let silenceThresholdMs: Int
    private let paddingSeconds: Double
    private let onChunk: (AudioChunk) -> Void
    private let onLevel: (Float) -> Void

    private var pcmBuffer = Data()
    private var bufferStartTime: Date?
    private var lastSoundTime = Date()
    private var isSilent = true
    private let noiseGate: Float

    private var preBuffer = Data()
    private var preBufferMaxBytes: Int

    init(sampleRate: Double, silenceThresholdMs: Int, noiseGate: Float = 0.01, paddingSeconds: Double = 0.3, onChunk: @escaping (AudioChunk) -> Void, onLevel: @escaping (Float) -> Void) {
        self.sampleRate = sampleRate
        self.silenceThresholdMs = silenceThresholdMs
        self.noiseGate = noiseGate
        self.paddingSeconds = paddingSeconds
        self.preBufferMaxBytes = Int(sampleRate * paddingSeconds) * 2
        self.onChunk = onChunk
        self.onLevel = onLevel
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .audio, sampleBuffer.isValid else { return }
        guard let blockBuffer = sampleBuffer.dataBuffer else { return }

        let length = blockBuffer.dataLength
        var rawData = Data(count: length)
        rawData.withUnsafeMutableBytes { (ptr: UnsafeMutableRawBufferPointer) in
            try? blockBuffer.copyDataBytes(to: ptr)
        }

        let floatSamples: [Float] = rawData.withUnsafeBytes { ptr in
            guard let base = ptr.baseAddress?.assumingMemoryBound(to: Float.self) else { return [] }
            return Array(UnsafeBufferPointer(start: base, count: rawData.count / MemoryLayout<Float>.size))
        }

        guard !floatSamples.isEmpty else { return }

        let sum = floatSamples.reduce(Float(0)) { $0 + $1 * $1 }
        let rms = sqrt(sum / Float(floatSamples.count))
        onLevel(rms)

        let int16Data = float32ToInt16(floatSamples)
        let now = Date()

        if rms > noiseGate {
            if pcmBuffer.isEmpty {
                pcmBuffer.append(preBuffer)
                bufferStartTime = now.addingTimeInterval(-Double(preBuffer.count / 2) / sampleRate)
            }
            pcmBuffer.append(int16Data)
            lastSoundTime = now
            isSilent = false
            preBuffer = Data()
        } else if !isSilent {
            pcmBuffer.append(int16Data)
            let silenceDuration = now.timeIntervalSince(lastSoundTime) * 1000
            let paddingMs = paddingSeconds * 1000
            if silenceDuration >= Double(silenceThresholdMs) + paddingMs && !pcmBuffer.isEmpty {
                let wav = wrapInWAV(pcmData: pcmBuffer, sampleRate: sampleRate)
                onChunk(AudioChunk(data: wav, startTime: bufferStartTime ?? now))
                pcmBuffer = Data()
                bufferStartTime = nil
                isSilent = true
            }
        } else {
            appendToPreBuffer(int16Data)
        }
    }

    private func appendToPreBuffer(_ data: Data) {
        preBuffer.append(data)
        if preBuffer.count > preBufferMaxBytes {
            preBuffer = preBuffer.suffix(preBufferMaxBytes)
        }
    }

    func flush() {
        guard !pcmBuffer.isEmpty else { return }
        let wav = wrapInWAV(pcmData: pcmBuffer, sampleRate: sampleRate)
        onChunk(AudioChunk(data: wav, startTime: bufferStartTime ?? Date()))
        pcmBuffer = Data()
        bufferStartTime = nil
        isSilent = true
    }

    private func float32ToInt16(_ samples: [Float]) -> Data {
        var data = Data(capacity: samples.count * 2)
        for sample in samples {
            let clamped = max(-1.0, min(1.0, sample))
            var int16 = Int16(clamped * Float(Int16.max))
            data.append(withUnsafeBytes(of: &int16) { Data($0) })
        }
        return data
    }

    private func wrapInWAV(pcmData: Data, sampleRate: Double) -> Data {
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
