import Foundation
import Testing
@testable import LordMouseCore

/// The copy for trying things is only made when somebody asks for it. An ordinary build uses the names people's data is saved under.
@Test func anOrdinaryBuildIsNotTheTestCopy() {
    #expect(!TestData.isCopy)
    #expect(Keys.service == "app.lordmouse.mac.api-key")
    #expect(TestData.folder?.path == ProcessInfo.processInfo.environment["LORDMOUSE_TESTDATA"])
}
