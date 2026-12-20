import Foundation
@testable import LordMouseCore
import Testing

@Suite(.serialized) struct PersonTypingTests {
    /// A tab isn't changed under somebody's hands. Keys for LordMouse itself, like its shortcut, aren't typing.
    @Test func onlyKeysForAnotherAppCount() {
        let now = Date(timeIntervalSinceNow: 10_000)      // later than any key a test beside this one presses
        PersonTyping.$sinceKey.withValue({ 1 }) {
            #expect(PersonTyping.isElsewhere(now: now))
            #expect(!PersonTyping.isElsewhere(within: 0.5, now: now))
        }
        PersonTyping.$sinceKey.withValue({ 60 }) { #expect(!PersonTyping.isElsewhere(now: now)) }
        PersonTyping.isForLordMouse()
        PersonTyping.$sinceKey.withValue({ 0.01 }) { #expect(!PersonTyping.isElsewhere()) }
    }
}
