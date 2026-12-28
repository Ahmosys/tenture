import Foundation

/// Everything that can go wrong, with the context needed to explain it.
package enum TentureError: Error, Equatable, LocalizedError {
    case usage
    case unreadable(path: String, reason: String)
    case cannotDecode(path: String)
    case invalidDuration(Double)
    case invalidAngle(Double)
    case invalidInterval(String)
    case noDifferentWallpaper
    case noEarlierWallpaper
    case noDisplay
    case unknownDisplay(String, connected: [String])
    case noImages(directory: String)
    case invalidFrame(String)
    case frameTooLarge
    case residentUnavailable(code: Int32)
    case residentRejected(String)
    case residentDidNotStart
    case residentNeeded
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
        case .invalidAngle(let value): "Angle \(value) is outside 0...360 degrees"
        case .invalidInterval(let value): "\"\(value)\" is not an interval from 10s to 7d, such as 30s, 10m or 1h30m"
        case .noDifferentWallpaper: "No different wallpaper available"
        case .noEarlierWallpaper: "No earlier wallpaper available"
        case .noDisplay: "No desktop session available"
        case .unknownDisplay(let name, let connected):
            "\"\(name)\" does not match a single display. Connected: \(connected.joined(separator: ", "))"
        case .noImages(let directory): "No images in \(directory)"
        case .invalidFrame(let reason): "Invalid frame: \(reason)"
        case .frameTooLarge: "Resident frame too large"
        case .residentUnavailable(let code): "Resident unavailable (\(code))"
        case .residentRejected(let reason): reason
        case .residentDidNotStart: "Cannot start resident"
        case .residentNeeded: "Automatic changes need the resident: run `tenture start`"
        case .residentDidNotStop: "Resident did not stop"
        case .nativeChangeFailed(let failures): failures.joined(separator: "\n")
        case .animationTimedOut: "Animation timed out"
        }
    }
}
