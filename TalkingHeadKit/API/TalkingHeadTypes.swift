import Foundation

public struct TalkingHeadPCM: Sendable, Equatable {
    public let samples: [Float]
    public let sampleRate: Double

    public init(samples: [Float], sampleRate: Double = TalkingHeadKitInfo.audioSampleRate) throws {
        guard sampleRate > 0, sampleRate.isFinite else {
            throw TalkingHeadError.unsupportedAudio("采样率必须为有限正数")
        }
        guard !samples.isEmpty else { throw TalkingHeadError.emptyAudio }
        guard samples.allSatisfy(\.isFinite) else {
            throw TalkingHeadError.unsupportedAudio("PCM 包含 NaN 或无穷值")
        }
        self.samples = samples
        self.sampleRate = sampleRate
    }

    public var duration: TimeInterval {
        Double(samples.count) / sampleRate
    }
}

public enum TalkingHeadAudioSource: Sendable, Equatable {
    case file(URL)
    case pcm(TalkingHeadPCM)
}

/// V0 supports a bundled, pre-registered identity. Arbitrary photos will be
/// added only when source registration and a multi-identity renderer exist.
public enum TalkingHeadIdentity: Sendable, Equatable {
    case bundled(name: String)
    case package(URL)
}

public struct TalkingHeadGenerationOptions: Sendable, Equatable {
    public var maximumDuration: TimeInterval?
    public var framesPerSecond: Double

    public init(
        maximumDuration: TimeInterval? = nil,
        framesPerSecond: Double = TalkingHeadKitInfo.motionFramesPerSecond
    ) {
        self.maximumDuration = maximumDuration
        self.framesPerSecond = framesPerSecond
    }
}

public enum TalkingHeadGenerationStage: String, Sendable, CaseIterable {
    case normalizingAudio
    case loadingModels
    case encodingAudio
    case generatingMotion
    case renderingFrames
    case exportingMovie
    case completed
}

public struct TalkingHeadProgress: Sendable, Equatable {
    public let stage: TalkingHeadGenerationStage
    public let completedUnits: Int?
    public let totalUnits: Int?

    public init(
        stage: TalkingHeadGenerationStage,
        completedUnits: Int? = nil,
        totalUnits: Int? = nil
    ) {
        self.stage = stage
        self.completedUnits = completedUnits
        self.totalUnits = totalUnits
    }

    public var fractionCompleted: Double? {
        guard let completedUnits, let totalUnits, totalUnits > 0 else { return nil }
        return min(1, max(0, Double(completedUnits) / Double(totalUnits)))
    }
}
