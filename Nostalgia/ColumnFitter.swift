import AppKit

/// Keeps the list's columns as wide as the list, each with its share of the width, so a wider or narrower window
/// changes all of them in proportion. The shares change only when the user drags a column's edge. Together they are
/// never wider than the list, which never scrolls sideways.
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
    /// The grid and Box Flow take the whole window while the list fades, and its columns stay as they are.
    var isPaused = false
    /// The width the list ends at while the inspector slides back in. The columns take it from the start: following the
    /// inspector they were a frame late, too wide for the list, and its rows lost and got back their rounded ends.
    var finalWidth: CGFloat? {
        didSet { if finalWidth != oldValue { fit() } }
    }
    /// The widths under which the columns get smaller only when all of them together don't fit. AppKit holds a column
    /// to its own minimum, so that one is lowered then, and the first is kept here with the lowered one.
    private var loweredMinimums: [ObjectIdentifier: (own: CGFloat, lowered: CGFloat)] = [:]
    /// The space around and between the columns as last measured at rest. While a column's width is changing, the table
    /// still has the places from before it, and a measure is off by the change.
    private var spacing: CGFloat = 0

    /// Takes over the table's columns, since every new table comes with AppKit's own resizing.
    func attach(to table: NSTableView) {
        if table.columnAutoresizingStyle != .noColumnAutoresizing { table.columnAutoresizingStyle = .noColumnAutoresizing }
        for column in table.tableColumns where column.resizingMask != .userResizingMask {
            column.resizingMask = .userResizingMask
        }
        if self.table !== table, let clip = table.enclosingScrollView?.contentView {
            detach()
            self.table = table
            table.enclosingScrollView?.hasHorizontalScroller = false
            table.enclosingScrollView?.horizontalScrollElasticity = .none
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
        loweredMinimums = [:]
        isDragging = false
        table = nil
    }

    private func fit() {
        guard !isPaused, !isDragging, let table else { return }
        let columns = table.tableColumns.filter { !$0.isHidden }
        let shares = ColumnShares.load()
        spacing = measuredSpacing(in: table)
        let room = room(in: table)
        resize(columns, shares: columns.map { shares[$0.title] ?? $0.width }, to: room)
        limit(columns, to: room)
    }

    /// The widest each column can be dragged: those before it stay, and those after it go down to their minimums.
    private func limit(_ columns: [NSTableColumn], to room: CGFloat) {
        guard room > 0 else { return }
        isFitting = true
        defer { isFitting = false }
        var before: CGFloat = 0
        for (index, column) in columns.enumerated() {
            let after = columns[(index + 1)...].reduce(0) { $0 + $1.minWidth }
            column.maxWidth = max(column.width, room - before - after)
            before += column.width
        }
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
        guard let clip = table.enclosingScrollView?.contentView else { return 0 }
        let now = clip.frame.width - clip.contentInsets.left - clip.contentInsets.right
        return min(now, finalWidth ?? now) - spacing
    }

    private func measuredSpacing(in table: NSTableView) -> CGFloat {
        let visible = table.tableColumns.indices.filter { !table.tableColumns[$0].isHidden }
        guard let first = visible.first, let last = visible.last else { return 0 }
        let leading = table.rect(ofColumn: first).minX
        let widths = visible.reduce(0) { $0 + table.tableColumns[$1].width }
        return table.rect(ofColumn: last).maxX + leading - widths
    }

    private func resize(_ columns: [NSTableColumn], shares: [CGFloat], to room: CGFloat) {
        guard !columns.isEmpty, room > 0 else { return }
        let widths = ColumnShares.widths(shares: shares, minimums: columns.map(minimum), room: room)
        isFitting = true
        defer { isFitting = false }
        for (column, width) in zip(columns, widths) {
            let own = minimum(of: column)
            let lowest = min(own, width)
            if column.minWidth != lowest { column.minWidth = lowest }
            loweredMinimums[ObjectIdentifier(column)] = lowest < own ? (own, lowest) : nil
            guard column.width != width else { continue }
            column.maxWidth = max(column.maxWidth, width)
            column.width = width
        }
    }

    /// The column's own minimum, also while a lower one is set on it.
    private func minimum(of column: NSTableColumn) -> CGFloat {
        guard let kept = loweredMinimums[ObjectIdentifier(column)], kept.lowered == column.minWidth else { return column.minWidth }
        return kept.own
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
    /// share the rest. When the minimums alone don't fit, all of them get smaller in proportion.
    static func widths(shares: [CGFloat], minimums: [CGFloat], room: CGFloat) -> [CGFloat] {
        let least = minimums.reduce(0, +)
        if least > room, room > 0 { return minimums.map { ($0 * room / least).rounded(.down) } }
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
