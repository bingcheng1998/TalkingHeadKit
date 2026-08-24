import Foundation
import XCTest
@testable import TalkingHeadKit

final class TalkingHeadAudioToMotionIntegrationTests: XCTestCase {
    func testFullLongAudioProducesExactly394Frames() async throws {
        guard let root = legacyRoot() else { throw XCTSkip("缺少 ditto-ios-test golden 资源") }
        let fixtures = root.appendingPathComponent("Audio2MotionFixtures", isDirectory: true)
        let rendererFixtures = root.appendingPathComponent("RendererFixtures", isDirectory: true)
        let models = root.appendingPathComponent("Models", isDirectory: true)
        let calibration = try TalkingHeadMotionStitchCalibration.load(from: fixtures)
        let pipeline = try TalkingHeadAudioToMotionPipeline(
            encoder: TalkingHeadAudioEncoder(
                modelURL: model(models, "DittoAudioStudentQualityV3"), computeUnits: .cpuOnly
            ),
            adapter: TalkingHeadAudioMotionAdapter(
                modelURL: model(models, "DittoAudioMotionAdapterV1"), computeUnits: .cpuOnly
            ),
            sampler: TalkingHeadLMDMSampler(
                modelURL: model(models, "DittoLMDMStep"), computeUnits: .cpuOnly
            ),
            stitch: TalkingHeadMotionStitch(
                modelURL: model(models, "DittoMotionStitch"),
                calibration: calibration,
                computeUnits: .cpuOnly
            ),
            conditioning: TalkingHeadMotionConditioning.load(from: fixtures)
        )
        let pcm = try TalkingHeadAudioNormalizer().normalize(
            fileAt: rendererFixtures.appendingPathComponent("ditto_long_audio.wav")
        )
        let sequence = try await pipeline.generate(pcm: pcm)
        XCTAssertEqual(sequence.frameCount, 394)
        XCTAssertEqual(sequence.keypoints.count, 394 * 63)
        XCTAssertTrue(sequence.keypoints.allSatisfy(\.isFinite))
    }

    func testQualityV3AdapterAndLMDMGolden() throws {
        guard let root = legacyRoot() else { throw XCTSkip("缺少 ditto-ios-test golden 资源") }
        let fixtures = root.appendingPathComponent("Audio2MotionFixtures", isDirectory: true)
        let models = root.appendingPathComponent("Models", isDirectory: true)
        let encoder = try TalkingHeadAudioEncoder(
            modelURL: model(models, "DittoAudioStudentQualityV3"), computeUnits: .cpuOnly
        )
        let adapter = try TalkingHeadAudioMotionAdapter(
            modelURL: model(models, "DittoAudioMotionAdapterV1"), computeUnits: .cpuOnly
        )
        let lmdm = try TalkingHeadLMDMSampler(
            modelURL: model(models, "DittoLMDMStep"), computeUnits: .cpuOnly
        )
        let windows = try floats(fixtures, "audio_windows_16_f32", count: 16 * 6480)
        let expectedStudent = try floats(fixtures, "student_features_80_f32", count: 80 * 1024)
        let expectedAdapted = try floats(fixtures, "adapted_features_scale040_80_f32", count: 80 * 1024)
        let extra = try floats(fixtures, "extra_condition_80x79_f32", count: 80 * 79)
        let keypointCondition = try floats(fixtures, "kp_condition_265_f32", count: 265)

        var student: [Float] = []
        student.reserveCapacity(80 * 1024)
        for windowIndex in 0..<16 {
            let start = windowIndex * 6480
            let encoded = try encoder.encode(window: Array(windows[start..<(start + 6480)]))
            for pooledFrame in 0..<5 {
                let first = (6 + pooledFrame * 2) * 1024
                let second = first + 1024
                for dimension in 0..<1024 {
                    student.append((encoded[first + dimension] + encoded[second + dimension]) * 0.5)
                }
            }
        }
        let studentMetrics = metrics(student, expectedStudent)
        XCTAssertGreaterThan(studentMetrics.cosine, 0.999)
        XCTAssertLessThan(studentMetrics.rmse, 0.01)

        var adapted: [Float] = []
        for group in 0..<16 {
            let start = group * 5 * 1024
            adapted.append(contentsOf: try adapter.adapt(Array(student[start..<(start + 5 * 1024)])))
        }
        let adaptedMetrics = metrics(adapted, expectedAdapted)
        XCTAssertGreaterThan(adaptedMetrics.cosine, 0.999)
        XCTAssertLessThan(adaptedMetrics.rmse, 0.01)

        var condition: [Float] = []
        condition.reserveCapacity(80 * 1103)
        for frame in 0..<80 {
            condition.append(contentsOf: adapted[(frame * 1024)..<((frame + 1) * 1024)])
            condition.append(contentsOf: extra[(frame * 79)..<((frame + 1) * 79)])
        }
        let trace = try lmdm.predictTrace(
            conditionValues: condition,
            keypointCondition: keypointCondition,
            initialX: floats(fixtures, "lmdm_initial_x_f32", count: 80 * 265),
            stepNoise: floats(fixtures, "lmdm_noise_49x80x265_f32", count: 49 * 80 * 265),
            schedule: floats(fixtures, "lmdm_schedule_49x3_f32", count: 49 * 3)
        )
        let actual = Array(trace.suffix(80 * 265))
        let expected = try floats(fixtures, "lmdm_output_80x265_f32", count: 80 * 265)
        let lmdmMetrics = metrics(actual, expected)
        XCTAssertGreaterThan(lmdmMetrics.cosine, 0.999)
        XCTAssertLessThan(lmdmMetrics.rmse, 0.01)
    }

    private func legacyRoot() -> URL? {
        let repositoryRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let sibling = repositoryRoot.appendingPathComponent("ditto-ios-test/ditto-ios-test", isDirectory: true)
        return FileManager.default.fileExists(atPath: sibling.path) ? sibling : nil
    }

    private func model(_ root: URL, _ name: String) -> URL {
        root.appendingPathComponent("\(name).bundle/\(name).mlmodelc", isDirectory: true)
    }

    private func floats(_ root: URL, _ name: String, count: Int) throws -> [Float] {
        let data = try Data(contentsOf: root.appendingPathComponent("\(name).bin"))
        guard data.count == count * MemoryLayout<Float>.size else {
            throw TalkingHeadError.invalidModelAsset(name)
        }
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
