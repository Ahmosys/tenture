import Foundation

/// Everything that can go wrong, with the context needed to explain it.
package enum TentureError: Error, Equatable, LocalizedError {
    case usage
    case unreadable(path: String, reason: String)
    case cannotDecode(path: String)
    case invalidDuration(Double)
    case invalidInterval(Double)
    case noDifferentWallpaper
    case noEarlierWallpaper
    case noDisplay
    case noImages(directory: String)
    case invalidFrame(String)
    case frameTooLarge
    case residentUnavailable(code: Int32)
    case residentRejected(String)
    case residentDidNotStart
    case residentDidNotStop
    case nativeChangeFailed([String])
    case animationTimedOut

    /// Message shown to the user.
    package var errorDescription: String? {
        switch self {
        case .usage: Command.usage
        case .unreadable(let path, let reason): "Cannot read \(path): \(reason)"
        case .cannotDecode(let path): "Cannot decode \(path)"
        case .invalidDuration(let value): "Duration \(value) is outside 0.1...5 seconds"
        case .invalidInterval(let value): "Interval \(value) is outside 1...1440 minutes"
        case .noDifferentWallpaper: "No different wallpaper available in this collection"
        case .noEarlierWallpaper: "No earlier wallpaper available"
        case .noDisplay: "No desktop session available"
        case .noImages(let directory): "No images in \(directory)"
        case .invalidFrame(let reason): "Invalid frame: \(reason)"
        case .frameTooLarge: "Resident frame too large"
        case .residentUnavailable(let code): "Resident unavailable (\(code))"
        case .residentRejected(let reason): reason
        case .residentDidNotStart: "Cannot start resident"
        case .residentDidNotStop: "Resident did not stop"
        case .nativeChangeFailed(let failures): failures.joined(separator: "\n")
        case .animationTimedOut: "Animation timed out"
        }
    }
}
