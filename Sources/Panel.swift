import SwiftUI

// MenuBarAgent hosts the real button in another process on macOS 27.
// Anchor the panel to the display's menu bar, not the proxy view's vertical origin.
final class TrayPanel: NSPanel {
  override var canBecomeKey: Bool { true }
  private var host: NSHostingController<Content>!
  private var outside: Any?
  private var anchor = NSPoint.zero
  private var closing = false
  private var motion: Timer?
  private var goal: NSRect?
  private var reduced: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
  var isShown: Bool { isVisible && !closing }

  // One interruptible transition keeps the top edge anchored under the arrows.
  private func transition(to target: NSRect, opacity: CGFloat, duration: TimeInterval) {
    motion?.invalidate()
    let start = frame
    let from = alphaValue
    let clock = ProcessInfo.processInfo.systemUptime
    goal = target
    func apply(_ amount: CGFloat) {
      let eased = 1 - pow(1 - amount, 3)
      let rect = CGRect(
        x: start.minX + (target.minX - start.minX) * eased,
        y: start.minY + (target.minY - start.minY) * eased,
        width: start.width + (target.width - start.width) * eased,
        height: start.height + (target.height - start.height) * eased
      ).integral
      if frame != rect { setFrame(rect, display: true) }
      alphaValue = from + (opacity - from) * eased
      if amount >= 1 {
        motion?.invalidate()
        motion = nil
        goal = nil
        if closing {
          orderOut(nil)
          closing = false
          ignoresMouseEvents = false
        } else {
          host.view.frame = CGRect(origin: .zero, size: target.size)
        }
      }
    }
    if reduced || (start == target && from == opacity) {
      apply(1)
      return
    }
    let timer = Timer(timeInterval: 1.0 / 90, repeats: true) { _ in
      MainActor.assumeIsolated {
        apply(min(1, (ProcessInfo.processInfo.systemUptime - clock) / duration))
      }
    }
    motion = timer
    RunLoop.main.add(timer, forMode: .common)
  }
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
    if !isVisible {
      setFrame(newFrame, display: false)
      host.view.frame = CGRect(origin: .zero, size: newFrame.size)
    } else if !closing && (goal ?? frame) != newFrame {
      if !reduced {
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0.12
        fade.toValue = 1
        fade.duration = 0.2
        host.view.layer?.add(fade, forKey: "content")
      }
      transition(to: newFrame, opacity: 1, duration: 0.21)
    }
  }
  func present(at point: NSPoint) {
    anchor = point
    let opening = !isVisible || closing
    if opening {
      motion?.invalidate()
      goal = nil
      closing = false
      ignoresMouseEvents = false
    }
    position()
    let target = goal ?? frame
    if !isVisible && !reduced {
      alphaValue = 0
      setFrame(target.offsetBy(dx: 0, dy: 5), display: false)
    }
    makeKeyAndOrderFront(nil)
    if opening { transition(to: target, opacity: 1, duration: 0.16) }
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
    guard isShown else { return }
    closing = true
    ignoresMouseEvents = true
    transition(to: frame, opacity: 0, duration: 0.11)
  }
}
