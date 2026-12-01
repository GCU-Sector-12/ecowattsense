import Foundation

public enum PowerMetricsError: Error, Equatable, LocalizedError {
    case noSamples
    case invalidSample(index: Int)
    case invalidElapsedTime(index: Int)
    case needsRoot
    case adminCancelled
    case streamEnded
    case passwordlessNotSet
    case powermetricsFailed(status: Int32, message: String)

    public var errorDescription: String? {
        switch self {
        case .noSamples:
            return "powermetrics output has no samples"
        case .invalidSample(let index):
            return "sample \(index) is not a valid powermetrics plist (Apple Silicon only)"
        case .invalidElapsedTime(let index):
            return "sample \(index) has no elapsed time"
        case .needsRoot:
            return "powermetrics needs root. Run with sudo."
        case .adminCancelled:
            return "The administrator password was not entered."
        case .streamEnded:
            return "powermetrics stopped sending data."
        case .passwordlessNotSet:
            return "Reading without a password is not set up. Run Scripts/install-passwordless-powermetrics.sh once."
        case .powermetricsFailed(let status, let message):
            return "powermetrics exited with status \(status): \(message)"
        }
    }
}
