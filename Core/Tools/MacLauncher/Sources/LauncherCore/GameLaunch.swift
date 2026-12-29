import Foundation

/// The game's detail presets, spelled as Options.ini spells them.
public enum DetailLevel: String, CaseIterable, Identifiable, Sendable {
    case low = "Low"
    case medium = "Medium"
    case high = "High"
    case veryHigh = "VeryHigh"

    public var id: String { rawValue }
    public var title: String { self == .veryHigh ? "Very high" : rawValue }
}

public struct LaunchOptions: Equatable, Sendable {
    public var fullscreen: Bool
    public var skipIntro: Bool
    /// nil leaves whatever the player chose in the game's own Options screen.
    public var detail: DetailLevel?
    public var screenWidth: Int
    public var screenHeight: Int

    public init(fullscreen: Bool, skipIntro: Bool, detail: DetailLevel?, screenWidth: Int,
                screenHeight: Int) {
        self.fullscreen = fullscreen
        self.skipIntro = skipIntro
        self.detail = detail
        self.screenWidth = screenWidth
        self.screenHeight = screenHeight
    }
}

public struct GameLaunch: Sendable {
    public let game: Game
    public let executable: URL
    public let arguments: [String]
    public let environment: [String: String]
    public let log: URL

    static let baseGameSection = "SOFTWARE\\Electronic Arts\\EA Games\\Generals"
    static let windowedSize = (width: 1280, height: 800)

    public init(game: Game, files: GameFiles, options: LaunchOptions, appContents: URL,
                folders: LauncherFolders, environment: [String: String]) throws {
        guard let folder = files.folder(for: game) else { throw LaunchError.gameNotInstalled(game) }
        self.game = game
        executable = appContents.appending(path: "Helpers/\(game.executableName)")
        log = folders.log(for: game)

        // The engine changes directory to argv[0]'s folder, which is how it finds its archives.
        var arguments = [folder.appending(path: game.executableName).path]
        var size = (width: options.screenWidth, height: options.screenHeight)
        if !options.fullscreen {
            arguments.append("-win")
            size = (min(size.width, Self.windowedSize.width),
                    min(size.height, Self.windowedSize.height))
        }
        arguments += ["-xres", String(size.width), "-yres", String(size.height)]
        if options.skipIntro { arguments.append("-nologo") }
        self.arguments = arguments

        self.environment = environment.merging([
            "CNC_SETTINGS_FILE": folders.gameSettings.path,
            // Otherwise the renderer looks in the directory it was built in.
            "SPIKE_SHADER_DIR": appContents.appending(path: "Resources/Shaders").path,
        ]) { _, launcherValue in launcherValue }
    }

    /// Writes the settings the game reads at startup, keeping every value that is not the launcher's.
    public static func writeSettings(files: GameFiles, detail: DetailLevel?, game: Game,
                                     folders: LauncherFolders) throws {
        try edit(folders.gameSettings) {
            SettingsFile.setting("STRING_InstallPath", to: latin1(bytesOf: files.generals.path + "/"),
                                 section: baseGameSection, separator: "=", in: $0)
        }
        guard let detail else { return }
        try edit(folders.options(for: game)) { text in
            ["IdealStaticGameLOD", "StaticGameLOD"].reduce(text) {
                SettingsFile.setting($1, to: detail.rawValue, section: nil, separator: " = ", in: $0)
            }
        }
    }

    /// The text whose Latin-1 bytes are the path's UTF-8 bytes, which is what the engine opens.
    private static func latin1(bytesOf path: String) -> String {
        String(String.UnicodeScalarView(path.utf8.map { Unicode.Scalar($0) }))
    }

    private static func edit(_ file: URL, _ change: (String) -> String) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        // Latin-1 maps every byte, so a line in the game's own encoding survives the round trip.
        let exists = FileManager.default.fileExists(atPath: file.path)
        let text = exists ? try String(contentsOf: file, encoding: .isoLatin1) : ""
        let changed = change(text)
        guard changed != text else { return }
        // Every scalar came from a byte, so none is above 255.
        try Data(changed.unicodeScalars.map { UInt8($0.value) }).write(to: file, options: .atomic)
    }

    /// Starts the game and returns its process identifier.
    public func start() throws -> pid_t {
        try FileManager.default.createDirectory(at: log.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        var actions: posix_spawn_file_actions_t?
        posix_spawn_file_actions_init(&actions)
        defer { posix_spawn_file_actions_destroy(&actions) }
        posix_spawn_file_actions_addopen(&actions, STDIN_FILENO, "/dev/null", O_RDONLY, 0)
        posix_spawn_file_actions_addopen(&actions, STDOUT_FILENO, log.path,
                                         O_WRONLY | O_CREAT | O_TRUNC, 0o644)
        posix_spawn_file_actions_adddup2(&actions, STDOUT_FILENO, STDERR_FILENO)

        var attributes: posix_spawnattr_t?
        posix_spawnattr_init(&attributes)
        defer { posix_spawnattr_destroy(&attributes) }
        posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_CLOEXEC_DEFAULT))

        // Process cannot set argv[0] apart from the executable, so this spawns directly.
        var argv = arguments.map { strdup($0) } + [nil]
        var envp = environment.map { strdup("\($0.key)=\($0.value)") } + [nil]
        defer { (argv + envp).forEach { free($0) } }
        var processIdentifier: pid_t = 0
        let status = posix_spawn(&processIdentifier, executable.path, &actions, &attributes, &argv,
                                 &envp)
        guard status == 0 else { throw LaunchError.couldNotStart(String(cString: strerror(status))) }
        return processIdentifier
    }

    /// Whether a game is running from any copy of this app, such as one started before a relaunch.
    /// Compares the end of the path because macOS may run a downloaded app from a random folder.
    public static func isRunning(_ game: Game, appName: String) -> Bool {
        let ending = "/\(appName)/Contents/Helpers/\(game.executableName)"
        var processIdentifiers = [pid_t](repeating: 0, count: 8192)
        let count = proc_listallpids(&processIdentifiers,
                                     Int32(processIdentifiers.count * MemoryLayout<pid_t>.size))
        return processIdentifiers.prefix(Int(max(count, 0))).contains { processIdentifier in
            var path = [CChar](repeating: 0, count: Int(MAXPATHLEN) * 4)
            guard proc_pidpath(processIdentifier, &path, UInt32(path.count)) > 0 else { return false }
            return String(cString: path).hasSuffix(ending)
        }
    }

    /// How a game's process ended, from waitpid(). Blocks until it does.
    public static func waitForExit(_ processIdentifier: pid_t) -> GameExit {
        var status: Int32 = 0
        while waitpid(processIdentifier, &status, 0) == -1 {
            guard errno == EINTR else { return .failed("it could not be watched") }
        }
        let signal = status & 0x7f
        if signal != 0 { return .failed(String(cString: strsignal(signal))) }
        let code = (status >> 8) & 0xff
        return code == 0 ? .normal : .failed("exit code \(code)")
    }
}

public enum GameExit: Equatable, Sendable {
    case normal
    case failed(String)
}

public enum LaunchError: Error, Equatable {
    case gameNotInstalled(Game)
    case couldNotStart(String)
}
