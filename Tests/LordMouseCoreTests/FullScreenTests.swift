import CoreGraphics
import Testing
@testable import LordMouseCore

@Test func onlyAWindowOverTheWholeScreenFillsIt() {
    let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
    func window(_ r: CGRect, pid: pid_t = 7, layer: Int = 0, alpha: Double = 1) -> [String: Any] {
        [kCGWindowOwnerPID as String: pid, kCGWindowLayer as String: layer, kCGWindowAlpha as String: alpha, kCGWindowBounds as String: r.dictionaryRepresentation]
    }
    #expect(FullScreen.isFilled([window(screen)], by: 7, screen) && FullScreen.isFilled([window(screen, layer: 1000)], by: 7, screen))
    // As big as it gets below the menu bar, one that can't be seen, another app's, and another screen's.
    #expect(!FullScreen.isFilled([window(CGRect(x: 0, y: 25, width: 1440, height: 875)), window(screen, alpha: 0), window(screen, pid: 8), window(screen, layer: -2147483603), window(screen.offsetBy(dx: 1440, dy: 0))], by: 7, screen))
}
