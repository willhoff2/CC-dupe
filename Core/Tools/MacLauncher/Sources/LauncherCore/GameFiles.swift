import Foundation

/// Where each game's archives are. Steam's Zero Hour holds the base game in `ZH_Generals`.
public struct GameFiles: Equatable, Sendable {
    public let generals: URL
    public let zeroHour: URL?

    public func folder(for game: Game) -> URL? {
        switch game {
        case .generals: generals
        case .zeroHour: zeroHour
        }
    }

    static let baseGameFolderName = "ZH_Generals"
    static let generalsArchives = [
        "Audio.big", "English.big", "INI.big", "Maps.big", "Music.big", "Speech.big", "Terrain.big",
        "Textures.big", "W3D.big", "Window.big",
    ]
    static let zeroHourArchives = [
        "AudioZH.big", "EnglishZH.big", "INIZH.big", "MapsZH.big", "MusicZH.big", "SpeechZH.big",
        "TerrainZH.big", "TexturesZH.big", "W3DZH.big", "WindowZH.big",
    ]

    public enum Problem: Error, Equatable {
        case notAGameFolder
        case missingArchives([String])
        case zeroHourWithoutGenerals
        case pathTooLong
    }

    /// Finds the games in a folder: Steam's Zero Hour, or the base game on its own.
    public static func find(in folder: URL) throws(Problem) -> GameFiles {
        // The engine copies its folder into a 260-byte buffer (_MAX_PATH), executable name included.
        guard folder.path.utf8.count + baseGameFolderName.utf8.count + 16 < 260 else {
            throw .pathTooLong
        }
        let missingZeroHour = missing(zeroHourArchives, in: folder)
        if missingZeroHour.count == zeroHourArchives.count {
            let missingGenerals = missing(generalsArchives, in: folder)
            guard missingGenerals.count < generalsArchives.count else { throw .notAGameFolder }
            guard missingGenerals.isEmpty else { throw .missingArchives(missingGenerals) }
            return GameFiles(generals: folder, zeroHour: nil)
        }
        guard missingZeroHour.isEmpty else { throw .missingArchives(missingZeroHour) }

        let baseGame = folder.appending(path: baseGameFolderName, directoryHint: .isDirectory)
        let missingGenerals = missing(generalsArchives, in: baseGame)
        guard missingGenerals.count < generalsArchives.count else { throw .zeroHourWithoutGenerals }
        guard missingGenerals.isEmpty else { throw .missingArchives(missingGenerals) }
        return GameFiles(generals: baseGame, zeroHour: folder)
    }

    private static func missing(_ archives: [String], in folder: URL) -> [String] {
        let present = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        let presentLowercased = Set(present.map { $0.lowercased() })
        return archives.filter { !presentLowercased.contains($0.lowercased()) }
    }
}
