import XCTest
@testable import LauncherCore

final class LauncherCoreTests: XCTestCase {
    private var root: URL!
    private var folders: LauncherFolders!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appending(path: "launcher \(UUID())")
        folders = LauncherFolders(applicationSupport: root.appending(path: "Application Support"),
                                  logs: root.appending(path: "Logs"))
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: root)
    }

    private func write(_ names: [String], in folder: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for name in names { try Data().write(to: folder.appending(path: name)) }
    }

    private func steamInstall() throws -> URL {
        let folder = root.appending(path: "Zero Hour")
        try write(GameFiles.zeroHourArchives, in: folder)
        // Steam's own spelling differs in case from the engine's.
        try write(GameFiles.generalsArchives.map { $0.lowercased() },
                  in: folder.appending(path: "ZH_Generals"))
        return folder
    }

    private let options = LaunchOptions(fullscreen: true, skipIntro: false, detail: .high,
                                        screenWidth: 1728, screenHeight: 1117)

    // MARK: Game files

    func testSteamInstallHasBothGames() throws {
        let folder = try steamInstall()
        let files = try GameFiles.find(in: folder)
        XCTAssertEqual(files.folder(for: .zeroHour), folder)
        XCTAssertEqual(files.folder(for: .generals)?.lastPathComponent, "ZH_Generals")
    }

    func testBaseGameAloneHasNoZeroHour() throws {
        let folder = root.appending(path: "Generals")
        try write(GameFiles.generalsArchives, in: folder)
        XCTAssertNil(try GameFiles.find(in: folder).zeroHour)
    }

    func testReportsWhatIsWrongWithAFolder() throws {
        XCTAssertThrowsError(try GameFiles.find(in: root)) {
            XCTAssertEqual($0 as? GameFiles.Problem, .notAGameFolder)
        }
        let folder = try steamInstall()
        try FileManager.default.removeItem(at: folder.appending(path: "W3DZH.big"))
        XCTAssertThrowsError(try GameFiles.find(in: folder)) {
            XCTAssertEqual($0 as? GameFiles.Problem, .missingArchives(["W3DZH.big"]))
        }
        let expansionOnly = root.appending(path: "Expansion")
        try write(GameFiles.zeroHourArchives, in: expansionOnly)
        XCTAssertThrowsError(try GameFiles.find(in: expansionOnly)) {
            XCTAssertEqual($0 as? GameFiles.Problem, .zeroHourWithoutGenerals)
        }
        let deep = root.appending(path: String(repeating: "x", count: 200))
        XCTAssertThrowsError(try GameFiles.find(in: deep)) {
            XCTAssertEqual($0 as? GameFiles.Problem, .pathTooLong)
        }
    }

    // MARK: Settings

    func testSettingAValueKeepsEveryOtherLine() {
        let text = "Brightness = 50\nStaticGameLOD = Low\nMusicVolume = 60\n"
        XCTAssertEqual(
            SettingsFile.setting("StaticGameLOD", to: "High", section: nil, separator: " = ",
                                 in: text),
            "Brightness = 50\nStaticGameLOD = High\nMusicVolume = 60\n")
        XCTAssertEqual(
            SettingsFile.setting("New", to: "1", section: nil, separator: " = ", in: text),
            text + "New = 1\n")
        XCTAssertEqual(SettingsFile.value(of: "MusicVolume", in: text), "60")
    }

    func testSettingAValueStaysInItsSection() {
        let text = "[One]\nPath=a\n[Two]\nPath=b\n"
        XCTAssertEqual(SettingsFile.setting("Path", to: "c", section: "Two", separator: "=", in: text),
                       "[One]\nPath=a\n[Two]\nPath=c\n")
        XCTAssertEqual(SettingsFile.setting("Path", to: "c", section: "Three", separator: "=", in: ""),
                       "[Three]\nPath=c\n")
    }

    func testWritesTheBaseGamePathAndDetail() throws {
        let files = try GameFiles.find(in: steamInstall())
        let optionsFile = folders.options(for: .zeroHour)
        try FileManager.default.createDirectory(at: optionsFile.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        // 0xE9 is not valid UTF-8 on its own; the game writes its own single-byte encoding.
        let original = Data("UserName = Andr".utf8) + [0xE9] + Data("\nStaticGameLOD = Low\n".utf8)
        try original.write(to: optionsFile)

        try GameLaunch.writeSettings(files: files, detail: nil, game: .zeroHour, folders: folders)
        XCTAssertEqual(try Data(contentsOf: optionsFile), original)

        try GameLaunch.writeSettings(files: files, detail: .high, game: .zeroHour, folders: folders)
        XCTAssertEqual(try Data(contentsOf: optionsFile),
                       Data("UserName = Andr".utf8) + [0xE9]
                           + Data("\nStaticGameLOD = High\nIdealStaticGameLOD = High\n".utf8))
        let registry = try String(contentsOf: folders.gameSettings, encoding: .utf8)
        XCTAssertEqual(SettingsFile.value(of: "STRING_InstallPath", in: registry),
                       files.generals.path + "/")
        XCTAssertFalse(FileManager.default.fileExists(atPath: folders.options(for: .generals).path))
    }

    func testInstallPathStaysCorrectWhenWrittenAgain() throws {
        for name in ["Plain", "Spiele für Mac", "Игры"] {
            let moved = root.appending(path: name)
            try FileManager.default.moveItem(at: steamInstall(), to: moved)
            let files = try GameFiles.find(in: moved)
            for _ in 1...3 {
                try GameLaunch.writeSettings(files: files, detail: nil, game: .zeroHour,
                                             folders: folders)
                let registry = try String(contentsOf: folders.gameSettings, encoding: .utf8)
                XCTAssertEqual(SettingsFile.value(of: "STRING_InstallPath", in: registry),
                               files.generals.path + "/")
            }
        }
    }

    func testWindowsLineEndingsAreKept() {
        XCTAssertEqual(
            SettingsFile.setting("Path", to: "c", section: "Two", separator: "=",
                                 in: "[One]\r\nPath=a\r\n[Two]\r\nPath=b\r\n"),
            "[One]\r\nPath=a\r\n[Two]\r\nPath=c\r\n")
    }

    // MARK: Launching

    private func launch(_ game: Game, _ options: LaunchOptions, appContents: URL) throws -> GameLaunch {
        try GameLaunch(game: game, files: GameFiles.find(in: steamInstall()), options: options,
                       appContents: appContents, folders: folders, environment: ["HOME": "/home"])
    }

    func testArguments() throws {
        let fullscreen = try launch(.zeroHour, options, appContents: root)
        XCTAssertEqual(Array(fullscreen.arguments.dropFirst()), ["-xres", "1728", "-yres", "1117"])
        var windowed = options
        windowed.fullscreen = false
        windowed.skipIntro = true
        XCTAssertEqual(Array(try launch(.zeroHour, windowed, appContents: root).arguments.dropFirst()),
                       ["-win", "-xres", "1280", "-yres", "800", "-nologo"])
    }

    func testStartsTheGameAsIfItWereInItsFilesFolder() throws {
        let helpers = root.appending(path: "Helpers")
        try FileManager.default.createDirectory(at: helpers, withIntermediateDirectories: true)
        // A stand-in that reports what the engine reads: argv[0], its arguments and its paths.
        try compile("""
        #include <stdio.h>
        #include <stdlib.h>
        int main(int argc, char **argv) {
            for (int i = 0; i < argc; ++i) puts(argv[i]);
            puts(getenv("CNC_SETTINGS_FILE"));
            puts(getenv("SPIKE_SHADER_DIR"));
            return 3;
        }
        """, to: helpers.appending(path: "generals"))

        let game = try launch(.generals, options, appContents: root)
        let processIdentifier = try game.start()
        XCTAssertEqual(GameLaunch.waitForExit(processIdentifier), .failed("exit code 3"))
        let filesFolder = root.appending(path: "Zero Hour/ZH_Generals/generals").path
        XCTAssertEqual(try String(contentsOf: game.log, encoding: .utf8),
                       "\(filesFolder)\n-xres\n1728\n-yres\n1117\n\(folders.gameSettings.path)\n"
                           + "\(root.path)/Resources/Shaders\n")
    }

    // MARK: Steam

    func testProgressReadsSteamsManifest() {
        func manifest(_ state: Int, _ done: Int, _ total: Int) -> String {
            """
            "AppState"
            {
            \t"StateFlags"\t\t"\(state)"
            \t"BytesToDownload"\t\t"\(total)"
            \t"BytesDownloaded"\t\t"\(done)"
            }
            """
        }
        XCTAssertEqual(SteamDownload.progress(manifest: manifest(1026, 25, 100)),
                       .downloading(fraction: 0.25))
        XCTAssertEqual(SteamDownload.progress(manifest: manifest(1026, 0, 0)),
                       .downloading(fraction: 0))
        XCTAssertEqual(SteamDownload.progress(manifest: manifest(4, 100, 100)), .finished)
        XCTAssertEqual(SteamDownload(folders: folders).progress(), .notStarted)
    }

    func testDownloadStageSaysWhatThePlayerIsWaitingFor() {
        func stage(_ progress: SteamDownload.Progress, running: Bool = false, opened: Bool = false,
                   files: Bool = false) -> DownloadStage {
            DownloadStage(progress: progress, isRunning: running, justOpened: opened, hasFiles: files)
        }
        XCTAssertEqual(stage(.notStarted), .notRunning)
        XCTAssertEqual(stage(.notStarted, opened: true), .signingIn)
        XCTAssertEqual(stage(.notStarted, running: true), .signingIn)
        XCTAssertEqual(stage(.downloading(fraction: 0.4), running: true), .downloading(fraction: 0.4))
        XCTAssertEqual(stage(.downloading(fraction: 0.4)), .stopped(fraction: 0.4))
        XCTAssertEqual(stage(.finished, running: true), .checking)
        XCTAssertEqual(stage(.finished, files: true), .ready)
    }

    func testOnlyValvesSignatureIsAccepted() throws {
        XCTAssertFalse(try SteamDownload.isFromValve(URL(filePath: "/bin/ls")))
        XCTAssertFalse(try SteamDownload.isFromValve(root.appending(path: "missing")))
    }

    func testAResumedDownloadNeedsLessSpace() throws {
        let download = SteamDownload(folders: folders)
        XCTAssertEqual(download.bytesStillNeeded(), SteamDownload.requiredBytes)
        let partial = folders.downloadedGame.appending(path: "steamapps/downloading")
        try FileManager.default.createDirectory(at: partial, withIntermediateDirectories: true)
        try Data(count: 1_048_576).write(to: partial.appending(path: "part"))
        XCTAssertEqual(download.bytesStillNeeded(), SteamDownload.requiredBytes - 1_048_576)
    }

    func testARunningDownloadIsNoticed() throws {
        let download = SteamDownload(folders: folders)
        XCTAssertFalse(download.isRunning())
        try FileManager.default.createDirectory(at: folders.launcher, withIntermediateDirectories: true)
        let lock = open(folders.downloadLock.path, O_CREAT | O_RDWR, 0o600)
        XCTAssertFalse(download.isRunning())
        XCTAssertEqual(flock(lock, LOCK_EX), 0)
        XCTAssertTrue(download.isRunning())
        close(lock)
        XCTAssertFalse(download.isRunning())
    }

    func testAGameFromAnEarlierLauncherIsNoticed() throws {
        let helpers = root.appending(path: "Test Launcher.app/Contents/Helpers")
        try FileManager.default.createDirectory(at: helpers, withIntermediateDirectories: true)
        try compile("#include <unistd.h>\nint main(void) { sleep(60); return 0; }",
                    to: helpers.appending(path: "zerohour"))
        XCTAssertFalse(GameLaunch.isRunning(.zeroHour, appName: "Test Launcher.app"))
        let game = try Process.run(helpers.appending(path: "zerohour"), arguments: [])
        defer { game.terminate() }
        XCTAssertTrue(GameLaunch.isRunning(.zeroHour, appName: "Test Launcher.app"))
        XCTAssertFalse(GameLaunch.isRunning(.generals, appName: "Test Launcher.app"))
    }

    private func compile(_ code: String, to program: URL) throws {
        let source = root.appending(path: "\(UUID()).c")
        try code.write(to: source, atomically: true, encoding: .utf8)
        let compiler = try Process.run(URL(filePath: "/usr/bin/clang"),
                                       arguments: [source.path, "-o", program.path])
        compiler.waitUntilExit()
        XCTAssertEqual(compiler.terminationStatus, 0)
    }

    /// Runs the real script with a stand-in SteamCMD that asks for one restart, as the real one does
    /// after updating itself, and then prints its arguments.
    private func runScript(account: String, steamCmdExit: Int32) throws -> String {
        let awkwardName = "\(steamCmdExit) It's \"here\" $HOME"
        let awkward = LauncherFolders(applicationSupport: root.appending(path: awkwardName),
                                      logs: root)
        try FileManager.default.createDirectory(at: awkward.steamCmd,
                                                withIntermediateDirectories: true)
        try compile("""
        #include <stdio.h>
        int main(int argc, char **argv) {
            if (!fopen("restarted", "r")) { fopen("restarted", "w"); return 42; }
            for (int i = 1; i < argc; ++i) printf("<%s>", argv[i]);
            return \(steamCmdExit);
        }
        """, to: awkward.steamCmd.appending(path: "steamcmd"))
        let script = root.appending(path: "download.command")
        try SteamDownload(folders: awkward).script(account: account)
            .write(to: script, atomically: true, encoding: .utf8)
        let shell = Process()
        shell.executableURL = URL(filePath: "/bin/bash")
        shell.arguments = [script.path]
        shell.environment = ["TERM": "dumb", "PATH": "/usr/bin:/bin:/usr/sbin"]
        let output = Pipe()
        shell.standardOutput = output
        shell.standardError = FileHandle.nullDevice
        shell.standardInput = FileHandle.nullDevice
        try shell.run()
        let text = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        shell.waitUntilExit()
        return text.replacingOccurrences(of: awkward.downloadedGame.path, with: "GAME")
    }

    func testScriptSignsInAndDownloadsTheWindowsFiles() throws {
        let output = try runScript(account: "player_1", steamCmdExit: 0)
        XCTAssertTrue(output.contains("Signing in as player_1."))
        XCTAssertTrue(output.contains(
            "<+@sSteamCmdForcePlatformType><windows><+force_install_dir><GAME>"
                + "<+login><player_1><+app_update><2732960><validate><+quit>"), output)
        XCTAssertTrue(output.contains("Done."))
    }

    func testAccountNamesThatCouldBeCommandsAreRefused() async throws {
        for name in ["player_1", "a.b-c", "old@example.com"] {
            XCTAssertTrue(SteamDownload.isAccountName(name), name)
        }
        for name in ["", "+quit", "-x", "a b", "a'b", "$(id)", "a\n+quit", "a\n"] {
            XCTAssertFalse(SteamDownload.isAccountName(name), name)
        }
        do {
            _ = try await SteamDownload(folders: folders).prepare(account: "+quit")
            XCTFail("a command was accepted")
        } catch {
            XCTAssertEqual(error as? SteamDownload.Failure, .invalidAccountName)
        }
    }

    func testScriptExplainsFailures() throws {
        XCTAssertTrue(try runScript(account: "player", steamCmdExit: 8)
            .contains("does not own Zero Hour"))
        XCTAssertTrue(try runScript(account: "player", steamCmdExit: 5).contains("SteamCMD code 5"))
    }
}
