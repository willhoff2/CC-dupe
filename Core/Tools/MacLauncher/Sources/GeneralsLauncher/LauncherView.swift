import LauncherCore
import SwiftUI

struct LauncherView: View {
    @Bindable var model: LauncherModel

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 12) {
                ForEach(Game.allCases) { game in
                    PlayButton(game: game, isRunning: model.runningGame == game) {
                        model.play(game)
                    }
                    .disabled(!model.canPlay(game))
                }
            }
            if model.files == nil {
                GetFilesView(model: model)
            } else {
                OptionsView(model: model)
            }
        }
        .padding(20)
        .frame(width: 480)
        .task {
            // Terminal does the download, so its progress has to be read back from disk.
            while !Task.isCancelled {
                if model.files == nil { model.refresh() }
                model.refreshRunningGame()
                try? await Task.sleep(for: .seconds(2))
            }
        }
        .alert("Something went wrong", isPresented: hasError) {
            Button("OK") {}
        } message: {
            Text(model.errorMessage ?? "")
        }
    }

    private var hasError: Binding<Bool> {
        Binding(get: { model.errorMessage != nil }, set: { if !$0 { model.errorMessage = nil } })
    }
}

private struct PlayButton: View {
    let game: Game
    let isRunning: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Text(game.title).font(.title2.weight(.semibold))
                Text(isRunning ? "Running" : "Play").font(.callout)
            }
            .frame(maxWidth: .infinity, minHeight: 64)
        }
        .buttonStyle(.borderedProminent)
        .accessibilityLabel("Play \(game.title)")
    }
}

private struct OptionsView: View {
    @Bindable var model: LauncherModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Toggle("Fullscreen", isOn: $model.fullscreen)
            Toggle("Skip intro videos", isOn: $model.skipIntro)
            Picker("Detail", selection: $model.detail) {
                Text("As set in the game").tag(DetailLevel?.none)
                ForEach(DetailLevel.allCases) { level in
                    Text(level.title).tag(DetailLevel?.some(level))
                }
            }
            .fixedSize()
            Divider()
            HStack {
                Label("Game files installed", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Change…") { Task { await model.chooseFolder() } }
                    .disabled(model.isChoosingFolder)
            }
        }
    }
}

private struct GetFilesView: View {
    @Bindable var model: LauncherModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Get the game files").font(.headline)
            step(1, "Own Zero Hour on Steam. It includes Generals. "
                + "[See it on Steam](\(SteamDownload.storePage.absoluteString))")
            step(2, "Quit Steam if it is open, then press Download. A Terminal window opens.")
            step(3, "Type your Steam account name, password and Steam Guard code there. They go to "
                + "Valve’s own program, never to this app.")
            step(4, "Wait for the download, about 3 GB. The Play buttons turn on when it is done.")

            if let problem = model.filesProblem {
                Label(problem, systemImage: "exclamationmark.triangle.fill")
                    .fixedSize(horizontal: false, vertical: true)
            }
            if case .downloading(let fraction) = model.download {
                let percent = fraction.formatted(.percent.precision(.fractionLength(0)))
                ProgressView(value: fraction) {
                    Text(model.isDownloadRunning
                        ? "Downloading: \(percent)"
                        : "Stopped at \(percent). Press Download from Steam to carry on.")
                }
            }
            HStack {
                Button("Download from Steam") {
                    Task { await model.downloadFromSteam() }
                }
                .disabled(model.isPreparingDownload || model.isDownloadRunning)
                if model.isPreparingDownload { ProgressView().controlSize(.small) }
                Spacer()
                Button("I Have the Files…") { Task { await model.chooseFolder() } }
                    .disabled(model.isChoosingFolder)
            }
        }
    }

    private func step(_ number: Int, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("\(number).").monospacedDigit().foregroundStyle(.secondary)
            Text(LocalizedStringKey(text)).fixedSize(horizontal: false, vertical: true)
        }
    }
}
