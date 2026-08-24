import XCTest
@testable import TalkingHeadKit

final class TalkingHeadEngineIntegrationTests: XCTestCase {
    func testPublicEnginePreparesAndRendersFixture() async throws {
        guard let root = legacyRoot() else { throw XCTSkip("缺少 ditto-ios-test golden 资源") }
        let models = root.appendingPathComponent("Models", isDirectory: true)
        let audioFixtures = root.appendingPathComponent("Audio2MotionFixtures", isDirectory: true)
        let rendererFixtures = root.appendingPathComponent("RendererFixtures", isDirectory: true)
        let provider = DirectoryModelAssetProvider(root: models, fileNames: [
            .audioEncoder: "DittoAudioStudentQualityV3.bundle/DittoAudioStudentQualityV3.mlmodelc",
            .audioMotionAdapter: "DittoAudioMotionAdapterV1.bundle/DittoAudioMotionAdapterV1.mlmodelc",
            .motionGenerator: "DittoLMDMStep.bundle/DittoLMDMStep.mlmodelc",
            .motionStitch: "DittoMotionStitch.bundle/DittoMotionStitch.mlmodelc",
            .renderer: "DittoRendererStudentV28.bundle/DittoRendererStudentV28.mlmodelc",
        ])
        let engine = try await TalkingHeadEngine(configuration: .init(
            modelProvider: provider,
            rendererIdentityDirectory: rendererFixtures,
            motionCalibrationDirectory: audioFixtures,
            motionConditioningDirectory: audioFixtures,
            audioComputeUnits: .cpuOnly,
            lmdmComputeUnits: .cpuOnly,
            rendererComputeUnits: .cpuOnly
        ))
        let sequence = try await engine.prepare(
            audio: .file(rendererFixtures.appendingPathComponent("ditto_long_audio.wav")),
            options: .init(maximumDuration: 3.2)
        )
        XCTAssertEqual(sequence.frameCount, 80)
        XCTAssertEqual(sequence.audio.sampleRate, 16_000)
        let frame = try await engine.render(sequence: sequence, frame: 0)
        XCTAssertEqual(frame.image.width, 512)
        XCTAssertEqual(frame.image.height, 512)
    }

    private func legacyRoot() -> URL? {
        let repositoryRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let sibling = repositoryRoot.appendingPathComponent("ditto-ios-test/ditto-ios-test", isDirectory: true)
        return FileManager.default.fileExists(atPath: sibling.path) ? sibling : nil
    }
}
