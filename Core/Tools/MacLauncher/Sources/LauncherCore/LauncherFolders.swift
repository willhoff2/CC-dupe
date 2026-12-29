import Foundation

/// Every path the launcher writes to, so a test can point them all somewhere else.
public struct LauncherFolders: Sendable {
    public let applicationSupport: URL
    public let logs: URL

    public init(applicationSupport: URL, logs: URL) {
        self.applicationSupport = applicationSupport
        self.logs = logs
    }

    public static let standard = LauncherFolders(
        applicationSupport: .applicationSupportDirectory,
        logs: .libraryDirectory.appending(path: "Logs/Generals Launcher"))

    public var launcher: URL { applicationSupport.appending(path: "Generals Launcher") }
    public var downloadedGame: URL { launcher.appending(path: "Zero Hour") }
    public var steamCmd: URL { launcher.appending(path: "SteamCMD") }
    public var downloadScript: URL { launcher.appending(path: "Download Game Files.command") }
    /// The download script holds a lock on this file for as long as it runs.
    public var downloadLock: URL { launcher.appending(path: "Download.lock") }
    public var gameSettings: URL { launcher.appending(path: "Registry.ini") }

    public func options(for game: Game) -> URL {
        applicationSupport.appending(path: game.userDataFolderName).appending(path: "Options.ini")
    }

    public func log(for game: Game) -> URL {
        logs.appending(path: game.executableName + ".log")
    }
}
