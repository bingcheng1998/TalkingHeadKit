import Foundation

public enum TalkingHeadError: Error, Sendable, Equatable {
    case emptyAudio
    case unsupportedAudio(String)
    case audioConversionFailed(String)
    case invalidConfiguration(String)
    case missingModel(String)
    case invalidModelAsset(String)
    case inferenceFailed(String)
    case missingModelOutput(String)
    case cancelled
}

extension TalkingHeadError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .emptyAudio:
            return "音频为空。"
        case .unsupportedAudio(let reason):
            return "不支持的音频：\(reason)"
        case .audioConversionFailed(let reason):
            return "音频转换失败：\(reason)"
        case .invalidConfiguration(let reason):
            return "TalkingHead 配置无效：\(reason)"
        case .missingModel(let name):
            return "缺少模型资源：\(name)"
        case .invalidModelAsset(let reason):
            return "模型资源无效：\(reason)"
        case .inferenceFailed(let reason):
            return "模型推理失败：\(reason)"
        case .missingModelOutput(let name):
            return "模型缺少输出：\(name)"
        case .cancelled:
            return "生成已取消。"
        }
    }
}
