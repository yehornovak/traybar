import AppKit

// Only edit existing, unambiguous third-party records.
struct SwitchTable {
  private var records: [[String: Any]]
  private var indices = [String: [Int]]()
  init?(_ data: Data) {
    guard data.count <= 8 * 1024 * 1024,
      let rows = try? PropertyListSerialization.propertyList(from: data, format: nil)
        as? [[String: Any]],
      !rows.isEmpty, rows.count.isMultiple(of: 2)
    else { return nil }
    records = rows
    for i in stride(from: 0, to: rows.count, by: 2) {
      if let id = (rows[i]["bundle"] as? [String: Any])?["_0"] as? String,
        id != own, !id.isEmpty, !id.hasPrefix("com.apple.")
      {
        indices[id, default: []].append(i + 1)
      }
    }
  }
  func enabled(_ id: String) -> Bool? {
    guard let hits = indices[id], hits.count == 1, let index = hits.first,
      let value = records[index]["isAllowed"] as? NSNumber,
      CFGetTypeID(value) == CFBooleanGetTypeID()
    else { return nil }
    return value.boolValue
  }
  mutating func edit(_ id: String, enabled flag: Bool) -> Bool {
    guard enabled(id) != nil, let i = indices[id]?.first else { return false }
    records[i]["isAllowed"] = flag
    return true
  }
  private typealias Location = [String: [String: String]]
  private static func location(_ id: String) -> Location { ["bundle": ["_0": id]] }

  // Only extend a helper-only list. Unknown types, aliases and duplicates must
  // survive unchanged, including when another app edits the record later.
  mutating func attachOwner(_ id: String, verified: (String, [String]) -> Bool) -> [String]? {
    guard enabled(id) == true, let index = indices[id]?.first,
      let entries = records[index]["menuItemLocations"] as? [Location], !entries.isEmpty
    else { return nil }
    let helpers = entries.compactMap { $0["bundle"]?["_0"] }
    guard helpers.map(Self.location) == entries, Set(helpers).count == entries.count,
      helpers.allSatisfy({ !$0.isEmpty && $0 != id && $0 != own && !$0.hasPrefix("com.apple.") }),
      !stride(from: 1, to: records.count, by: 2).contains(where: { other in
        guard other != index, let list = records[other]["menuItemLocations"] as? [[String: Any]]
        else { return false }
        return list.contains { ($0["bundle"] as? [String: Any])?["_0"] as? String == id }
      }),
      verified(id, helpers)
    else { return nil }
    records[index]["menuItemLocations"] = entries + [Self.location(id)]
    return helpers
  }

  mutating func detachOwner(_ id: String, original: [String]) -> Bool {
    guard enabled(id) == true, let index = indices[id]?.first, !original.isEmpty,
      let entries = records[index]["menuItemLocations"] as? [Location],
      entries == (original + [id]).map(Self.location)
    else { return false }
    records[index]["menuItemLocations"] = original.map(Self.location)
    return true
  }

  func encoded() -> Data? {
    guard
      let bytes = try? PropertyListSerialization.data(
        fromPropertyList: records, format: .binary, options: 0),
      let copy = SwitchTable(bytes), (records as NSArray).isEqual(to: copy.records)
    else { return nil }
    return bytes
  }
}

enum MenuOwner {
  static func nested(_ helper: URL, in app: URL) -> Bool {
    let contents = app.resolvingSymlinksInPath().standardizedFileURL.appendingPathComponent(
      "Contents")
    return helper.resolvingSymlinksInPath().standardizedFileURL.path.hasPrefix(contents.path + "/")
  }

  static func verify(_ id: String, _ helpers: [String]) -> Bool {
    let apps = NSRunningApplication.runningApplications(withBundleIdentifier: id)
    guard apps.count == 1, let app = apps.first, let url = app.bundleURL,
      Bundle(url: url)?.bundleIdentifier == id
    else { return false }
    // Resolve by bundle, not by a common name or identifier prefix.
    for helper in helpers {
      guard let child = NSWorkspace.shared.urlForApplication(withBundleIdentifier: helper),
        nested(child, in: url), Bundle(url: child)?.bundleIdentifier == helper
      else { return false }
    }
    let root = AXUIElementCreateApplication(app.processIdentifier)
    AXUIElementSetMessagingTimeout(root, 0.2)
    var extras: CFTypeRef?
    guard AXUIElementCopyAttributeValue(root, "AXExtrasMenuBar" as CFString, &extras) == .success,
      let bar = extras, CFGetTypeID(bar) == AXUIElementGetTypeID()
    else { return false }
    var count: CFIndex = 0
    return AXUIElementGetAttributeValueCount(
      bar as! AXUIElement, kAXChildrenAttribute as CFString, &count) == .success && count > 0
  }
}

