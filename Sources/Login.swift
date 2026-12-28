import ServiceManagement
import SwiftUI

private final class LoginModel: ObservableObject {
  @Published var status = SMAppService.mainApp.status
  @Published var failed = false
  var requested: Bool { status == .enabled || status == .requiresApproval }

}

struct LoginSetting: View {
  @StateObject private var model = LoginModel()
  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      Toggle(
        isOn: Binding(
          get: { model.requested },
          set: { enable in
            do {
              if enable {
                try SMAppService.mainApp.register()
              } else {
                try SMAppService.mainApp.unregister()
              }
              model.failed = false
            } catch { model.failed = true }
            model.status = SMAppService.mainApp.status
          })
      ) {
        HStack {
          Text("Запускать при входе")
          Spacer()
        }
      }.toggleStyle(.switch)
        .accessibilityLabel("Запускать при входе").controlSize(.small)
        .frame(maxWidth: .infinity, alignment: .leading)
      if model.failed || model.status == .requiresApproval {
        Button(model.failed ? "Проверить настройки входа…" : "Разрешить в настройках входа…") {
          SMAppService.openSystemSettingsLoginItems()
        }.font(.caption)
      }
    }
    .onAppear { model.status = SMAppService.mainApp.status }
    .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
      model.status = SMAppService.mainApp.status
    }
  }
}
