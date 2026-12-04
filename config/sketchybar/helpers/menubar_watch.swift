// menubar_watch — hides sketchybar's item content while the (auto-hidden)
// macOS menu bar is revealed, so the native menu bar sits cleanly inside the
// empty sketchybar pill instead of overlapping the items.
//
// How it works: the WindowServer owns a "Menubar" window at the main-menu
// window level. While auto-hidden it sits just above the top of its display
// (e.g. y = -33 on the built-in screen); when revealed it slides down to the
// display's top edge. We watch its frame and, on each transition, animate the
// y_offset of every item so the content slides out of (and back into) the bar.
// Item windows are clipped to the bar height, so an offset >= bar height makes
// the content invisible. No plugin script touches y_offset, so this never
// fights with scripts that toggle `drawing`.
//
// Cost: each frame query is a WindowServer round-trip (~0.4 ms CPU), so we
// avoid polling when nothing can happen. An invisible 2px tracking strip at
// each screen's top edge wakes us only when the cursor touches it — that's
// what reveals the menu bar. (A global mouse-moved monitor costs ~3% CPU
// while the mouse moves, just for event delivery.) Then we poll fast until it
// has hidden again. A slow fallback poll catches keyboard reveals (ctrl+F2).
//
// Usage: menubar_watch [sketchybar-pid]
//   Exits on its own once the given sketchybar process is gone.

import AppKit

let fastPoll: TimeInterval = 0.016     // while the cursor is near the top / menu bar out
let fallbackPoll: TimeInterval = 1.0   // otherwise
let edgeHeight: CGFloat = 2            // px tall tracking strip at each screen's top edge
let topBand: CGFloat = 40              // keep fast-polling while the cursor is this close to the top
let hiddenOffset = -30                 // > bar height (28) so the content is fully clipped
let hideAnimation = ["--animate", "tanh", "12"]
let showAnimation = ["--animate", "tanh", "10"]

let barPID: pid_t? = CommandLine.arguments.dropFirst().first.flatMap { pid_t($0) }
let menuLevel = Int(CGWindowLevelForKey(.mainMenuWindow))

// MARK: - WindowServer queries

func findMenubarWindows() -> [CGWindowID] {
  guard let list = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID)
    as? [[String: Any]] else { return [] }
  return list.compactMap { w in
    guard w[kCGWindowOwnerName as String] as? String == "Window Server",
          w[kCGWindowLayer as String] as? Int == menuLevel,
          (w[kCGWindowName as String] as? String).map({ $0 == "Menubar" }) ?? true,
          let id = w[kCGWindowNumber as String] as? Int
    else { return nil }
    return CGWindowID(id)
  }
}

func displayBounds() -> [CGRect] {
  var count: UInt32 = 0
  CGGetActiveDisplayList(0, nil, &count)
  var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
  CGGetActiveDisplayList(count, &ids, &count)
  return ids.prefix(Int(count)).map { CGDisplayBounds($0) }
}

/// How far the menu bar has slid down: 0 = fully hidden, `height` = fully
/// shown (max across displays). nil => cached window list is stale.
func menubarExtent(_ ids: [CGWindowID], _ displays: [CGRect]) -> CGFloat? {
  guard !ids.isEmpty else { return nil }
  var ptrs = ids.map { UnsafeRawPointer(bitPattern: UInt($0)) }
  guard let arr = CFArrayCreate(nil, &ptrs, ptrs.count, nil),
        let descs = CGWindowListCreateDescriptionFromArray(arr) as? [[String: Any]],
        descs.count == ids.count
  else { return nil }

  var extent: CGFloat = 0
  for d in descs {
    guard let dict = d[kCGWindowBounds as String] as? [String: Any],
          let r = CGRect(dictionaryRepresentation: dict as CFDictionary) else { continue }
    // Match the menu bar to its display (same x-origin and width, top edge
    // within one menu-bar height), then measure how far it has slid down.
    for db in displays where abs(db.minX - r.minX) < 1 && abs(db.width - r.width) < 1 {
      let shown = r.maxY - db.minY
      if shown >= -1 && shown <= 2 * r.height { extent = max(extent, min(shown, r.height)) }
    }
  }
  return extent
}

// MARK: - sketchybar

func sketchybar(_ args: [String]) {
  let p = Process()
  p.executableURL = URL(fileURLWithPath: "/usr/bin/env")
  p.arguments = ["sketchybar"] + args
  try? p.run()
  p.waitUntilExit()
}

func apply(hidden: Bool) {
  sketchybar((hidden ? hideAnimation : showAnimation)
             + ["--set", "/.*/", "y_offset=\(hidden ? hiddenOffset : 0)"])
}

