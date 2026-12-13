import SwiftUI
import UIKit

struct CatalogView: View {
    @Environment(ShopStore.self) private var shop
    @Environment(AppSettings.self) private var settings
    @State private var category: String?
    @State private var query = ""

    private let columns = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]

    private var filtered: [Product] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        return shop.products
            .filter { category == nil || $0.category == category }
            .filter { q.isEmpty || $0.name.lowercased().contains(q) || ($0.namePl ?? "").lowercased().contains(q) }
            .sorted { a, b in
                // в наличии — выше, затем хиты, затем по названию
                if a.inStock != b.inStock { return a.inStock }
                if a.featured != b.featured { return a.featured }
                return a.title(settings.lang) < b.title(settings.lang)
            }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    header
                    OrderHoursBanner()
                    chips
                    content
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
            .background(Theme.background)
            .refreshable { await shop.load(force: true) }
            .searchable(text: $query, prompt: L.t("search"))
            .navigationTitle(L.t("tab.catalog"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) { BrandTitle(size: 22) }
            }
            .navigationDestination(for: Product.self) { ProductDetailView(productID: $0.id) }
        }
    }

    private var header: some View {
        VStack(spacing: 6) {
            Image("Logo")
                .resizable()
                .scaledToFit()
                .frame(width: 150, height: 150)
                .clipShape(Circle())
                .overlay(Circle().stroke(Theme.gold.opacity(0.6), lineWidth: 1.5))
                .shadow(color: Theme.gold.opacity(0.35), radius: 18)
            Text(L.t("tagline"))
                .font(.subheadline)
                .foregroundStyle(Theme.muted)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 8)
    }

    private var chips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chip(L.t("all"), selected: category == nil) { category = nil }
                ForEach(shop.categories, id: \.self) { key in
                    chip(shop.categoryName(key, settings.lang), selected: category == key) { category = key }
                }
            }
        }
    }

    private func chip(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(Theme.head(15))
                .textCase(.uppercase)
                .padding(.vertical, 8)
                .padding(.horizontal, 14)
                .foregroundStyle(selected ? Color.black : Theme.gold2)
                .background {
                    if selected { Capsule().fill(Theme.goldGradient) } else { Capsule().stroke(Theme.line, lineWidth: 1) }
                }
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var content: some View {
        if shop.products.isEmpty {
            if let e = shop.error {
                LoadErrorView(message: e) { Task { await shop.load(force: true) } }.frame(maxWidth: .infinity)
            } else {
                VStack(spacing: 10) {
                    ProgressView().tint(Theme.gold)
                    Text(L.t("loading")).foregroundStyle(Theme.muted)
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 40)
            }
        } else if filtered.isEmpty {
            Text(L.t("empty.search")).foregroundStyle(Theme.muted).frame(maxWidth: .infinity).padding(.top, 30)
        } else {
            LazyVGrid(columns: columns, spacing: 12) {
                ForEach(filtered) { p in
                    NavigationLink(value: p) { ProductCard(product: p) }
                        .buttonStyle(.plain)
                }
            }
        }
    }
}

struct ProductCard: View {
    let product: Product
    @Environment(CartStore.self) private var cart
    @Environment(FavoritesStore.self) private var favorites
    @Environment(AppSettings.self) private var settings

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack(alignment: .topTrailing) {
                ProductImageView(url: product.imageURL)
                    .aspectRatio(1, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .overlay(alignment: .topLeading) { badge }
                Button { favorites.toggle(product.id) } label: {
                    Image(systemName: favorites.contains(product.id) ? "heart.fill" : "heart")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(favorites.contains(product.id) ? Theme.caviar : .white)
                        .padding(7)
                        .background(.black.opacity(0.55), in: Circle())
                }
                .buttonStyle(.plain)
                .padding(6)
            }
            Text(product.title(settings.lang))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.text)
                .lineLimit(2, reservesSpace: true)
            PriceLabel(product: product, size: 17)
            action
        }
        .panel(padding: 8)
        .opacity(product.inStock ? 1 : 0.6)
    }

    @ViewBuilder
    private var badge: some View {
        if let b = product.badge, !b.isEmpty {
            Text(settings.lang == .pl ? (badgesPl[b.uppercased()] ?? b) : b)
                .font(Theme.head(12))
                .textCase(.uppercase)
                .foregroundStyle(.black)
                .padding(.vertical, 3)
                .padding(.horizontal, 7)
                .background(Theme.goldGradient, in: Capsule())
                .padding(6)
        }
    }

    @ViewBuilder
    private var action: some View {
        if !product.inStock {
            Text(L.t("p.out")).font(.caption).foregroundStyle(Theme.muted).frame(maxWidth: .infinity, minHeight: 34)
        } else if product.priceOnRequest {
            Link(destination: URL(string: "tel:\(API.phone)")!) {
                Label(L.t("p.call"), systemImage: "phone.fill").frame(maxWidth: .infinity)
            }
            .buttonStyle(GoldButtonStyle(small: true))
        } else {
            Button {
                cart.add(product)
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
            } label: {
                Label(cart.qty(product.id) > 0 ? "\(cart.qty(product.id))" : L.t("p.add"), systemImage: "cart.badge.plus")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(GoldButtonStyle(small: true))
        }
    }
}

/// Цена: «45 zł / кг», «Цена по запросу»
struct PriceLabel: View {
    let product: Product
    var size: CGFloat = 17

    var body: some View {
        if product.priceOnRequest {
            Text(L.t("p.priceAsk")).font(Theme.head(size - 2)).foregroundStyle(Theme.gold2)
        } else {
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(L.zl(product.price)).font(Theme.head(size)).foregroundStyle(Theme.gold2)
                Text("/ " + (product.pieceWeight != nil ? L.t("p.perKg") : L.unit(product.unit)))
                    .font(.caption).foregroundStyle(Theme.muted)
            }
        }
    }
}

struct ProductImageView: View {
    let url: URL?

    var body: some View {
        Theme.bg2
            .overlay {
                AsyncImage(url: url, transaction: Transaction(animation: .easeIn(duration: 0.2))) { phase in
                    switch phase {
                    case .success(let img): img.resizable().scaledToFill()
                    case .failure: placeholder
                    default: ProgressView().tint(Theme.gold)
                    }
                }
            }
            .clipped()
    }

    private var placeholder: some View {
        Image(systemName: "fish").font(.system(size: 34)).foregroundStyle(Theme.gold.opacity(0.5))
    }
}

/// Значки товаров на польском — как BADGES_PL на сайте
let badgesPl: [String: String] = [
    "ХИТ": "HIT", "НОВИНКА": "NOWOŚĆ", "НОВОЕ": "NOWOŚĆ", "АКЦИЯ": "PROMOCJA", "СКИДКА": "RABAT",
    "ПОДАРОК": "PREZENT", "НАБОР": "ZESTAW", "В НАЛИЧИИ": "DOSTĘPNE",
]
