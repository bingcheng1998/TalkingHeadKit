import Foundation

public struct TalkingHeadMotionSequence: Sendable {
    public let keypoints: [Float]
    public let framesPerSecond: Double

    public var frameCount: Int { keypoints.count / 63 }

    public init(keypoints: [Float], framesPerSecond: Double = 25) throws {
        guard !keypoints.isEmpty, keypoints.count % 63 == 0, keypoints.allSatisfy(\.isFinite) else {
            throw TalkingHeadError.invalidConfiguration("motion sequence 必须是 Nx21x3")
        }
        guard framesPerSecond > 0, framesPerSecond.isFinite else {
            throw TalkingHeadError.invalidConfiguration("motion FPS 必须为有限正数")
        }
        self.keypoints = keypoints
        self.framesPerSecond = framesPerSecond
    }

    public func keypoints(at frame: Int) throws -> [Float] {
        guard frame >= 0, frame < frameCount else {
            throw TalkingHeadError.invalidConfiguration("motion frame 越界：\(frame)")
        }
        return Array(keypoints[(frame * 63)..<((frame + 1) * 63)])
    }
}

/// Offline-first production pipeline. It accepts arbitrary normalized PCM and produces
/// all driving keypoints before playback, avoiding Core ML/renderer accelerator contention.
public actor TalkingHeadAudioToMotionPipeline {
    private let encoder: TalkingHeadAudioEncoder
    private let adapter: TalkingHeadAudioMotionAdapter
    private let sampler: TalkingHeadLMDMSampler
    private let stitch: TalkingHeadMotionStitch
    private let conditioning: TalkingHeadMotionConditioning
    private let clipPlanner: TalkingHeadClipPlanner

    public init(
        encoder: TalkingHeadAudioEncoder,
        adapter: TalkingHeadAudioMotionAdapter,
        sampler: TalkingHeadLMDMSampler,
        stitch: TalkingHeadMotionStitch,
        conditioning: TalkingHeadMotionConditioning,
        clipPlanner: TalkingHeadClipPlanner? = nil
    ) throws {
        self.encoder = encoder
        self.adapter = adapter
        self.sampler = sampler
        self.stitch = stitch
        self.conditioning = conditioning
        self.clipPlanner = try clipPlanner ?? TalkingHeadClipPlanner()
    }

    public func generate(
        pcm: TalkingHeadPCM,
        progress: (@Sendable (TalkingHeadProgress) -> Void)? = nil
    ) throws -> TalkingHeadMotionSequence {
        guard abs(pcm.sampleRate - TalkingHeadKitInfo.audioSampleRate) < 0.5 else {
            throw TalkingHeadError.invalidConfiguration("Audio-to-Motion 需要 16kHz PCM")
        }
        let plan = try clipPlanner.plan(duration: pcm.duration)
        progress?(TalkingHeadProgress(stage: .encodingAudio, completedUnits: 0, totalUnits: plan.totalFrames))
        let adapted = try encode(pcm: pcm, frameCount: plan.totalFrames, progress: progress)
        try Task.checkCancellation()
        progress?(TalkingHeadProgress(stage: .generatingMotion, completedUnits: 0, totalUnits: plan.clips.count))

        var keypointCondition = conditioning.initialKeypointCondition
        var rawMotion: [Float] = []
        for (clipIndex, clip) in plan.clips.enumerated() {
            try Task.checkCancellation()
            let condition = makeCondition(
                adapted: adapted, totalFrames: plan.totalFrames, clipStart: clip.startFrame
            )
            let predicted = try sampler.predict(
                conditionValues: condition, keypointCondition: keypointCondition
            )
            Self.fuse(predicted: predicted, into: &rawMotion, overlap: plan.overlapFrames)
            if clipIndex == 0 {
                Self.smooth(&rawMotion, frames: 0..<plan.clipFrames)
            } else {
                let fusedFrames = rawMotion.count / 265
                let stride = plan.clipFrames - plan.overlapFrames
                let start = fusedFrames - stride - plan.overlapFrames
                let end = fusedFrames - stride + 1
                Self.smooth(&rawMotion, frames: start..<end)
            }
            let rawFrames = rawMotion.count / 265
            let conditionFrame = max(0, rawFrames - plan.overlapFrames - 1)
            keypointCondition = conditioning.initialKeypointCondition
            for dimension in 0..<202 {
                keypointCondition[dimension] = rawMotion[conditionFrame * 265 + dimension]
            }
            progress?(TalkingHeadProgress(
                stage: .generatingMotion, completedUnits: clipIndex + 1, totalUnits: plan.clips.count
            ))
        }
        let required = plan.totalFrames * 265
        guard rawMotion.count >= required else {
            throw TalkingHeadError.inferenceFailed("连续动作少于目标帧数")
        }
        let keypoints = try stitch.processIncrementallySmoothed(
            rawMotion: Array(rawMotion.prefix(required))
        )
        return try TalkingHeadMotionSequence(keypoints: keypoints)
    }

    private func encode(
        pcm: TalkingHeadPCM,
        frameCount: Int,
        progress: (@Sendable (TalkingHeadProgress) -> Void)?
    ) throws -> [Float] {
        let prefixSamples = 2_000, windowSamples = 6_480, stepSamples = 3_200
        let windowCount = (frameCount + 4) / 5
        var padded = [Float](repeating: 0, count: prefixSamples + pcm.samples.count + windowSamples)
        padded.replaceSubrange(prefixSamples..<(prefixSamples + pcm.samples.count), with: pcm.samples)
        var adapted: [Float] = []
        adapted.reserveCapacity(frameCount * 1024)
        for windowIndex in 0..<windowCount {
            try Task.checkCancellation()
            let start = windowIndex * stepSamples
            let encoded = try encoder.encode(window: Array(padded[start..<(start + windowSamples)]))
            var pooled: [Float] = []
            pooled.reserveCapacity(5 * 1024)
            for pooledFrame in 0..<5 {
                let first = (6 + pooledFrame * 2) * 1024
                let second = first + 1024
                for dimension in 0..<1024 {
                    pooled.append((encoded[first + dimension] + encoded[second + dimension]) * 0.5)
                }
            }
            let corrected = try adapter.adapt(pooled)
            adapted.append(contentsOf: corrected.prefix(min(corrected.count, frameCount * 1024 - adapted.count)))
            progress?(TalkingHeadProgress(
                stage: .encodingAudio,
                completedUnits: min(frameCount, (windowIndex + 1) * 5),
                totalUnits: frameCount
            ))
        }
        return adapted
    }

    private func makeCondition(adapted: [Float], totalFrames: Int, clipStart: Int) -> [Float] {
        var condition: [Float] = []
        condition.reserveCapacity(80 * 1103)
        for localFrame in 0..<80 {
            let frame = min(clipStart + localFrame, totalFrames - 1)
            condition.append(contentsOf: adapted[(frame * 1024)..<((frame + 1) * 1024)])
            condition.append(contentsOf: conditioning.extraCondition)
        }
        return condition
    }

    static func fuse(predicted: [Float], into accumulated: inout [Float], overlap: Int) {
        guard !accumulated.isEmpty else { accumulated = predicted; return }
        let existingFrames = accumulated.count / 265
        for frame in 0..<overlap {
            let alpha = Float(frame) / Float(overlap)
            let existingOffset = (existingFrames - overlap + frame) * 265
            let predictedOffset = frame * 265
            for dimension in 0..<265 {
                accumulated[existingOffset + dimension] =
                    accumulated[existingOffset + dimension] * (1 - alpha)
                    + predicted[predictedOffset + dimension] * alpha
            }
        }
        accumulated.append(contentsOf: predicted[(overlap * 265)...])
    }

    static func smooth(_ motion: inout [Float], frames: Range<Int>) {
        let original = motion
        let frameCount = original.count / 265
        for frame in frames where frame >= 0 && frame < frameCount {
            let lower = max(0, frame - 1), upper = min(frameCount, frame + 2)
            for dimension in 0..<202 {
                var sum: Float = 0
                for sample in lower..<upper { sum += original[sample * 265 + dimension] }
                motion[frame * 265 + dimension] = sum / Float(upper - lower)
            }
        }
    }
}