final class MenuSwitches {
  static let shared = MenuSwitches()
  private let folder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(
    "Library/Group Containers/group.com.apple.controlcenter/Library/Preferences", isDirectory: true)
  private var domain: CFString {
    folder.appendingPathComponent("group.com.apple.controlcenter").path as CFString
  }
  private let key = "trackedApplications" as CFString
  private let user = kCFPreferencesCurrentUser, host = kCFPreferencesAnyHost
  private let defaults = UserDefaults.standard
  private var scope: URL?
  private let journal = "switchesChangedByTraybar"
  var owned: Set<String> { Set(defaults.stringArray(forKey: journal) ?? []) }
  private func record(_ ids: Set<String>) -> Bool {
    defaults.set(ids.sorted(), forKey: journal)
    return defaults.synchronize()
  }
  private func read() -> Data? {
    CFPreferencesSynchronize(domain, user, host)
    return CFPreferencesCopyValue(key, domain, user, host) as? Data
  }
  func connect() -> Bool {
    guard ProcessInfo.processInfo.operatingSystemVersion.majorVersion == 27 else { return false }
    var stale = false
    if scope == nil, let data = defaults.data(forKey: "switchFolder"),
      let url = try? URL(
        resolvingBookmarkData: data, options: [.withSecurityScope, .withoutUI, .withoutMounting],
        relativeTo: nil, bookmarkDataIsStale: &stale),
      url.path == folder.path, url.startAccessingSecurityScopedResource()
    {
      scope = url
      if stale { remember(url) }
    }
    return read().flatMap(SwitchTable.init) != nil
  }
  private func remember(_ url: URL) {
    if let data = try? url.bookmarkData(options: .withSecurityScope) {
      defaults.set(data, forKey: "switchFolder")
    }
  }
  func request() -> Bool {
    let panel = NSOpenPanel()
    panel.directoryURL = folder
    panel.canChooseDirectories = true
    panel.canChooseFiles = false
    panel.canCreateDirectories = false
    panel.showsHiddenFiles = true
    panel.prompt = "Выбрать"
    panel.message =
      "Выбери папку Preferences внутри group.com.apple.controlcenter. Traybar будет менять только видимость выбранных значков."
    NSApp.activate(ignoringOtherApps: true)
    guard panel.runModal() == .OK, let url = panel.url, url.path == folder.path else {
      return false
    }
    remember(url)
    return connect()
  }
  func supportedIDs(_ ids: Set<String>) -> Set<String> {
    guard let table = read().flatMap(SwitchTable.init) else { return [] }
    let mine = owned
    return ids.filter {
      table.enabled($0) == true || (table.enabled($0) == false && mine.contains($0))
    }
  }
  private let locationKey = "temporaryMenuOwners"
  private var locations: [String: [String]] {
    defaults.dictionary(forKey: locationKey) as? [String: [String]] ?? [:]
  }
  var hasTemporaryLocation: Bool { !locations.isEmpty }
  var temporaryIDs: [String] { locations.keys.sorted() }

  // First enable the item with its owner still attached. Remove only our
  // additions after MenuBarAgent has processed the enable operation.
  func finishRestore() {
    var pending = locations
    let released = Set(pending.keys).subtracting(owned)
    guard !released.isEmpty, let raw = read(), var table = SwitchTable(raw) else { return }
    var changed = false
    for id in released {
      guard table.enabled(id) == true, let original = pending[id] else { continue }
      if table.detachOwner(id, original: original) { changed = true }
      pending.removeValue(forKey: id)
    }
    if changed {
      guard let next = table.encoded(), read() == raw else { return }
      CFPreferencesSetValue(key, next as CFData, domain, user, host)
      guard CFPreferencesSynchronize(domain, user, host), read() == next else { return }
    }
    defaults.set(pending, forKey: locationKey)
    defaults.synchronize()
  }

  // Journal first. A crash between write and verification must not orphan an icon.
  func apply(_ target: Set<String>) -> Bool {
    let old = owned
    if old.isEmpty && target.isEmpty {
      if hasTemporaryLocation { scheduleRestore() }
      return true
    }
    guard let raw = read(), var table = SwitchTable(raw) else { return false }
    var retained = Set<String>()
    for id in old.subtracting(target) {
      if table.enabled(id) == false {
        _ = table.edit(id, enabled: true)
      } else if table.enabled(id) == nil {
        retained.insert(id)
      }
    }
    var pending = locations
    for id in target {
      if let helpers = table.attachOwner(id, verified: MenuOwner.verify) { pending[id] = helpers }
      guard table.enabled(id) == true || (old.contains(id) && table.enabled(id) == false),
        table.edit(id, enabled: false)
      else { return false }
    }
    guard let next = table.encoded(), record(old.union(target)) else { return false }
    guard read() == raw else {
      _ = record(old)
      return false
    }
    if pending != locations {
      defaults.set(pending, forKey: locationKey)
      guard defaults.synchronize() else { return false }
    }
    if raw != next {
      CFPreferencesSetValue(key, next as CFData, domain, user, host)
      guard CFPreferencesSynchronize(domain, user, host),
        let check = read().flatMap(SwitchTable.init),
        target.allSatisfy({ check.enabled($0) == false }),
        old.subtracting(target).subtracting(retained).allSatisfy({ check.enabled($0) == true })
      else { return false }
    }
    guard record(target.union(retained)) else { return false }
    if !Set(pending.keys).isSubset(of: target) { scheduleRestore() }
    return true
  }

  private var restoreJob: DispatchWorkItem?
  private func scheduleRestore() {
    restoreJob?.cancel()
    let job = DispatchWorkItem { [weak self] in self?.finishRestore() }
    restoreJob = job
    DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: job)
  }
}
