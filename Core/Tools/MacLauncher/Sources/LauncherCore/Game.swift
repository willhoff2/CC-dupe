import Foundation

public enum Game: String, CaseIterable, Identifiable, Sendable {
    case generals
    case zeroHour

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .generals: "Generals"
        case .zeroHour: "Zero Hour"
        }
    }

    /// The binary's name in the app's Contents/Helpers.
    public var executableName: String {
        switch self {
        case .generals: "generals"
        case .zeroHour: "zerohour"
        }
    }

    /// The folder in ~/Library/Application Support where the game keeps saves and Options.ini.
    public var userDataFolderName: String {
        switch self {
        case .generals: "Command and Conquer Generals Data"
        case .zeroHour: "Command and Conquer Generals Zero Hour Data"
        }
    }
}
