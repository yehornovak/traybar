import AppKit

// Only explicit user decisions are persisted. Interruptions affect the session only.
struct Recovery {
  private(set) var desired: Set<String>
  private(set) var enabled: Bool
  private(set) var sleeping = false
  private(set) var suspended = false
  private(set) var resumeAfter: TimeInterval = 0
  private(set) var failures = 0

  init(saved: [String], paused: Bool) {
    desired = Set(saved.filter { !$0.isEmpty && $0 != own && !$0.hasPrefix("com.apple.") })
    enabled = !paused && !desired.isEmpty
  }

  mutating func commit(_ ids: Set<String>) {
    desired = ids
    enabled = !ids.isEmpty
    failures = 0
  }

  mutating func pause() { enabled = false }
  mutating func sleep() { sleeping = true }
  mutating func wake(now: TimeInterval) {
    sleeping = false
    failures = 0
    resumeAfter = now + 1
  }

  mutating func availability(available: Bool, now: TimeInterval) {
    if !available {
      suspended = true
    } else if suspended {
      suspended = false
      failures = 0
      resumeAfter = now + 0.7
    }
  }

  mutating func retry(now: TimeInterval) {
    failures += 1
    resumeAfter = now + (failures < 3 ? 2 : 15)
  }
  mutating func succeeded() { failures = 0 }
  func target(running: Set<String>, now: TimeInterval) -> Set<String> {
    guard enabled, !sleeping, !suspended, now >= resumeAfter, failures < 5 else { return [] }
    return desired.intersection(running)
  }
}

// Tests substitute local snapshots and handles. No global notifications, camera
// sessions or system menu changes are needed to drive the same controller.
struct TrayEnvironment {
  var uptime: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
  var applications: () -> Set<String> = running
  var authorized: () -> Bool = AXIsProcessTrusted
  var connect: () -> Bool = MenuSwitches.shared.connect
  var managed: () -> Set<String> = { MenuSwitches.shared.owned }
  var supported: (Set<String>) -> Set<String> = MenuSwitches.shared.supportedIDs
  var change: (Set<String>) -> Bool = MenuSwitches.shared.apply
  var snapshot: () -> Set<String>? = { Bar.scan().map { Set($0.keys) } }
}
