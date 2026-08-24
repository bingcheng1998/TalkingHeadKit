import XCTest
@testable import TalkingHeadKit

final class TalkingHeadAudioToMotionPipelineTests: XCTestCase {
    func testFuseAddsSeventyFramesAndCrossfadesTen() {
        var accumulated = [Float](repeating: 0, count: 80 * 265)
        let predicted = [Float](repeating: 10, count: 80 * 265)
        TalkingHeadAudioToMotionPipeline.fuse(predicted: predicted, into: &accumulated, overlap: 10)
        XCTAssertEqual(accumulated.count, 150 * 265)
        XCTAssertEqual(accumulated[70 * 265], 0, accuracy: 0.0001)
        XCTAssertEqual(accumulated[75 * 265], 5, accuracy: 0.0001)
        XCTAssertEqual(accumulated[79 * 265], 9, accuracy: 0.0001)
        XCTAssertEqual(accumulated[80 * 265], 10, accuracy: 0.0001)
    }

    func testSmoothingOnlyTouchesFirst202Dimensions() {
        var motion = [Float](repeating: 0, count: 3 * 265)
        motion[265 + 10] = 9
        motion[265 + 220] = 9
        TalkingHeadAudioToMotionPipeline.smooth(&motion, frames: 0..<3)
        XCTAssertEqual(motion[10], 4.5, accuracy: 0.0001)
        XCTAssertEqual(motion[265 + 10], 3, accuracy: 0.0001)
        XCTAssertEqual(motion[2 * 265 + 10], 4.5, accuracy: 0.0001)
        XCTAssertEqual(motion[265 + 220], 9, accuracy: 0.0001)
    }

    func testMotionSequenceFrameAccess() throws {
        let sequence = try TalkingHeadMotionSequence(
            keypoints: (0..<(3 * 63)).map(Float.init)
        )
        XCTAssertEqual(sequence.frameCount, 3)
        XCTAssertEqual(try sequence.keypoints(at: 2).first, 126)
        XCTAssertThrowsError(try sequence.keypoints(at: 3))
    }
}
