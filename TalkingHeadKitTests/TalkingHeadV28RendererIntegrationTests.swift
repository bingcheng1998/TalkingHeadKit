import CoreGraphics
import Foundation
import XCTest
@testable import TalkingHeadKit

final class TalkingHeadV28RendererIntegrationTests: XCTestCase {
    func testSelectedLegacyFrames() throws {
        guard let root = legacyRoot() else { throw XCTSkip("缺少 ditto-ios-test golden 资源") }
        let fixtures = root.appendingPathComponent("RendererFixtures", isDirectory: true)
        let model = root.appendingPathComponent(
            "Models/DittoRendererStudentV28.bundle/DittoRendererStudentV28.mlmodelc",
            isDirectory: true
        )
        let identity = try TalkingHeadIdentityPackage.load(from: fixtures)
        let driving = try floats(
            fixtures.appendingPathComponent("kp_driving_full.bin"), count: 394 * 63
        )
        let renderer = try TalkingHeadV28Renderer(
            modelURL: model, identity: identity, computeUnits: .cpuOnly
        )
        let expectedHashes: [Int: UInt64] = [
            0: 13_188_274_245_060_512_784,
            102: 523_643_703_178_545_159,
            150: 14_125_327_013_869_318_561,
            300: 12_729_080_526_227_680_066,
        ]
        for frameIndex in [0, 102, 150, 300] {
            let offset = frameIndex * 63
            let frame = try renderer.render(keypoints: Array(driving[offset..<(offset + 63)]))
            XCTAssertEqual(frame.image.width, 512)
            XCTAssertEqual(frame.image.height, 512)
            XCTAssertEqual(fnv1a(frame.image), expectedHashes[frameIndex], "frame \(frameIndex)")
        }
    }

    private func legacyRoot() -> URL? {
        let repositoryRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let sibling = repositoryRoot.appendingPathComponent("ditto-ios-test/ditto-ios-test", isDirectory: true)
        return FileManager.default.fileExists(atPath: sibling.path) ? sibling : nil
    }

    private func floats(_ url: URL, count: Int) throws -> [Float] {
        let data = try Data(contentsOf: url)
        guard data.count == count * MemoryLayout<Float>.size else {
            throw TalkingHeadError.invalidModelAsset(url.lastPathComponent)
        }
        return data.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
    }

    private func fnv1a(_ image: CGImage) -> UInt64 {
        guard let data = image.dataProvider?.data else { return 0 }
        var hash: UInt64 = 14_695_981_039_346_656_037
        for byte in Data(referencing: data) {
            hash ^= UInt64(byte)
            hash &*= 1_099_511_628_211
        }
        return hash
    }
}
