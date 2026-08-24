import Foundation
import XCTest
@testable import TalkingHeadKit

final class TalkingHeadModelAssetProviderTests: XCTestCase {
    func testDirectoryProviderResolvesCompiledModelDirectory() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let model = root.appendingPathComponent("Renderer.mlmodelc", isDirectory: true)
        try FileManager.default.createDirectory(at: model, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let provider = DirectoryModelAssetProvider(
            root: root,
            fileNames: [.renderer: "Renderer.mlmodelc"]
        )
        let resolved = try await provider.url(for: .renderer)
        XCTAssertEqual(resolved.standardizedFileURL, model.standardizedFileURL)
    }

    func testDirectoryProviderReportsMissingAsset() async {
        let provider = DirectoryModelAssetProvider(root: FileManager.default.temporaryDirectory, fileNames: [:])
        do {
            _ = try await provider.url(for: .renderer)
            XCTFail("expected missing model")
        } catch {
            XCTAssertEqual(error as? TalkingHeadError, .missingModel("renderer"))
        }
    }

    func testDirectoryProviderRejectsPathTraversal() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let provider = DirectoryModelAssetProvider(root: root, fileNames: [.renderer: "../Other.mlmodelc"])
        do {
            _ = try await provider.url(for: .renderer)
            XCTFail("expected invalid model path")
        } catch {
            guard case TalkingHeadError.invalidModelAsset = error else {
                XCTFail("unexpected error: \(error)")
                return
            }
        }
    }
}
