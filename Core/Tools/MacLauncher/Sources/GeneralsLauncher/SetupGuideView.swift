import LauncherCore
import SwiftUI

/// Walks a new player from no files to playing. Each page has the controls for its own step.
struct SetupGuideView: View {
    enum Page { case start, download, signIn, play }

    @Bindable var model: LauncherModel
    @State var page = Page.start

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            switch page {
            case .start: StartPage(model: model) { page = .download }
            case .download: DownloadPage(model: model, openTerminal: openTerminal)
            case .signIn: SignInPage(model: model, openTerminal: openTerminal)
            case .play: PlayPage(model: model)
            }
            Spacer(minLength: 0)
            Divider()
            HStack {
                Toggle("Don’t show this when the launcher opens", isOn: $model.hidesGuideAtLaunch)
                Spacer()
                if let previous { Button("Back") { page = previous } }
                Button("Close") { model.isShowingGuide = false }.keyboardShortcut(.cancelAction)
            }
        }
        .padding(20)
        .frame(width: 500, height: 480)
        .onAppear { if model.files != nil { page = .play } }
        .onChange(of: model.files) { _, files in if files != nil { page = .play } }
        .errorAlert(model, isActive: true)
    }

    private var previous: Page? {
        switch page {
        case .start: nil
        case .download: .start
        case .signIn: .download
        case .play: model.files == nil ? .start : nil
        }
    }

    private func openTerminal() {
        Task { if await model.downloadFromSteam() { page = .signIn } }
    }
}

private struct StartPage: View {
    let model: LauncherModel
    let download: () -> Void

    var body: some View {
        Text("First, the game files").font(.title2.weight(.semibold))
        Text("The launcher doesn’t come with the games. Where should it get them?")
            .foregroundStyle(.secondary)
        ChoiceButton(title: "Download from Steam", symbol: "arrow.down.circle",
                     detail: "You own Zero Hour on Steam. It includes Generals. About 3 GB, and "
                         + "6 GB of free space.",
                     action: download)
        ChoiceButton(title: "I already have the files", symbol: "folder",
                     detail: "Choose your Zero Hour folder. One from a Windows PC works, if the game "
                         + "is in English.") {
            Task { await model.chooseFolder() }
        }
        .disabled(model.isChoosingFolder)
        Link("Don’t own it yet? See Zero Hour on Steam", destination: SteamDownload.storePage)
    }
}

private struct ChoiceButton: View {
    let title: String
    let symbol: String
    let detail: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: symbol).font(.title).frame(width: 36)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.headline)
                    Text(detail).foregroundStyle(.secondary).multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").foregroundStyle(.secondary)
            }
            .padding(12)
            .contentShape(Rectangle())
            .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
    }
}

private struct DownloadPage: View {
    @Bindable var model: LauncherModel
    let openTerminal: () -> Void

    var body: some View {
        Text("Download from Steam").font(.title2.weight(.semibold))
        Text("What name do you sign in to Steam with?")
        TextField("Steam account name", text: $model.steamAccount, prompt: Text("Steam account name"))
            .textFieldStyle(.roundedBorder)
            .autocorrectionDisabled()
            .onSubmit { if model.canDownload { openTerminal() } }
        Text("Not your display name. Not sure? In Steam, it’s at the top of Account Details.")
            .font(.callout).foregroundStyle(.secondary)
        Text("Quit Steam first if it’s open. Next, a Terminal window opens and Valve’s own download "
            + "tool asks for your password there, so this app never sees it.")
            .fixedSize(horizontal: false, vertical: true)
        HStack {
            Button("Open Terminal and Continue", action: openTerminal)
                .keyboardShortcut(.defaultAction)
                .controlSize(.large)
                .disabled(!model.canDownload)
            if model.isPreparingDownload { ProgressView().controlSize(.small) }
        }
    }
}

private struct SignInPage: View {
    let model: LauncherModel
    let openTerminal: () -> Void

    var body: some View {
        Text("Now switch to the Terminal window").font(.title2.weight(.semibold))
        Text("It can take a minute to get ready. Then answer what it asks:").foregroundStyle(.secondary)
        Grid(alignment: .topLeading, horizontalSpacing: 14, verticalSpacing: 12) {
            GridRow {
                Text("When it says")
                Text("Do this")
            }
            .font(.callout).foregroundStyle(.secondary)
            answer(["password:"], "Type your Steam password and press Return. **It stays blank while "
                + "you type.** That’s normal.")
            answer(["confirm the login", "in the Steam Mobile app"],
                   "Open the Steam app on your phone and approve.")
            answer(["Steam Guard code:", "Two-factor code:"],
                   "Type the code from your email or the Steam app, and press Return.")
        }
        if let problem = model.filesProblem {
            Text(problem).fixedSize(horizontal: false, vertical: true)
        }
        StatusCard(stage: model.downloadStage, openTerminal: openTerminal)
    }

    private func answer(_ prompts: [String], _ action: String) -> some View {
        GridRow {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(prompts, id: \.self) { Text($0) }
            }
            .font(.callout.monospaced())
            .foregroundStyle(.white)
            .padding(6)
            .background(.black, in: RoundedRectangle(cornerRadius: 5))
            Text(LocalizedStringKey(action)).fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct StatusCard: View {
    let stage: DownloadStage
    let openTerminal: () -> Void

    private static let privacySettings =
        URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Security")!

    var body: some View {
        Group {
            switch stage {
            case .signingIn: waiting("Waiting for you to sign in, in Terminal…")
            case .checking: waiting("Downloaded. Checking the files…")
            case .downloading(let fraction):
                ProgressView(value: fraction) {
                    Text("Downloading: \(percent(fraction)). You can leave this open.")
                }
            case .stopped(let fraction):
                reopen("The download stopped at \(percent(fraction)). It carries on from there.")
            case .notRunning:
                VStack(alignment: .leading, spacing: 6) {
                    reopen("Nothing is running in Terminal.")
                    Link("Did macOS block it? Click Open Anyway in Privacy & Security",
                         destination: Self.privacySettings).font(.callout)
                }
            case .ready: Label("The game files are ready.", systemImage: "checkmark.circle.fill")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
    }

    private func waiting(_ text: String) -> some View {
        HStack(spacing: 8) {
            ProgressView().controlSize(.small)
            Text(text)
        }
    }

    private func reopen(_ text: String) -> some View {
        HStack {
            Text(text)
            Spacer()
            Button("Open Terminal Again", action: openTerminal)
        }
    }

    private func percent(_ fraction: Double) -> String {
        fraction.formatted(.percent.precision(.fractionLength(0)))
    }
}

private struct PlayPage: View {
    let model: LauncherModel

    var body: some View {
        Label("You’re ready to play", systemImage: "checkmark.circle.fill")
            .font(.title2.weight(.semibold))
        HStack(spacing: 12) {
            ForEach(Game.allCases) { game in
                PlayButton(game: game, isRunning: model.runningGame == game) {
                    model.isShowingGuide = false
                    model.play(game)
                }
                .disabled(!model.canPlay(game))
            }
        }
        Text("Press Command-Q to quit a game. Online multiplayer is not included.")
        Text("If a game closes by itself, paste this into Terminal to find its log:")
        CopyableCommand(command: "open ~/Library/Logs/'Generals Launcher'")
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
