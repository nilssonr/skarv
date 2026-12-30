import AppKit
import SkarvCore

/// Shows all shortcuts in the middle of a display. It never takes focus or clicks.
@MainActor
final class CheatSheetPanel {
    private var panel: NSPanel?

    var isOpen: Bool { panel != nil }

    /// `key` is the one that opens the sheet, if any.
    func show(_ sheet: CheatSheet, key: SheetKey?, on screen: NSScreen) {
        close()
        let view = Self.makeView(sheet, key: key, fitting: screen.visibleFrame.insetBy(dx: 20, dy: 20).size)
        let panel = Self.makePanel()
        panel.contentView = view
        let (area, size) = (screen.visibleFrame, view.fittingSize)
        panel.setFrame(
            NSRect(x: (area.midX - size.width / 2).rounded(), y: (area.midY - size.height / 2).rounded(),
                width: size.width, height: size.height),
            display: true)
        panel.orderFrontRegardless()
        self.panel = panel
    }

    func close() {
        panel?.orderOut(nil)
        panel = nil
    }

    static func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .modalPanel
        panel.ignoresMouseEvents = true
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hidesOnDeactivate = false
        // "Hide Others" in another app would hide it for good.
        panel.canHide = false
        panel.animationBehavior = .none
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        return panel
    }

    /// Uses smaller text when there are too many shortcuts for the display.
    static func makeView(_ sheet: CheatSheet, key: SheetKey?, fitting size: NSSize) -> NSView {
        var view = NSView()
        for font in stride(from: 13.0, through: 7, by: -1) {
            let line = lineHeight(font)
            view = makeView(sheet, key: key, font: font, lines: Int((size.height - 2 * margin - 2 * line) / line))
            let fitting = view.fittingSize
            if fitting.width <= size.width, fitting.height <= size.height { break }
        }
        return view
    }

    private static let margin = 24.0

    private static func lineHeight(_ font: Double) -> Double { (font * 1.75).rounded() }

    private static func makeView(_ sheet: CheatSheet, key: SheetKey?, font: Double, lines: Int) -> NSView {
        let columns = NSStackView(views: sheet.columns(lines: lines).map { makeColumn($0, font) })
        columns.alignment = .top
        columns.spacing = font * 3
        var close = "Press Escape to close."
        if let key { close = "Press \(key.name) twice or Escape to close." }
        let hint = label(close, .systemFont(ofSize: font - 1), .secondaryLabelColor)
        let empty = label("There are no shortcuts in the config yet.", .systemFont(ofSize: font), .labelColor)
        let stack = NSStackView(views: [sheet.groups.isEmpty ? empty : columns, hint])
        stack.orientation = .vertical
        stack.spacing = lineHeight(font)

        let box = NSBox()
        box.boxType = .custom
        box.titlePosition = .noTitle
        box.fillColor = .windowBackgroundColor
        box.borderColor = .separatorColor
        box.cornerRadius = 16
        box.addSubview(stack)
        // A box doesn't take the size of its content by itself.
        stack.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: margin),
            stack.trailingAnchor.constraint(equalTo: box.trailingAnchor, constant: -margin),
            stack.topAnchor.constraint(equalTo: box.topAnchor, constant: margin),
            stack.bottomAnchor.constraint(equalTo: box.bottomAnchor, constant: -margin),
        ])
        return box
    }

    private static func makeColumn(_ groups: [CheatSheet.Group], _ font: Double) -> NSView {
        let grid = NSGridView()
        grid.rowSpacing = 0
        grid.columnSpacing = font * 1.5
        for (index, group) in groups.enumerated() {
            if index > 0 { grid.addRow(with: [NSView(), NSView()]) }
            // The rest of a split group begins level with the shortcuts beside it.
            grid.addRow(with: [label(group.title, .boldSystemFont(ofSize: font), .labelColor), NSView()])
            for row in group.rows {
                grid.addRow(with: [
                    label(row.name, .systemFont(ofSize: font), .labelColor),
                    label(row.keys, .systemFont(ofSize: font, weight: .medium), .secondaryLabelColor),
                ])
            }
        }
        for row in 0..<grid.numberOfRows {
            grid.row(at: row).height = lineHeight(font)
            grid.row(at: row).yPlacement = .center
        }
        grid.column(at: 1).xPlacement = .trailing
        return grid
    }

    private static func label(_ text: String, _ font: NSFont, _ color: NSColor) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = font
        label.textColor = color
        return label
    }
}
