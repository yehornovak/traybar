import Foundation

// These checks never activate a filter or press a menu bar item.
let candidates: Set<String> = ["one", "two", "three", own, "com.apple.test"]
for mask in 0..<32 {
  let requested = Set(
    candidates.sorted().enumerated().compactMap {
      (mask & (1 << $0.offset)) != 0 ? $0.element : nil
    })
  let result = allowed(candidates, hiding: requested)
  precondition(result == Array(Set(result)).sorted())
  precondition(result.contains(own) && result.contains("com.apple.test"))
  for id in ["one", "two", "three"] {
    precondition(result.contains(id) != requested.contains(id))
  }
}
precondition(allowed([], hiding: ["not.running"]) == [own])
precondition(Entry(own) == nil && Entry("com.apple.test") == nil)
print("32 combinations, empty list and excluded entries passed.")

var check = FilterCheck(baseline: [own, "keep", "hide"], hidden: ["hide"])
precondition(!check.confirmed([own, "keep", "hide"]))
precondition(!check.confirmed([own, "keep"]))
precondition(!check.confirmed(nil))
precondition(!check.confirmed([own, "keep"]))
precondition(!check.confirmed([]))
precondition(!check.confirmed(["other"]))
precondition(!check.confirmed([own, "keep"]))
precondition(check.confirmed([own, "keep"]))
precondition(!check.confirmed([own, "keep", "hide"]))
print("Delayed and incomplete menu bar updates passed.")

precondition(!check.confirmed(["keep"]))
precondition(!check.confirmed(["keep"]))
let applied: Set<String> = ["A", "B", "closed"]
let visible: Set<String> = [own, "C"]
let available = knownItems(visible: visible, applied: applied, running: [own, "A", "B", "C"])
precondition(available == [own, "A", "B", "C"])
var draft = applied.intersection(available)
draft.remove("A")
precondition(applied.contains("A"))
precondition(Set(allowed(available, hiding: applied)) == visible)
precondition(Set(allowed(available, hiding: draft)) == visible.union(["A"]))
var updated = FilterCheck(baseline: available, hidden: draft)
precondition(!updated.confirmed(visible))
precondition(!updated.confirmed(visible.union(["A"])))
precondition(updated.confirmed(visible.union(["A"])))
print("Settings list, draft isolation, partial reveal and native status item checks passed.")

let grid = (0..<9).map(String.init)
let moved = IconOrder.moving("8", in: grid, to: 1)
precondition(moved == ["0", "8", "1", "2", "3", "4", "5", "6", "7"])
precondition(IconOrder.moving("8", in: moved, to: 8) == grid)
precondition(IconOrder.moving("8", in: moved, to: 9) == moved)
precondition(IconOrder.saving(moved, in: []) == moved)
precondition(IconOrder.merged(moved, with: grid + ["new"]) == moved + ["new"])
precondition(IconOrder.saving(["C", "A"], in: ["A", "inactive", "C"]) == ["C", "inactive", "A"])
print("Reordering, row boundaries, absent apps and new apps passed.")

func bytes(_ rows: [[String: Any]]) -> Data {
  try! PropertyListSerialization.data(fromPropertyList: rows, format: .binary, options: 0)
}
func key(_ id: String) -> [String: Any] { ["bundle": ["_0": id]] }
let rows: [[String: Any]] = [
  key("demo"), ["isAllowed": true, "other": "preserved"], key("off"), ["isAllowed": false],
  key(own), ["isAllowed": true], key("com.apple.test"), ["isAllowed": true], key("bad"),
  ["isAllowed": 1],
]
precondition(SwitchTable(bytes([key("demo")])) == nil)
precondition(SwitchTable(bytes(rows + rows))?.enabled("demo") == nil)
var table = SwitchTable(bytes(rows))!
for id in ["com.apple.test", own, "unknown", "bad"] {
  precondition(!table.edit(id, enabled: false))
}
precondition(table.edit("demo", enabled: false))
precondition(table.enabled("off") == false && table.enabled("demo") == false)
precondition(table.edit("demo", enabled: true))
let roundtrip =
  try! PropertyListSerialization.propertyList(from: table.encoded()!, format: nil) as! NSArray
precondition(roundtrip.isEqual(to: rows))
print("PASS toggle, restoration, preserved metadata, duplicates and malformed switches")

func locations(_ ids: [String]) -> [[String: [String: String]]] {
  ids.map { ["bundle": ["_0": $0]] }
}
func appRows(_ id: String, _ list: Any, _ enabled: Bool = true) -> [[String: Any]] {
  [key(id), ["isAllowed": enabled, "menuItemLocations": list, "metadata": "keep"]]
}
let alpha = "org.example.alpha"
let beta = "org.example.beta"
let a = ["org.unrelated.spot"]
let b = ["org.beta.sync", "org.beta.upload"]
let fixture = appRows(alpha, locations(a)) + appRows(beta, locations(b)) + rows
var switches = SwitchTable(bytes(fixture))!
let savedA = switches.attachOwner(alpha) { $0 == alpha && $1 == a }
let savedB = switches.attachOwner(beta) { $0 == beta && $1 == b }
precondition(savedA == a && savedB == b)
precondition(!switches.detachOwner(alpha, original: b))
precondition(switches.edit(alpha, enabled: false))
precondition(!switches.detachOwner(alpha, original: a))
precondition(switches.detachOwner(beta, original: b))
precondition(switches.edit(alpha, enabled: true))
precondition(switches.detachOwner(alpha, original: a))
let restored =
  try! PropertyListSerialization.propertyList(from: switches.encoded()!, format: nil) as! NSArray
precondition(restored.isEqual(to: fixture))
for input in [
  appRows(alpha, locations(a + [alpha])), appRows(alpha, locations(a), false),
  appRows(alpha, locations(a + a)), appRows(alpha, "invalid"),
  appRows(alpha, locations(a)) + appRows(alpha, locations(b)),
  appRows(alpha, locations(["com.apple.test"])), appRows(alpha, [["path": "unknown"]]),
  appRows(alpha, locations([])),
] {
  var table = SwitchTable(bytes(input))!
  precondition(table.attachOwner(alpha) { _, _ in true } == nil)
}
precondition(switches.attachOwner(alpha) { _, _ in false } == nil)
let base = URL(fileURLWithPath: "/Applications/Example.app")
precondition(
  MenuOwner.nested(base.appendingPathComponent("Contents/Resources/Helper.app"), in: base))
for path in [
  "ContentsExtra/Other.app", "Contents/../../Other.app", "../Example.app2/Contents/Helper.app",
] {
  precondition(!MenuOwner.nested(base.appendingPathComponent(path), in: base))
}
print(
  "PASS helper groups, two-step independent restoration, malformed records and unrelated bundles")

var conflict = SwitchTable(bytes(appRows(alpha, locations(a)) + appRows(beta, locations([alpha]))))!
precondition(conflict.attachOwner(alpha) { _, _ in true } == nil)
var updatedRecord = SwitchTable(bytes(appRows(alpha, locations(a + [alpha, "org.new.helper"]))))!
precondition(!updatedRecord.detachOwner(alpha, original: a))
print("PASS conflicting ownership and external record changes")
