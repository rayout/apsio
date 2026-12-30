import Foundation

/// A virtual index for Home. Widget slots never enter Layout.contents. All
/// editing commands translate a display index back to the original app list.
struct GridProjection {
    let columns: Int
    let rows: Int
    private let dividers: Set<Int>
    private(set) var widgets: [GridWidget] = []
    private(set) var occupied = Set<Int>()
    private(set) var items: [String] = []
    var capacity: Int { columns * rows }
    static func placeholder(_ id: String) -> Bool { id.hasPrefix("gap:apsio:") }

    init(items original: [String], widgets saved: [GridWidget], columns: Int, rows: Int,
         dividers: Set<Int> = []) {
        self.columns = columns
        self.rows = rows
        self.dividers = dividers
        // Honor all saved positions that still fit before relocating others.
        var relocated: [GridWidget] = []
        for tile in saved {
            if fits(tile) { place(tile) } else { relocated.append(tile) }
        }
        for tile in relocated {
            // At most saved.count pages can already have an occupied cell.
            for offset in 0...saved.count {
                let page = (tile.page + offset) % 1000
                if let free = nearest(tile, on: page) { place(free); break }
            }
        }
        guard let last = occupied.max() else { items = original; return }
        items.reserveCapacity(max(last + 1, original.count + occupied.count))
        var source = 0
        while items.count <= last || source < original.count {
            if source == original.count || occupied.contains(items.count) {
                items.append("gap:apsio:\(items.count)")
            } else {
                items.append(original[source])
                source += 1
            }
        }
    }

    private func cells(_ tile: GridWidget) -> [Int] {
        let start = tile.page * capacity + tile.row * columns + tile.column
        return (0..<tile.kind.height).flatMap { row in
            (0..<tile.kind.width).map { start + row * columns + $0 }
        }
    }

    private mutating func place(_ tile: GridWidget) {
        occupied.formUnion(cells(tile))
        widgets.append(tile)
    }

    func fits(_ tile: GridWidget, excluding id: UUID? = nil) -> Bool {
        guard tile.valid, tile.row + tile.kind.height <= rows,
              tile.column + tile.kind.width <= columns else { return false }
        // A 2×2 month can span a divider, but leave a place for its title
        // even on a page filled with multiple adjacent calendars.
        if tile.kind == .calendar, dividers.contains(tile.page * rows + tile.row + 1) {
            let crossing = widgets.filter {
                $0.id != id && $0.kind == .calendar && $0.row == tile.row && $0.page == tile.page
            }
            if (crossing.count + 1) * tile.kind.width >= columns { return false }
        }
        let ignored = id.flatMap { key in widgets.first { $0.id == key } }.map(cells) ?? []
        return cells(tile).allSatisfy { !occupied.contains($0) || ignored.contains($0) }
    }

    func nearest(_ tile: GridWidget, on page: Int) -> GridWidget? {
        var best: GridWidget?
        var bestDistance = Int.max
        for row in 0..<rows {
            for column in 0..<columns {
                let distance = abs(tile.column - column) + abs(tile.row - row)
                guard distance < bestDistance else { continue }
                var choice = tile
                choice.page = page
                choice.column = column
                choice.row = row
                guard fits(choice) else { continue }
                if distance == 0 { return choice }
                best = choice
                bestDistance = distance
            }
        }
        return best
    }

    func originalIndex(_ displayIndex: Int) -> Int? {
        guard displayIndex >= 0, !occupied.contains(displayIndex) else { return nil }
        return displayIndex - occupied.reduce(0) { $0 + ($1 < displayIndex ? 1 : 0) }
    }
}

@MainActor
extension Session {
    func rebuildGridProjection() {
        guard preferences.elements.widgets, let tiles = layout.gridWidgets, !tiles.isEmpty else {
            homeProjection = nil
            return
        }
        homeProjection = GridProjection(items: homeOrder, widgets: tiles, columns: preferences.desktop.columns,
                                        rows: preferences.desktop.rows, dividers: Set((layout.rowTitles?[Layout.home] ?? [:]).keys))
    }

    var pageWidgets: [GridWidget] {
        guard atHome else { return [] }
        return homeProjection?.widgets.filter { $0.page == page } ?? []
    }

    private func proposedWidget(_ kind: GridWidget.Kind, at localSlot: Int?) -> GridWidget? {
        guard atHome, !readOnly, !modal, preferences.elements.widgets else { return nil }
        let projection = homeProjection ?? GridProjection(items: [], widgets: [], columns: columns, rows: rows)
        let slot = localSlot ?? (columns - kind.width)
        guard (0..<pageSize).contains(slot), projection.widgets.count < GridWidget.limit,
              let tile = projection.nearest(.init(kind: kind, page: page, row: slot / columns,
                                                  column: slot % columns), on: page) else {
            notice = Notice(key: .tileNoSpace)
            return nil
        }
        return tile
    }

    func beginGridNote(at slot: Int? = nil) {
        guard let tile = proposedWidget(.note, at: slot) else { return }
        begin(.tileNote(tile.id, inserting: tile))
    }

    @discardableResult
    func addGridWidget(_ kind: GridWidget.Kind, at localSlot: Int? = nil) -> UUID? {
        guard let tile = proposedWidget(kind, at: localSlot),
              commit({ $0.gridWidgets = ($0.gridWidgets ?? []) + [tile] }) else { return nil }
        return tile.id
    }

    @discardableResult
    func moveGridWidget(_ id: UUID, to targetPage: Int, row: Int, column: Int) -> Bool {
        guard atHome, !readOnly, !modal, preferences.elements.widgets, let projection = homeProjection,
              let index = layout.gridWidgets?.firstIndex(where: { $0.id == id }),
              var tile = layout.gridWidgets?[index], (0..<pageCount).contains(targetPage) else { return false }
        tile.page = targetPage
        tile.column = max(0, min(column, columns - tile.kind.width))
        tile.row = max(0, min(row, rows - tile.kind.height))
        if !projection.fits(tile, excluding: id) {
            guard targetPage != page, let free = projection.nearest(tile, on: targetPage) else {
                notice = Notice(key: .tileNoSpace)
                return false
            }
            tile = free
        }
        guard commit({ $0.gridWidgets?[index] = tile }) else { return false }
        showPage(targetPage)
        return true
    }

    func removeGridWidget(_ id: UUID) {
        guard atHome, !modal, !readOnly else { return }
        commit {
            $0.gridWidgets?.removeAll { $0.id == id }
            if $0.gridWidgets?.isEmpty == true { $0.gridWidgets = nil }
        }
    }
}
