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
