import Foundation

extension Screen {
    /// The screen is locked, or somebody else is using the Mac. Whoever talks then may not be the person.
    public static var locked: Bool { Power.screenLocked }
}
