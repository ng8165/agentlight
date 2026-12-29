import Foundation
import ServiceManagement
import Testing
@testable import AgentLightMenuBar

@MainActor
private final class FakeLoginItemService: LoginItemService {
    var status: SMAppService.Status
    var statusAfterRegister = SMAppService.Status.enabled
    var error: Error?

    init(status: SMAppService.Status = .notRegistered) { self.status = status }

    func register() throws {
        // The system can record the item as awaiting approval and still throw.
        if error == nil || statusAfterRegister == .requiresApproval { status = statusAfterRegister }
        if let error { throw error }
    }

    func unregister() throws {
        if let error { throw error }
        status = .notRegistered
    }
}

private let failure = NSError(domain: "test", code: 1, userInfo: [NSLocalizedDescriptionKey: "Not allowed"])

@MainActor
@Test func loginSwitchRegistersAndUnregistersTheApp() {
    let service = FakeLoginItemService()
    let model = LoginItemModel(service: service)
    #expect(!model.isOn)
    model.setOn(true)
    #expect(model.isOn && service.status == .enabled)
    model.setOn(false)
    #expect(!model.isOn && service.status == .notRegistered)
}

@MainActor
@Test func failedLoginChangeKeepsTheRealStateAndExplainsWhy() {
    let service = FakeLoginItemService()
    service.error = failure
    let model = LoginItemModel(service: service)
    model.setOn(true)
    #expect(!model.isOn)
    #expect(model.errorMessage == "Not allowed")
    model.refresh()
    #expect(model.errorMessage == nil)
}

@MainActor
@Test func loginItemAwaitingApprovalAsksForItInsteadOfShowingAnError() {
    let service = FakeLoginItemService()
    service.statusAfterRegister = .requiresApproval
    service.error = failure
    let model = LoginItemModel(service: service)
    model.setOn(true)
    #expect(model.isOn && model.needsApproval)
    #expect(model.errorMessage == nil)
}

@MainActor
@Test func loginSwitchFollowsChangesMadeInSystemSettings() {
    let service = FakeLoginItemService(status: .enabled)
    let model = LoginItemModel(service: service)
    #expect(model.isOn)
    service.status = .notRegistered
    model.refresh()
    #expect(!model.isOn)
}

@MainActor
@Test func failedTurnOffWhileAwaitingApprovalStillExplainsWhy() {
    let service = FakeLoginItemService(status: .requiresApproval)
    service.error = failure
    let model = LoginItemModel(service: service)
    model.setOn(false)
    #expect(model.isOn && model.needsApproval)
    #expect(model.errorMessage == "Not allowed")
}
