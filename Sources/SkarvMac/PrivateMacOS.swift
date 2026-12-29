import ApplicationServices
import CPrivateMacOS

/// A call to the Accessibility API that didn't succeed.
struct AccessibilityError: Error, Equatable {
    let code: AXError
}

/// The only file that calls private macOS functions.
enum PrivateMacOS {
    static func windowNumber(of element: AXUIElement) throws(AccessibilityError) -> CGWindowID {
        var number = CGWindowID()
        let error = _AXUIElementGetWindow(element, &number)
        guard error == .success else { throw AccessibilityError(code: error) }
        return number
    }
}
