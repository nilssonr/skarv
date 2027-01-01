// Checks the installed skarv with real windows, and prints how long it takes until they are in place.
//
//   swiftc -O scripts/check-windows.swift -o /tmp/check-windows && /tmp/check-windows [open minimize large warp desktop tabs]
//
// It opens windows of its own, moves yours while it runs, and goes to desktop 2 and back. Don't use the Mac meanwhile.
// Ends with status 1 if a window isn't where it should be. Times are only printed, because they depend on the Mac.
import AppKit

setvbuf(stdout, nil, _IOLBF, 0)
let skarv = NSHomeDirectory() + "/Applications/skarv.app/Contents/MacOS/skarv"

func now() -> Double { ProcessInfo.processInfo.systemUptime * 1000 }

@MainActor final class TestWindow: NSObject, NSWindowDelegate {
    let window: NSWindow
    var changes: [Double] = []

    init(_ title: String, minimum: NSSize = NSSize(width: 100, height: 100)) {
        window = NSWindow(
            contentRect: NSRect(x: 300, y: 300, width: max(420, minimum.width), height: max(320, minimum.height)),
            styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
        super.init()
        window.isReleasedWhenClosed = false
        window.title = "skarv check: \(title)"
        window.minSize = minimum
        window.tabbingMode = .disallowed
        window.delegate = self
    }

    func windowDidMove(_ notification: Notification) { changes.append(now()) }
    func windowDidResize(_ notification: Notification) { changes.append(now()) }

    func show() {
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    /// The time of the last change since `start`, once nothing changed for a while. Nil if nothing changed.
    func settled(since start: Double, quiet: Double = 450, limit: Double = 3000) async -> Double? {
        while now() - start < limit {
            await pause(5)
            if let last = changes.last, last >= start, now() - last > quiet { break }
        }
        return changes.last { $0 >= start }.map { $0 - start }
    }
}

@MainActor func pause(_ milliseconds: Double) async { try? await Task.sleep(for: .microseconds(Int(milliseconds * 1000))) }

/// Random, so that the timer of skarv is at another point every time.
@MainActor func rest() async { await pause(500 + Double.random(in: 0..<250)) }

@MainActor var times: [(name: String, values: [Double])] = []
@MainActor var failures: [String] = []

@MainActor func add(_ name: String, _ time: Double?) {
    guard let time else { return failures.append("\(name): the window wasn't moved") }
    if let index = times.firstIndex(where: { $0.name == name }) { times[index].values.append(time) } else { times.append((name, [time])) }
}

@MainActor func expect(_ condition: Bool, _ problem: String) { if !condition { failures.append(problem) } }

@MainActor func expectNoOverlap(_ name: String, _ first: TestWindow, _ second: TestWindow) {
    let shared = first.window.frame.intersection(second.window.frame)
    expect(shared.width < 1 || shared.height < 1, "\(name): windows overlap, \(first.window.frame) and \(second.window.frame)")
}

func isClose(_ a: NSRect, _ b: NSRect) -> Bool {
    abs(a.minX - b.minX) < 1 && abs(a.minY - b.minY) < 1 && abs(a.width - b.width) < 1 && abs(a.height - b.height) < 1
}

func run(_ words: String) async -> String {
    await Task.detached {
        let process = Process()
        process.executableURL = URL(filePath: skarv)
        process.arguments = words.split(separator: " ").map(String.init)
        let output = Pipe()
        process.standardOutput = output
        process.standardError = output
        do { try process.run() } catch { return "\(error)" }
        return String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    }.value
}

@MainActor func check(_ cases: Set<String>) async {
    let main = TestWindow("main")
    var start = now()
    main.show()
    guard await main.settled(since: start) != nil else { return failures.append("skarv didn't move the first window. Is it running?") }
    await rest()

    /// Runs `body` with a second window, and expects that the main one gets its old frame back when that is closed.
    func withWindow(_ name: String, minimum: NSSize = NSSize(width: 100, height: 100), _ body: (TestWindow, Double) async -> Void) async {
        let before = main.window.frame
        let other = TestWindow(name, minimum: minimum)
        let start = now()
        other.show()
        await body(other, start)
        await rest()
        let closed = now()
        other.window.close()
        let time = await main.settled(since: closed)
        if name == "open" { add("close", time) }
        expect(isClose(main.window.frame, before), "\(name): the space wasn't filled after closing: \(main.window.frame), before \(before)")
        await rest()
    }

    if cases.contains("open") {
        for _ in 0..<12 {
            await withWindow("open") { other, start in
                add("open", await other.settled(since: start))
                expectNoOverlap("open", main, other)
            }
        }
    }
    if cases.contains("minimize") {
        for _ in 0..<5 {
            let before = main.window.frame
            await withWindow("minimize") { other, start in
                _ = await other.settled(since: start)
                await rest()
                let minimized = now()
                other.window.miniaturize(nil)
                add("minimize", await main.settled(since: minimized))
                expect(isClose(main.window.frame, before), "minimize: the space wasn't filled")
                other.window.deminiaturize(nil)
                await pause(1200)
                expectNoOverlap("minimize", main, other)
            }
        }
    }
    if cases.contains("large") {
        let area = NSScreen.main!.visibleFrame
        // More than half in both directions, so that it can't fit in any split.
        let minimum = NSSize(width: (area.width * 0.6).rounded(), height: (area.height * 0.6).rounded())
        for _ in 0..<8 {
            await withWindow("too large", minimum: minimum) { other, start in
                add("too large", await other.settled(since: start, quiet: 800))
                let size = other.window.frame.size
                expect(size.width >= minimum.width && size.height >= minimum.height, "too large: the window is smaller than its minimum")
                expect(area.insetBy(dx: -1, dy: -1).contains(other.window.frame), "too large: the window is partly off the screen")
            }
        }
    }
    if cases.contains("warp") {
        await withWindow("warp") { other, start in
            _ = await other.settled(since: start)
            for direction in ["west", "east", "north", "south", "west", "east"] {
                other.show()
                await rest()
                let start = now()
                let problem = await run("warp \(direction)")
                expect(problem.isEmpty, "warp \(direction): \(problem)")
                // There may be nothing on that side.
                if let time = await other.settled(since: start, limit: 800) { add("warp", time) }
                expectNoOverlap("warp", main, other)
            }
        }
    }
    if cases.contains("desktop") {
        await withWindow("desktop") { other, start in
            _ = await other.settled(since: start)
            for number in [2, 1, 2, 1, 2, 1, 2, 1] {
                await rest()
                let start = now()
                let problem = await run("move to desktop \(number)")
                expect(problem.isEmpty, "move to desktop \(number): \(problem)")
                add("move to another desktop", await other.settled(since: start, quiet: 1000))
                if number == 1 { expectNoOverlap("move to another desktop", main, other) }
            }
        }
    }
    if cases.contains("tabs") {
        for _ in 0..<4 {
            let before = main.window.frame
            let tab = TestWindow("tab")
            for window in [main.window, tab.window] { window.tabbingMode = .preferred }
            start = now()
            main.window.addTabbedWindow(tab.window, ordered: .above)
            tab.show()
            await pause(1300)
            expect(isClose(tab.window.frame, before), "tabs: a new tab got another place: \(tab.window.frame), before \(before)")
            main.show()
            await pause(900)
            expect(isClose(main.window.frame, before), "tabs: the first tab got another place: \(main.window.frame), before \(before)")
            tab.window.close()
            await pause(900)
            expect(isClose(main.window.frame, before), "tabs: the place changed when a tab was closed")
        }
        print("tabs checked")
    }
    main.window.close()
    await pause(400)
}

let all: Set = ["open", "minimize", "large", "warp", "desktop", "tabs"]
let chosen = Set(CommandLine.arguments.dropFirst())
guard chosen.isSubset(of: all) else {
    print("Unknown: \(chosen.subtracting(all).sorted()). Choose from \(all.sorted())")
    exit(2)
}
NSApplication.shared.setActivationPolicy(.regular)
DispatchQueue.main.async {
    Task { @MainActor in
        await check(chosen.isEmpty ? all : chosen)
        for (name, values) in times {
            let sorted = values.sorted()
            print("\(name): median \(Int(sorted[sorted.count / 2])) ms, \(Int(sorted[0]))-\(Int(sorted.last!)) ms, \(sorted.count) times")
        }
        for failure in failures { print("FAILED \(failure)") }
        print(failures.isEmpty ? "All windows were in the right place" : "\(failures.count) checks failed")
        exit(failures.isEmpty ? 0 : 1)
    }
}
NSApplication.shared.run()