// MARK: - State machine

// Window IDs and display layout only change on display reconfiguration, so
// they're cached and refreshed on screen changes or when a window vanishes.
var windows = findMenubarWindows()
var displays = displayBounds()
var revealed = false
var lastExtent: CGFloat = 0
var fastTimer: Timer?

func rescan() {
  windows = findMenubarWindows()
  displays = displayBounds()
}

// Screen frames in Cocoa coordinates (bottom-left origin), cached.
var screenFrames = NSScreen.screens.map(\.frame)

func nearTop(_ p: NSPoint) -> Bool {
  for f in screenFrames where p.y >= f.maxY - topBand && p.y <= f.maxY && p.x >= f.minX && p.x < f.maxX {
    return true
  }
  return false
}

func cursorNearTop() -> Bool { nearTop(NSEvent.mouseLocation) }

func check() {
  var state = menubarExtent(windows, displays)
  if state == nil { rescan(); state = menubarExtent(windows, displays) }
  guard let extent = state else { return }
  defer { lastExtent = extent }

  if !revealed && extent > 2 && extent >= lastExtent {
    // Starting to slide in (or already in): get out of the way.
    revealed = true
    apply(hidden: true)
  } else if revealed && (extent < lastExtent || extent <= 2) {
    // First frame of the slide-up: come back right away instead of waiting
    // for the menu bar to finish hiding.
    revealed = false
    apply(hidden: false)
  }
}

func startFastPolling() {
  guard fastTimer == nil else { return }
  let t = Timer(timeInterval: fastPoll, repeats: true) { timer in
    check()
    if !revealed && !cursorNearTop() { timer.invalidate(); fastTimer = nil }
  }
  RunLoop.main.add(t, forMode: .common)
  fastTimer = t
}

// MARK: - Top-edge tracking strips

// An invisible strip along the top edge of each screen, just below the menu
// bar's window level, with a tracking area: WindowServer tells us only when
// the cursor enters it — no per-mouse-move cost. Once the menu bar slides in
// it covers the strip, so clicks on the menu bar are unaffected. It is not
// shown in fullscreen spaces (no .fullScreenAuxiliary), where sketchybar is
// hidden anyway.
final class EdgeView: NSView {
  override func updateTrackingAreas() {
    super.updateTrackingAreas()
    trackingAreas.forEach(removeTrackingArea)
    addTrackingArea(NSTrackingArea(
      rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
      owner: self, userInfo: nil))
  }
  override func mouseEntered(with event: NSEvent) { startFastPolling() }
}

// AppKit normally pushes windows below the menu bar; the strip must sit at y=0.
final class EdgePanel: NSPanel {
  override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

var edgeWindows: [NSWindow] = []

func buildEdgeStrips() {
  edgeWindows.forEach { $0.orderOut(nil) }
  edgeWindows = NSScreen.screens.map { s in
    let f = NSRect(x: s.frame.minX, y: s.frame.maxY - edgeHeight,
                   width: s.frame.width, height: edgeHeight)
    let w = EdgePanel(contentRect: f, styleMask: [.borderless, .nonactivatingPanel],
                      backing: .buffered, defer: false)
    w.level = NSWindow.Level(rawValue: menuLevel - 1)
    w.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
    // Fully transparent pixels are click-through (and thus untracked);
    // near-zero alpha keeps the strip invisible but hit-testable.
    w.backgroundColor = NSColor(white: 0, alpha: 0.001)
    w.isOpaque = false
    w.hasShadow = false
    w.isReleasedWhenClosed = false
    w.contentView = EdgeView(frame: NSRect(origin: .zero, size: f.size))
    w.setFrame(f, display: false)
    w.orderFrontRegardless()
    return w
  }
}

// MARK: - Main

let app = NSApplication.shared
app.setActivationPolicy(.prohibited)  // no Dock icon, never activates

// Start from a known state (e.g. after a reload while the menu bar is open).
apply(hidden: false)
buildEdgeStrips()

// Fallback for reveals not driven by the cursor, plus the parent liveness check.
let fallback = Timer(timeInterval: fallbackPoll, repeats: true) { _ in
  if let pid = barPID, kill(pid, 0) != 0 { exit(0) }
  guard fastTimer == nil else { return }
  check()
  if revealed { startFastPolling() }
}
fallback.tolerance = 0.25
RunLoop.main.add(fallback, forMode: .common)

NotificationCenter.default.addObserver(
  forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
) { _ in
  screenFrames = NSScreen.screens.map(\.frame)
  rescan()
  buildEdgeStrips()
}

if cursorNearTop() { startFastPolling() }
app.run()
