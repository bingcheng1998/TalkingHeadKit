import Foundation

/// Static tensors for one renderer identity. V2.8 currently supports only identities
/// registered offline; constructing this type does not make arbitrary photos compatible.
public struct TalkingHeadIdentityPackage: Sendable {
    public static let imageSize = 512
    public static let identityFeatureCount = 64 * 64 * 64
    public static let baseImageCount = 3 * imageSize * imageSize

    public let identityFeature: [Float]
    public let baseImage: [Float]
    public let sourceKeypoints: [Float]

    public init(identityFeature: [Float], baseImage: [Float], sourceKeypoints: [Float]) throws {
        let fields: [(String, [Float], Int)] = [
            ("identityFeature", identityFeature, Self.identityFeatureCount),
            ("baseImage", baseImage, Self.baseImageCount),
            ("sourceKeypoints", sourceKeypoints, 63),
        ]
        for (name, values, count) in fields {
            guard values.count == count else {
                throw TalkingHeadError.invalidConfiguration("\(name) 应为 \(count) 个 Float")
            }
            guard values.allSatisfy(\.isFinite) else {
                throw TalkingHeadError.invalidConfiguration("\(name) 包含非有限数值")
            }
        }
        self.identityFeature = identityFeature
        self.baseImage = baseImage
        self.sourceKeypoints = sourceKeypoints
    }

    public static func load(from directory: URL) throws -> Self {
        try Self(
            identityFeature: loadFloats(
                directory.appendingPathComponent("student_identity_2d.bin"),
                count: identityFeatureCount
            ),
            baseImage: loadFloats(
                directory.appendingPathComponent("student_base_image_512.bin"),
                count: baseImageCount
            ),
            sourceKeypoints: loadFloats(
                directory.appendingPathComponent("kp_source.bin"), count: 63
            )
        )
    }

    private static func loadFloats(_ url: URL, count: Int) throws -> [Float] {
        let data: Data
        do { data = try Data(contentsOf: url) }
        catch { throw TalkingHeadError.invalidModelAsset("无法读取 \(url.path)：\(error.localizedDescription)") }
        guard data.count == count * MemoryLayout<Float>.size else {
            throw TalkingHeadError.invalidModelAsset("\(url.lastPathComponent) 大小不正确")
        }
        return data.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
    }
}
