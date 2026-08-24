import XCTest
@testable import TalkingHeadKit

final class TalkingHeadMotionMathTests: XCTestCase {
    func testCalibrationRejectsWrongShape() {
        XCTAssertThrowsError(try makeCalibration(sourceKeypoints: [0]))
    }

    func testCalibrationRejectsInvertedClipRange() {
        var minimum = [Float](repeating: -10, count: 265)
        let maximum = [Float](repeating: 10, count: 265)
        minimum[7] = 11
        XCTAssertThrowsError(try makeCalibration(minimum: minimum, maximum: maximum))
    }

    func testPostprocessSmoothsFirst202DimensionsAndClipsAllDimensions() throws {
        let calibration = try makeCalibration(
            minimum: [Float](repeating: -5, count: 265),
            maximum: [Float](repeating: 5, count: 265)
        )
        var raw = [Float](repeating: 0, count: 3 * 265)
        raw[265 + 10] = 30
        raw[265 + 220] = 30

        let result = try TalkingHeadMotionMath.postprocess(raw, calibration: calibration)

        XCTAssertEqual(result[10], 5, accuracy: 0.0001)
        XCTAssertEqual(result[265 + 10], 5, accuracy: 0.0001)
        XCTAssertEqual(result[2 * 265 + 10], 5, accuracy: 0.0001)
        XCTAssertEqual(result[265 + 220], 5, accuracy: 0.0001)
        XCTAssertEqual(result[220], 0, accuracy: 0.0001)
    }

    func testTransformProducesOneKeypointSetPerFrame() throws {
        let calibration = try makeCalibration()
        let raw = [Float](repeating: 0, count: 4 * 265)
        let result = try TalkingHeadMotionMath.transformFrames(raw, calibration: calibration)
        XCTAssertEqual(result.count, 4 * 63)
        XCTAssertTrue(result.allSatisfy(\.isFinite))
    }

    func testMotionRejectsNaN() throws {
        let calibration = try makeCalibration()
        var raw = [Float](repeating: 0, count: 265)
        raw[0] = .nan
        XCTAssertThrowsError(try TalkingHeadMotionMath.postprocess(raw, calibration: calibration))
    }

    private func makeCalibration(
        sourceKeypoints: [Float] = [Float](repeating: 0, count: 63),
        minimum: [Float] = [Float](repeating: -10, count: 265),
        maximum: [Float] = [Float](repeating: 10, count: 265)
    ) throws -> TalkingHeadMotionStitchCalibration {
        try TalkingHeadMotionStitchCalibration(
            sourceKeypoints: sourceKeypoints,
            sourceScale: 1,
            sourcePitch: [Float](repeating: 0, count: 66),
            sourceYaw: [Float](repeating: 0, count: 66),
            sourceRoll: [Float](repeating: 0, count: 66),
            sourceTranslation: [Float](repeating: 0, count: 3),
            sourceExpression: [Float](repeating: 0, count: 63),
            transformedSource: [Float](repeating: 0, count: 63),
            factors: [Float](repeating: 1, count: 5),
            minimum: minimum,
            maximum: maximum
        )
    }
}
