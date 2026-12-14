import SwiftUI

@main
struct ShulFishApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var shop = ShopStore()
    @State private var cart = CartStore()
    @State private var favorites = FavoritesStore()
    @State private var settings = AppSettings()
    @State private var account = AccountStore()
    @State private var work = WorkStore()

    init() {
        Theme.configureAppearance()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(shop)
                .environment(cart)
                .environment(favorites)
                .environment(settings)
                .environment(account)
                .environment(work)
                .preferredColorScheme(.dark)
                .tint(Theme.gold)
        }
    }
}
