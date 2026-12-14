import SwiftUI

enum AppTab: Hashable { case catalog, favorites, cart, work, account, shop }

struct RootView: View {
    @Environment(ShopStore.self) private var shop
    @Environment(CartStore.self) private var cart
    @Environment(AppSettings.self) private var settings
    @Environment(AccountStore.self) private var account
    @Environment(\.scenePhase) private var phase
    @State private var tab: AppTab = .catalog

    var body: some View {
        TabView(selection: $tab) {
            CatalogView()
                .tabItem { Label(L.t("tab.catalog"), systemImage: "fish") }
                .tag(AppTab.catalog)
            // У сотрудника вместо «Избранного» — «Работа» (на iPhone помещается 5 вкладок)
            if let user = account.user, user.hasWork {
                WorkView(user: user)
                    .tabItem { Label(L.t("tab.work"), systemImage: "shippingbox") }
                    .tag(AppTab.work)
            } else {
                FavoritesView()
                    .tabItem { Label(L.t("tab.favorites"), systemImage: "heart") }
                    .tag(AppTab.favorites)
            }
            CartView(tab: $tab)
                .tabItem { Label(L.t("tab.cart"), systemImage: "cart") }
                .badge(cart.count)
                .tag(AppTab.cart)
            AccountView()
                .tabItem { Label(L.t("tab.account"), systemImage: "person.crop.circle") }
                .tag(AppTab.account)
            ShopInfoView()
                .tabItem { Label(L.t("tab.shop"), systemImage: "storefront") }
                .tag(AppTab.shop)
        }
        // смена языка перерисовывает все экраны
        .id(settings.lang)
        .task {
            await account.refresh()
            await shop.load()
        }
        // нажали на уведомление — открываем вкладку заказа
        .onChange(of: PushManager.shared.openTab) { _, t in
            if let t {
                if t != .work || account.user?.hasWork == true { tab = t }
                PushManager.shared.openTab = nil
            }
        }
        .onChange(of: account.user?.hasWork) { _, has in
            if has != true && tab == .work { tab = .account }
        }
        .onChange(of: phase) { _, p in
            if p == .active { Task { await shop.load() } }
        }
    }
}

/// Плашка о приёме заказов — как на сайте
struct OrderHoursBanner: View {
    @Environment(ShopStore.self) private var shop

    var body: some View {
        if let meta = shop.meta {
            if meta.ordersPaused {
                note(L.t("cart.paused"), color: Theme.warn, icon: "pause.circle")
            } else if let h = meta.orderHours {
                let text = L.t("hours.bar", ["days": L.days(h.days), "from": h.from, "to": h.to])
                    + " · " + (meta.ordersOpenNow ? L.t("hours.open") : L.t("hours.closed"))
                note(text, color: meta.ordersOpenNow ? Theme.ok : Theme.muted, icon: "clock")
            }
        }
    }

    private func note(_ text: String, color: Color, icon: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: icon).foregroundStyle(color)
            Text(text).font(.footnote).foregroundStyle(Theme.text.opacity(0.9))
            Spacer(minLength: 0)
        }
        .panel(padding: 10)
    }
}

/// Ошибка загрузки с кнопкой «Повторить»
struct LoadErrorView: View {
    let message: String
    let retry: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "wifi.exclamationmark").font(.system(size: 40)).foregroundStyle(Theme.gold)
            Text(message).multilineTextAlignment(.center).foregroundStyle(Theme.muted)
            Button(L.t("retry"), action: retry).buttonStyle(GoldButtonStyle(small: true))
        }
        .padding(30)
    }
}

/// Логотип-надпись SHUL.FISH, как в шапке сайта
struct BrandTitle: View {
    var size: CGFloat = 30
    var body: some View {
        HStack(spacing: 0) {
            Text("SHUL").foregroundStyle(Theme.text)
            Text(".").foregroundStyle(Theme.gold)
            Text("FISH").foregroundStyle(Theme.text)
        }
        .font(Theme.head(size))
        .tracking(1.5)
    }
}
