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
            Button("Setup Guide") { model.isShowingGuide = true }.buttonStyle(.link)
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
        .sheet(isPresented: $model.isShowingGuide) { SetupGuideView(model: model) }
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
            Text("New here? The setup guide walks you through it.").foregroundStyle(.secondary)
            TextField("Steam account name", text: $model.steamAccount,
                      prompt: Text("Steam account name (not your email)"))
                .textFieldStyle(.roundedBorder)
                .autocorrectionDisabled()
                .disabled(model.isDownloadRunning)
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
                .disabled(!model.canDownload)
                if model.isPreparingDownload { ProgressView().controlSize(.small) }
                Spacer()
                Button("I Have the Files…") { Task { await model.chooseFolder() } }
                    .disabled(model.isChoosingFolder)
            }
        }
    }
}
