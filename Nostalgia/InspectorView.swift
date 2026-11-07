import AppKit
import SwiftUI

struct InspectorView: View {
    var game: Game?
    var onReveal: (Game) -> Void
    var onOpenEmulator: (Emulator) -> Void

    @State private var cover: NSImage?
    @State private var isLoadingCover = false

    var body: some View {
        HStack(spacing: 0) {
            Divider()
                .ignoresSafeArea(edges: .vertical)
            inspectorContent
        }
    }

    private var inspectorContent: some View {
        Group {
            if let game {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        coverView
                        Text(game.title)
                            .font(.title3.weight(.semibold))
                            .fixedSize(horizontal: false, vertical: true)
                        details(for: game)
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                ContentUnavailableView(
                    "No game selected",
                    systemImage: "sidebar.right",
                    description: Text("Select a game to see its details.")
                )
            }
        }
        .task(id: game?.id) {
            await load(game)
        }
    }

    private var coverView: some View {
        ZStack {
            if let cover {
                Image(nsImage: cover)
                    .resizable()
                    .scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: 8))
            } else if isLoadingCover {
                ProgressView()
                    .controlSize(.small)
            } else {
                VStack(spacing: 8) {
                    Image(systemName: "opticaldisc")
                        .font(.system(size: 36))
                        .foregroundStyle(.secondary)
                    Text(game == nil ? "" : "No cover")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 280)
    }

    /// Two columns of equal width, in pairs: System and Year, Developer and Publisher, Genre and Last Played,
    /// File and Format, then Emulator on a row of its own.
    /// A detail that isn't known shows a dash, so each one keeps its place from game to game.
    private func details(for game: Game) -> some View {
        Grid(alignment: .topLeading, horizontalSpacing: 12, verticalSpacing: 8) {
            GridRow {
                cell("System", game.system.title)
                cell("Year", game.year.map(String.init))
            }
            GridRow {
                cell("Developer", game.details.developer)
                cell("Publisher", game.details.publisher)
            }
            GridRow {
                cell("Genre", game.details.genre)
                cell("Last Played", game.lastPlayedText)
            }
            GridRow {
                fileCell(game)
                cell("Format", game.format)
            }
            GridRow {
                emulatorCell(game.system.emulator)
                Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
            }
        }
    }

    private func cell(_ label: String, _ value: String?) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value ?? "—")
                .font(.callout)
                .foregroundStyle(value == nil ? .secondary : .primary)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// The file name with Show in Finder right after it, as Safari's downloads list does.
    private func fileCell(_ game: Game) -> some View {
        actionCell("File", game.fileName, symbol: "magnifyingglass.circle.fill", help: "Show in Finder") {
            onReveal(game)
        }
    }

    /// The emulator's name with a button that opens it alone, without a game.
    /// A command-line emulator has nothing to show without a game, so it gets no button.
    @ViewBuilder
    private func emulatorCell(_ emulator: Emulator) -> some View {
        if emulator.isCommandLine {
            cell("Emulator", emulator.displayName)
        } else {
            emulatorButtonCell(emulator)
        }
    }

    private func emulatorButtonCell(_ emulator: Emulator) -> some View {
        actionCell(
            "Emulator",
            emulator.displayName,
            symbol: "arrow.up.forward.circle.fill",
            help: "Open \(emulator.displayName)"
        ) {
            onOpenEmulator(emulator)
        }
    }

    /// A detail with a small secondary icon right after its value, which runs `action`.
    private func actionCell(
        _ label: String,
        _ value: String,
        symbol: String,
        help: String,
        action: @escaping () -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(value)
                    .font(.callout)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                Button(action: action) {
                    Image(systemName: symbol)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help(help)
                .accessibilityLabel(help)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func load(_ game: Game?) async {
        cover = nil
        guard let game else {
            isLoadingCover = false
            return
        }
        isLoadingCover = true
        let loaded = await Task.detached(priority: .userInitiated) {
            await GameCatalog.lookup(game)
        }.value
        guard !Task.isCancelled else { return }
        guard let payload = await CoverStore.load(loaded) else {
            guard !Task.isCancelled else { return }
            isLoadingCover = false
            return
        }
        guard !Task.isCancelled, let image = NSImage(data: payload.data), image.isValid else {
            isLoadingCover = false
            return
        }
        cover = image
        isLoadingCover = false
    }
}
