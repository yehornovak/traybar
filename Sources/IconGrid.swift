import SwiftUI

struct IconGrid: View {
  @ObservedObject var tray: Tray
  private final class Drag: ObservableObject {
    @Published var hovered: String?
    @Published var lifted: String?
    @Published var location = CGPoint.zero
    @Published var destination = 0
  }

  @StateObject private var drag = Drag()
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  static let pitch: CGFloat = 40
  static let columns = 8
  static func center(_ index: Int) -> CGPoint {
    CGPoint(x: CGFloat(index % columns) * pitch + 20, y: CGFloat(index / columns) * pitch + 20)
  }

  var body: some View {
    let items = tray.compactEntries
    let ids = items.map(\.id)
    let order = drag.lifted.map { IconOrder.moving($0, in: ids, to: drag.destination) } ?? ids
    let size = CGSize(
      width: CGFloat(min(Self.columns, max(1, ids.count))) * Self.pitch,
      height: CGFloat(max(1, (ids.count + Self.columns - 1) / Self.columns)) * Self.pitch)
    ZStack(alignment: .topLeading) {
      ForEach(items) { item in
        let dragging = drag.lifted == item.id
        let index = order.firstIndex(of: item.id) ?? 0
        let center = Self.center(index)
        Image(nsImage: item.icon)
          .resizable().frame(width: 30, height: 30)
          .scaleEffect(
            reduceMotion
              ? 1 : (dragging ? 1.1 : (drag.hovered == item.id && drag.lifted == nil ? 1.055 : 1))
          )
          .shadow(color: .black.opacity(dragging ? 0.25 : 0), radius: 4, y: 2)
          .animation(reduceMotion ? nil : .easeOut(duration: 0.13), value: dragging)
          .animation(reduceMotion ? nil : .easeOut(duration: 0.13), value: drag.hovered)
          .frame(width: 38, height: 38).contentShape(Rectangle())
          .gesture(
            DragGesture(minimumDistance: 4, coordinateSpace: .named("icons"))
              .onChanged { value in
                if drag.lifted == nil { drag.lifted = item.id }
                let p = value.location
                drag.location = CGPoint(
                  x: min(size.width - 16, max(16, p.x)), y: min(size.height - 16, max(16, p.y)))
                let column = min(Self.columns - 1, Int(drag.location.x / Self.pitch))
                drag.destination = min(
                  ids.count - 1, Int(drag.location.y / Self.pitch) * Self.columns + column)
              }
              .onEnded { value in
                defer { drag.lifted = nil }
                guard drag.lifted == item.id,
                  CGRect(origin: .zero, size: size).insetBy(dx: -8, dy: -8).contains(value.location)
                else { return }
                tray.saveOrder(IconOrder.moving(item.id, in: ids, to: drag.destination))
              }
              .exclusively(before: TapGesture().onEnded { tray.openMenu(item.id) })
          )
          .onHover { inside in
            if inside {
              drag.hovered = item.id
            } else if drag.hovered == item.id {
              drag.hovered = nil
            }
          }
          .help(item.name)
          .accessibilityLabel(item.name)
          .accessibilityAddTraits(.isButton)
          .accessibilityAction { tray.openMenu(item.id) }
          .accessibilityAdjustableAction { direction in
            let target = index + (direction == .increment ? 1 : -1)
            tray.saveOrder(IconOrder.moving(item.id, in: ids, to: target))
          }
          .position(dragging ? drag.location : center)
          .animation(dragging || reduceMotion ? nil : .easeOut(duration: 0.14), value: index)
          .animation(dragging || reduceMotion ? nil : .easeOut(duration: 0.15), value: dragging)
          .transition(reduceMotion ? .identity : .scale(scale: 0.82).combined(with: .opacity))
          .zIndex(dragging ? 1 : 0)
      }
    }
    .frame(width: size.width, height: size.height, alignment: .topLeading)
    .coordinateSpace(name: "icons")
    .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: Set(ids))
    .onChange(of: ids) { _, _ in drag.lifted = nil }
  }
}
