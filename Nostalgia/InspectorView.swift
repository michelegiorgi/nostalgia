import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct InspectorView: View {
    var game: Game?
    var model: LibraryModel
    var onReveal: (Game) -> Void
    var onOpenEmulator: (Emulator) -> Void

    @State private var cover: NSImage?
    @State private var isHoveringCover = false
    @State private var isChoosingCover = false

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
                        coverView(game)
                        editable(.title, of: game, label: nil, value: game.title, font: .title3.weight(.semibold))
                        details(for: game)
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else if model.games.isEmpty {
                // An empty library has nothing to select, so there is nothing to ask for.
                Color.clear
            } else {
                ContentUnavailableView(
                    "No game selected",
                    systemImage: "sidebar.right",
                    description: Text("Select a game to see its details.")
                )
            }
        }
        .task(id: game?.cover) {
            await load(game?.cover)
        }
    }

    /// The cover takes an image dropped on it or chosen with its button. On hover, Choose Image and Look Up Again
    /// sit in its corner.
    private func coverView(_ game: Game) -> some View {
        ZStack {
            if let cover {
                Image(nsImage: cover)
                    .resizable()
                    .scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .overlay(alignment: .bottomTrailing) { coverActions(game) }
            } else {
                VStack(spacing: 8) {
                    Image(systemName: "opticaldisc")
                        .font(.system(size: 36))
                        .foregroundStyle(.secondary)
                    Text("No cover")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay(alignment: .bottomTrailing) { coverActions(game) }
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 280)
        .contentShape(Rectangle())
        .onHover { isHoveringCover = $0 }
        .dropDestination(for: URL.self) { urls, _ in
            // An image is the cover; anything else is a game dropped on the window.
            if let url = urls.first, urls.count == 1, UTType(filenameExtension: url.pathExtension)?.conforms(to: .image) == true {
                model.setCover(of: game.id, from: url)
            } else {
                model.addDropped(urls)
            }
            return true
        }
        .fileImporter(isPresented: $isChoosingCover, allowedContentTypes: [.image]) { result in
            guard case .success(let url) = result else { return }
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            model.setCover(of: game.id, from: url)
        }
    }

    private func coverActions(_ game: Game) -> some View {
        let isRefreshing = model.isRefreshing(.cover, of: game.id)
        return HStack(spacing: 6) {
            Button {
                isChoosingCover = true
            } label: {
                Image(systemName: "photo.circle.fill")
            }
            .help("Choose Image…")
            .accessibilityLabel("Choose Image…")
            if isRefreshing {
                ProgressView()
                    .controlSize(.small)
            } else {
                Button {
                    model.refresh(.cover, of: game.id)
                } label: {
                    Image(systemName: "arrow.clockwise.circle.fill")
                }
                .help("Look Up Again")
                .accessibilityLabel("Look Up Again")
            }
        }
        .buttonStyle(.plain)
        .font(.title2)
        .symbolRenderingMode(.palette)
        .foregroundStyle(.white, .black.opacity(0.55))
        .padding(8)
        .opacity(isHoveringCover || isRefreshing ? 1 : 0)
    }

    /// A value that reads as text and becomes a field when clicked, with Look Up Again after it on hover.
    private func editable(_ field: GameField, of game: Game, label: String?, value: String?, font: Font = .callout) -> some View {
        EditableValue(
            gameID: game.id,
            label: label,
            value: value,
            font: font,
            isRefreshing: model.isRefreshing(field, of: game.id),
            onCommit: { id, text in model.edit(field, of: id, to: text) },
            onRefresh: { model.refresh(field, of: game.id) }
        )
    }

    /// Two columns of equal width, in pairs: System and Year, Developer and Publisher, Genre and Last Played,
    /// File and Format, then Emulator on a row of its own.
    /// A detail that isn't known shows a dash, so each one keeps its place from game to game.
    private func details(for game: Game) -> some View {
        Grid(alignment: .topLeading, horizontalSpacing: 12, verticalSpacing: 8) {
            GridRow {
                cell("System", game.system.title)
                editable(.year, of: game, label: "Year", value: game.year.map(String.init))
            }
            GridRow {
                editable(.developer, of: game, label: "Developer", value: game.details.developer)
                editable(.publisher, of: game, label: "Publisher", value: game.details.publisher)
            }
            GridRow {
                editable(.genre, of: game, label: "Genre", value: game.details.genre)
                cell("Last Played", game.lastPlayedText)
            }
            GridRow {
                fileCell(game)
                cell("Format", game.format)
            }
            GridRow {
                emulatorCell(game.emulator)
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

    private func load(_ path: String?) async {
        guard let path else {
            cover = nil
            return
        }
        let image = await Task.detached(priority: .userInitiated) { NSImage(contentsOfFile: path) }.value
        guard !Task.isCancelled else { return }
        cover = image.flatMap { $0.isValid ? $0 : nil }
    }
}

/// Text that turns into a field in place, in the same font and without a border. Return or leaving the field saves it,
/// Escape puts the value back. A value being edited when the selection changes is saved to the game it belongs to.
private struct EditableValue: View {
    var gameID: Game.ID
    var label: String?
    var value: String?
    var font: Font
    var isRefreshing: Bool
    var onCommit: (Game.ID, String) -> Void
    var onRefresh: () -> Void

    @State private var draft = ""
    @State private var isHovering = false
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            if let label {
                Text(label)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                TextField(label ?? "Title", text: $draft, prompt: Text("—"), axis: .vertical)
                    .textFieldStyle(.plain)
                    .font(font)
                    .focused($isFocused)
                    .onSubmit { isFocused = false }
                    .onExitCommand {
                        draft = value ?? ""
                        isFocused = false
                    }
                refreshButton
                    .opacity(isHovering || isRefreshing ? 1 : 0)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onHover { isHovering = $0 }
        .onAppear { draft = value ?? "" }
        .onChange(of: value) { _, value in
            if !isFocused { draft = value ?? "" }
        }
        .onChange(of: gameID) { previous, _ in
            if isFocused { onCommit(previous, draft) }
            draft = value ?? ""
        }
        // The draft goes back to the old value at once; a saved change then arrives through `value`.
        // A year that is not a number is not saved, so the old value stays.
        .onChange(of: isFocused) { _, focused in
            guard !focused else { return }
            if draft != (value ?? "") { onCommit(gameID, draft) }
            draft = value ?? ""
        }
    }

    @ViewBuilder
    private var refreshButton: some View {
        if isRefreshing {
            ProgressView()
                .controlSize(.mini)
        } else {
            Button(action: onRefresh) {
                Image(systemName: "arrow.clockwise.circle.fill")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help("Look Up Again")
            .accessibilityLabel("Look Up Again")
        }
    }
}
