import AppKit
import CoreGraphics
import Foundation
import ITerm2
import Panes

/// `tools/panes`: iTerm2's windows and panes as the reader of panes reads them, for a person at a terminal and for
/// the proof of the Deck. For each window it prints the window's frame, and for each pane its bounds, its first cell,
/// its count of lines and whether the pane has the focus. It reads and changes nothing. It prints no line's text
/// unless it is given `--text`, since a pane says what the owner's sessions say.
///
/// `--shape` prints each line's length in cells under its pane, which says where the rows are and not what they say.
/// `--time` prints the median and the 95th percentile of 100 reads of each pane, in milliseconds.
/// The shell script `tools/panes` builds this. It runs under the terminal's own permission to read Accessibility.
@main
enum PanesTool {
    static func main() {
        let flags = Set(CommandLine.arguments.dropFirst())
        let known: Set<String> = ["--shape", "--text", "--time"]
        guard flags.isSubset(of: known) else {
            print("usage: tools/panes [--shape] [--text] [--time]")
            exit(64)
        }
        print("allowed: \(PaneAccess.isAllowed)")
        guard PaneAccess.isAllowed else { exit(1) }
        guard let iterm = NSRunningApplication.runningApplications(withBundleIdentifier: ITerm2Identity.bundleID).first else {
            print("iTerm2 is not running")
            return
        }
        let panes = LivePanes()
        let focused = panes.focusedPane(processID: iterm.processIdentifier)
        for (number, window) in panes.windows(processID: iterm.processIdentifier).enumerated() {
            print("window \(number + 1): \(rect(window.frame))")
            for (index, handle) in window.panes.enumerated() {
                guard let pane = panes.read(handle) else {
                    print("  pane \(index + 1): not on screen")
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
        if let focused, panes.read(focused) == nil { print("the focused pane does not read") }
        if focused == nil { print("no pane has the focus") }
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
        let whole = measure { _ = panes.read(handle) }
        let bounds = measure { _ = panes.bounds(of: handle) }
        print(String(format: "    read ms: median %.2f p95 %.2f | bounds ms: median %.2f p95 %.2f", whole[50], whole[94], bounds[50], bounds[94]))
    }
}
