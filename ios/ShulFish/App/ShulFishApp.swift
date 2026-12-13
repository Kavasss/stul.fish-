import SwiftUI

@main
struct ShulFishApp: App {
    @State private var shop = ShopStore()
    @State private var cart = CartStore()
    @State private var favorites = FavoritesStore()
    @State private var settings = AppSettings()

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
                .preferredColorScheme(.dark)
                .tint(Theme.gold)
        }
    }
}
