import AVFoundation
import Foundation

public struct TalkingHeadAudioNormalizer: Sendable {
    public let targetSampleRate: Double

    public init(targetSampleRate: Double = TalkingHeadKitInfo.audioSampleRate) {
        self.targetSampleRate = targetSampleRate
    }

    public func normalize(fileAt url: URL) throws -> TalkingHeadPCM {
        let file: AVAudioFile
        do {
            file = try AVAudioFile(forReading: url)
        } catch {
            throw TalkingHeadError.unsupportedAudio(error.localizedDescription)
        }
        guard file.length > 0 else { throw TalkingHeadError.emptyAudio }
        guard let source = AVAudioPCMBuffer(
            pcmFormat: file.processingFormat,
            frameCapacity: AVAudioFrameCount(file.length)
        ) else {
            throw TalkingHeadError.audioConversionFailed("无法创建输入 PCM buffer")
        }
        do {
            try file.read(into: source)
        } catch {
            throw TalkingHeadError.audioConversionFailed(error.localizedDescription)
        }
        return try normalize(buffer: source)
    }

    public func normalize(buffer source: AVAudioPCMBuffer) throws -> TalkingHeadPCM {
        guard source.frameLength > 0 else { throw TalkingHeadError.emptyAudio }
        guard targetSampleRate > 0, targetSampleRate.isFinite else {
            throw TalkingHeadError.invalidConfiguration("目标采样率必须为有限正数")
        }
        guard let targetFormat = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: targetSampleRate,
            channels: 1,
            interleaved: false
        ), let converter = AVAudioConverter(from: source.format, to: targetFormat) else {
            throw TalkingHeadError.audioConversionFailed(
                "无法建立 \(Int(source.format.sampleRate))Hz/\(source.format.channelCount)ch → \(Int(targetSampleRate))Hz/mono 转换器"
            )
        }

        let ratio = targetSampleRate / source.format.sampleRate
        let estimatedFrames = ceil(Double(source.frameLength) * ratio)
        let capacity = AVAudioFrameCount(max(1, estimatedFrames + 64))
        guard let output = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: capacity) else {
            throw TalkingHeadError.audioConversionFailed("无法创建输出 PCM buffer")
        }

        var suppliedInput = false
        var conversionError: NSError?
        let status = converter.convert(to: output, error: &conversionError) { _, inputStatus in
            if suppliedInput {
                inputStatus.pointee = .endOfStream
                return nil
            }
            suppliedInput = true
            inputStatus.pointee = .haveData
            return source
        }
        if let conversionError {
            throw TalkingHeadError.audioConversionFailed(conversionError.localizedDescription)
        }
        guard status != .error, output.frameLength > 0, let channel = output.floatChannelData?[0] else {
            throw TalkingHeadError.audioConversionFailed("AVAudioConverter 没有产生有效 Float32 PCM")
        }
        let samples = Array(UnsafeBufferPointer(start: channel, count: Int(output.frameLength)))
        return try TalkingHeadPCM(samples: samples, sampleRate: targetSampleRate)
    }
}
