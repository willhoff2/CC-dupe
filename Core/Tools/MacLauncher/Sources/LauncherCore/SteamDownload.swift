import Foundation

/// Downloads the game with Valve's SteamCMD. The player signs in to SteamCMD itself, in Terminal, so
/// the launcher never handles the password or the Steam Guard code.
public struct SteamDownload: Sendable {
    /// Steam's Zero Hour, which contains the base game.
    public static let appIdentifier = "2732960"
    public static let storePage = URL(string: "https://store.steampowered.com/app/2732960/")!
    static let steamCmdArchive =
        URL(string: "https://steamcdn-a.akamaihd.net/client/installer/steamcmd_osx.tar.gz")!
    /// Only code signed by Valve's Apple developer team may run.
    static let valveRequirement =
        "anchor apple generic and certificate leaf[subject.OU] = MXGJJ98X76"
    /// The files, SteamCMD, and Steam's working space while it downloads.
    static let requiredBytes: Int64 = 6_000_000_000
    static let minimumFreeBytes: Int64 = 1_000_000_000

    let folders: LauncherFolders

    public init(folders: LauncherFolders) {
        self.folders = folders
    }

    public enum Progress: Equatable, Sendable {
        case notStarted
        case downloading(fraction: Double)
        case finished
    }

    public enum Failure: Error, Equatable {
        case alreadyRunning
        case invalidAccountName
        case notEnoughSpace(neededBytes: Int64, availableBytes: Int64)
        case steamCmdUnavailable(String)
        case steamCmdNotFromValve
    }

    /// Reads Steam's own record of the download.
    public func progress() -> Progress {
        let manifest = folders.downloadedGame
            .appending(path: "steamapps/appmanifest_\(Self.appIdentifier).acf")
        guard let text = try? String(contentsOf: manifest, encoding: .utf8) else {
            return .notStarted
        }
        return Self.progress(manifest: text)
    }

    /// Allows only what a Steam account name can hold, so that it cannot be read as a command.
    public static func isAccountName(_ text: String) -> Bool {
        text.range(of: #"\A[A-Za-z0-9_.@][A-Za-z0-9_.@-]*\z"#, options: .regularExpression) != nil
    }

    /// Whether the script is still running in Terminal. The lock goes away with its last process.
    public func isRunning() -> Bool {
        let lock = open(folders.downloadLock.path, O_RDONLY | O_CLOEXEC)
        guard lock >= 0 else { return false }
        defer { close(lock) }
        return flock(lock, LOCK_SH | LOCK_NB) == -1 && errno == EWOULDBLOCK
    }

    /// The free space a download still needs: a resumed one already has part of the files.
    func bytesStillNeeded() -> Int64 {
        let keys: Set<URLResourceKey> = [.totalFileAllocatedSizeKey]
        let files = FileManager.default.enumerator(at: folders.downloadedGame,
                                                   includingPropertiesForKeys: Array(keys))
        var downloaded: Int64 = 0
        while let file = files?.nextObject() as? URL {
            let size = try? file.resourceValues(forKeys: keys).totalFileAllocatedSize
            downloaded += Int64(size ?? 0)
        }
        return max(Self.requiredBytes - downloaded, Self.minimumFreeBytes)
    }

    static func progress(manifest: String) -> Progress {
        func number(_ key: String) -> Double? {
            let pattern = "\"\(key)\"\\s+\"([0-9]+)\""
            guard let match = manifest.range(of: pattern, options: .regularExpression) else {
                return nil
            }
            return Double(manifest[match].split(separator: "\"").last.map(String.init) ?? "")
        }
        let fullyInstalled = 4.0
        if number("StateFlags") == fullyInstalled { return .finished }
        guard let total = number("BytesToDownload"), total > 0 else {
            return .downloading(fraction: 0)
        }
        return .downloading(fraction: min((number("BytesDownloaded") ?? 0) / total, 1))
    }

    /// Fetches SteamCMD if needed and writes the script to open in Terminal.
    public func prepare(account: String) async throws -> URL {
        guard Self.isAccountName(account) else { throw Failure.invalidAccountName }
        guard !isRunning() else { throw Failure.alreadyRunning }
        let fileManager = FileManager.default
        try fileManager.createDirectory(at: folders.launcher, withIntermediateDirectories: true)
        let available = try folders.launcher
            .resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
            .volumeAvailableCapacityForImportantUsage ?? 0
        let needed = bytesStillNeeded()
        guard available >= needed else {
            throw Failure.notEnoughSpace(neededBytes: needed, availableBytes: available)
        }
        if try !Self.isFromValve(folders.steamCmd.appending(path: "steamcmd")) {
            try await installSteamCmd()
        }
        try script(account: account).write(to: folders.downloadScript, atomically: true, encoding: .utf8)
        try fileManager.setAttributes([.posixPermissions: 0o700],
                                      ofItemAtPath: folders.downloadScript.path)
        return folders.downloadScript
    }

    private func installSteamCmd() async throws {
        let archive: URL
        do {
            let (file, response) = try await URLSession.shared.download(from: Self.steamCmdArchive)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else {
                throw Failure.steamCmdUnavailable("Valve's server did not return the file.")
            }
            archive = file
        } catch let error as URLError {
            throw Failure.steamCmdUnavailable(error.localizedDescription)
        }
        let unpacked = folders.launcher.appending(path: "SteamCMD.new")
        try? FileManager.default.removeItem(at: unpacked)
        try FileManager.default.createDirectory(at: unpacked, withIntermediateDirectories: true)
        guard try Self.run("/usr/bin/tar", "-xzf", archive.path, "-C", unpacked.path) else {
            throw Failure.steamCmdUnavailable("The download was damaged.")
        }
        guard try Self.programsAreFromValve(in: unpacked) else {
            try FileManager.default.removeItem(at: unpacked)
            throw Failure.steamCmdNotFromValve
        }
        try? FileManager.default.removeItem(at: folders.steamCmd)
        try FileManager.default.moveItem(at: unpacked, to: folders.steamCmd)
    }

    /// Checks SteamCMD and the libraries it loads. Its wrapper script is unsigned, and never run.
    static func programsAreFromValve(in folder: URL) throws -> Bool {
        let libraries = try FileManager.default
            .contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "dylib" }
        return try ([folder.appending(path: "steamcmd")] + libraries).allSatisfy(isFromValve)
    }

