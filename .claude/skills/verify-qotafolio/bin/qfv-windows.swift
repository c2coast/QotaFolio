#!/usr/bin/env swift
// qfv-windows: what python cannot read of the Mac's windows, for `qfv deck`. It reads, and never changes anything.
//
// It is compiled by `qfv deck` into .build/verify/tools/ and called by qfv-deck. It posts no event, asks for no
// permission, and reads no window's title: it needs neither Accessibility nor Screen Recording.
//
//   qfv-windows lock                    {"locked":true|false}: whether the screen is locked
//   qfv-windows screen                  the primary screen: its height, and its visible frame, in Cocoa points
//   qfv-windows pid <bundle id>         the pids of the running apps of that bundle identifier
//   qfv-windows list                    one sample, as below
//   qfv-windows sample <hz>             one sample line, <hz> times a second, until it is stopped or its parent ends
//
// A sample is one JSON line: {"t": ms since 1970, "front": {"pid":…, "bundle":…}, "windows": [window, ...]}. The windows
// are the on-screen ones, in the window server's order, the front window first. A window is {"n": number,
// "pid": owner, "layer": layer, "bounds": [x, y, w, h], "alpha": alpha}. Bounds have their origin at the top left of the
// primary screen, as the window list gives them.
//
// Test seam: with QFV_TEST_SCREEN_LOCKED set to 1 or 0, `lock` answers that and reads no session. `qfv deck` tests its
// refusal of a locked screen this way, because a test must not lock the screen.
import AppKit
import CoreGraphics
import Foundation

func line(_ object: [String: Any]) -> String {
    let data = (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])) ?? Data("{}".utf8)
    return String(decoding: data, as: UTF8.self)
}

func say(_ object: [String: Any]) {
    FileHandle.standardOutput.write(Data((line(object) + "\n").utf8))
}

func locked() -> Bool {
    if let seam = ProcessInfo.processInfo.environment["QFV_TEST_SCREEN_LOCKED"] { return seam == "1" }
    guard let session = CGSessionCopyCurrentDictionary() as? [String: Any] else { return false }
    return (session["CGSSessionScreenIsLocked"] as? Bool) ?? ((session["CGSSessionScreenIsLocked"] as? Int) == 1)
}

func number(_ value: Any?) -> Double {
    (value as? NSNumber)?.doubleValue ?? 0
}

func sample() -> [String: Any] {
    let info = (CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]]) ?? []
    var windows: [[String: Any]] = []
    for entry in info {
        guard let bounds = entry[kCGWindowBounds as String] as? [String: Any] else { continue }
        windows.append([
            "n": Int(number(entry[kCGWindowNumber as String])),
            "pid": Int(number(entry[kCGWindowOwnerPID as String])),
            "layer": Int(number(entry[kCGWindowLayer as String])),
            "bounds": [number(bounds["X"]), number(bounds["Y"]), number(bounds["Width"]), number(bounds["Height"])],
            "alpha": entry[kCGWindowAlpha as String].map { number($0) } ?? 1,
        ])
    }
    let front = NSWorkspace.shared.frontmostApplication
    return [
        "t": Int((Date().timeIntervalSince1970 * 1000).rounded()),
        "front": ["pid": Int(front?.processIdentifier ?? 0), "bundle": front?.bundleIdentifier ?? ""],
        "windows": windows,
    ]
}

let arguments = CommandLine.arguments
guard arguments.count >= 2 else {
    FileHandle.standardError.write(Data("usage: qfv-windows lock|screen|pid <bundle id>|list|sample <hz>\n".utf8))
    exit(64)
}

switch arguments[1] {
case "lock":
    say(["locked": locked()])
case "screen":
    guard let primary = NSScreen.screens.first else {
        FileHandle.standardError.write(Data("qfv-windows: no screen\n".utf8))
        exit(1)
    }
    let visible = primary.visibleFrame
    say(["primaryHeight": primary.frame.height, "primaryWidth": primary.frame.width,
         "visible": [visible.minX, visible.minY, visible.width, visible.height]])
case "pid":
    guard arguments.count == 3 else { exit(64) }
    say(["pids": NSRunningApplication.runningApplications(withBundleIdentifier: arguments[2]).map { Int($0.processIdentifier) }])
case "list":
    print(line(sample()))
case "sample":
    guard arguments.count == 3, let hz = Double(arguments[2]), hz > 0 else { exit(64) }
    setvbuf(stdout, nil, _IOLBF, 0)
    let parent = getppid()
    // The run loop runs, so that NSWorkspace hears the front app change. Each tick prints one line.
    let timer = Timer(timeInterval: 1 / hz, repeats: true) { _ in
        if getppid() != parent { exit(0) }  // the script that started it ended: stop, whatever way it ended
        print(line(sample()))
    }
    RunLoop.main.add(timer, forMode: .common)
    signal(SIGPIPE, SIG_DFL)
    RunLoop.main.run()
default:
    FileHandle.standardError.write(Data("qfv-windows: unknown command \(arguments[1])\n".utf8))
    exit(64)
}
