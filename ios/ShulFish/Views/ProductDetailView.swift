import SwiftUI
import UIKit

struct ProductDetailView: View {
    let productID: Int
    @Environment(ShopStore.self) private var shop
    @Environment(CartStore.self) private var cart
    @Environment(FavoritesStore.self) private var favorites
    @Environment(AppSettings.self) private var settings
    @State private var qty = 1
    @State private var added = false

    var body: some View {
        Group {
            if let p = shop.product(productID) {
                content(p)
            } else {
                Text(L.t("p.out")).foregroundStyle(Theme.muted)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.background)
        .navigationBarTitleDisplayMode(.inline)
    }

    private func content(_ p: Product) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                gallery(p)
                VStack(alignment: .leading, spacing: 8) {
                    Text(shop.categoryName(p.category, settings.lang))
                        .font(Theme.head(13)).textCase(.uppercase).foregroundStyle(Theme.gold)
                    Text(p.title(settings.lang))
                        .font(Theme.head(30)).foregroundStyle(Theme.text)
                    PriceLabel(product: p, size: 26)
                    stockLine(p)
                }
                if !p.text(settings.lang).isEmpty {
                    Text(p.text(settings.lang))
                        .font(.body)
                        .foregroundStyle(Theme.text.opacity(0.88))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .panel()
                }
                buy(p)
            }
            .padding(16)
        }
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if let url = URL(string: "/product/\(p.id)", relativeTo: API.base) {
                    ShareLink(item: url.absoluteURL, subject: Text(p.title(settings.lang))) {
                        Image(systemName: "square.and.arrow.up")
                    }
                }
                Button { favorites.toggle(p.id) } label: {
                    Image(systemName: favorites.contains(p.id) ? "heart.fill" : "heart")
                        .foregroundStyle(favorites.contains(p.id) ? Theme.caviar : Theme.gold)
                }
            }
        }
    }

    @ViewBuilder
    private func gallery(_ p: Product) -> some View {
        let urls = p.images.compactMap { API.absolute($0.url) }
        if urls.count > 1 {
            TabView {
                ForEach(urls, id: \.self) { ProductImageView(url: $0) }
            }
            .tabViewStyle(.page)
            .aspectRatio(1, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: Theme.radius))
        } else {
            ProductImageView(url: urls.first)
                .aspectRatio(1, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: Theme.radius))
        }
    }

    private func stockLine(_ p: Product) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            // Складской учёт на сайте выключен: «В наличии» не показываем,
            // «Нет в наличии» — только если сайт снова включит учёт.
            if !p.inStock {
                Label(L.t("p.out"), systemImage: "xmark.circle")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.muted)
            }
            if let w = p.pieceWeight {
                Text(L.t("p.stepPiece", ["g": "\(Int((w * 1000).rounded()))"])).font(.footnote).foregroundStyle(Theme.muted)
            } else if p.unit == "кг" {
                Text(L.t("p.stepKg")).font(.footnote).foregroundStyle(Theme.muted)
            }
        }
    }

    @ViewBuilder
    private func buy(_ p: Product) -> some View {
        if p.priceOnRequest {
            VStack(alignment: .leading, spacing: 12) {
                Text(L.t("p.askNote")).foregroundStyle(Theme.muted)
                Link(destination: URL(string: "tel:\(API.phone)")!) {
                    Label("\(L.t("p.call")) \(API.phoneDisplay)", systemImage: "phone.fill")
                }
                .buttonStyle(GoldButtonStyle())
            }
            .panel()
        } else if p.inStock {
            VStack(spacing: 14) {
                HStack {
                    Text(L.t("p.qty")).foregroundStyle(Theme.muted)
                    Spacer()
                    Stepper(value: $qty, in: 1...CartStore.maxQty) {
                        Text("\(qty) \(L.unit(p.unit))").font(Theme.head(20)).foregroundStyle(Theme.text)
                    }
                    .fixedSize()
                }
                HStack {
                    Text(p.pieceWeight != nil ? "≈ \(L.zl(p.sum(qty: qty)))" : L.zl(p.sum(qty: qty)))
                        .font(Theme.head(24)).foregroundStyle(Theme.gold2)
                    Spacer()
                    if cart.qty(p.id) > 0 {
                        Text(L.t("p.inCart", ["n": "\(cart.qty(p.id))"])).font(.footnote).foregroundStyle(Theme.muted)
                    }
                }
                Button {
                    cart.add(p, qty: qty)
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                    withAnimation { added = true }
                    Task {
                        try? await Task.sleep(for: .seconds(1.6))
                        withAnimation { added = false }
                    }
                } label: {
                    Label(added ? L.t("p.added") : L.t("p.add"), systemImage: added ? "checkmark" : "cart.badge.plus")
                }
                .buttonStyle(GoldButtonStyle())
            }
            .panel()
        }
    }
}
