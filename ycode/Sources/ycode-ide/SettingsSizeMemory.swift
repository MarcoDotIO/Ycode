import Foundation
import SwiftUI
import YcodeIDECore

/// The Settings window keeps its size across launches (beta 6,
/// `WindowSizeMemory.settings`, as the macOS IDE's): its content's size is
/// kept in the user defaults, written half a second after the last change
/// (swift-corelibs-foundation writes them only when asked).
///
/// `YcodeIDEApp` opens the scene at `SettingsSizeMemory.openingSize` (its
/// `defaultSize`; OpenViews keeps the content's ideal size as the minimum,
/// round 2).
struct SettingsSizeMemory: ViewModifier {
    @State private var pending: Task<Void, Never>?

    /// The size to open at: the kept one, if any.
    static var openingSize: CGSize? { WindowSizeMemory.settings.load(from: .standard) }

    func body(content: Content) -> some View {
        content.onGeometryChange(for: CGSize.self) { $0.size } action: { size in
            guard size.width > 0, size.height > 0 else { return }
            pending?.cancel()
            pending = Task { @MainActor in
                try? await Task.sleep(nanoseconds: 500_000_000)
                guard !Task.isCancelled else { return }
                WindowSizeMemory.settings.save(size, to: .standard)
                ShellPreferences.persist()
            }
        }
    }
}
