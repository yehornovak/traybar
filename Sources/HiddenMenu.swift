import AppKit

// Query the owner directly. MenuBarAgent drops hidden items from its own tree.
struct HiddenMenu {
  struct Row {
    let title: String
    let enabled: Bool
    let mark: String?
    let element: AXUIElement
    let children: [Row]
  }
  let button: AXUIElement
  let rows: [Row]?

  private static func read(_ item: AXUIElement, _ key: String) -> CFTypeRef? {
    var result: CFTypeRef?
    AXUIElementCopyAttributeValue(item, key as CFString, &result)
    return result
  }

  private static func children(_ item: AXUIElement) -> [AXUIElement] {
    read(item, "AXChildren") as? [AXUIElement] ?? []
  }

  static func load(_ id: String, direct: Bool) -> HiddenMenu? {
    guard id != own, !id.hasPrefix("com.apple."), AXIsProcessTrusted() else { return nil }
    for app in NSRunningApplication.runningApplications(withBundleIdentifier: id) {
      let root = AXUIElementCreateApplication(app.processIdentifier)
      AXUIElementSetMessagingTimeout(root, 0.25)
      guard let extras = read(root, "AXExtrasMenuBar"),
        CFGetTypeID(extras) == AXUIElementGetTypeID(),
        let item = children(extras as! AXUIElement).first(where: {
          read($0, "AXRole") as? String == "AXMenuBarItem"
        })
      else { continue }
      let fallback = HiddenMenu(button: item, rows: nil)
      guard !direct, let menu = children(item).first, read(menu, "AXRole") as? String == "AXMenu"
      else { return fallback }
      let deadline = ProcessInfo.processInfo.systemUptime + 0.65
      var budget = 120
      func collect(_ node: AXUIElement, depth: Int) -> [Row]? {
        guard depth < 5 else { return nil }
        var rows = [Row]()
        for child in children(node) {
          budget -= 1
          guard budget >= 0, ProcessInfo.processInfo.systemUptime < deadline,
            read(child, "AXRole") as? String == "AXMenuItem",
            let enabled = read(child, "AXEnabled") as? Bool
          else { return nil }
          if read(child, "AXHidden") as? Bool == true { continue }
          let title = read(child, "AXTitle") as? String ?? ""
          guard !title.isEmpty || !enabled else { return nil }
          var nested = [Row]()
          if let sub = children(child).first {
            guard read(sub, "AXRole") as? String == "AXMenu",
              let items = collect(sub, depth: depth + 1)
            else { return nil }
            nested = items
          }
          rows.append(
            Row(
              title: title, enabled: enabled, mark: read(child, "AXMenuItemMarkChar") as? String,
              element: child, children: nested))
        }
        return rows.contains(where: { !$0.title.isEmpty }) ? rows : nil
      }
      return HiddenMenu(button: item, rows: collect(menu, depth: 0))
    }
    return nil
  }

  static func press(_ element: AXUIElement) {
    AXUIElementSetMessagingTimeout(element, 0.45)
    // Menu tracking can outlive the AX timeout. Never repeat a command.
    let code = AXUIElementPerformAction(element, "AXPress" as CFString)
    if code != .success && code != .cannotComplete { DispatchQueue.main.async { NSSound.beep() } }
  }

  @MainActor static func render(_ rows: [Row], target: Tray) -> NSMenu {
    let menu = NSMenu()
    menu.autoenablesItems = false
    for row in rows {
      if row.title.isEmpty {
        menu.addItem(.separator())
        continue
      }
      let item = NSMenuItem(title: row.title, action: nil, keyEquivalent: "")
      item.isEnabled = row.enabled
      if let mark = row.mark, !mark.isEmpty {
        item.state = ["–", "-"].contains(mark) ? .mixed : .on
      }
      if !row.children.isEmpty {
        item.submenu = render(row.children, target: target)
      } else {
        item.representedObject = row
        item.target = target
        item.action = #selector(Tray.runCommand(_:))
      }
      menu.addItem(item)
    }
    return menu
  }
}
