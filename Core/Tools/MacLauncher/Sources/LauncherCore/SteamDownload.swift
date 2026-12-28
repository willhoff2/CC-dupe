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
    public static let requiredBytes: Int64 = 6_000_000_000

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
        case notEnoughSpace(availableBytes: Int64)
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
    public func prepare() async throws -> URL {
        let fileManager = FileManager.default
        try fileManager.createDirectory(at: folders.launcher, withIntermediateDirectories: true)
        let available = try folders.launcher
            .resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
            .volumeAvailableCapacityForImportantUsage ?? 0
        guard available >= Self.requiredBytes else {
            throw Failure.notEnoughSpace(availableBytes: available)
        }
        if !fileManager.isExecutableFile(atPath: folders.steamCmd.appending(path: "steamcmd").path) {
            try await installSteamCmd()
        }
        try script().write(to: folders.downloadScript, atomically: true, encoding: .utf8)
        try fileManager.setAttributes([.posixPermissions: 0o700],
                                      ofItemAtPath: folders.downloadScript.path)
        return folders.downloadScript
    }

    private func installSteamCmd() async throws {
        let archive: URL
        do {
            let (file, response) = try await URLSession.shared.download(from: Self.steamCmdArchive)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else {
                throw Failure.steamCmdUnavailable("Valve's server did not return the file")
            }
            archive = file
        } catch let error as URLError {
            throw Failure.steamCmdUnavailable(error.localizedDescription)
        }
        let unpacked = folders.launcher.appending(path: "SteamCMD.new")
        try? FileManager.default.removeItem(at: unpacked)
        try FileManager.default.createDirectory(at: unpacked, withIntermediateDirectories: true)
        guard try Self.run("/usr/bin/tar", "-xzf", archive.path, "-C", unpacked.path) else {
            throw Failure.steamCmdUnavailable("the download was damaged")
        }
        guard try Self.isFromValve(unpacked.appending(path: "steamcmd")) else {
            try FileManager.default.removeItem(at: unpacked)
            throw Failure.steamCmdNotFromValve
        }
        try? FileManager.default.removeItem(at: folders.steamCmd)
        try FileManager.default.moveItem(at: unpacked, to: folders.steamCmd)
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
    func script() -> String {
        """
        #!/bin/bash
        # Written by Generals Launcher. Downloads Zero Hour (which includes Generals) from Steam.
        cd \(Self.shellQuoted(folders.steamCmd.path)) || exit 1
        clear
        echo "Download Command & Conquer Generals and Zero Hour from Steam"
        echo
        echo "Sign in with the Steam account that owns Zero Hour. Valve's SteamCMD asks for your"
        echo "password and Steam Guard code; Generals Launcher never sees them. Nothing appears"
        echo "while you type the password. That is normal."
        echo
        # Valve's first download is an Intel program that then updates itself to Apple silicon.
        if ! file steamcmd | grep -q arm64 && ! arch -x86_64 /usr/bin/true 2>/dev/null; then
            echo "SteamCMD needs Apple's Rosetta to start the first time. Installing it now."
            softwareupdate --install-rosetta || exit 1
        fi
        while true; do
            read -r -p "Steam account name (not your email or display name): " account || exit 1
            [[ "$account" =~ ^[A-Za-z0-9_.@-]+$ ]] && break
            echo "That does not look like a Steam account name."
        done
        ./steamcmd.sh +@sSteamCmdForcePlatformType windows \\
            +force_install_dir \(Self.shellQuoted(folders.downloadedGame.path)) \\
            +login "$account" +app_update \(Self.appIdentifier) validate +quit
        status=$?
        echo
        if [ $status -eq 0 ]; then
            echo "Done. Close this window and go back to Generals Launcher."
        elif [ $status -eq 8 ]; then
            echo "Steam would not download the game. If it says \\"No subscription\\" above, this"
            echo "account does not own Zero Hour: \(Self.storePage.absoluteString)"
        else
            echo "The download did not finish (SteamCMD code $status). Press Download in Generals"
            echo "Launcher to try again; it carries on from where it stopped."
        fi

        """
    }

    static func shellQuoted(_ text: String) -> String {
        "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}
