import CoreGraphics
import Foundation

public struct TalkingHeadEngineConfiguration: Sendable {
    public let modelProvider: any TalkingHeadModelAssetProviding
    public let rendererIdentityDirectory: URL
    public let motionCalibrationDirectory: URL
    public let motionConditioningDirectory: URL
    public let audioComputeUnits: TalkingHeadComputeUnits
    public let lmdmComputeUnits: TalkingHeadComputeUnits
    public let rendererComputeUnits: TalkingHeadComputeUnits

    public init(
        modelProvider: any TalkingHeadModelAssetProviding,
        rendererIdentityDirectory: URL,
        motionCalibrationDirectory: URL,
        motionConditioningDirectory: URL,
        audioComputeUnits: TalkingHeadComputeUnits = .all,
        lmdmComputeUnits: TalkingHeadComputeUnits = .cpuOnly,
        rendererComputeUnits: TalkingHeadComputeUnits = .all
    ) {
        self.modelProvider = modelProvider
        self.rendererIdentityDirectory = rendererIdentityDirectory
        self.motionCalibrationDirectory = motionCalibrationDirectory
        self.motionConditioningDirectory = motionConditioningDirectory
        self.audioComputeUnits = audioComputeUnits
        self.lmdmComputeUnits = lmdmComputeUnits
        self.rendererComputeUnits = rendererComputeUnits
    }
}

public struct TalkingHeadPreparedSequence: Sendable {
    public let audio: TalkingHeadPCM
    public let motion: TalkingHeadMotionSequence

    public var duration: TimeInterval { audio.duration }
    public var frameCount: Int { motion.frameCount }
}

/// High-level, offline-first API consumed by an app. AVAudioSession, recording,
/// playback clocks and UI remain app responsibilities.
public actor TalkingHeadEngine {
    private let audioNormalizer: TalkingHeadAudioNormalizer
    private let audioToMotion: TalkingHeadAudioToMotionPipeline
    private let renderer: TalkingHeadV28Renderer

    public init(configuration: TalkingHeadEngineConfiguration) async throws {
        let provider = configuration.modelProvider
        async let encoderURL = provider.url(for: .audioEncoder)
        async let adapterURL = provider.url(for: .audioMotionAdapter)
        async let generatorURL = provider.url(for: .motionGenerator)
        async let stitchURL = provider.url(for: .motionStitch)
        async let rendererURL = provider.url(for: .renderer)
        let identity = try TalkingHeadIdentityPackage.load(
            from: configuration.rendererIdentityDirectory
        )
        let calibration = try TalkingHeadMotionStitchCalibration.load(
            from: configuration.motionCalibrationDirectory
        )
        let conditioning = try TalkingHeadMotionConditioning.load(
            from: configuration.motionConditioningDirectory
        )
        let encoder = try TalkingHeadAudioEncoder(
            modelURL: await encoderURL, computeUnits: configuration.audioComputeUnits
        )
        let adapter = try TalkingHeadAudioMotionAdapter(
            modelURL: await adapterURL, computeUnits: configuration.audioComputeUnits
        )
        let sampler = try TalkingHeadLMDMSampler(
            modelURL: await generatorURL, computeUnits: configuration.lmdmComputeUnits
        )
        let stitch = try TalkingHeadMotionStitch(
            modelURL: await stitchURL, calibration: calibration, computeUnits: .cpuOnly
        )
        audioToMotion = try TalkingHeadAudioToMotionPipeline(
            encoder: encoder, adapter: adapter, sampler: sampler, stitch: stitch,
            conditioning: conditioning
        )
        renderer = try TalkingHeadV28Renderer(
            modelURL: await rendererURL,
            identity: identity,
            computeUnits: configuration.rendererComputeUnits
        )
        audioNormalizer = TalkingHeadAudioNormalizer()
    }

    public func prepare(
        audio source: TalkingHeadAudioSource,
        options: TalkingHeadGenerationOptions = .init(),
        progress: (@Sendable (TalkingHeadProgress) -> Void)? = nil
    ) async throws -> TalkingHeadPreparedSequence {
        try Task.checkCancellation()
        progress?(TalkingHeadProgress(stage: .normalizingAudio))
        var pcm: TalkingHeadPCM
        switch source {
        case .file(let url): pcm = try audioNormalizer.normalize(fileAt: url)
        case .pcm(let value):
            guard abs(value.sampleRate - TalkingHeadKitInfo.audioSampleRate) < 0.5 else {
                throw TalkingHeadError.invalidConfiguration(
                    "PCM 输入必须预先转换为 16kHz；文件输入会自动转换"
                )
            }
            pcm = value
        }
        if let maximum = options.maximumDuration {
            guard maximum > 0, maximum.isFinite else {
                throw TalkingHeadError.invalidConfiguration("maximumDuration 必须为有限正数")
            }
            let maximumSamples = Int(maximum * pcm.sampleRate)
            if pcm.samples.count > maximumSamples {
                pcm = try TalkingHeadPCM(
                    samples: Array(pcm.samples.prefix(maximumSamples)), sampleRate: pcm.sampleRate
                )
            }
        }
        guard abs(options.framesPerSecond - TalkingHeadKitInfo.motionFramesPerSecond) < 0.001 else {
            throw TalkingHeadError.invalidConfiguration("当前模型固定输出 25 FPS")
        }
        let motion = try await audioToMotion.generate(pcm: pcm, progress: progress)
        return TalkingHeadPreparedSequence(audio: pcm, motion: motion)
    }

    public func render(
        sequence: TalkingHeadPreparedSequence,
        frame: Int
    ) throws -> TalkingHeadRenderedFrame {
        try renderer.render(keypoints: sequence.motion.keypoints(at: frame))
    }

    public func render(
        keypoints: [Float]
    ) throws -> TalkingHeadRenderedFrame {
        try renderer.render(keypoints: keypoints)
    }
}
