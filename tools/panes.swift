import AppKit
import CoreGraphics
import DeckWindow
import Foundation
import ITerm2
import Panes

/// `tools/panes`: iTerm2's windows and panes as the reader of panes reads them, for a person at a terminal and for
/// the proof of the Deck. For each window it prints the window's frame, and for each pane its bounds, its first cell,
/// its count of lines and whether the pane has the focus. It reads and changes nothing. It prints no line's text
/// unless it is given `--text`, since a pane says what the owner's sessions say.
///
/// `--shape` prints each line's length in cells under its pane, which says where the rows are and not what they say.
/// `--time` prints the median and the 95th percentile of 100 reads of each pane, in milliseconds, and the CPU time this
/// process spent in one read, on average: what a read costs the app, beside what it waits for iTerm2.
///
/// `--rows` is for `qfv deck`. It prints one JSON line for each pane and nothing else: the window's frame, the pane's
/// bounds, its first cell, its count of lines, its focus, and `AgentRows` on its lines, which is the lines and columns
/// of Claude Code's agent rows and never what a line says. A frame is `[x, y, width, height]` in points from the top
/// left of the primary screen, as the window list gives it. `--window x,y,width,height` keeps only the window whose
/// frame is that, each number within 2 points, and fails with status 3 when none is. `--capture <file>` writes the
/// lines of the one pane of that window that holds agent rows, as the files of app/deck/window/tests/fixtures/ are:
/// each line with its trailing spaces cut, one line for each row. It needs `--window`, and fails with status 4 when
/// the window holds no pane with agent rows, or more than one. A capture says what a session says: the caller keeps
/// it out of the repository until a person has read it.
///
/// The shell script `tools/panes` builds this. It runs under the terminal's own permission to read Accessibility.
@main
enum PanesTool {
    static let usage = "usage: tools/panes [--shape] [--text] [--time] [--rows [--window x,y,w,h] [--capture file]]"

    static func main() {
        var arguments = Array(CommandLine.arguments.dropFirst())
        var window: [Double]?
        var capture: String?
        func take(_ name: String) -> String? {
            guard let at = arguments.firstIndex(of: name) else { return nil }
            guard at + 1 < arguments.count else { fail(usage, 64) }
            defer { arguments.removeSubrange(at...at + 1) }
            return arguments[at + 1]
        }
        window = take("--window").map { $0.split(separator: ",").compactMap { Double($0) } }
        capture = take("--capture")
        let flags = Set(arguments)
        let known: Set<String> = ["--shape", "--text", "--time", "--rows"]
        guard flags.isSubset(of: known), window == nil || window?.count == 4,
              flags.contains("--rows") || (window == nil && capture == nil),
              capture == nil || window != nil else { fail(usage, 64) }
        let rowsMode = flags.contains("--rows")
        if !rowsMode { print("allowed: \(PaneAccess.isAllowed)") }
        guard PaneAccess.isAllowed else { fail("Accessibility is not allowed for this terminal", 1) }
        guard let iterm = NSRunningApplication.runningApplications(withBundleIdentifier: ITerm2Identity.bundleID).first else {
            if rowsMode { fail("iTerm2 is not running", 2) }
            print("iTerm2 is not running")
            return
        }
        let panes = LivePanes()
        var windows = panes.windows(processID: iterm.processIdentifier)
        if let window {
            windows = windows.filter { zip(frame($0.frame), window).allSatisfy { abs($0 - $1) <= 2 } }
            if windows.isEmpty { fail("no window of iTerm2 has the frame \(window)", 3) }
        }
        if rowsMode {
            rows(windows, panes, process: iterm.processIdentifier, capture: capture)
            return
        }
        let focused = panes.focusedPane(processID: iterm.processIdentifier).found
        for (number, window) in windows.enumerated() {
            print("window \(number + 1): \(rect(window.frame))")
            for (index, handle) in window.panes.enumerated() {
                let answer = panes.read(handle)
                guard let pane = answer.found else {
                    print("  pane \(index + 1): " + (answer == .unanswered ? "no answer" : "not on screen"))
                    continue
                }
                let focus = handle == focused ? "focus" : "no focus"
                print("  pane \(index + 1): bounds \(rect(pane.bounds)) first cell \(rect(pane.firstCell)) lines \(pane.lines.count) \(focus)")
                if flags.contains("--shape") {
                    print("    cells: " + pane.lines.map { String($0.count) }.joined(separator: " "))
                }
                if flags.contains("--text") {
                    for line in pane.lines { print("    |" + line) }
                }
                if flags.contains("--time") {
                    time(panes, handle)
                }
            }
        }
        if let focused, panes.read(focused).found == nil { print("the focused pane does not read") }
        if focused == nil { print("no pane has the focus") }
    }

