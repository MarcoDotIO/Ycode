import AppKit

/// Text undo belongs to the file (`specs/ide/source-editor.md`, "Text undo
/// belongs to the file"). Each file shown in a window's editors has one
/// undo history, shared by every editor on the file: the editor's text view
/// asks for the manager of the file it shows
/// (`SourceEditorController.undoManager(for:)`), so ⌘Z after a file switch
/// acts only on the file on screen and never on the text of the file shown
/// before. The window's own undo manager keeps the navigator's and the Find
/// navigator's entries.
///
/// The steps are the file's, not a text view's (beta 6, B6-EDITING): the
/// text views register nothing themselves (`SourceTextView.shouldChangeText`
/// turns their registration off); every change of a file's text is recorded
/// here as a `TextUndoStep` and undone through whichever editor shows the
/// file. So two editors on one file (a split, the assistant) share one text
/// (each change is mirrored to the other editors as the same edit) and one
/// history, and an editor that showed the file and moved on to another file
/// takes nothing with it: the other editor still undoes every step.
///
/// The steps follow the macOS text view's own: typed text, Return, Tab and
/// Delete Backward coalesce into one "Typing" step while the insertion
/// point stays where the last keystroke left it; with several insertion
/// points a keystroke edits at each and the run is still one step (P-061).
/// Paste and Cut are named by the text view, commands name their own step
/// ("Comment Selection"), other changes (Delete Forward) are unnamed.
///
/// The history is kept only while the file's text is the text it was left
/// with: a file changed on disk while no editor showed it, or reloaded after
/// a change on disk, starts again with an empty history. Closing the file's
/// last editor (File ▸ Close "file"), or closing every editor that showed it,
/// ends its history.
@MainActor
public final class TextUndoHistories {
    @MainActor final class History {
        let manager = UndoManager()
        /// The file (its standardized path; a navigator move changes it).
        var key: String
        /// The editors that showed the file: the history lasts while one lives.
        var viewers: [Weak] = []
        /// The text when the last editor showing the file left it.
        var leftText: String?
        /// The "Typing" step that may still take keystrokes.
        var openStep: TextUndoStep?
        /// The step that takes every edit of a batch (several insertion
        /// points: one keystroke is several edits).
        var batchStep: TextUndoStep?
        var inBatch = false
        /// The step whose ending selections are still to read, and the
        /// editor to read them from (after the event that made it).
        var endStep: TextUndoStep?
        weak var endEditor: SourceEditorController?

        init(key: String) { self.key = key }
    }

    struct Weak {
        weak var editor: SourceEditorController?
    }

    private var histories: [String: History] = [:]
    /// An undo or redo is changing the text (nothing is recorded).
    private var applying = false
    /// The editors of the window (the editor area's, or the lone editor).
    var liveEditors: () -> [SourceEditorController] = { [] }
    /// The manager of an editor that shows no file: never anything to undo.
    let noFile = UndoManager()

    public init() {}

    static func key(_ url: URL) -> String { url.standardizedFileURL.path }

    /// The files with a history (tests).
    public var paths: [String] { histories.keys.sorted() }

    /// The undo manager of `url`'s text (made on first use).
    public func manager(for url: URL) -> UndoManager {
        history(Self.key(url)).manager
    }

    private func history(_ key: String) -> History {
        if let h = histories[key] { return h }
        let h = History(key: key)
        histories[key] = h
        return h
    }

    /// The live editors other than `e` showing `key`.
    func others(showing key: String, besides e: SourceEditorController) -> [SourceEditorController] {
        liveEditors().filter { $0 !== e && $0.fileURL.map(Self.key) == key }
    }

    // MARK: Recording

