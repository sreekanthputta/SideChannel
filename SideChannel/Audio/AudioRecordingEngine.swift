import Foundation

struct RecordingSegment: Codable {
    let wallClockStart: Date
    let audioByteOffset: Int
}

struct RecordingResult {
    let fileURL: URL
    let durationSeconds: Double
}

actor AudioRecordingEngine {
    private let sampleRate: Double = 16000
    private let bytesPerSample = 2
    private let wavHeaderSize = 44

    private var fileHandle: FileHandle?
    private var fileURL: URL?
    private var segmentStartTime: Date?
    private var segmentAudioOffset: Int = 0
    private var currentFileLength: Int = 0

    func start(sessionID: UUID, existingLength: Int = 0) throws -> Date {
        let dir = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".sidechannel/recordings")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        let url = dir.appendingPathComponent("\(sessionID.uuidString).wav")
        fileURL = url

        let now = Date()
        segmentStartTime = now
        segmentAudioOffset = existingLength

        if existingLength > 0 && FileManager.default.fileExists(atPath: url.path) {
            fileHandle = try FileHandle(forUpdating: url)
            currentFileLength = existingLength
            fileHandle?.seekToEndOfFile()
        } else {
            FileManager.default.createFile(atPath: url.path, contents: nil)
            fileHandle = try FileHandle(forWritingTo: url)
            writeWAVHeader(dataSize: 0)
            currentFileLength = 0
        }

        return now
    }

    func writeChunk(_ chunk: AudioChunk) {
        guard let fileHandle, let segmentStartTime else { return }

        let offsetSeconds = chunk.startTime.timeIntervalSince(segmentStartTime)
        guard offsetSeconds >= 0 else { return }

        let targetPosition = segmentAudioOffset + Int(offsetSeconds * sampleRate) * bytesPerSample

        if targetPosition > currentFileLength {
            let silenceBytes = targetPosition - currentFileLength
            let silence = Data(count: silenceBytes)
            fileHandle.seekToEndOfFile()
            fileHandle.write(silence)
            currentFileLength = targetPosition
        }

        let pcmData = Data(chunk.data.dropFirst(wavHeaderSize))
        guard !pcmData.isEmpty else { return }

        let fileOffset = UInt64(wavHeaderSize + targetPosition)
        let overlapLength = min(pcmData.count, max(0, currentFileLength - targetPosition))

        if overlapLength > 0 {
            fileHandle.seek(toFileOffset: fileOffset)
            let existing = fileHandle.readData(ofLength: overlapLength)
            let mixed = mixPCM(existing: existing, new: pcmData.prefix(overlapLength))
            fileHandle.seek(toFileOffset: fileOffset)
            fileHandle.write(mixed)
            if pcmData.count > overlapLength {
                fileHandle.write(pcmData.dropFirst(overlapLength))
            }
        } else {
            fileHandle.seek(toFileOffset: fileOffset)
            fileHandle.write(pcmData)
        }

        let endPosition = targetPosition + pcmData.count
        if endPosition > currentFileLength {
            currentFileLength = endPosition
        }

        updateWAVHeader()
    }

    private func mixPCM(existing: Data, new: Data) -> Data {
        let sampleCount = min(existing.count, new.count) / bytesPerSample
        var result = Data(count: sampleCount * bytesPerSample)

        existing.withUnsafeBytes { existingPtr in
            new.withUnsafeBytes { newPtr in
                result.withUnsafeMutableBytes { outPtr in
                    let eSamples = existingPtr.bindMemory(to: Int16.self)
                    let nSamples = newPtr.bindMemory(to: Int16.self)
                    let oSamples = outPtr.bindMemory(to: Int16.self)
                    for i in 0..<sampleCount {
                        let sum = Int32(eSamples[i]) + Int32(nSamples[i])
                        oSamples[i] = Int16(clamping: sum)
                    }
                }
            }
        }
        return result
    }

    func stop() -> RecordingResult? {
        guard let fileHandle, let fileURL else { return nil }
        guard currentFileLength > 0 else {
            fileHandle.closeFile()
            try? FileManager.default.removeItem(at: fileURL)
            self.fileHandle = nil
            return nil
        }

        updateWAVHeader()
        fileHandle.closeFile()
        self.fileHandle = nil

        let duration = Double(currentFileLength) / (sampleRate * Double(bytesPerSample))
        return RecordingResult(fileURL: fileURL, durationSeconds: duration)
    }

    private func writeWAVHeader(dataSize: UInt32) {
        guard let fileHandle else { return }
        let header = buildWAVHeader(dataSize: dataSize)
        fileHandle.seek(toFileOffset: 0)
        fileHandle.write(header)
    }

    private func updateWAVHeader() {
        guard let fileHandle else { return }
        let dataSize = UInt32(currentFileLength)
        let fileSize = UInt32(36) + dataSize

        fileHandle.seek(toFileOffset: 4)
        fileHandle.write(withUnsafeBytes(of: fileSize.littleEndian) { Data($0) })

        fileHandle.seek(toFileOffset: 40)
        fileHandle.write(withUnsafeBytes(of: dataSize.littleEndian) { Data($0) })
    }

    private func buildWAVHeader(dataSize: UInt32) -> Data {
        let channels: UInt16 = 1
        let bitsPerSample: UInt16 = 16
        let byteRate = UInt32(sampleRate) * UInt32(channels) * UInt32(bitsPerSample / 8)
        let blockAlign = channels * (bitsPerSample / 8)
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
        return header
    }
}
