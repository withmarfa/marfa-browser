import Foundation

/// The items a person selected in a list.
///
/// A selection holds item IDs and never positions, so rows inserted or removed elsewhere in the list leave it alone. The
/// position of the item last clicked is only a hint to the next range or arrow key, checked against the list before it
/// is used.
struct ListSelection: Equatable, Sendable {
    private(set) var ids: Set<String> = []
    private(set) var anchor: String?
    private var anchorHint: Int?
    /// The end of the selection a key moves, which is the anchor until a range grows.
    private var cursor: String?
    private var cursorHint: Int?
    /// Where the keys go on from after the selection was cleared in place, so the next arrow moves from that row.
    private var resume: String?
    private var resumeHint: Int?

    var count: Int { ids.count }
    var isEmpty: Bool { ids.isEmpty }

    func contains(_ id: String) -> Bool { ids.contains(id) }

    /// Selects this item alone.
    mutating func select(only id: String, at index: Int) {
        resume = nil
        resumeHint = nil
        ids = [id]
        anchor = id
        anchorHint = index
        cursor = id
        cursorHint = index
    }

    /// Adds the item to the selection or takes it out.
    mutating func toggle(_ id: String, at index: Int) {
        if ids.remove(id) == nil {
            ids.insert(id)
            anchor = id
            anchorHint = index
            cursor = id
            cursorHint = index
        } else {
            forgetPosition(of: id)
        }
    }

    /// Selects every item from the one last clicked to `index`, and nothing else.
    ///
    /// With no item last clicked, or one the list no longer holds near where it was, this selects the item at `index`
    /// alone.
    mutating func extend(to index: Int, count: Int, idAt: (Int) -> String?) {
        guard let target = idAt(index) else { return }
        guard let from = anchorIndex(count: count, idAt: idAt), let anchor else {
            select(only: target, at: index)
            return
        }
        let range = min(from, index)...max(from, index)
        ids = Set(range.compactMap(idAt))
        self.anchor = anchor
        anchorHint = from
        cursor = target
        cursorHint = index
    }

    /// Selects every item in the list.
    mutating func selectAll(count: Int, idAt: (Int) -> String?) {
        ids = Set((0..<count).compactMap(idAt))
        if anchor == nil, let first = idAt(0) {
            anchor = first
            anchorHint = 0
            cursor = first
            cursorHint = 0
        }
    }

    /// Moves the selection by `delta` rows from the one last clicked, and returns where it moved to.
    ///
    /// With nothing selected, a move down selects the first row and a move up the last. With `extending`, the
    /// selection grows to the new row instead of moving.
    @discardableResult
    mutating func move(by delta: Int, extending: Bool, count: Int, idAt: (Int) -> String?) -> Int? {
        guard count > 0 else { return nil }
        let current = cursorIndex(count: count, idAt: idAt)
        let target: Int
        if let current {
            target = min(max(current + delta, 0), count - 1)
        } else {
            target = delta >= 0 ? 0 : count - 1
        }
        return move(to: target, extending: extending, count: count, idAt: idAt)
    }

    /// Moves the selection to the row at `target`, or grows it there with `extending`, and returns where it moved to.
    @discardableResult
    mutating func move(to target: Int, extending: Bool, count: Int, idAt: (Int) -> String?) -> Int? {
        guard let id = idAt(target) else { return nil }
        if extending, cursorIndex(count: count, idAt: idAt) != nil {
            extend(to: target, count: count, idAt: idAt)
        } else {
            select(only: id, at: target)
        }
        return target
    }

    /// Selects nothing.
    ///
    /// With `keepingPlace`, the next key moves on from the row the keys were at, as after Escape.
    mutating func clear(keepingPlace: Bool = false) {
        resume = keepingPlace ? cursor : nil
        resumeHint = keepingPlace ? cursorHint : nil
        ids = []
        anchor = nil
        anchorHint = nil
        cursor = nil
        cursorHint = nil
    }

    /// Takes items out of the selection, such as the ones an action has just moved elsewhere.
    mutating func remove(_ gone: some Sequence<String>) {
        for id in gone {
            ids.remove(id)
            forgetPosition(of: id)
        }
    }

    private mutating func forgetPosition(of id: String) {
        if anchor == id {
            anchor = nil
            anchorHint = nil
        }
        if cursor == id {
            cursor = nil
            cursorHint = nil
        }
    }

    /// Where `id` is now when it is the item last clicked or the end a key moves, or `nil` otherwise.
    func index(of id: String, count: Int, idAt: (Int) -> String?) -> Int? {
        if cursor == id { return cursorIndex(count: count, idAt: idAt) }
        if anchor == id { return anchorIndex(count: count, idAt: idAt) }
        return nil
    }

    /// Where the end a key moves is now, or `nil` when the list no longer holds it near where it was.
    func cursorIndex(count: Int, idAt: (Int) -> String?) -> Int? {
        guard let cursor, let hint = cursorHint else { return nil }
        return Self.locate(cursor, near: hint, count: count, idAt: idAt)
    }

    /// Where the keys go on from when nothing is selected: the row the selection was cleared at, or `nil`.
    func resumeIndex(count: Int, idAt: (Int) -> String?) -> Int? {
        guard ids.isEmpty, let resume, let hint = resumeHint else { return nil }
        return Self.locate(resume, near: hint, count: count, idAt: idAt)
    }

    /// Where the item last clicked is now, or `nil` when the list no longer holds it near where it was.
    func anchorIndex(count: Int, idAt: (Int) -> String?) -> Int? {
        guard let anchor, let hint = anchorHint else { return nil }
        return Self.locate(anchor, near: hint, count: count, idAt: idAt)
    }

    /// The position of `id`, looked for outward from `hint` and no further than `radius` rows, so a list of any size
    /// costs the same.
    static func locate(_ id: String, near hint: Int, count: Int, radius: Int = 1_000, idAt: (Int) -> String?) -> Int? {
        guard count > 0 else { return nil }
        let start = min(max(hint, 0), count - 1)
        if idAt(start) == id { return start }
        for offset in 1...max(1, radius) {
            let below = start - offset
            let above = start + offset
            if below < 0, above >= count { return nil }
            if below >= 0, idAt(below) == id { return below }
            if above < count, idAt(above) == id { return above }
        }
        return nil
    }
}