    /// `e`'s text view is about to replace `range` with `replacement`
    /// (`SourceTextView.shouldChangeText`, after it said yes): the change
    /// joins the open typing step or becomes a step of its own.
    func record(_ range: NSRange, _ replacement: String, by e: SourceEditorController) {
        guard !applying, !e.isMirroringEdit, let url = e.fileURL else { return }
        let h = history(Self.key(url))
        let ns = e.textView.string as NSString
        guard NSMaxRange(range) <= ns.length else { return }
        let edit = TextUndoStep.Edit(location: range.location, old: ns.substring(with: range), new: replacement)
        if h.inBatch, let step = h.batchStep {
            step.edits.append(edit)
            return
        }
        let typing = e.undoTyping > 0
        captureEnd(h)
        let now = e.selectionRangesForUndo
        let step: TextUndoStep
        if typing, let run = h.openStep, run.end == now {
            step = run
            step.edits.append(edit)
        } else {
            step = TextUndoStep(typing: typing, before: now)
            step.edits.append(edit)
            h.manager.registerUndo(withTarget: self) { [h] histories in histories.revert(step, in: h, undoing: true) }
            if typing { h.manager.setActionName("Typing") }
            h.openStep = typing ? step : nil
        }
        if h.inBatch { h.batchStep = step }
        scheduleEnd(step, in: h, from: e)
    }

    /// Several edits of `e` that make one step (a keystroke at several
    /// insertion points): `body` runs with the batch open.
    func batch(by e: SourceEditorController, _ body: () -> Void) {
        guard let url = e.fileURL, !applying else { return body() }
        let h = history(Self.key(url))
        // The batch's first edit decides whether it continues the typing run.
        h.inBatch = true
        h.batchStep = nil
        defer {
            h.inBatch = false
            h.batchStep = nil
        }
        body()
    }

    /// The selections where a step ends are read once the event that made
    /// it is over (the typing rules move the insertion point after their
    /// edit), or before the next change, whichever comes first.
    private func scheduleEnd(_ step: TextUndoStep, in h: History, from e: SourceEditorController) {
        step.end = nil
        h.endStep = step
        h.endEditor = e
        RunLoop.main.perform(inModes: [.default, .eventTracking, .modalPanel]) { [weak self, h] in
            MainActor.assumeIsolated { self?.captureEnd(h) }
        }
    }

    private func captureEnd(_ h: History) {
        guard let step = h.endStep else { return }
        h.endStep = nil
        guard let e = h.endEditor, e.fileURL.map(Self.key) == h.key else { return }
        let now = e.selectionRangesForUndo
        step.after = now
        if step === h.openStep { step.end = now }
    }

    /// Typing after this starts a step of its own (the editor left the
    /// file, a save).
    func breakCoalescing(_ url: URL) {
        guard let h = histories[Self.key(url)] else { return }
        captureEnd(h)
        h.openStep = nil
    }

    // MARK: Undo and redo

    /// Undoes (or redoes) `step` through an editor showing the file, and
    /// registers its inverse.
    private func revert(_ step: TextUndoStep, in h: History, undoing: Bool) {
        captureEnd(h)
        h.openStep = nil
        let showing = liveEditors().filter { $0.fileURL.map(Self.key) == h.key }
        guard let e = showing.first(where: { $0.textView.window?.firstResponder === $0.textView }) ?? showing.first else { return }
        applying = true
        defer { applying = false }
        let ns = e.textView.string as NSString
        var edits: [(NSRange, String)] = []
        if undoing {
            for x in step.edits.reversed() { edits.append((NSRange(location: x.location, length: (x.new as NSString).length), x.old)) }
        } else {
            for x in step.edits { edits.append((NSRange(location: x.location, length: (x.old as NSString).length), x.new)) }
        }
        // A text that is not the step's any more (it cannot be: the history
        // is cleared when the file changes elsewhere) is left alone.
        guard edits.allSatisfy({ NSMaxRange($0.0) <= ns.length }) else { return }
        let selections = undoing ? step.before : (step.after ?? step.defaultAfter)
        e.applyUndoEdits(edits, selections: selections)
        h.manager.registerUndo(withTarget: self) { [h] histories in histories.revert(step, in: h, undoing: !undoing) }
    }

    // MARK: Editors and files

    /// `e` stops showing `url` (it shows another file, a non-text view, or
    /// nothing). `text` is what it showed.
    func editor(_ e: SourceEditorController, left url: URL, text: String) {
        let key = Self.key(url)
        guard let h = histories[key] else { return }
        captureEnd(h)
        h.openStep = nil
        if others(showing: key, besides: e).isEmpty { h.leftText = text }
    }

