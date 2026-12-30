import AppKit

/// Shows what is wrong in the top right corner. It never takes focus. A click on a message closes it.
@MainActor
final class ProblemPanel {
    private var panel: NSPanel?
    private let dismiss: (String) -> Void

    init(dismiss: @escaping (String) -> Void) {
        self.dismiss = dismiss
    }

    func show(_ problems: [String], on screen: NSScreen?) {
        guard !problems.isEmpty, let area = screen?.visibleFrame else {
            panel?.orderOut(nil)
            return
        }
        let panel = self.panel ?? Self.makePanel()
        self.panel = panel
        let view = Self.makeView(problems, dismiss: dismiss)
        panel.contentView = view
        let size = view.fittingSize
        panel.setFrame(
            NSRect(x: area.maxX - size.width - 12, y: area.maxY - size.height - 12, width: size.width, height: size.height),
            display: true)
        panel.orderFrontRegardless()
    }

    static func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .statusBar
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hidesOnDeactivate = false
        // "Hide Others" in another app would hide it for good.
        panel.canHide = false
        panel.animationBehavior = .none
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .stationary]
        return panel
    }

    static func makeView(_ problems: [String], dismiss: @escaping (String) -> Void) -> NSView {
        let stack = NSStackView(views: problems.map { problem in Card(problem) { dismiss(problem) } })
        stack.orientation = .vertical
        stack.spacing = 8
        return stack
    }
}

/// One message.
private final class Card: NSBox {
    private let onClick: () -> Void

    init(_ text: String, onClick: @escaping () -> Void) {
        self.onClick = onClick
        super.init(frame: .zero)
        boxType = .custom
        titlePosition = .noTitle
        fillColor = .windowBackgroundColor
        borderColor = .separatorColor
        cornerRadius = 12

        let icon = NSImageView(image: NSImage(systemSymbolName: "exclamationmark.triangle.fill", accessibilityDescription: "Problem")!)
        icon.contentTintColor = .systemOrange
        icon.setContentHuggingPriority(.required, for: .horizontal)
        let title = NSTextField(labelWithString: "skarv")
        title.font = .boldSystemFont(ofSize: 13)
        let hint = NSTextField(labelWithString: "Click to close")
        hint.font = .systemFont(ofSize: 11)
        hint.textColor = .secondaryLabelColor
        let body = NSTextField(wrappingLabelWithString: text)
        body.isSelectable = false
        body.preferredMaxLayoutWidth = 320
        let heading = NSStackView(views: [icon, title, NSView(), hint])
        let stack = NSStackView(views: [heading, body])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 6
        addSubview(stack)
        // A box doesn't take the size of its content by itself.
        stack.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            body.widthAnchor.constraint(equalToConstant: 320),
            heading.widthAnchor.constraint(equalTo: body.widthAnchor),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            stack.topAnchor.constraint(equalTo: topAnchor, constant: 12),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -12),
        ])
    }

    required init?(coder: NSCoder) { nil }

    // The whole card is one button, also where the text is, and in an app that isn't active.
    override func hitTest(_ point: NSPoint) -> NSView? { frame.contains(point) ? self : nil }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {}
    override func mouseUp(with event: NSEvent) { onClick() }
}
