import AppKit

/// Keeps the list's columns as wide as the list, each with its share of the width, so a wider or narrower window
/// changes all of them in proportion. The shares change only when the user drags a column's edge.
@MainActor
final class ColumnFitter {
    private weak var table: NSTableView?
    private var frameObserver: NSObjectProtocol?
    private var insetsObservation: NSKeyValueObservation?
    private var observedColumns: [NSTableColumn] = []
    private var widthObservations: [NSKeyValueObservation] = []
    private var isFitting = false
    private var isDragging = false
    private var fitPending = false
    /// The grid and Cover Flow take the whole window while the list fades, and its columns stay as they are.
    var isPaused = false

    /// Takes over the table's columns, since every new table comes with AppKit's own resizing.
    func attach(to table: NSTableView) {
        if table.columnAutoresizingStyle != .noColumnAutoresizing { table.columnAutoresizingStyle = .noColumnAutoresizing }
        for column in table.tableColumns where column.resizingMask != .userResizingMask {
            column.resizingMask = .userResizingMask
        }
        if self.table !== table, let clip = table.enclosingScrollView?.contentView {
            detach()
            self.table = table
            clip.postsFrameChangedNotifications = true
            frameObserver = NotificationCenter.default.addObserver(
                forName: NSView.frameDidChangeNotification, object: clip, queue: nil
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.fit() }
            }
            // The list runs under the inspector, whose width is an inset. It changes without the frame, as back from the grid.
            insetsObservation = clip.observe(\.contentInsets) { [weak self] _, _ in
                MainActor.assumeIsolated { self?.fitSoon() }
            }
        }
        if observedColumns != table.tableColumns {
            observedColumns = table.tableColumns
            // SwiftUI's table posts no columnDidResizeNotification while an edge is dragged.
            widthObservations = observedColumns.map { column in
                column.observe(\.width) { [weak self] _, _ in
                    MainActor.assumeIsolated { self?.widthChanged() }
                }
            }
        }
        fit()
    }

    private func detach() {
        if let frameObserver { NotificationCenter.default.removeObserver(frameObserver) }
        frameObserver = nil
        insetsObservation = nil
        observedColumns = []
        widthObservations = []
        isDragging = false
        table = nil
    }

    private func fit() {
        guard !isPaused, !isDragging, let table else { return }
        let columns = table.tableColumns.filter { !$0.isHidden }
        let shares = ColumnShares.load()
        resize(columns, shares: columns.map { shares[$0.title] ?? $0.width }, to: room(in: table))
    }

    private func widthChanged() {
        guard !isFitting, !isPaused, let table else { return }
        let dragged = table.headerView?.resizedColumn ?? -1
        if table.tableColumns.indices.contains(dragged) {
            followDrag(of: dragged, in: table)
        } else {
            // SwiftUI set a width of its own.
            fitSoon()
        }
    }

    private func fitSoon() {
        guard !fitPending else { return }
        fitPending = true
        DispatchQueue.main.async { [weak self] in
            self?.fitPending = false
            self?.fit()
        }
    }

    /// The columns after the dragged one share what it leaves. Those before it stay, so its edge stays under the pointer.
    private func followDrag(of index: Int, in table: NSTableView) {
        let after = table.tableColumns[(index + 1)...].filter { !$0.isHidden }
        let before = table.tableColumns[...index].filter { !$0.isHidden }
        let shares = ColumnShares.load()
        resize(after, shares: after.map { shares[$0.title] ?? $0.width },
               to: room(in: table) - before.reduce(0) { $0 + $1.width })
        guard !isDragging else { return }
        isDragging = true
        // The header tracks the pointer in a loop of its own; the default mode comes back when the button is released.
        RunLoop.main.perform(inModes: [.default]) { [weak self] in
            MainActor.assumeIsolated { self?.dragEnded() }
        }
    }

    private func dragEnded() {
        guard isDragging, let table else { return }
        isDragging = false
        ColumnShares.save(widthsOf: table.tableColumns.filter { !$0.isHidden })
        fit()
    }

    /// The width the visible columns can have together: the list's, without its side insets and the space between columns.
    private func room(in table: NSTableView) -> CGFloat {
        let visible = table.tableColumns.indices.filter { !table.tableColumns[$0].isHidden }
        guard let first = visible.first, let last = visible.last,
              let clip = table.enclosingScrollView?.contentView
        else { return 0 }
        let leading = table.rect(ofColumn: first).minX
        let widths = visible.reduce(0) { $0 + table.tableColumns[$1].width }
        let spacing = table.rect(ofColumn: last).maxX - leading - widths
        return clip.frame.width - clip.contentInsets.left - clip.contentInsets.right - 2 * leading - spacing
    }

    private func resize(_ columns: [NSTableColumn], shares: [CGFloat], to room: CGFloat) {
        guard !columns.isEmpty, room > 0 else { return }
        let widths = ColumnShares.widths(shares: shares, minimums: columns.map(\.minWidth), room: room)
        isFitting = true
        defer { isFitting = false }
        for (column, width) in zip(columns, widths) where column.width != width { column.width = width }
    }
}

/// Each column's part of the list, by title since SwiftUI gives the columns generated identifiers. They are in points
/// of the first arrangement, so a column shown later has a fitting part next to the others.
enum ColumnShares {
    private static let key = "nostalgia.columnShares"
    static let initial: [String: CGFloat] = [
        "Year": 48, "Game": 300, "Developer": 166, "System": 122, "Publisher": 170, "Genre": 140,
        "Last Played": 110, "Emulator": 100, "Format": 72, "File": 240,
    ]

    static func reset() {
        UserDefaults.standard.removeObject(forKey: key)
    }

    static func load() -> [String: CGFloat] {
        let saved = UserDefaults.standard.dictionary(forKey: key) as? [String: Double] ?? [:]
        return initial.merging(saved.mapValues { CGFloat($0) }) { $1 }
    }

    /// The columns' widths become their shares, scaled to the sum their shares had.
    @MainActor
    static func save(widthsOf columns: [NSTableColumn]) {
        var shares = load()
        let total = columns.reduce(0) { $0 + $1.width }
        guard total > 0 else { return }
        let sum = columns.reduce(0) { $0 + (shares[$1.title] ?? $1.width) }
        for column in columns { shares[column.title] = column.width * sum / total }
        UserDefaults.standard.set(shares.mapValues(Double.init), forKey: key)
    }

    /// Whole points that add up to `room`. A column whose part is under its minimum gets the minimum, and the others
    /// share the rest. Only when the minimums alone don't fit is the sum larger.
    static func widths(shares: [CGFloat], minimums: [CGFloat], room: CGFloat) -> [CGFloat] {
        var widths = minimums
        var free = Set(shares.indices)
        while !free.isEmpty {
            let rest = room - shares.indices.filter { !free.contains($0) }.reduce(0) { $0 + minimums[$1] }
            let sum = free.reduce(0) { $0 + shares[$1] }
            guard rest > 0, sum > 0 else { break }
            let short = free.filter { shares[$0] * rest / sum < minimums[$0] }
            if short.isEmpty {
                for index in free { widths[index] = (shares[index] * rest / sum).rounded(.down) }
                if let widest = free.max(by: { (widths[$0], $1) < (widths[$1], $0) }) {
                    widths[widest] += (room - widths.reduce(0, +)).rounded(.down)
                }
                break
            }
            free.subtract(short)
        }
        return widths
    }
}
