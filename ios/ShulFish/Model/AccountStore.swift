import Foundation
import Observation

/// Аккаунт покупателя: вход, регистрация, профиль, заказы, двухфакторная проверка.
/// Тот же аккаунт, что на сайте shulfish.pl.
@Observable
final class AccountStore {
    var user: User?
    var orders: [MyOrder] = []
    var checked = false

    enum LoginResult { case done, needCode(ticket: String) }

    @MainActor
    func refresh() async {
        defer { checked = true }
        guard API.hasSession else { user = nil; return }
        do {
            let u = try await API.me()
            if u == nil { API.forgetSession() } // сессия истекла или закрыта на другом устройстве
            let first = user == nil && u != nil
            user = u
            if first { await PushManager.shared.activate() }
        } catch {
            // нет сети — оставляем как было, не выходим из аккаунта
        }
    }

    @MainActor
    func login(email: String, password: String) async throws -> LoginResult {
        let r = try await API.login(email: email.trimmingCharacters(in: .whitespaces), password: password)
        if r.twofaRequired == true, let ticket = r.ticket { return .needCode(ticket: ticket) }
        user = r.user
        await PushManager.shared.activate()
        return .done
    }

    @MainActor
    func verify(ticket: String, code: String) async throws {
        user = try await API.twofaLogin(ticket: ticket, code: code.trimmingCharacters(in: .whitespaces)).user
        await PushManager.shared.activate()
    }

    @MainActor
    func register(name: String, email: String, phone: String, password: String) async throws {
        user = try await API.register(
            name: name.trimmingCharacters(in: .whitespaces), email: email.trimmingCharacters(in: .whitespaces),
            phone: phone.trimmingCharacters(in: .whitespaces), password: password
        ).user
        await PushManager.shared.activate()
    }

    @MainActor
    func logout() async {
        await PushManager.shared.deactivate()
        await API.logout()
        user = nil
        orders = []
    }

    @MainActor
    func loadOrders() async {
        guard user != nil, user?.needsTwofa == false else { orders = []; return }
        if let o = try? await API.myOrders() { orders = o }
    }

    @MainActor
    func save(name: String, phone: String, oldPassword: String, newPassword: String) async throws {
        user = try await API.updateProfile(name: name, phone: phone, oldPassword: oldPassword, newPassword: newPassword)
    }

    @MainActor
    func deleteAccount(password: String) async throws {
        await PushManager.shared.deactivate()
        try await API.deleteAccount(password: password)
        user = nil
        orders = []
    }

    @MainActor
    func enableTwofa(code: String) async throws -> [String] {
        let r = try await API.twofaEnable(code: code.trimmingCharacters(in: .whitespaces))
        if let u = r.user { user = u }
        await PushManager.shared.activate()
        return r.backupCodes
    }

    @MainActor
    func disableTwofa(password: String, code: String) async throws {
        user = try await API.twofaDisable(password: password, code: code.trimmingCharacters(in: .whitespaces))
    }

    @MainActor
    func newBackupCodes(password: String, code: String) async throws -> [String] {
        let codes = try await API.twofaNewBackup(password: password, code: code.trimmingCharacters(in: .whitespaces))
        await refresh()
        return codes
    }
}
