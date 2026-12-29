import ApplicationServices
import Testing

@testable import SkarvMac

struct PrivateMacOSTests {
    @Test func anElementThatIsNotAWindowGivesAnError() {
        #expect(throws: AccessibilityError.self) {
            try PrivateMacOS.windowNumber(of: AXUIElementCreateSystemWide())
        }
    }
}
