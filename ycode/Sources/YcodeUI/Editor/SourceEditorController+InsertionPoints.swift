import AppKit
import YcodeIDECore

/// Several insertion points (P-061, `specs/ide/parity-inventory.md`):
/// ⌃⇧-click adds one, the status bar reads "3 selected ranges", typing and
/// deleting edit at each (`SourceTextView.editEachSelection`), and ⌘Z
/// undoes a typed run as one step with the insertion points back
/// (TextUndoHistories.swift).
extension SourceTextView {
    /// ⌃⇧-click: an insertion point at the click, added to the selections;
    /// false for any other click. AppKit offers a Control-click to the
    /// contextual menu first (`menu(for:)`, which may see it as a right
    /// mouse-down) and then, with no menu, to `mouseDown(with:)`; a ⌃⇧
    /// right mouse-down comes here too (`rightMouseDown(with:)`). Adding
    /// the same point twice keeps one.
    func addInsertionPoint(for event: NSEvent) -> Bool {
        let m = event.modifierFlags.intersection([.control, .shift, .option, .command])
        guard event.type == .leftMouseDown || event.type == .rightMouseDown, m == [.control, .shift],
              let owner, owner.fileURL != nil, isEditable else { return false }
        // The same click reaches `menu(for:)` and then `mouseDown(with:)`:
        // it adds (or removes) one insertion point, once.
        let id = HandledClick(time: event.timestamp, number: event.eventNumber, window: event.windowNumber)
        if Self.handledClick == id { return true }
        Self.handledClick = id
        let offset = characterIndexForInsertion(at: convert(event.locationInWindow, from: nil))
        owner.addInsertionPoint(at: offset)
        return true
    }
}

/// A mouse-down already turned into an insertion point.
struct HandledClick: Equatable {
    var time: TimeInterval
    var number: Int
    var window: Int
}

extension SourceTextView {
    static var handledClick: HandledClick?
}

extension SourceEditorController {
    /// Adds an insertion point at `offset` to the selections (it becomes
    /// the primary one); on an insertion point already there, removes it
    /// unless it is the only selection (`editor-depth-observed.md` §8).
    public func addInsertionPoint(at offset: Int) {
        _ = view
        let len = (textView.string as NSString).length
        let o = min(max(0, offset), len)
        let caret = NSRange(location: o, length: 0)
        let current = selectionRanges
        if current.contains(caret) {
            guard current.count > 1 else { return }
            let rest = current.filter { $0 != caret }
            let primary = textView.selectedRange()
            if rest.count == 1 { clearMultipleSelection(); textView.setSelectedRange(rest[0]) } else {
                textView.setMultipleRanges(rest, primary: rest.contains(primary) ? primary : rest.last)
            }
            return
        }
        // A click inside a selection keeps that selection.
        if let inside = current.first(where: { $0.length > 0 && o > $0.location && o < NSMaxRange($0) }) {
            if current.count > 1 { textView.setMultipleRanges(current, primary: inside) }
            return
        }
        let all = current.contains(caret) ? current : current + [caret]
        textView.setMultipleRanges(all, primary: caret)
        if all.count == 1 { textView.setSelectedRange(caret) }
    }

    /// An arrow key with several insertion points: every one moves
    /// (`editor-depth-observed.md` §8); a selection collapses to its edge
    /// on ← and →; ones that meet merge. False with one selection.
    func moveEachInsertionPoint(_ direction: ArrowDirection) -> Bool {
        let ranges = textView.multipleRanges
        guard ranges.count > 1 else { return false }
        let ns = textView.string as NSString
        let len = ns.length
        let vertical = direction == .up || direction == .down
        // ↑ and ↓ keep each point's x, as one caret keeps its goal column:
        // the x it had when vertical moves began (a shorter or empty line
        // on the way does not pull it to column 1).
        var goals: [Int: CGFloat] = [:]
        var clamped: Set<Int> = []   // points that ran into the document's start or end
        if vertical, let g = textView.insertionPointGoals, g.ranges == ranges {
            for (r, x) in zip(g.ranges, g.xs) { goals[r.location] = x }
        }
        func moved(_ r: NSRange) -> NSRange {
            switch direction {
            case .left:
                if r.length > 0 { return NSRange(location: r.location, length: 0) }
                return NSRange(location: r.location > 0 ? ns.rangeOfComposedCharacterSequence(at: r.location - 1).location : 0, length: 0)
            case .right:
                if r.length > 0 { return NSRange(location: NSMaxRange(r), length: 0) }
                return NSRange(location: r.location < len ? NSMaxRange(ns.rangeOfComposedCharacterSequence(at: r.location)) : len, length: 0)
            case .up, .down:
                let from = direction == .up ? r.location : NSMaxRange(r)
                guard let c = textView.caretRect(at: from) else { return NSRange(location: from, length: 0) }
                let y = direction == .up ? c.minY - c.height / 2 : c.maxY + c.height / 2
                if y < textView.textContainerOrigin.y { clamped.insert(r.location); return NSRange(location: 0, length: 0) }
                let o = textView.characterIndexForInsertion(at: NSPoint(x: goals[r.location] ?? c.minX, y: y))
                if direction == .down, o <= from { clamped.insert(r.location); return NSRange(location: len, length: 0) }
                return NSRange(location: min(max(0, o), len), length: 0)
            }
        }
        // Each point's goal x: kept from before, else where it is now.
        var goalOf: [Int: CGFloat] = [:]
        if vertical {
            for r in ranges {
                let from = direction == .up ? r.location : NSMaxRange(r)
                goalOf[r.location] = goals[r.location] ?? textView.caretRect(at: from)?.minX
            }
        }
        let primary = moved(textView.selectedRange())
        var unique: [NSRange] = []
        var xs: [CGFloat] = []
        for r in ranges {
            let m = moved(r)
            if unique.contains(m) { continue }   // points that meet merge (the first keeps its x)
            unique.append(m)
            // A point stopped at the document's start or end takes its new
            // place as its column, so it does not land on its neighbour later.
            xs.append(clamped.contains(r.location) ? textView.caretRect(at: m.location)?.minX ?? 0 : goalOf[r.location] ?? 0)
        }
        let order = unique.indices.sorted { unique[$0].location < unique[$1].location }
        unique = order.map { unique[$0] }
        xs = order.map { xs[$0] }
        if unique.count == 1 { clearMultipleSelection(); textView.setSelectedRange(unique[0]) } else {
            textView.setMultipleRanges(unique, primary: primary)
            if vertical, textView.multipleRanges == unique { textView.insertionPointGoals = (unique, xs) }
        }
        textView.scrollRangeToVisible(primary)
        return true
    }

    enum ArrowDirection { case left, right, up, down }

    /// The number of selections or insertion points (1: the ordinary one).
    public var selectionCount: Int { max(1, textView.multipleRanges.count) }

    /// The status bar's position text: "Line: 12  Col: 8", or "3 selected
    /// ranges" with several (`EditorPositionText`).
    public var positionText: String {
        let p = caretPosition
        return EditorPositionText.text(line: p.line + 1, column: p.character + 1, selections: selectionCount)
    }

    /// The number of selections changed: the status bar follows.
    func selectionCountChanged() {
        guard let url = fileURL else { return }
        onSelectionChange?(url, caretPosition)
    }
}