    static func isFromValve(_ file: URL) throws -> Bool {
        try run("/usr/bin/codesign", "--verify", "--strict", "-R=" + valveRequirement, file.path)
    }

    private static func run(_ tool: String, _ arguments: String...) throws -> Bool {
        let process = Process()
        process.executableURL = URL(filePath: tool)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        return process.terminationStatus == 0
    }

    /// What Terminal runs. SteamCMD asks for the password and the Steam Guard code itself.
    func script(account: String) -> String {
        """
        #!/bin/bash
        # Written by Generals Launcher. Downloads Zero Hour (which includes Generals) from Steam.
        cd \(Self.shellQuoted(folders.steamCmd.path)) || exit 1
        # Held until this script and SteamCMD end, so that two downloads cannot run at once.
        exec 9>\(Self.shellQuoted(folders.downloadLock.path))
        if ! perl -e 'use Fcntl ":flock"; open(L, ">&=", 9) or exit 1;
                      for (1..5) { exit 0 if flock(L, LOCK_EX | LOCK_NB); sleep 1 } exit 1'; then
            echo "A download is already running in another Terminal window."
            exit 1
        fi
        clear
        echo "Download Command & Conquer Generals and Zero Hour from Steam"
        echo
        echo "Signing in as \(account)."
        echo "Valve's SteamCMD asks for your password and Steam Guard code; Generals Launcher never"
        echo "sees them. Nothing appears while you type the password. That is normal."
        echo
        # Valve's first download is an Intel program that then updates itself to Apple silicon.
        if ! file steamcmd | grep -q arm64 && ! arch -x86_64 /usr/bin/true 2>/dev/null; then
            echo "SteamCMD needs Apple's Rosetta to start the first time. Installing it now."
            softwareupdate --install-rosetta || exit 1
        fi
        # What Valve's own steamcmd.sh does, which is not signed: 42 asks for a restart.
        export DYLD_LIBRARY_PATH="$PWD" DYLD_FRAMEWORK_PATH="$PWD"
        ulimit -n 2048
        status=42
        while [ $status -eq 42 ]; do
            ./steamcmd +@sSteamCmdForcePlatformType windows \\
                +force_install_dir \(Self.shellQuoted(folders.downloadedGame.path)) \\
                +login \(Self.shellQuoted(account)) +app_update \(Self.appIdentifier) validate +quit
            status=$?
        done
        echo
        if [ $status -eq 0 ]; then
            echo "Done. Close this window and go back to Generals Launcher."
        elif [ $status -eq 8 ]; then
            echo "Steam would not download the game. If it says \\"No subscription\\" above, this"
            echo "account does not own Zero Hour: \(Self.storePage.absoluteString)"
        else
            echo "The download did not finish (SteamCMD code $status). If it says \\"Invalid Password\\""
            echo "above, check your account name and password. Press Download in Generals Launcher to"
            echo "try again; anything already downloaded is kept."
        fi

        """
    }

    static func shellQuoted(_ text: String) -> String {
        "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}
