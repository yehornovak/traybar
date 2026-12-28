import AppKit
import ServiceManagement
import SwiftUI

if CommandLine.arguments.contains("--check") {
  print(
    "Login enabled:", SMAppService.mainApp.status == .enabled, "approval:",
    SMAppService.mainApp.status == .requiresApproval)
  let switches = MenuSwitches.shared
  let connected = switches.connect()
  print("AX:", AXIsProcessTrusted(), "switches:", connected, "managed:", switches.owned.count)
  if connected {
    let selected = Set(UserDefaults.standard.stringArray(forKey: "selection") ?? [])
    print("Temporary owners:", switches.temporaryIDs)
    print("No matching switch:", selected.subtracting(switches.supportedIDs(selected)).sorted())
  }
  exit(0)
}

final class Tray: NSObject, NSApplicationDelegate, ObservableObject {
  let pop = TrayPanel()
  var item: NSStatusItem!
  @Published var entries = [Entry]()
  @Published var selected: Set<String>
  private(set) var recovery: Recovery
  private let defaults: UserDefaults
  private let environment: TrayEnvironment
  private var now: TimeInterval { environment.uptime() }

  init(defaults: UserDefaults = .standard, environment: TrayEnvironment = TrayEnvironment()) {
    self.environment = environment
    self.defaults = defaults
    self.iconOrder = defaults.stringArray(forKey: "iconOrder") ?? []
    let saved = Recovery(
      saved: defaults.stringArray(forKey: "selection") ?? [],
      paused: defaults.bool(forKey: "showAll"))
    recovery = saved
    selected = saved.desired
    super.init()
  }
  private func saveSelection(_ ids: Set<String>) {
    recovery.commit(ids)
    defaults.set(Array(ids).sorted(), forKey: "selection")
    defaults.set(!recovery.enabled, forKey: "showAll")
    selected = ids
  }
  @Published var note = ""
  @Published var trusted = false
  @Published var ready = false
  @Published var active = false
  @Published var editing = true
  @Published var loading = false
  @Published var applying = false
  @Published var applied = Set<String>()
  @Published private var iconOrder: [String]
  var compactEntries: [Entry] {
    let visible = entries.filter { applied.contains($0.id) }
    let lookup = Dictionary(uniqueKeysWithValues: visible.map { ($0.id, $0) })
    return IconOrder.merged(iconOrder, with: visible.map(\.id)).compactMap { lookup[$0] }
  }
  func saveOrder(_ ids: [String]) {
    let current = compactEntries.map(\.id)
    guard ids != current, ids.count == current.count, Set(ids) == Set(current) else { return }
    menuRequest += 1
    iconOrder = IconOrder.saving(ids, in: iconOrder)
    defaults.set(iconOrder, forKey: "iconOrder")
  }
  @Published var connected = false
  @Published var supportedIDs = Set<String>()

  func requestFolder() {
    pop.performClose(nil)
    connected = MenuSwitches.shared.request()
    if connected {
      recovery.availability(available: true, now: now)
      if !recovery.enabled { _ = environment.change([]) }
      scan()
    } else {
      note = "Нет доступа к папке Preferences. Проверь выбранную папку."
    }
    show()
  }
  var generation = 0
  private var incompatible = Set<String>()
  var baseline = Set<String>()

  var timer: Timer?
  var menuRequest = 0

  private var scanVersion = 0

