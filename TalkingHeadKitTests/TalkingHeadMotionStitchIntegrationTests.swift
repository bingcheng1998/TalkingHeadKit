import Foundation
import XCTest
@testable import TalkingHeadKit

final class TalkingHeadMotionStitchIntegrationTests: XCTestCase {
    func testLegacyGoldenFixture() throws {
        guard let root = legacyRoot() else {
            throw XCTSkip("设置 DITTO_LEGACY_APP_ROOT 后运行真实 MotionStitch 数值回归")
        }
        let fixtures = root.appendingPathComponent("Audio2MotionFixtures", isDirectory: true)
        let model = root.appendingPathComponent(
            "Models/DittoMotionStitch.bundle/DittoMotionStitch.mlmodelc", isDirectory: true
        )
        let calibration = try TalkingHeadMotionStitchCalibration.load(from: fixtures)
        let raw = try floats(fixtures.appendingPathComponent("lmdm_output_80x265_f32.bin"), count: 80 * 265)
        let expectedTransform = try floats(
            fixtures.appendingPathComponent("motion_transformed_80x21x3_f32.bin"), count: 80 * 63
        )
        let expectedStitched = try floats(
            fixtures.appendingPathComponent("motion_stitched_80x21x3_f32.bin"), count: 80 * 63
        )

        let postprocessed = try TalkingHeadMotionMath.postprocess(raw, calibration: calibration)
        let transformed = try TalkingHeadMotionMath.transformFrames(postprocessed, calibration: calibration)
        let transformMetrics = metrics(transformed, expectedTransform)
        XCTAssertGreaterThan(transformMetrics.cosine, 0.99999)
        XCTAssertLessThan(transformMetrics.rmse, 0.001)

        let stitch = try TalkingHeadMotionStitch(
            modelURL: model, calibration: calibration, computeUnits: .cpuOnly
        )
        let actual = try stitch.process(rawMotion: raw)
        let stitchMetrics = metrics(actual, expectedStitched)
        XCTAssertGreaterThan(stitchMetrics.cosine, 0.9999)
        XCTAssertLessThan(stitchMetrics.rmse, 0.002)
    }

    private func legacyRoot() -> URL? {
        if let path = ProcessInfo.processInfo.environment["DITTO_LEGACY_APP_ROOT"] {
            return URL(fileURLWithPath: path, isDirectory: true)
        }
        let repositoryRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let sibling = repositoryRoot.appendingPathComponent("ditto-ios-test/ditto-ios-test", isDirectory: true)
        return FileManager.default.fileExists(atPath: sibling.path) ? sibling : nil
    }

    private func floats(_ url: URL, count: Int) throws -> [Float] {
        let data = try Data(contentsOf: url)
        XCTAssertEqual(data.count, count * MemoryLayout<Float>.size)
        return data.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
    }

    private func metrics(_ actual: [Float], _ expected: [Float]) -> (cosine: Double, rmse: Double) {
        XCTAssertEqual(actual.count, expected.count)
        var dot = 0.0, normA = 0.0, normB = 0.0, squared = 0.0
        for index in actual.indices {
            let a = Double(actual[index]), b = Double(expected[index]), delta = a - b
            dot += a * b; normA += a * a; normB += b * b; squared += delta * delta
        }
        return (dot / (sqrt(normA) * sqrt(normB) + 1e-12), sqrt(squared / Double(actual.count)))
    }
}