    /// `e` starts showing `url` with `text`. The history stays only when
    /// its text is still `text`.
    func editor(_ e: SourceEditorController, entered url: URL, text: String) {
        prune()
        let key = Self.key(url)
        let h = history(key)
        if !h.viewers.contains(where: { $0.editor === e }) { h.viewers.append(Weak(editor: e)) }
        let showing = others(showing: key, besides: e)
        if showing.isEmpty, let left = h.leftText, left != text { clear(key) }
        h.leftText = nil
    }

    /// The file's history is cleared (a reload after a change on disk).
    func clear(_ url: URL) { clear(Self.key(url)) }

    private func clear(_ key: String) {
        guard let h = histories[key] else { return }
        h.manager.removeAllActions()
        h.openStep = nil
        h.batchStep = nil
        h.endStep = nil
        h.leftText = nil
    }

    /// File ▸ Close "file": with no other editor showing it, its history ends.
    func close(_ url: URL, by e: SourceEditorController) {
        let key = Self.key(url)
        guard others(showing: key, besides: e).isEmpty, let h = histories.removeValue(forKey: key) else { return }
        h.manager.removeAllActions()
    }

    /// Files moved in the navigator keep their histories (by old path → new
    /// path; a moved folder moves the files in it). The editors still on
    /// the old path open the new one next: the history keeps the text they
    /// show, so it stays only if the moved file still has it.
    func move(_ moved: [String: String]) {
        let live = liveEditors()
        for (old, new) in moved {
            let o = URL(fileURLWithPath: old).standardizedFileURL.path
            let n = URL(fileURLWithPath: new).standardizedFileURL.path
            for key in histories.keys where key == o || key.hasPrefix(o + "/") {
                guard let h = histories.removeValue(forKey: key) else { continue }
                if let shown = live.first(where: { $0.fileURL.map(Self.key) == key }) { h.leftText = shown.text }
                h.key = n + key.dropFirst(o.count)
                histories[h.key] = h
            }
        }
    }

    /// Histories no live editor can use again go: every editor that showed
    /// the file closed.
    private func prune() {
        let live = liveEditors()
        for (key, h) in histories {
            let anyLive = h.viewers.contains { v in live.contains { $0 === v.editor } }
            let shown = live.contains { $0.fileURL.map(Self.key) == key }
            if !anyLive, !shown {
                histories[key] = nil
                h.manager.removeAllActions()
            }
        }
    }

    /// The text of a live editor other than `e` showing `url`, and whether
    /// it is unsaved (a new editor on an open file shows that editor's text).
    func shownText(of url: URL, besides e: SourceEditorController) -> (text: String, isDirty: Bool)? {
        others(showing: Self.key(url), besides: e).first.map { ($0.text, $0.isDirty) }
    }

    /// `e` changed its file's text: the other editors on the file show it too.
    func mirror(from e: SourceEditorController) {
        guard let url = e.fileURL else { return }
        for o in others(showing: Self.key(url), besides: e) { o.mirror(e.text, isDirty: e.isDirty) }
    }

    /// `e` saved its file: the other editors on the file are saved too, and
    /// typing after the save starts a step of its own.
    func noteSaved(by e: SourceEditorController) {
        guard let url = e.fileURL else { return }
        breakCoalescing(url)
        for o in others(showing: Self.key(url), besides: e) where o.text == e.text { o.isDirty = false }
    }
}

/// One step of a file's undo history: its edits in the order made (each
/// in the text as it was when made), and the selections before and after.
@MainActor
final class TextUndoStep {
    struct Edit {
        var location: Int
        var old: String
        var new: String
    }

    var edits: [Edit] = []
    let isTyping: Bool
    /// The selections (several insertion points: each) before the step.
    let before: [NSRange]
    /// The selections after it, read after its last event.
    var after: [NSRange]?
    /// Where a typing run's insertion points are now: typing there
    /// continues the run (nil until read).
    var end: [NSRange]?

    init(typing: Bool, before: [NSRange]) {
        isTyping = typing
        self.before = before
    }

    /// An insertion point after the last edit (the step's selection was
    /// never read).
    var defaultAfter: [NSRange] {
        guard let last = edits.last else { return before }
        return [NSRange(location: last.location + (last.new as NSString).length, length: 0)]
    }
}
