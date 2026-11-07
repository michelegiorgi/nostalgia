// Prints the on-screen windows of one process: layer, title, origin, and size, in points,
// with 0,0 at the top-left of the display that shows the menu bar.
// This is how a full-screen launch is checked without a screenshot.
//
//   swift Scripts/windows.swift <pid>
//
// A full-screen window sits at layer 25 and matches the monitor's frame exactly.
import CoreGraphics

guard CommandLine.arguments.count > 1, let pid = Int(CommandLine.arguments[1]) else {
    print("usage: swift Scripts/windows.swift <pid>")
    exit(1)
}
let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
for window in windows where (window[kCGWindowOwnerPID as String] as? Int) == pid {
    let bounds = window[kCGWindowBounds as String] as? [String: Any] ?? [:]
    let layer = window[kCGWindowLayer as String] ?? "?"
    let title = window[kCGWindowName as String] ?? ""
    print("layer=\(layer) x=\(bounds["X"] ?? "?") y=\(bounds["Y"] ?? "?") \(bounds["Width"] ?? "?")x\(bounds["Height"] ?? "?") \(title)")
}
