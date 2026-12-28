import AppKit

func runRecoveryTests() {
  let suite = "Traybar.Tests." + UUID().uuidString
  let store = UserDefaults(suiteName: suite)!
  defer { store.removePersistentDomain(forName: suite) }
  let wanted = Set(sampleIDs)
  store.set(sampleIDs, forKey: "selection")
  store.set(Array(sampleIDs.reversed()), forKey: "iconOrder")
  var time = 10.0
  var idle = true
  var access = true
  var live = wanted.union([own])
  var visible = live
  var probes = 0
  var current: NSObject?
  var env = TrayEnvironment()
  env.uptime = { time }
  env.applications = { live }
  env.authorized = { access }
  env.idle = { idle }
  env.available = { true }
  env.snapshot = { visible }
  env.activate = { allowed, callback in
    let token = NSObject()
    current = token
    probes += 1
    visible = Set(allowed)
    DispatchQueue.main.async { callback(true) }
    return token
  }
  env.release = { token in
    if let token, token === current {
      current = nil
      visible = live
    }
  }
  func waitUntil(_ description: String, _ check: () -> Bool) {
    let until = Date().addingTimeInterval(5)
    while !check() && Date() < until {
      RunLoop.main.run(until: Date().addingTimeInterval(0.02))
    }
    precondition(check(), description)
  }
  let t = Tray(defaults: store, environment: env)
  func verify(_ expected: Set<String>, _ description: String) {
    t.tick()
    waitUntil(description) { t.active && !t.applying && t.applied == expected }
    precondition(t.recovery.desired == wanted && visible == live.subtracting(expected))
    print("PASS", description)
  }
  verify(wanted, "startup from 0.5 selection")
  t.editing = true
  t.selected.remove(sampleIDs[1])
  t.sleepNow()
  t.tick()
  precondition(!t.active && current == nil && t.selected == wanted)
  t.wake()
  t.tick()
  precondition(current == nil)
  time += 2
  verify(wanted, "wake discards unsaved draft")
  idle = false
  t.tick()
  t.tick()
  precondition(current == nil && !t.active)
  t.sleepNow()
  t.wake()
  time += 3
  t.tick()
  precondition(current == nil)
  idle = true
  t.tick()
  precondition(current == nil)
  time += 1
  verify(wanted, "resume only after wake and camera release")
  idle = false
  t.tick()
  idle = true
  t.tick()
  time += 1
  verify(wanted, "camera busy then idle")
  live.remove(sampleIDs[1])
  verify(wanted.intersection(live), "quit one app")
  live.insert(sampleIDs[1])
  verify(wanted, "relaunch app")
  live = [own]
  t.tick()
  precondition(!t.active && current == nil)
  live = wanted.union([own])
  visible = live
  verify(wanted, "all apps exit and return")
  access = false
  t.tick()
  precondition(!t.trusted && !t.active && current == nil)
  access = true
  t.tick()
  time += 1
  verify(wanted, "permission restored")
  t.restore()
  waitUntil("pause scan") { !t.loading }
  t.sleepNow()
  t.wake()
  time += 3
  t.tick()
  let paused = Tray(defaults: store, environment: env)
  paused.trusted = true
  paused.tick()
  precondition(!paused.active && !paused.loading && !paused.recovery.enabled && current == nil)
  precondition(store.stringArray(forKey: "iconOrder") == Array(sampleIDs.reversed()))
  print("PASS show all persists and order unchanged")
  store.set(false, forKey: "showAll")
  let pending = Tray(defaults: store, environment: env)
  pending.tick()
  waitUntil("initial activation") { pending.applying }
  pending.sleepNow()
  RunLoop.main.run(until: Date().addingTimeInterval(0.55))
  precondition(!pending.active && current == nil)
  print("PASS interrupted activation cancelled", probes)
}