    /// The JSON lines of `--rows`, and the capture of `--capture`.
    static func rows(_ windows: [LivePanes.Window], _ panes: LivePanes, process: pid_t, capture: String?) {
        let focused = panes.focusedPane(processID: process).found
        var withRows: [Pane] = []
        for (number, window) in windows.enumerated() {
            for (index, handle) in window.panes.enumerated() {
                guard let pane = panes.read(handle).found else { continue }
                let found = AgentRows.find(in: pane.lines)
                if found != nil { withRows.append(pane) }
                var line: [String: Any] = [
                    "window": frame(window.frame), "windowNumber": number + 1, "pane": index + 1,
                    "bounds": frame(pane.bounds), "cell": frame(pane.firstCell), "lines": pane.lines.count,
                    "focus": handle == focused,
                ]
                line["rows"] = found.map { ["first": $0.first, "last": $0.last, "rule": $0.rule, "namesEnd": $0.namesEnd, "timesBegin": $0.timesBegin.map { $0 as Any } ?? NSNull()] } ?? NSNull()
                emit(line)
            }
        }
        guard let capture else { return }
        guard withRows.count == 1 else { fail("the window holds \(withRows.count) panes with agent rows, and a capture needs exactly one", 4) }
        let text = withRows[0].lines.map { String($0.reversed().drop(while: \.isWhitespace).reversed()) }.joined(separator: "\n") + "\n"
        do { try text.write(toFile: capture, atomically: true, encoding: .utf8) } catch { fail("the capture was not written: \(error)", 5) }
        emit(["capture": capture, "lines": withRows[0].lines.count])
    }

    static func emit(_ line: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: line, options: [.sortedKeys]) else { return }
        print(String(decoding: data, as: UTF8.self))
    }

    static func fail(_ text: String, _ status: Int32) -> Never {
        FileHandle.standardError.write(Data((text + "\n").utf8))
        exit(status)
    }

    static func frame(_ r: CGRect) -> [Double] {
        [r.minX, r.minY, r.width, r.height]
    }

    static func rect(_ r: CGRect) -> String {
        "(\(Int(r.minX)),\(Int(r.minY))) \(Int(r.width))x\(Int(r.height))"
    }

    static func time(_ panes: LivePanes, _ handle: PaneHandle) {
        func measure(_ body: () -> Void) -> [Double] {
            (0..<100).map { _ in
                let start = DispatchTime.now().uptimeNanoseconds
                body()
                return Double(DispatchTime.now().uptimeNanoseconds - start) / 1e6
            }.sorted()
        }
        let cpu0 = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
        let whole = measure { _ = panes.read(handle) }
        let cpu = Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - cpu0) / 1e6 / 100
        let bounds = measure { _ = panes.bounds(of: handle) }
        print(String(format: "    read ms: median %.2f p95 %.2f, this process's CPU %.3f a read | bounds ms: median %.2f p95 %.2f", whole[50], whole[94], cpu, bounds[50], bounds[94]))
    }
}
