import AppKit
import LauncherCore
import Observation

@MainActor
@Observable
final class LauncherModel {
    private enum DefaultsKey {
        static let gameFolder = "gameFolder"
        static let fullscreen = "fullscreen"
        static let skipIntro = "skipIntro"
        static let detail = "detail"
        static let steamAccount = "steamAccount"
        static let hidesGuideAtLaunch = "hidesGuideAtLaunch"
    }

    private(set) var files: GameFiles?
    private(set) var download = SteamDownload.Progress.notStarted
    private(set) var isDownloadRunning = false
    private(set) var downloadStage = DownloadStage.notRunning
    private(set) var isPreparingDownload = false
    private(set) var isChoosingFolder = false
    /// Why the chosen folder or the finished download cannot be played.
    private(set) var filesProblem: String?
    private(set) var runningGame: Game?
    var errorMessage: String?
    var isShowingGuide: Bool
    var hidesGuideAtLaunch: Bool {
        didSet { defaults.set(hidesGuideAtLaunch, forKey: DefaultsKey.hidesGuideAtLaunch) }
    }
    /// The name only. SteamCMD asks for the password.
    var steamAccount: String {
        didSet { defaults.set(steamAccount, forKey: DefaultsKey.steamAccount) }
    }
    var canDownload: Bool {
        SteamDownload.isAccountName(trimmedSteamAccount) && !isPreparingDownload && !isDownloadRunning
    }
    private var trimmedSteamAccount: String {
        steamAccount.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var fullscreen: Bool { didSet { defaults.set(fullscreen, forKey: DefaultsKey.fullscreen) } }
    var skipIntro: Bool { didSet { defaults.set(skipIntro, forKey: DefaultsKey.skipIntro) } }
    /// nil keeps the level chosen in the game's own Options screen.
    var detail: DetailLevel? {
        didSet { defaults.set(detail?.rawValue ?? "", forKey: DefaultsKey.detail) }
    }

    let folders: LauncherFolders
    private let defaults: UserDefaults
    private let steam: SteamDownload
    private let appContents: URL
    private var isWatchingGame = false
    private var terminalOpenedAt: Date?

    init(folders: LauncherFolders = .standard, defaults: UserDefaults = .standard,
         appContents: URL = Bundle.main.bundleURL.appending(path: "Contents")) {
        self.folders = folders
        self.defaults = defaults
        self.appContents = appContents
        steam = SteamDownload(folders: folders)
        fullscreen = defaults.object(forKey: DefaultsKey.fullscreen) as? Bool ?? true
        skipIntro = defaults.bool(forKey: DefaultsKey.skipIntro)
        steamAccount = defaults.string(forKey: DefaultsKey.steamAccount) ?? ""
        let hidesGuide = defaults.bool(forKey: DefaultsKey.hidesGuideAtLaunch)
        hidesGuideAtLaunch = hidesGuide
        isShowingGuide = !hidesGuide
        if let saved = defaults.string(forKey: DefaultsKey.detail) {
            detail = DetailLevel(rawValue: saved)
        } else {
            // Somebody who already plays keeps the level they chose in the game.
            let hasPlayed = Game.allCases.contains {
                FileManager.default.fileExists(atPath: folders.options(for: $0).path)
            }
            detail = hasPlayed ? nil : .high
            // Saved now: after the first game this Mac counts as having played.
            defaults.set(detail?.rawValue ?? "", forKey: DefaultsKey.detail)
        }
        refresh()
    }

    /// Looks for the game files again: the folder the player chose, else the Steam download.
    func refresh() {
        download = steam.progress()
        isDownloadRunning = steam.isRunning()
        defer {
            let justOpened = terminalOpenedAt.map { Date.now.timeIntervalSince($0) < 10 } ?? false
            downloadStage = DownloadStage(progress: download, isRunning: isDownloadRunning,
                                          justOpened: justOpened, hasFiles: files != nil)
        }
        files = nil
        filesProblem = nil
        if let chosen = defaults.string(forKey: DefaultsKey.gameFolder) {
            find(in: URL(filePath: chosen), advice: "Choose the folder again, or download the game.")
        } else if download == .finished && !isDownloadRunning {
            find(in: folders.downloadedGame,
                 advice: "Press Download from Steam to check and repair the download.")
        }
    }

    private func find(in folder: URL, advice: String) {
        do throws(GameFiles.Problem) {
            files = try GameFiles.find(in: folder)
        } catch {
            filesProblem = "\(folder.path) cannot be used. \(describe(error)) \(advice)"
        }
    }

    /// Notices a game that was started before the launcher was quit and reopened.
    func refreshRunningGame() {
        guard !isWatchingGame else { return }
        runningGame = Game.allCases.first {
            GameLaunch.isRunning($0, appName: Bundle.main.bundleURL.lastPathComponent)
        }
    }

    func canPlay(_ game: Game) -> Bool {
        runningGame == nil && files?.folder(for: game) != nil
    }

    /// Whether the Terminal window opened.
    func downloadFromSteam() async -> Bool {
        isPreparingDownload = true
        defer { isPreparingDownload = false }
        do {
            let script = try await steam.prepare(account: trimmedSteamAccount)
            defaults.removeObject(forKey: DefaultsKey.gameFolder)
            guard NSWorkspace.shared.open(script) else {
                errorMessage = "Terminal could not be opened."
                return false
            }
            terminalOpenedAt = .now
            refresh()
            return true
        } catch {
            errorMessage = describe(error)
            return false
        }
    }

    func chooseFolder() async {
        isChoosingFolder = true
        defer { isChoosingFolder = false }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.message = "Choose the Command & Conquer Generals Zero Hour folder."
        panel.prompt = "Use This Folder"
        panel.directoryURL = .homeDirectory
        // runModal() would block SwiftUI in the middle of the button's action while the panel is open.
        guard await panel.begin() == .OK, let folder = panel.url else { return }
        do throws(GameFiles.Problem) {
            files = try GameFiles.find(in: folder)
            filesProblem = nil
            defaults.set(folder.path, forKey: DefaultsKey.gameFolder)
        } catch {
            errorMessage = describe(error)
        }
    }

    func play(_ game: Game) {
        refreshRunningGame()
        guard canPlay(game), let files, let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        let options = LaunchOptions(fullscreen: fullscreen, skipIntro: skipIntro, detail: detail,
                                    screenWidth: Int(screen.frame.width),
                                    screenHeight: Int(screen.frame.height))
        do {
            let launch = try GameLaunch(game: game, files: files, options: options,
                                        appContents: appContents, folders: folders,
                                        environment: ProcessInfo.processInfo.environment)
            try GameLaunch.writeSettings(files: files, detail: detail, game: game, folders: folders)
            let processIdentifier = try launch.start()
            runningGame = game
            isWatchingGame = true
            Task { await bringToFront(processIdentifier) }
            Task { await waitForExit(of: launch, processIdentifier) }
        } catch {
            errorMessage = describe(error)
        }
    }

    /// Since macOS 14 an app comes to the front only if the active app yields to it.
    private func bringToFront(_ processIdentifier: pid_t) async {
        for _ in 0..<50 {
            if let game = NSRunningApplication(processIdentifier: processIdentifier),
               game.activationPolicy == .regular {
                NSApp.yieldActivation(to: game)
                game.activate(from: .current)
                return
            }
            try? await Task.sleep(for: .milliseconds(200))
        }
    }

    private func waitForExit(of launch: GameLaunch, _ processIdentifier: pid_t) async {
        let exit = await Task.detached { GameLaunch.waitForExit(processIdentifier) }.value
        runningGame = nil
        isWatchingGame = false
        if case .failed(let reason) = exit {
            errorMessage = "\(launch.game.title) stopped unexpectedly (\(reason)). "
                + "Its log is at \(launch.log.path)."
        }
        NSApp.activate()
    }

    private func describe(_ error: Error) -> String {
        switch error {
        case GameFiles.Problem.notAGameFolder:
            "That folder does not contain Generals or Zero Hour. Choose the folder that has the "
                + "game's .big files in it."
        case GameFiles.Problem.missingArchives(let names):
            "Some game files are missing: \(names.joined(separator: ", "))."
        case GameFiles.Problem.zeroHourWithoutGenerals:
            "Zero Hour also needs the Generals files, in a folder named ZH_Generals inside it. "
                + "The Steam version has them."
        case GameFiles.Problem.pathTooLong:
            "The path to that folder is too long for the game. Move it somewhere shorter."
        case SteamDownload.Failure.alreadyRunning:
            "A download is already running. Look for its Terminal window."
        case SteamDownload.Failure.invalidAccountName:
            "That does not look like a Steam account name."
        case SteamDownload.Failure.notEnoughSpace(let needed, let available):
            "The download needs \(gigabytes(needed)) of free space. This Mac "
                + "has \(gigabytes(available))."
        case SteamDownload.Failure.steamCmdUnavailable(let reason):
            "SteamCMD could not be downloaded from Valve. \(reason)"
        case SteamDownload.Failure.steamCmdNotFromValve:
            "The SteamCMD download was not signed by Valve, so it was deleted. Try again on a "
                + "network you trust."
        case LaunchError.couldNotStart(let reason):
            "The game could not be started: \(reason)."
        default:
            error.localizedDescription
        }
    }

    private func gigabytes(_ bytes: Int64) -> String {
        bytes.formatted(.byteCount(style: .file))
    }
}
