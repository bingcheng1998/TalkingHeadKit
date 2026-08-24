import Foundation

public struct TalkingHeadClipPlan: Sendable, Equatable {
    public struct Clip: Sendable, Equatable {
        public let index: Int
        public let startFrame: Int
        public let modelFrameCount: Int
        public let committedFrameCount: Int
        public let overlapWithPrevious: Int
        public let isFinal: Bool

        public var committedRange: Range<Int> {
            startFrame..<(startFrame + committedFrameCount)
        }
    }

    public let totalFrames: Int
    public let framesPerSecond: Double
    public let clipFrames: Int
    public let overlapFrames: Int
    public let clips: [Clip]

    public var duration: TimeInterval {
        Double(totalFrames) / framesPerSecond
    }
}

public struct TalkingHeadClipPlanner: Sendable {
    public let framesPerSecond: Double
    public let clipFrames: Int
    public let overlapFrames: Int

    public init(
        framesPerSecond: Double = TalkingHeadKitInfo.motionFramesPerSecond,
        clipFrames: Int = 80,
        overlapFrames: Int = 10
    ) throws {
        guard framesPerSecond > 0, framesPerSecond.isFinite else {
            throw TalkingHeadError.invalidConfiguration("FPS 必须为有限正数")
        }
        guard clipFrames > 0 else {
            throw TalkingHeadError.invalidConfiguration("clipFrames 必须大于零")
        }
        guard overlapFrames >= 0, overlapFrames < clipFrames else {
            throw TalkingHeadError.invalidConfiguration("overlapFrames 必须位于 0..<clipFrames")
        }
        self.framesPerSecond = framesPerSecond
        self.clipFrames = clipFrames
        self.overlapFrames = overlapFrames
    }

    public func plan(duration: TimeInterval) throws -> TalkingHeadClipPlan {
        guard duration > 0, duration.isFinite else { throw TalkingHeadError.emptyAudio }
        return plan(frameCount: Int(ceil(duration * framesPerSecond)))
    }

    public func plan(frameCount: Int) -> TalkingHeadClipPlan {
        guard frameCount > 0 else {
            return TalkingHeadClipPlan(
                totalFrames: 0,
                framesPerSecond: framesPerSecond,
                clipFrames: clipFrames,
                overlapFrames: overlapFrames,
                clips: []
            )
        }
        let stride = clipFrames - overlapFrames
        var clips: [TalkingHeadClipPlan.Clip] = []
        var start = 0
        while start < frameCount {
            let remaining = frameCount - start
            let isFinal = remaining <= clipFrames
            let committed = isFinal ? remaining : stride
            clips.append(
                .init(
                    index: clips.count,
                    startFrame: start,
                    modelFrameCount: min(clipFrames, remaining),
                    committedFrameCount: committed,
                    overlapWithPrevious: clips.isEmpty ? 0 : min(overlapFrames, remaining),
                    isFinal: isFinal
                )
            )
            if isFinal { break }
            start += stride
        }
        return TalkingHeadClipPlan(
            totalFrames: frameCount,
            framesPerSecond: framesPerSecond,
            clipFrames: clipFrames,
            overlapFrames: overlapFrames,
            clips: clips
        )
    }
}
