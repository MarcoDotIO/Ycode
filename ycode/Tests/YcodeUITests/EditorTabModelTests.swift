import Testing
import Foundation
@testable import YcodeUI

@Suite struct EditorTabModelTests {
    @MainActor @Test func hoverShowsOnlyThatTabsCloseButton() {
        let area = EditorAreaController(first: SourceEditorController())
        _ = area.view
        area.newTab()
        // The selected tab always shows its ×; another tab while hovered (P-063).
        #expect(area.closeButtons.count == 2 && area.closeButtons.map(\.isHidden) == [true, false])
        area.hover(0)
        #expect(area.closeButtons.map(\.isHidden) == [false, false])
        #expect(area.closeTab(at: 1) && area.tabs.count == 1 && area.selectedTab == 0)
    }
}
