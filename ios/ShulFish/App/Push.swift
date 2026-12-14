import SwiftUI
import UIKit
import UserNotifications

/// Push-уведомления: разрешение, токен устройства, привязка к аккаунту на сервере, нажатие на уведомление.
@Observable
final class PushManager {
    static let shared = PushManager()

    /// Токен APNs этого iPhone (hex)
    private(set) var deviceToken: String?
    private(set) var authorized = false
    /// Уведомление о заказе нажато — какую вкладку открыть
    var openTab: AppTab?
    /// Пришло уведомление о заказах — экраны «Работы» обновляют списки
    private(set) var ordersChanged = Date()

    #if DEBUG
    private let env = "sandbox"
    #else
    private let env = "production"
    #endif

    /// После входа: спросить разрешение (один раз) и зарегистрировать телефон для этого аккаунта
    @MainActor
    func activate() async {
        let center = UNUserNotificationCenter.current()
        let granted = (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        authorized = granted
        guard granted else { return }
        UIApplication.shared.registerForRemoteNotifications()
        await sendToken()
    }

    /// Перед выходом из аккаунта: телефон больше не получает уведомления этого пользователя
    @MainActor
    func deactivate() async {
        if let deviceToken { await API.pushUnregister(token: deviceToken) }
        UIApplication.shared.applicationIconBadgeNumber = 0
    }

    @MainActor
    func didRegister(_ token: Data) {
        deviceToken = token.map { String(format: "%02x", $0) }.joined()
        Task { await sendToken() }
    }

    @MainActor
    private func sendToken() async {
        guard let deviceToken, API.hasSession else { return }
        _ = try? await API.pushRegister(token: deviceToken, env: env)
    }

    @MainActor
    func handle(userInfo: [AnyHashable: Any], tapped: Bool) {
        ordersChanged = Date()
        guard tapped else { return }
        switch userInfo["kind"] as? String {
        case "new_order", "courier": openTab = .work
        case "my_order": openTab = .account
        default: break
        }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        Task { @MainActor in PushManager.shared.didRegister(deviceToken) }
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        // Симулятор без поддержки push или нет подписки разработчика — приложение работает без уведомлений
        print("Push: \(error.localizedDescription)")
    }

    // Уведомление при открытом приложении: показываем баннер со звуком
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        let info = notification.request.content.userInfo
        await MainActor.run { PushManager.shared.handle(userInfo: info, tapped: false) }
        return [.banner, .sound, .list]
    }

    // Нажали на уведомление — открываем нужную вкладку
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let info = response.notification.request.content.userInfo
        await MainActor.run { PushManager.shared.handle(userInfo: info, tapped: true) }
    }
}
