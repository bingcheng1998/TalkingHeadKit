import CoreML
import Foundation

public enum TalkingHeadComputeUnits: String, Sendable, CaseIterable {
    case cpuOnly
    case all
    case cpuAndGPU
    case cpuAndNeuralEngine

    var coreMLValue: MLComputeUnits {
        switch self {
        case .cpuOnly: .cpuOnly
        case .all: .all
        case .cpuAndGPU: .cpuAndGPU
        case .cpuAndNeuralEngine: .cpuAndNeuralEngine
        }
    }
}
