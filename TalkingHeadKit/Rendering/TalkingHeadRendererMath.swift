import Darwin
import Foundation

enum TalkingHeadRendererMath {
    static let heatmapSide = 64
    static let keypointCount = 21

    static func gaussianHeatmap(keypoints: [Float]) throws -> [Float] {
        guard keypoints.count == keypointCount * 3, keypoints.allSatisfy(\.isFinite) else {
            throw TalkingHeadError.invalidConfiguration("renderer keypoints 必须是 21x3 有限数值")
        }
        let plane = heatmapSide * heatmapSide
        var result = [Float](repeating: 0, count: keypointCount * plane)
        let denominator = Float(heatmapSide - 1)
        for keypoint in 0..<keypointCount {
            let base = keypoint * 3
            let keypointX = keypoints[base]
            let keypointY = keypoints[base + 1]
            let keypointZ = keypoints[base + 2]
            let channelStart = keypoint * plane
            for y in 0..<heatmapSide {
                let dy = (-1 + 2 * Float(y) / denominator) - keypointY
                for x in 0..<heatmapSide {
                    let dx = (-1 + 2 * Float(x) / denominator) - keypointX
                    result[channelStart + y * heatmapSide + x] = expf(
                        -0.5 * (dx * dx + dy * dy + keypointZ * keypointZ) / 0.01
                    )
                }
            }
        }
        return result
    }

    static func motionHeatmap(source: [Float], driving: [Float]) throws -> [Float] {
        let sourceHeatmap = try gaussianHeatmap(keypoints: source)
        let drivingHeatmap = try gaussianHeatmap(keypoints: driving)
        return zip(drivingHeatmap, sourceHeatmap).map(-)
    }

    static func rawMotion(source: [Float], driving: [Float]) throws -> [Float] {
        guard source.count == 63, driving.count == 63,
              source.allSatisfy(\.isFinite), driving.allSatisfy(\.isFinite)
        else { throw TalkingHeadError.invalidConfiguration("renderer keypoints 必须是 21x3 有限数值") }
        return zip(driving, source).map(-)
    }
}
