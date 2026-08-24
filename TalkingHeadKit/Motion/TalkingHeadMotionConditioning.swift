import Foundation

/// Identity-level conditioning required by LMDM. For a still-image identity the
/// 79-D condition is constant: emotion(8), eye-open(2), gaze(6), source condition(63).
public struct TalkingHeadMotionConditioning: Sendable {
    public let extraCondition: [Float]
    public let initialKeypointCondition: [Float]

    public init(extraCondition: [Float], initialKeypointCondition: [Float]) throws {
        guard extraCondition.count == 79, extraCondition.allSatisfy(\.isFinite) else {
            throw TalkingHeadError.invalidConfiguration("extraCondition 必须是 79 个有限 Float")
        }
        guard initialKeypointCondition.count == 265,
              initialKeypointCondition.allSatisfy(\.isFinite)
        else { throw TalkingHeadError.invalidConfiguration("keypointCondition 必须是 265 个有限 Float") }
        self.extraCondition = extraCondition
        self.initialKeypointCondition = initialKeypointCondition
    }

    /// Loads the legacy capture format. Only the first 79-D row is needed for a still identity.
    public static func load(from directory: URL) throws -> Self {
        let extraURL = directory.appendingPathComponent("extra_condition_80x79_f32.bin")
        let extraData = try Data(contentsOf: extraURL)
        guard extraData.count >= 79 * MemoryLayout<Float>.size else {
            throw TalkingHeadError.invalidModelAsset(extraURL.lastPathComponent)
        }
        let extra = extraData.withUnsafeBytes { raw in
            Array(raw.bindMemory(to: Float.self).prefix(79))
        }
        let kpURL = directory.appendingPathComponent("kp_condition_265_f32.bin")
        let kpData = try Data(contentsOf: kpURL)
        guard kpData.count == 265 * MemoryLayout<Float>.size else {
            throw TalkingHeadError.invalidModelAsset(kpURL.lastPathComponent)
        }
        let kp = kpData.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
        return try Self(extraCondition: extra, initialKeypointCondition: kp)
    }
}
