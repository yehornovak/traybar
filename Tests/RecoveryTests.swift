import AppKit

func runRecoveryTests() {
  let suite = "Traybar.Tests." + UUID().uuidString
  let store = UserDefaults(suiteName: suite)!
  defer { store.removePersistentDomain(forName: suite) }
  let sampleIDs = ["org.example.alpha", "org.example.beta", "org.example.gamma"]
  let wanted = Set(sampleIDs)
  store.set(sampleIDs, forKey: "selection")
  store.set(Array(sampleIDs.reversed()), forKey: "iconOrder")
  var time = 10.0
  var managed = Set<String>()
  var access = true
  var live = wanted.union([own])
  var visible = live
  var probes = 0
  var current: NSObject?
  var env = TrayEnvironment()
  env.uptime = { time }
  env.applications = { live }
  env.authorized = { access }
  env.connect = { true }
  env.supported = { $0 }
  env.managed = { managed }
  env.snapshot = { visible }
  env.change = { hidden in
    managed = hidden
    current = hidden.isEmpty ? nil : NSObject()
    probes += 1
    visible = live.subtracting(hidden)
    return true
  }
  func waitUntil(_ description: String, _ check: () -> Bool) {
    let until = Date().addingTimeInterval(5)
    while !check() && Date() < until {
      RunLoop.main.run(until: Date().addingTimeInterval(0.02))
    }
    precondition(check(), description)
  }
  let t = Tray(defaults: store, environment: env)
  t.connected = true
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
  let held = probes
  for _ in 0..<10 { t.tick() }
  precondition(probes == held && managed == wanted)
  print("PASS steady state does not rewrite switches")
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
  pending.connected = true
  pending.tick()
  waitUntil("initial activation") { pending.applying }
  pending.sleepNow()
  RunLoop.main.run(until: Date().addingTimeInterval(0.55))
  precondition(!pending.active && current == nil)
  print("PASS interrupted activation cancelled", probes)
}
