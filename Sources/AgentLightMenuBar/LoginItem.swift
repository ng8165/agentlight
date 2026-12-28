import ServiceManagement
import SwiftUI

/// The parts of `SMAppService` the switch needs, so tests can run without changing real login items.
@MainActor
protocol LoginItemService {
    var status: SMAppService.Status { get }
    func register() throws
    func unregister() throws
}

@MainActor
struct MainAppLoginItemService: LoginItemService {
    var status: SMAppService.Status { SMAppService.mainApp.status }
    func register() throws { try SMAppService.mainApp.register() }
    func unregister() throws { try SMAppService.mainApp.unregister() }
}

/// Mirrors the system's login item setting, which can also be changed in System Settings.
@MainActor
final class LoginItemModel: ObservableObject {
    @Published private(set) var isOn = false
    @Published private(set) var needsApproval = false
    @Published private(set) var errorMessage: String?
    private let service: LoginItemService

    init(service: LoginItemService = MainAppLoginItemService()) {
        self.service = service
        readStatus()
    }

    func refresh() {
        errorMessage = nil
        readStatus()
    }

    func setOn(_ on: Bool) {
        errorMessage = nil
        do {
            if on { try service.register() } else { try service.unregister() }
        } catch {
            errorMessage = error.localizedDescription
        }
        readStatus()
        // Registering can throw merely because the user has to approve it, which has its own message.
        if needsApproval { errorMessage = nil }
    }

    private func readStatus() {
        let status = service.status
        needsApproval = status == .requiresApproval
        isOn = status == .enabled || needsApproval
    }
}

struct LoginItemRow: View {
    @ObservedObject var model: LoginItemModel

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Open at login").font(.subheadline)
                Spacer()
                Toggle("Open at login", isOn: Binding(get: { model.isOn }, set: { model.setOn($0) }))
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.mini)
            }
            if model.needsApproval {
                Button("Allow AgentLight in System Settings") { SMAppService.openSystemSettingsLoginItems() }
                    .buttonStyle(.link).font(.caption)
            } else if let message = model.errorMessage {
                Text(message).font(.caption).foregroundStyle(.red)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }
}
