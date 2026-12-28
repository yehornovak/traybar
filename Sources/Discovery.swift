import AppKit
import ApplicationServices

let own = "com.yehornovak.traybar"
let sampleIDs = [
  "com.bitwarden.desktop", "com.anthropic.claudefordesktop", "com.yehornovak.shakedrop",
]
func running() -> Set<String> {
  Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier)).union([own])
}

struct Entry: Identifiable {
  let id: String
  let name: String
  let icon: NSImage
  init?(_ id: String) {
    guard id != own, !id.hasPrefix("com.apple."),
      let url = NSRunningApplication.runningApplications(withBundleIdentifier: id).first?.bundleURL
        ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)
    else { return nil }
    self.id = id
    name = url.deletingPathExtension().lastPathComponent
    icon = NSWorkspace.shared.icon(forFile: url.path)
  }
}

enum Bar {
  static let worker = DispatchQueue(label: "Traybar.read")
  static func scan() -> [String: AXUIElement]? {
    guard AXIsProcessTrusted(),
      let agent = NSRunningApplication.runningApplications(
        withBundleIdentifier: "com.apple.MenuBarAgent"
      ).first
    else { return nil }
    let pid = agent.processIdentifier
    let root = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(root, 0.2)
    let deadline = ProcessInfo.processInfo.systemUptime + 2
    var found = [String: AXUIElement]()
    var remaining = 2048
    func attribute(_ node: AXUIElement, _ key: String) -> CFTypeRef? {
      var result: CFTypeRef?
      AXUIElementCopyAttributeValue(node, key as CFString, &result)
      return result
    }
    func visit(_ node: AXUIElement, _ depth: Int) {
      remaining -= 1
      guard remaining > 0, depth <= 6, ProcessInfo.processInfo.systemUptime < deadline else {
        return
      }
      var owner: pid_t = 0
      guard AXUIElementGetPid(node, &owner) == .success else { return }
      if owner != pid {
        if let id = NSRunningApplication(processIdentifier: owner)?.bundleIdentifier,
          found[id] == nil
        {
          found[id] = node
        }
        return
      }
      for child in attribute(node, "AXChildren") as? [AXUIElement] ?? [] { visit(child, depth + 1) }
    }
    for window in attribute(root, "AXChildren") as? [AXUIElement] ?? [] {
      if attribute(window, "AXRole") as? String == "AXWindow" { visit(window, 0) }
    }
    guard remaining > 0, ProcessInfo.processInfo.systemUptime < deadline else { return nil }
    return found
  }

}

func allowed(_ active: Set<String>, hiding: Set<String>) -> [String] {
  active.subtracting(hiding.filter { !$0.hasPrefix("com.apple.") }).union([own]).sorted()
}

// MenuBarAgent can report the previous AX tree for several frames after
// the visible icons have changed. Require two matching observations.
struct FilterCheck {
  let required: Set<String>
  let hidden: Set<String>
  private var previous: Set<String>?

  init(baseline: Set<String>, hidden: Set<String>) {
    required = baseline.subtracting(hidden).union([own])
    self.hidden = hidden
  }

  mutating func confirmed(_ ids: Set<String>?) -> Bool {
    guard let ids, !ids.isEmpty, required.isSubset(of: ids), ids.isDisjoint(with: hidden) else {
      previous = nil
      return false
    }
    defer { previous = ids }
    return previous == ids
  }
}

func knownItems(visible: Set<String>, applied: Set<String>, running: Set<String>) -> Set<String> {
  visible.union(applied.intersection(running))
}

// Order belongs to Traybar, independently of the macOS menu bar and settings list.
enum IconOrder {
  static func merged(_ saved: [String], with current: [String]) -> [String] {
    var seen = Set<String>()
    return (saved + current).filter { seen.insert($0).inserted }
  }

  static func moving(_ id: String, in ids: [String], to index: Int) -> [String] {
    guard let from = ids.firstIndex(of: id), ids.indices.contains(index) else { return ids }
    var result = ids
    result.remove(at: from)
    result.insert(id, at: index)
    return result
  }

  static func saving(_ visible: [String], in saved: [String]) -> [String] {
    let slots = Set(visible)
    var next = visible.makeIterator()
    return merged(saved, with: visible).map { slots.contains($0) ? next.next() ?? $0 : $0 }
  }
}
