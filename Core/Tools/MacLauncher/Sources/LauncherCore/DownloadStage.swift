/// What the player is waiting for, as far as the launcher can tell from outside Terminal.
public enum DownloadStage: Equatable, Sendable {
    case notRunning
    case signingIn
    case downloading(fraction: Double)
    case stopped(fraction: Double)
    case checking
    case ready

    /// `justOpened` covers the moments before the script in Terminal has taken its lock.
    public init(progress: SteamDownload.Progress, isRunning: Bool, justOpened: Bool, hasFiles: Bool) {
        let isActive = isRunning || justOpened
        switch progress {
        case _ where hasFiles: self = .ready
        case .notStarted: self = isActive ? .signingIn : .notRunning
        case .downloading(let fraction):
            self = isActive ? .downloading(fraction: fraction) : .stopped(fraction: fraction)
        case .finished: self = isActive ? .checking : .notRunning
        }
    }
}
