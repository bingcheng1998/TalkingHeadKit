import XCTest
@testable import TalkingHeadKit

final class TalkingHeadClipPlannerTests: XCTestCase {
    func testKnown394FramePlanMatchesDittoContinuousPipeline() throws {
        let planner = try TalkingHeadClipPlanner()
        let plan = planner.plan(frameCount: 394)

        XCTAssertEqual(plan.clips.map(\.startFrame), [0, 70, 140, 210, 280, 350])
        XCTAssertEqual(plan.clips.map(\.committedFrameCount), [70, 70, 70, 70, 70, 44])
        XCTAssertEqual(plan.clips.reduce(0) { $0 + $1.committedFrameCount }, 394)
        XCTAssertEqual(plan.clips.last?.modelFrameCount, 44)
        XCTAssertEqual(plan.clips.last?.isFinal, true)
    }

    func testShortAudioUsesOneFinalClip() throws {
        let plan = try TalkingHeadClipPlanner().plan(frameCount: 25)
        XCTAssertEqual(plan.clips.count, 1)
        XCTAssertEqual(plan.clips[0].committedRange, 0..<25)
        XCTAssertEqual(plan.clips[0].overlapWithPrevious, 0)
    }

    func testDurationRoundsUpToAvoidDroppingTailAudio() throws {
        let plan = try TalkingHeadClipPlanner().plan(duration: 1.001)
        XCTAssertEqual(plan.totalFrames, 26)
    }

    func testInvalidOverlapIsRejected() {
        XCTAssertThrowsError(try TalkingHeadClipPlanner(clipFrames: 80, overlapFrames: 80))
    }
}
