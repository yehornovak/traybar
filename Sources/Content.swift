import SwiftUI

struct Content: View {
  @ObservedObject var tray: Tray
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  var body: some View {
    if tray.editing {
      VStack(alignment: .leading, spacing: 12) {
        HStack {
          if tray.active {
            Button {
              tray.back()
            } label: {
              Image(systemName: "chevron.left").frame(width: 20, height: 20)
            }
            .buttonStyle(PanelButton()).accessibilityLabel("Назад").help("Назад без изменений")
          }
          Text(tray.active ? "Параметры" : "Traybar").font(.headline)
          Spacer()
          if tray.loading || tray.applying { ProgressView().controlSize(.small) }
          Button {
            tray.scan()
          } label: {
            Image(systemName: "arrow.clockwise")
          }.buttonStyle(PanelButton()).help("Обновить список")
          Button {
            tray.quit()
          } label: {
            Image(systemName: "power").accessibilityLabel("Завершить Traybar")
          }.buttonStyle(PanelButton()).help("Завершить Traybar")
        }
        if !tray.note.isEmpty {
          Text(tray.note).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
        }
        if !tray.trusted {
          Text(
            "Чтобы видеть все значки и открывать их меню, разреши Traybar управлять Mac в разделе «Универсальный доступ»."
          ).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
          Button("Открыть настройки…") {
            tray.pop.performClose(nil)
            let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
            _ = AXIsProcessTrustedWithOptions(options)
            NSWorkspace.shared.open(
              URL(
                string:
                  "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
          }
          Divider()
        }
        if tray.trusted && !tray.connected {
          Text(
            "Для фонового скрытия выбери папку Preferences внутри group.com.apple.controlcenter. Traybar меняет только переключатели выбранных приложений."
          )
          .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
          Button("Выбрать папку…") { tray.requestFolder() }
        }
        if tray.trusted && tray.connected {
          Text("Какие значки скрыть?").font(.subheadline).foregroundStyle(.secondary)
          if tray.entries.isEmpty {
            Text("Нет доступных приложений").foregroundStyle(.secondary)
          } else {
            ScrollView {
              VStack(spacing: 0) {
                ForEach(tray.entries) { entry in
                  Toggle(
                    isOn: Binding(
                      get: {
                        tray.supportedIDs.contains(entry.id) && tray.selected.contains(entry.id)
                      },
                      set: { on in
                        if on {
                          tray.selected.insert(entry.id)
                        } else {
                          tray.selected.remove(entry.id)
                        }
                      })
                  ) {
                    HStack(spacing: 8) {
                      Image(nsImage: entry.icon).resizable().frame(width: 26, height: 26)
                      Text(entry.name).lineLimit(1)
                      Spacer()
                    }
                  }.toggleStyle(.switch).controlSize(.small).frame(height: 36)
                    .disabled(!tray.supportedIDs.contains(entry.id))
                    .help(
                      tray.supportedIDs.contains(entry.id)
                        ? entry.name : "У macOS нет доступного переключателя для этого приложения")
                }
              }.padding(.horizontal, 2)
                .animation(
                  reduceMotion ? nil : .easeInOut(duration: 0.18), value: tray.entries.map(\.id))
            }.frame(height: min(288, CGFloat(tray.entries.count) * 36))
          }
          Divider()
          LoginSetting()
          Button {
            tray.applySelection()
          } label: {
            Text(tray.active && tray.chosen.isEmpty ? "Показать все" : "Скрыть").frame(
              maxWidth: .infinity)
          }.buttonStyle(.borderedProminent).controlSize(.large)
            .disabled(!tray.ready || (!tray.active && tray.chosen.isEmpty) || tray.loading)
        }
      }.padding(16).frame(width: 310)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: tray.note)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: tray.chosen.isEmpty)
        .disabled(tray.applying)
    } else {
      HStack(spacing: 6) {
        IconGrid(tray: tray)
        Divider().frame(height: 24)
        Button {
          tray.editSelection()
        } label: {
          Image(systemName: "slider.horizontal.3").frame(width: 26, height: 28)
        }.buttonStyle(PanelButton()).accessibilityLabel("Параметры").help("Параметры").disabled(
          tray.applying)
      }.padding(10)
    }
  }
}

private struct PanelButton: ButtonStyle {
  @Environment(\.accessibilityReduceMotion) private var reduced
  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .contentShape(Rectangle())
      .opacity(configuration.isPressed ? 0.58 : 1)
      .scaleEffect(configuration.isPressed && !reduced ? 0.91 : 1)
      .animation(reduced ? nil : .easeOut(duration: 0.12), value: configuration.isPressed)
  }
}
