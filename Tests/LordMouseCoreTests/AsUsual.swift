import Testing
@testable import LordMouseCore

/// How often LordMouse asks is one setting for all. Tests that need it to be as usual say so here, while others change it.
struct AsksAsUsual: TestTrait, SuiteTrait, TestScoping {
    var isRecursive: Bool { true }
    func provideScope(for test: Test, testCase: Test.Case?, performing function: @Sendable () async throws -> Void) async throws {
        try await Preferences.$askHere.withValue(.risky) { try await function() }
    }
}
extension Trait where Self == AsksAsUsual { static var asksAsUsual: Self { .init() } }
