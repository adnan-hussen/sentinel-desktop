import Foundation

public struct VideoFinding: Codable {
    public var forgeryProbability: Double
    public var suspiciousFrameFraction: Double
    public var analyzedFrames: Int
    public var clipDuration: Double
    public var lipSyncOffset: Double?
    public var lipSyncConfidence: Double?
    public var pulseSignalDetected: Bool?
    public var model: String
    public var shouldWarn: Bool {
        // Aggregate the trained forgery detector's output, never infer a fake from missing sound/pulse.
        forgeryProbability.isFinite && suspiciousFrameFraction.isFinite && clipDuration > 0 &&
        analyzedFrames >= 8 && forgeryProbability >= 0.95 && suspiciousFrameFraction >= 0.8
    }
}
