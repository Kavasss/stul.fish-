import SwiftUI

struct FavoritesView: View {
    @Environment(ShopStore.self) private var shop
    @Environment(FavoritesStore.self) private var favorites

    private let columns = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]

    var body: some View {
        NavigationStack {
            Group {
                let items = shop.products.filter { favorites.contains($0.id) }
                if items.isEmpty {
                    VStack(spacing: 14) {
                        Image(systemName: "heart").font(.system(size: 50)).foregroundStyle(Theme.gold.opacity(0.7))
                        Text(L.t("fav.empty")).multilineTextAlignment(.center).foregroundStyle(Theme.muted)
                    }
                    .padding(30)
                } else {
                    ScrollView {
                        LazyVGrid(columns: columns, spacing: 12) {
                            ForEach(items) { p in
                                NavigationLink(value: p) { ProductCard(product: p) }.buttonStyle(.plain)
                            }
                        }
                        .padding(16)
                    }
                    .refreshable { await shop.load(force: true) }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.background)
            .navigationTitle(L.t("tab.favorites"))
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: Product.self) { ProductDetailView(productID: $0.id) }
        }
    }
}