  func applicationDidFinishLaunching(_ notification: Notification) {
    guard NSRunningApplication.runningApplications(withBundleIdentifier: own).count <= 1 else {
      NSApp.terminate(nil)
      return
    }
    item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    let b = item.button!
    b.image =
      NSImage(systemSymbolName: "chevron.down.2", accessibilityDescription: "Traybar")
      ?? NSImage(systemSymbolName: "chevron.down", accessibilityDescription: "Traybar")
    b.toolTip = "Traybar"
    b.target = self
    b.action = #selector(toggle)
    b.sendAction(on: [.leftMouseUp, .rightMouseUp])
    pop.install(self)
    NSWorkspace.shared.notificationCenter.addObserver(
      self, selector: #selector(sleepNow), name: NSWorkspace.willSleepNotification, object: nil)
    NSWorkspace.shared.notificationCenter.addObserver(
      self, selector: #selector(wake), name: NSWorkspace.didWakeNotification, object: nil)
    timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.tick()
    }
    connected = environment.connect()
    trusted = self.environment.authorized()
    if connected && (!recovery.enabled || !trusted) { _ = environment.change([]) }
    if recovery.enabled && trusted && connected {
      tick()
    } else {
      scan()
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
        if !self.active && !self.applying { self.show() }
      }
    }
  }
  func editSelection() {
    guard active, !applying else { return }
    selected = recovery.desired
    editing = true
    menuRequest += 1
    resize()
    scan()
  }
  func back() {
    guard active, !applying else { return }
    selected = recovery.desired
    note = ""
    editing = false
    resize()
  }
  func resize() {
    DispatchQueue.main.async { if self.pop.isShown { self.pop.position() } }
  }
  @objc func sleepNow() {
    recovery.sleep()
    pop.performClose(nil)
    reset()
  }
  @objc func wake() {
    recovery.wake(now: now)
  }
  func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    guard item != nil, connected, MenuSwitches.shared.hasTemporaryLocation else {
      return .terminateNow
    }
    timer?.invalidate()
    recovery.pause()
    reset()
    DispatchQueue.main.asyncAfter(deadline: .now() + 1.1) {
      MenuSwitches.shared.finishRestore()
      sender.reply(toApplicationShouldTerminate: true)
    }
    return .terminateLater
  }
  func applicationWillTerminate(_ notification: Notification) {
    if item != nil && connected { reset() }
  }
  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool
  {
    if editing { scan() }
    show()
    return true
  }
  func show() {
    guard let b = item?.button else { return }
    let rect = b.window?.convertToScreen(b.convert(b.bounds, to: nil)) ?? .zero
    let frame = rect
    let point = NSPoint(x: frame.midX, y: frame.midY)
    pop.present(at: point)
  }
  @objc func toggle() {
    if NSApp.currentEvent?.type == .rightMouseUp {
      pop.performClose(nil)
      let menu = NSMenu()
      for (title, action) in [
        ("Показать все", #selector(restore)), ("Завершить Traybar", #selector(quit)),
      ] {
        menu.addItem(withTitle: title, action: action, keyEquivalent: "").target = self
      }
      item.menu = menu
      item.button?.performClick(nil)
      item.menu = nil
    } else if pop.isShown {
      pop.performClose(nil)
    } else {
      if active && editing && !applying { back() }
      if editing { scan() }
      show()
    }
  }
  @objc func quit() { NSApp.terminate(nil) }
  @objc func restore() {
    recovery.pause()
    defaults.set(true, forKey: "showAll")
    reset()
    scan()
  }
  func scan(automatic: Bool = false) {
    guard !loading, !applying else { return }
    trusted = self.environment.authorized()
    note = ""
    guard trusted && connected else {
      ready = false
      entries = []
      return
    }
    loading = true
    let version = scanVersion
    Bar.worker.async {
      var ids = self.environment.snapshot()
      for _ in 0..<6 {
        if ids?.contains(own) == true { break }
        Thread.sleep(forTimeInterval: 0.18)
        ids = self.environment.snapshot()
      }
      let snapshot = ids
      DispatchQueue.main.async {
        guard self.scanVersion == version else { return }
        self.loading = false
        guard let ids = snapshot, ids.contains(own) else {
          if automatic { self.recovery.retry(now: self.now) }
          self.note = "Не удалось обновить список. Попробуй ещё раз."
          self.resize()
          return
        }
        // Hidden apps are absent from MenuBarAgent. Merge them without lifting the filter.
        self.baseline = knownItems(
          visible: ids, applied: self.applied.union(self.environment.managed()),
          running: self.environment.applications())
        self.supportedIDs = self.environment.supported(self.baseline).subtracting(self.incompatible)
        self.entries = self.baseline.compactMap(Entry.init).sorted {
          $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
        self.ready = true
        self.resize()
        if automatic && !self.recovery.sleeping {
          let target = self.recovery.target(running: self.environment.applications(), now: self.now)
            .intersection(
              self.supportedIDs)
          if !target.isEmpty {
            self.applySwitches(target, userEdit: false)
          } else {
            self.recovery.retry(now: self.now)
          }
        }
      }
    }
  }
  var chosen: Set<String> { selected.intersection(entries.map(\.id)).intersection(supportedIDs) }

  func reset(_ message: String = "") {
    if !editing { pop.performClose(nil) }
    generation += 1
    scanVersion += 1
    loading = false
    menuRequest += 1
    let restored = !connected || environment.change([])
    active = false
    applying = false
    applied = []
    selected = recovery.desired
    editing = true
    note = restored ? message : "Проверь доступ к папке и верни значки в настройках строки меню."
    resize()
  }

  func applySelection() {
    guard ready, !loading, !applying else { return }
    let target = chosen
    if target.isEmpty {
      guard active else { return }
      let deferred = selected.subtracting(entries.map(\.id))
      reset()
      saveSelection(deferred)
      pop.performClose(nil)
      return
    }
    if active && target == applied {
      saveSelection(selected)
      back()
      return
    }
    applySwitches(target, userEdit: true)
  }

  func applySwitches(_ target: Set<String>, userEdit: Bool) {
    guard !applying, !recovery.sleeping, connected, environment.authorized() else {
      note = "Проверь доступ к переключателям и универсальный доступ."
      resize()
      return
    }
    generation += 1
    let request = generation
    let current = self.environment.applications()
    let required = baseline.intersection(current)
    let initial = FilterCheck(baseline: required, hidden: target)
    let draft = selected
    let wasActive = active
    applying = true
    note = ""
    guard environment.change(target) else {
      recovery.retry(now: now)
      reset("Не удалось изменить переключатели. Проверь доступ к папке.")
      connected = environment.connect()
      return
    }
    supportedIDs.formUnion(target)
    Bar.worker.async {
      var check = initial
      var previous: Set<String>?
      var stable: Set<String>?
      let deadline = ProcessInfo.processInfo.systemUptime + 3.5
      while ProcessInfo.processInfo.systemUptime < deadline {
        Thread.sleep(forTimeInterval: 0.16)
        guard let ids = self.environment.snapshot() else {
          previous = nil
          stable = nil
          continue
        }
        stable = ids == previous ? ids : nil
        previous = ids
        guard check.confirmed(ids) else { continue }
        DispatchQueue.main.async {
          guard self.generation == request else { return }
          self.recovery.succeeded()
          self.applied = target
          self.active = true
          self.applying = false
          if userEdit { self.saveSelection(draft) }
          if userEdit || !wasActive {
            self.editing = false
            if self.pop.isShown { self.show() }
          }
          self.resize()
        }
        return
      }
      let last = stable
      DispatchQueue.main.async {
        guard self.generation == request else { return }
        if let last, required.subtracting(target).union([own]).isSubset(of: last) {
          let refused = target.intersection(last)
          let confirmed = target.subtracting(refused)
          if !refused.isEmpty {
            self.incompatible.formUnion(refused)
            self.supportedIDs.subtract(refused)
            if !confirmed.isEmpty && self.environment.change(confirmed) {
              self.applied = confirmed
              self.active = true
              self.applying = false
              self.recovery.succeeded()
              if userEdit { self.saveSelection(draft.subtracting(refused)) }
              self.editing = true
              self.note = "macOS не скрыла часть значков. Их переключатели восстановлены."
              self.resize()
              return
            }
          }
        }
        self.recovery.retry(now: self.now)
        self.reset("Не удалось проверить скрытие. Значки возвращены.")
      }
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 6) {
      if self.generation == request && self.applying {
        self.recovery.retry(now: self.now)
        self.reset("macOS не ответила. Значки возвращены.")
      }
    }
  }

  func tick() {
    guard !recovery.sleeping else { return }
    if pop.isShown { pop.position() }
    let authorized = self.environment.authorized()
    let regained = authorized && !trusted
    if trusted != authorized { trusted = authorized }
    recovery.availability(available: authorized && connected, now: now)
    if regained && !connected && item != nil {
      requestFolder()
      return
    }
    if !authorized || !connected {
      if active || applying || loading { reset() }
      if !authorized {
        ready = false
        entries = []
      }
      return
    }
    if regained {
      if recovery.enabled {
        pop.performClose(nil)
      } else {
        scan()
        show()
      }
    }
    guard recovery.enabled, !applying, !loading else { return }
    let current = self.environment.applications()
    let target = recovery.target(running: current, now: now)
    if target.isEmpty {
      if active && recovery.desired.isDisjoint(with: current) { reset() }
      return
    }
    guard active else {
      scan(automatic: true)
      return
    }
    let remaining = applied.intersection(current)
    if remaining != applied {
      applied = remaining
      entries.removeAll { !current.contains($0.id) }
      resize()
    }
    let candidates = target.subtracting(applied).subtracting(incompatible)
    guard !candidates.isEmpty else { return }
    let added = environment.supported(candidates)
    guard !added.isEmpty else { return }
    do {
      let existing = Set(entries.map(\.id))
      entries.append(contentsOf: added.subtracting(existing).compactMap(Entry.init))
      entries.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
      baseline.formUnion(added)
    }
    applySwitches(remaining.union(added), userEdit: false)
  }
  @objc func runCommand(_ sender: NSMenuItem) {
    guard let row = sender.representedObject as? HiddenMenu.Row, row.enabled else { return }
    Bar.worker.async { HiddenMenu.press(row.element) }
  }
  func openMenu(_ id: String) {
    guard active, !editing, applied.contains(id) else { return }
    menuRequest += 1
    let request = menuRequest
    let direct = NSEvent.modifierFlags.contains(.option)
    let list = compactEntries
    guard let index = list.firstIndex(where: { $0.id == id }) else { return }

    let point = NSPoint(
      x: pop.frame.minX + 10 + IconGrid.center(index).x,
      y: pop.frame.minY - 4)
    Bar.worker.async {
      let source = HiddenMenu.load(id, direct: direct)
      DispatchQueue.main.async {
        guard self.menuRequest == request, self.pop.isShown, self.active else { return }
        guard let source else {
          NSSound.beep()
          return
        }
        if let rows = source.rows {
          let menu = HiddenMenu.render(rows, target: self)
          menu.popUp(
            positioning: nil, at: NSPoint(x: point.x - menu.size.width / 2, y: point.y), in: nil)
          self.pop.performClose(nil)
        } else {
          self.pop.performClose(nil)
          Bar.worker.async { HiddenMenu.press(source.button) }
        }
      }
    }
  }
}

#if RECOVERY_TESTS
  runRecoveryTests()
#else
  let app = NSApplication.shared
  let tray = Tray()
  app.delegate = tray
  app.setActivationPolicy(.accessory)
  app.run()

#endif
