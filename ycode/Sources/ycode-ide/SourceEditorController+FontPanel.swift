import Foundation
import SwiftUI
import YcodeIDECore

#if os(Linux)
/// Edit ▸ Format ▸ Show Fonts on Linux (owner decision 17): the focused
/// source editor is the font panel's target, as macOS's Show Fonts acts on
/// the focused text view. The panel shows the editor's font; a size chosen
/// there becomes the source editor's font size (`Preferences.sourceFontSize`,
/// the setting Editor ▸ Font Size steps), so every editor follows. The
/// Linux editor draws the system's monospaced face, so a family chosen in
/// the panel keeps that face.
extension SourceEditorController: FontPanelTarget {
    /// The family the panel shows for the editor's face (OpenViews' first
    /// monospaced family).
    static let fontPanelFamily = "Noto Sans Mono"

    var fontPanelSelection: FontPanelSelection? {
        FontPanelSelection(family: Self.fontPanelFamily, size: CGFloat(ShellPreferences.fontSize))
    }

    func fontPanelChanged(_ selection: FontPanelSelection) {
        let r = Preferences.fontSizeRange
        let size = min(r.upperBound, max(r.lowerBound, Double(selection.size)))
        Preferences.shared.sourceFontSize = size == Preferences.shared.theme.fontSize ? nil : size
    }
}
#endif
