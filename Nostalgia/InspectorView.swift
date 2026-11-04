import AppKit
import SwiftUI

struct InspectorView: View {
    var game: Game?
    var onPlay: (Game) -> Void
    var onReveal: (Game) -> Void

    @State private var facts: GameFacts?
    @State private var cover: NSImage?
    @State private var coverSource: String?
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
                        Text(facts?.title ?? game.title)
                            .font(.title3.weight(.semibold))
                            .fixedSize(horizontal: false, vertical: true)
                        details(for: game)
                        if let summary = facts?.summary {
                            Text(summary)
                                .font(.callout)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        HStack {
                            Button("Gioca") { onPlay(game) }
                                .buttonStyle(.borderedProminent)
                            Button("Mostra nel Finder") { onReveal(game) }
                        }
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                ContentUnavailableView(
                    "Nessun gioco selezionato",
                    systemImage: "sidebar.right",
                    description: Text("Seleziona un titolo per vedere la scheda.")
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
                    Text(game == nil ? "" : "Nessuna copertina")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 280)
        .overlay(alignment: .bottomTrailing) {
            if let coverSource, cover != nil {
                Text(coverSource)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(.thinMaterial, in: Capsule())
                    .padding(10)
            }
        }
    }

    @ViewBuilder
    private func details(for game: Game) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            row("Sistema", game.system.title)
            row("Formato", game.format)
            row("File", game.fileName)
            if let developer = facts?.developer { row("Sviluppatore", developer) }
            if let publisher = facts?.publisher { row("Editore", publisher) }
            if let genre = facts?.genre { row("Genere", genre) }
            if let released = facts?.released { row("Uscita", released) }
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
        facts = nil
        cover = nil
        coverSource = nil
        guard let game else {
            isLoadingCover = false
            return
        }
        isLoadingCover = true
        let loaded = await Task.detached(priority: .userInitiated) {
            GameCatalog.lookup(game)
        }.value
        guard !Task.isCancelled else { return }
        facts = loaded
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
        coverSource = payload.source
        isLoadingCover = false
    }
}
