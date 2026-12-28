import AppKit

// Only edit flags on existing, unambiguous third-party bundle records.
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
  func encoded() -> Data? {
    guard
      let bytes = try? PropertyListSerialization.data(
        fromPropertyList: records, format: .binary, options: 0),
      let copy = SwitchTable(bytes), (records as NSArray).isEqual(to: copy.records)
    else { return nil }
    return bytes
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
  // Journal first. A crash between write and verification must not orphan an icon.
  func apply(_ target: Set<String>) -> Bool {
    let old = owned
    if old.isEmpty && target.isEmpty { return true }
    guard let raw = read(), var table = SwitchTable(raw) else { return false }
    var retained = Set<String>()
    for id in old.subtracting(target) {
      if table.enabled(id) == false {
        _ = table.edit(id, enabled: true)
      } else if table.enabled(id) == nil {
        retained.insert(id)
      }
    }
    for id in target {
      guard table.enabled(id) == true || (old.contains(id) && table.enabled(id) == false),
        table.edit(id, enabled: false)
      else { return false }
    }
    guard let next = table.encoded(), record(old.union(target)) else { return false }
    guard read() == raw else {
      _ = record(old)
      return false
    }
    if raw != next {
      CFPreferencesSetValue(key, next as CFData, domain, user, host)
      guard CFPreferencesSynchronize(domain, user, host),
        let check = read().flatMap(SwitchTable.init),
        target.allSatisfy({ check.enabled($0) == false }),
        old.subtracting(target).subtracting(retained).allSatisfy({ check.enabled($0) == true })
      else { return false }
    }
    return record(target.union(retained))
  }
}
