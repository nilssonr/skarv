import AppKit
import ApplicationServices
import SkarvCore

/// Reading and changing one window through the Accessibility API. Only for the thread of its app.
extension AXUIElement {
    func traits() -> Result<WindowTraits, AccessibilityError> {
        var subrole: CFTypeRef?
        let error = AXUIElementCopyAttributeValue(self, kAXSubroleAttribute as CFString, &subrole)
        // Some windows have no subrole. That is an answer, not a failure.
        guard [.success, .noValue, .attributeUnsupported].contains(error) else {
            return .failure(AccessibilityError(code: error))
        }
        var canResize = DarwinBoolean(false)
        let sizeError = AXUIElementIsAttributeSettable(self, kAXSizeAttribute as CFString, &canResize)
        guard [.success, .noValue, .attributeUnsupported].contains(sizeError) else {
            return .failure(AccessibilityError(code: sizeError))
        }
        // Panels for opening and saving say that they are normal windows, but they have fixed identifiers.
        var identifier: CFTypeRef?
        let identifierError = AXUIElementCopyAttributeValue(self, kAXIdentifierAttribute as CFString, &identifier)
        if identifierError == .cannotComplete { return .failure(AccessibilityError(code: identifierError)) }
        let isFilePanel = ["open-panel", "save-panel"].contains(identifier as? String)
        // A full screen window may have a fixed size for now, but it can be resized when it comes back.
        var isFullScreen: CFTypeRef?
        let fullScreenError = AXUIElementCopyAttributeValue(self, "AXFullScreen" as CFString, &isFullScreen)
        if fullScreenError == .cannotComplete { return .failure(AccessibilityError(code: fullScreenError)) }
        return .success(
            WindowTraits(
                isStandard: subrole as? String == kAXStandardWindowSubrole && !isFilePanel,
                isResizable: canResize.boolValue || isFullScreen as? Bool == true))
    }

    /// Moves and resizes the window, and checks the result. An app may choose another size, for example
    /// because of a minimum width. After a few attempts that size is accepted, and returned.
    func setFrame(_ frame: Rect) -> Result<Rect?, AccessibilityError> {
        var isFullScreen: CFTypeRef?
        let error = AXUIElementCopyAttributeValue(self, "AXFullScreen" as CFString, &isFullScreen)
        if error == .cannotComplete || error == .invalidUIElement { return .failure(AccessibilityError(code: error)) }
        // A full screen window has a Space of its own, and macOS decides its size.
        if isFullScreen as? Bool == true { return .success(nil) }
        // A window can have become a dialog with a fixed size. It can still be moved.
        var canResize = DarwinBoolean(false)
        let sizeError = AXUIElementIsAttributeSettable(self, kAXSizeAttribute as CFString, &canResize)
        guard [.success, .noValue, .attributeUnsupported].contains(sizeError) else {
            return .failure(AccessibilityError(code: sizeError))
        }
        let writes = canResize.boolValue ? [setSize, setPosition, setSize] : [setPosition]
        var chosen: Rect?
        for _ in 1...3 {
            // The size goes first, because macOS keeps a window that is too large from moving to an edge. It
            // goes last too, because the size that is possible can depend on the position.
            for write in writes {
                let error = write(frame)
                guard error == .success else { return .failure(AccessibilityError(code: error)) }
            }
            switch readFrame() {
            case .success(let actual) where actual.isClose(to: frame): return .success(nil)
            case .success(let actual): chosen = actual
            case .failure(let error): return .failure(error)
            }
        }
        return .success(chosen)
    }

    private func setSize(_ frame: Rect) -> AXError {
        var size = CGSize(width: frame.width, height: frame.height)
        return AXUIElementSetAttributeValue(self, kAXSizeAttribute as CFString, AXValueCreate(.cgSize, &size)!)
    }

    private func setPosition(_ frame: Rect) -> AXError {
        var position = CGPoint(x: frame.x, y: frame.y)
        return AXUIElementSetAttributeValue(self, kAXPositionAttribute as CFString, AXValueCreate(.cgPoint, &position)!)
    }

    private func readFrame() -> Result<Rect, AccessibilityError> {
        var position: CFTypeRef?
        var size: CFTypeRef?
        for (name, error) in [
            (kAXPositionAttribute, AXUIElementCopyAttributeValue(self, kAXPositionAttribute as CFString, &position)),
            (kAXSizeAttribute, AXUIElementCopyAttributeValue(self, kAXSizeAttribute as CFString, &size)),
        ] where error != .success {
            SkarvApp.log.debug("Reading \(name) failed: \(error.rawValue)")
            return .failure(AccessibilityError(code: error))
        }
        var frame = CGRect.zero
        AXValueGetValue(position as! AXValue, .cgPoint, &frame.origin)
        AXValueGetValue(size as! AXValue, .cgSize, &frame.size)
        return .success(Rect(frame))
    }
}

/// Some apps animate every change while this is on, which makes moving slow. It is turned off during a
/// move, except when VoiceOver needs it.
struct EnhancedUI {
    private static var attribute: CFString { "AXEnhancedUserInterface" as CFString }
    private let app: AXUIElement

    static func pause(for app: AXUIElement) -> EnhancedUI? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, attribute, &value) == .success, value as? Bool == true,
            !NSWorkspace.shared.isVoiceOverEnabled
        else { return nil }
        // An app that answers too late can still have turned it off.
        let error = AXUIElementSetAttributeValue(app, attribute, kCFBooleanFalse)
        return error == .success || error == .cannotComplete ? EnhancedUI(app: app) : nil
    }

    /// Gives false if the app is busy, and this must be tried again.
    func resume() -> Bool {
        let error = AXUIElementSetAttributeValue(app, Self.attribute, kCFBooleanTrue)
        if error == .cannotComplete { return false }
        if error != .success {
            SkarvApp.log.error("Enhanced user interface can't be turned on again: Accessibility error \(error.rawValue)")
        }
        return true
    }
}
