import ApplicationServices
import CPrivateMacOS
import Foundation
import SkarvCore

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

    /// Gives nil when macOS doesn't answer in the form that is expected.
    static func displaySpaces() -> [DisplaySpaces]? {
        guard let displays = CGSCopyManagedDisplaySpaces(CGSMainConnectionID()) as? [[String: Any]] else { return nil }
        var result: [DisplaySpaces] = []
        for display in displays {
            guard let name = display["Display Identifier"] as? String,
                let current = (display["Current Space"] as? [String: Any]).flatMap(space),
                let all = display["Spaces"] as? [[String: Any]]
            else { return nil }
            let spaces = all.compactMap(space)
            result.append(
                DisplaySpaces(
                    display: name, current: current, all: Set(spaces.map(\.id)),
                    fullScreen: Set(spaces.filter { !$0.isDesktop }.map(\.id))))
        }
        return result
    }

    private static func space(_ info: [String: Any]) -> DisplaySpaces.Space? {
        guard let id = info["ManagedSpaceID"] as? SpaceID, let type = info["type"] as? Int else { return nil }
        return DisplaySpaces.Space(id: id, isDesktop: type == 0)
    }

    /// Empty when macOS doesn't know, for example because the window was just closed.
    static func spaces(of window: WindowID) -> Set<SpaceID> {
        let spaces = CGSCopySpacesForWindows(CGSMainConnectionID(), 7, [NSNumber(value: window)] as CFArray)
        return Set(spaces as? [SpaceID] ?? [])
    }
}

/// The spaces of one display, or of all displays when they don't have separate spaces.
struct DisplaySpaces {
    struct Space {
        var id: SpaceID
        /// Other spaces belong to full screen apps.
        var isDesktop: Bool
    }

    var display: String
    var current: Space
    var all: Set<SpaceID>
    /// The ones in `all` that belong to full screen apps.
    var fullScreen: Set<SpaceID>
}
