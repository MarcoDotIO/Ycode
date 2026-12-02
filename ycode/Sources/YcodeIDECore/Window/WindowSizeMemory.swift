import Foundation

/// A window whose size is kept across launches (beta 6): the Settings
/// window opens at the size it was left at, within its limits. Both IDEs
/// read and write it in their preferences (`UserDefaults`); a stored size
/// outside the limits is clamped, and one that cannot be read is ignored.
public struct WindowSizeMemory: Sendable, Equatable {
    /// The preferences key.
    public var key: String
    public var minimum: CGSize
    public var maximum: CGSize

    public init(key: String, minimum: CGSize, maximum: CGSize) {
        self.key = key
        self.minimum = minimum
        self.maximum = maximum
    }

    /// The Settings window: from its 710 × 452 (`SettingsLayout`) up.
    public static let settings = WindowSizeMemory(key: "Ycode.SettingsWindowSize", minimum: SettingsLayout.windowSize,
                                                  maximum: CGSize(width: 4000, height: 4000))

    /// `size` within the limits (whole points).
    public func clamped(_ size: CGSize) -> CGSize {
        CGSize(width: min(max(size.width, minimum.width), maximum.width).rounded(),
               height: min(max(size.height, minimum.height), maximum.height).rounded())
    }

    /// The size kept in `defaults`, clamped (nil: none kept).
    public func load(from defaults: UserDefaults) -> CGSize? {
        guard let s = defaults.string(forKey: key) else { return nil }
        let parts = s.split(separator: "x").compactMap { Double($0) }
        guard parts.count == 2, parts.allSatisfy({ $0.isFinite && $0 > 0 }) else { return nil }
        return clamped(CGSize(width: parts[0], height: parts[1]))
    }

    /// Keeps `size` (clamped) in `defaults`.
    public func save(_ size: CGSize, to defaults: UserDefaults) {
        let c = clamped(size)
        defaults.set("\(Int(c.width))x\(Int(c.height))", forKey: key)
    }
}
