import AppKit
import ImageIO
import SwiftUI

struct GameGrid: View {
    var games: [Game]
    @Binding var selection: Set<Game.ID>
    @Binding var columnCount: Int
    /// The width the grid has with the inspector hidden. Columns are counted from it, not from the current width,
    /// so the count stays put while the inspector slides and the cards only widen or narrow.
    var finalWidth: CGFloat
    var canLaunch: Bool
    var onLaunch: (Set<Game.ID>) -> Void
    var onReveal: (Set<Game.ID>) -> Void

    private let minimumCellWidth: CGFloat = 160
    private let spacing: CGFloat = 28
    private let horizontalPadding: CGFloat = 32

    private var fittingColumns: Int {
        let available = finalWidth - horizontalPadding * 2 + spacing
        return max(1, Int(available / (minimumCellWidth + spacing)))
    }

    var body: some View {
        let columns = fittingColumns
        return ScrollViewReader { proxy in
            ScrollView {
                LazyVGrid(
                    columns: Array(repeating: GridItem(.flexible(), spacing: spacing, alignment: .top), count: columns),
                    spacing: spacing
                ) {
                    ForEach(games) { game in
                        GameGridCell(game: game, isSelected: selection.contains(game.id))
                            .id(game.id)
                            .contentShape(Rectangle())
                            .onTapGesture(count: 2) {
                                selection = [game.id]
                                onLaunch([game.id])
                            }
                            .simultaneousGesture(TapGesture().onEnded { selection = [game.id] })
                            .contextMenu {
                                Button("Play") { onLaunch([game.id]) }
                                    .disabled(!canLaunch)
                                Button("Show in Finder") { onReveal([game.id]) }
                            }
                    }
                }
                .padding(.horizontal, horizontalPadding)
                .padding(.vertical, 28)
            }
            .onChange(of: columns, initial: true) { _, columns in
                if columns != columnCount { columnCount = columns }
            }
            .onChange(of: selection) { _, selection in
                guard let id = games.first(where: { selection.contains($0.id) })?.id else { return }
                proxy.scrollTo(id)
            }
        }
    }
}

private struct GameGridCell: View {
    var game: Game
    var isSelected: Bool

    @State private var entry: GridCovers.Entry?

    private let coverHeight: CGFloat = 190

    var body: some View {
        VStack(spacing: 10) {
            coverView
                .frame(maxWidth: .infinity)
                .frame(height: coverHeight, alignment: .bottom)
                .padding(6)
                .background(
                    RoundedRectangle(cornerRadius: 8)
                        .fill(isSelected ? AnyShapeStyle(.quaternary) : AnyShapeStyle(.clear))
                )
            Text(game.title)
                .font(.callout)
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .foregroundStyle(isSelected ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(
                    RoundedRectangle(cornerRadius: 5)
                        .fill(isSelected ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.clear))
                )
        }
        .task(id: game.cover) {
            entry = await GridCovers.entry(for: game.cover)
        }
    }

    @ViewBuilder
    private var coverView: some View {
        if let image = entry?.image {
            Image(nsImage: image)
                .resizable()
                .scaledToFit()
                .shadow(color: .black.opacity(0.35), radius: 3, y: 2)
        } else {
            RoundedRectangle(cornerRadius: 6)
                .fill(.quaternary.opacity(0.45))
                .aspectRatio(0.71, contentMode: .fit)
                .overlay {
                    if entry == nil {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Image(systemName: "opticaldisc")
                            .font(.system(size: 32))
                            .foregroundStyle(.secondary)
                    }
                }
        }
    }
}

/// Thumbnails of the covers already shown in the grid, by file, kept for the session so scrolling back does not read them again.
@MainActor
private enum GridCovers {
    struct Entry {
        var image: NSImage?
    }

    private static var entries: [String: Entry] = [:]

    static func entry(for cover: String?) async -> Entry? {
        guard let cover else { return Entry(image: nil) }
        if let cached = entries[cover] { return cached }
        let thumbnail = await Task.detached(priority: .utility) {
            thumbnail(from: URL(fileURLWithPath: cover))
        }.value
        guard !Task.isCancelled else { return nil }
        let entry = Entry(image: thumbnail.map { NSImage(cgImage: $0, size: .zero) })
        entries[cover] = entry
        return entry
    }

    nonisolated private static func thumbnail(from file: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 480,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }
}
