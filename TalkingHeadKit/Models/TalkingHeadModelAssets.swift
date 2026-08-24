import Foundation

public enum TalkingHeadModelAsset: String, Sendable, CaseIterable {
    case audioEncoder
    case audioMotionAdapter
    case motionGenerator
    case motionStitch
    case renderer
}

public protocol TalkingHeadModelAssetProviding: Sendable {
    func url(for asset: TalkingHeadModelAsset) async throws -> URL
}

public struct TalkingHeadModelSet: Sendable, Equatable {
    public let version: String
    public let assets: [TalkingHeadModelAsset: URL]

    public init(version: String, assets: [TalkingHeadModelAsset: URL]) throws {
        guard !version.isEmpty else {
            throw TalkingHeadError.invalidModelAsset("模型版本不能为空")
        }
        self.version = version
        self.assets = assets
    }
}

public struct DirectoryModelAssetProvider: TalkingHeadModelAssetProviding, Sendable {
    public let root: URL
    public let fileNames: [TalkingHeadModelAsset: String]

    public init(root: URL, fileNames: [TalkingHeadModelAsset: String]) {
        self.root = root
        self.fileNames = fileNames
    }

    public func url(for asset: TalkingHeadModelAsset) async throws -> URL {
        guard let fileName = fileNames[asset] else {
            throw TalkingHeadError.missingModel(asset.rawValue)
        }
        let normalizedRoot = root.standardizedFileURL
        let candidate = normalizedRoot.appendingPathComponent(fileName, isDirectory: true).standardizedFileURL
        let rootPrefix = normalizedRoot.path.hasSuffix("/") ? normalizedRoot.path : normalizedRoot.path + "/"
        guard candidate.path.hasPrefix(rootPrefix) else {
            throw TalkingHeadError.invalidModelAsset("模型路径不能离开配置目录：\(fileName)")
        }
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: candidate.path, isDirectory: &isDirectory) else {
            throw TalkingHeadError.missingModel(candidate.path)
        }
        guard isDirectory.boolValue || candidate.pathExtension == "mlmodel" else {
            throw TalkingHeadError.invalidModelAsset(candidate.path)
        }
        return candidate
    }
}

public final class BundleModelAssetProvider: TalkingHeadModelAssetProviding, @unchecked Sendable {
    private let bundle: Bundle
    private let names: [TalkingHeadModelAsset: String]
    private let subdirectory: String?

    public init(
        bundle: Bundle,
        names: [TalkingHeadModelAsset: String],
        subdirectory: String? = nil
    ) {
        self.bundle = bundle
        self.names = names
        self.subdirectory = subdirectory
    }

    public func url(for asset: TalkingHeadModelAsset) async throws -> URL {
        guard let name = names[asset] else { throw TalkingHeadError.missingModel(asset.rawValue) }
        let split = name.split(separator: ".", maxSplits: 1).map(String.init)
        let resource = split[0]
        let fileExtension = split.count == 2 ? split[1] : "mlmodelc"
        guard let url = bundle.url(
            forResource: resource,
            withExtension: fileExtension,
            subdirectory: subdirectory
        ) else {
            throw TalkingHeadError.missingModel(name)
        }
        return url
    }
}
