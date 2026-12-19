import CoreML
import Foundation

/// Which hardware Core ML runs the stem model on (Settings › General).
enum StemComputeChoice: String, CaseIterable, Codable, Identifiable, Sendable {
    case gpu = "GPU (recommended)"
    case neuralEngine = "Neural Engine (experimental, poor quality)"
    case cpu = "CPU (slow)"
    var id: String { rawValue }

    var computeUnits: MLComputeUnits {
        switch self {
        case .gpu: return .cpuAndGPU
        case .neuralEngine: return .cpuAndNeuralEngine
        case .cpu: return .cpuOnly
        }
    }
}
