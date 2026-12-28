import SwiftUI

// MenuBarAgent hosts the real button in another process on macOS 27.
// Anchor the panel to the display's menu bar, not the proxy view's vertical origin.
final class TrayPanel: NSPanel {
  override var canBecomeKey: Bool { true }
  private var host: NSHostingController<Content>!
  private var outside: Any?
  private var anchor = NSPoint.zero
  var isShown: Bool { isVisible }
  init() {
    super.init(
      contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered,
      defer: false)
    isOpaque = false
    backgroundColor = .clear
    level = .popUpMenu
    hasShadow = true
    collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary, .transient]
    isReleasedWhenClosed = false
  }
  func install(_ tray: Tray) {
    host = NSHostingController(rootView: Content(tray: tray))
    host.sizingOptions = []
    host.view.focusRingType = .none
    let glass = NSGlassEffectView()
    glass.cornerRadius = 22
    glass.focusRingType = .none
    glass.wantsLayer = true
    glass.layer?.cornerRadius = glass.cornerRadius
    glass.layer?.masksToBounds = true
    glass.contentView = host.view
    contentView = glass
  }
  func position() {
    guard let screen = NSScreen.screens.first(where: { $0.frame.contains(anchor) }) ?? NSScreen.main
    else { return }
    let f = screen.frame
    let size = host.sizeThatFits(in: CGSize(width: 420, height: 710))
    let x = min(max(anchor.x - size.width / 2, f.minX + 6), f.maxX - size.width - 6)
    let top = min(
      anchor.y - 20, f.maxY - max(NSStatusBar.system.thickness, screen.safeAreaInsets.top) - 6)
    let newFrame = NSRect(x: x, y: top - size.height, width: size.width, height: size.height)
      .integral
    if newFrame != frame { setFrame(newFrame, display: true) }
    host.view.frame = CGRect(origin: .zero, size: newFrame.size)
  }
  func present(at point: NSPoint) {
    anchor = point
    position()
    makeKeyAndOrderFront(nil)
    if outside == nil {
      outside = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) {
        [weak self] event in
        guard let self else { return }
        let pt = NSEvent.mouseLocation
        if abs(pt.x - self.anchor.x) < 15 && pt.y > self.frame.maxY { return }
        self.performClose(nil)
      }
    }
  }
  override func cancelOperation(_ sender: Any?) { performClose(nil) }
  override func performClose(_ sender: Any?) {
    if let outside {
      NSEvent.removeMonitor(outside)
      self.outside = nil
    }
    orderOut(nil)
  }
}
