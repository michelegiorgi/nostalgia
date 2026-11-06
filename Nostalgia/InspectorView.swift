import AppKit
import SwiftUI

struct InspectorView: View {
    var game: Game?
    var onReveal: (Game) -> Void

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
                        Button("Show in Finder") { onReveal(game) }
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
            RoundedRectangle(cornerRadius: 10)
                .fill(.quaternary.opacity(0.45))
            if let cover {
                Image(nsImage: cover)
                    .resizable()
                    .scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .padding(8)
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

    @ViewBuilder
    private func details(for game: Game) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            row("System", game.system.title)
            row("Format", game.format)
            row("File", game.fileName)
            if let developer = game.details.developer { row("Developer", developer) }
            if let publisher = game.details.publisher { row("Publisher", publisher) }
            if let year = game.year { row("Released", String(year)) }
        }
    }

    private func row(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.callout)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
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
