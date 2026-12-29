import LauncherCore
import SwiftUI

/// Walks a new player through setup, one page at a time.
struct SetupGuideView: View {
    @Bindable var model: LauncherModel
    @State var pageIndex = 0

    private var page: SetupGuidePage { SetupGuidePage.all[pageIndex] }
    private var isLastPage: Bool { pageIndex == SetupGuidePage.all.count - 1 }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label(page.title, systemImage: page.symbol).font(.title2.weight(.semibold))
            VStack(alignment: .leading, spacing: 10) {
                ForEach(page.lines, id: \.self) { line in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("•").foregroundStyle(.secondary)
                        Text(LocalizedStringKey(line)).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            if let command = page.command { CopyableCommand(command: command) }
            Spacer(minLength: 0)
            Divider()
            Toggle("Don’t show this when the launcher opens", isOn: $model.hidesGuideAtLaunch)
            HStack {
                Button("Close") { model.isShowingGuide = false }
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Text("\(pageIndex + 1) of \(SetupGuidePage.all.count)").foregroundStyle(.secondary)
                Button("Back") { pageIndex -= 1 }.disabled(pageIndex == 0)
                Button(isLastPage ? "Done" : "Next") {
                    if isLastPage { model.isShowingGuide = false } else { pageIndex += 1 }
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 460, height: 400)
    }
}

private struct CopyableCommand: View {
    let command: String

    var body: some View {
        HStack {
            Text(command).font(.body.monospaced()).textSelection(.enabled)
            Spacer()
            Button("Copy") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(command, forType: .string)
            }
        }
        .padding(8)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 6))
    }
}

struct SetupGuidePage {
    let title: String
    let symbol: String
    let lines: [String]
    /// A Terminal command that the last line introduces.
    var command: String?

    private static let privacySettings =
        "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Security"

    static let all = [
        SetupGuidePage(title: "What you need", symbol: "checklist", lines: [
            "Command & Conquer Generals Zero Hour on your own Steam account. It includes Generals. "
                + "[See it on Steam](\(SteamDownload.storePage.absoluteString))",
            "About 6 GB of free space.",
            "Already have the game’s files, in English? You can skip the download: close this and "
                + "click **I Have the Files**. Files from a Windows PC work.",
        ]),
        SetupGuidePage(title: "Get the game files", symbol: "arrow.down.circle", lines: [
            "Quit Steam if it is open.",
            "Type your Steam account name in the launcher. It is the name you sign in with, not your "
                + "display name or email.",
            "Click **Download from Steam**. A Terminal window opens. If macOS blocks it, click "
                + "**Open Anyway** in [Privacy & Security](\(privacySettings)).",
            "If it offers to install Rosetta, agree. Valve’s download tool needs it to start.",
        ]),
        SetupGuidePage(title: "Sign in to Steam", symbol: "lock", lines: [
            "In Terminal, type your Steam password and press Return. Nothing appears while you type.",
            "Approve the sign-in in the Steam app on your phone, or type the code Steam sends you.",
            "Your password goes only to Valve’s own program, SteamCMD. This app never sees it.",
            "Wait for **Done**. It downloads about 3 GB. If it stops, click **Download from Steam** "
                + "again and it carries on.",
        ]),
        SetupGuidePage(title: "Play", symbol: "gamecontroller", lines: [
            "Click **Generals** or **Zero Hour**. Quit a game with Command-Q.",
            "Online multiplayer is not included.",
            "If the intro looks wrong, turn on **Skip intro videos**.",
            "To see this again, click **Setup Guide** in the launcher.",
            "If a game closes by itself, paste this into Terminal to find its log:",
        ], command: "open ~/Library/Logs/'Generals Launcher'"),
    ]
}
