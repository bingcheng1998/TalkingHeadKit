import XCTest
@testable import TalkingHeadKit

final class TalkingHeadRendererMathTests: XCTestCase {
    func testSourceEqualsDrivingProducesZeroMotion() throws {
        let keypoints = [Float](repeating: 0, count: 63)
        let heatmap = try TalkingHeadRendererMath.motionHeatmap(source: keypoints, driving: keypoints)
        let raw = try TalkingHeadRendererMath.rawMotion(source: keypoints, driving: keypoints)
        XCTAssertEqual(heatmap.count, 21 * 64 * 64)
        XCTAssertTrue(heatmap.allSatisfy { $0 == 0 })
        XCTAssertTrue(raw.allSatisfy { $0 == 0 })
    }

    func testGaussianPeakIsAtCenteredGridNeighborhood() throws {
        let keypoints = [Float](repeating: 0, count: 63)
        let heatmap = try TalkingHeadRendererMath.gaussianHeatmap(keypoints: keypoints)
        let centerA = heatmap[31 * 64 + 31]
        let centerB = heatmap[32 * 64 + 32]
        XCTAssertEqual(centerA, centerB, accuracy: 0.000001)
        XCTAssertGreaterThan(centerA, heatmap[0])
    }

    func testInvalidKeypointShapeIsRejected() {
        XCTAssertThrowsError(try TalkingHeadRendererMath.gaussianHeatmap(keypoints: [0]))
    }
}
