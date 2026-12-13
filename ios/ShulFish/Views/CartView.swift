import SwiftUI

struct CartView: View {
    @Binding var tab: AppTab
    @Environment(ShopStore.self) private var shop
    @Environment(CartStore.self) private var cart
    @Environment(AppSettings.self) private var settings
    @State private var path = NavigationPath()

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                let items = cart.items(in: shop)
                if items.isEmpty {
                    empty
                } else {
                    list(items)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.background)
            .navigationTitle(L.t("tab.cart"))
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: String.self) { _ in
                CheckoutView { path = NavigationPath() }
            }
            .navigationDestination(for: Product.self) { ProductDetailView(productID: $0.id) }
            .toolbar {
                if cart.count > 0 {
                    Button(L.t("cart.clear"), role: .destructive) { cart.clear() }
                }
            }
        }
    }

    private var empty: some View {
        VStack(spacing: 16) {
            Image(systemName: "cart").font(.system(size: 54)).foregroundStyle(Theme.gold.opacity(0.7))
            Text(L.t("cart.empty")).font(Theme.head(24)).foregroundStyle(Theme.text)
            Button(L.t("cart.toCatalog")) { tab = .catalog }
                .buttonStyle(GoldButtonStyle(small: true))
        }
    }

    private func list(_ items: [CartLine]) -> some View {
        ScrollView {
            VStack(spacing: 12) {
                OrderHoursBanner()
                ForEach(items) { item in
                    CartRow(product: item.product, qty: item.qty)
                }
                summary
            }
            .padding(16)
        }
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(L.t("cart.goods")).foregroundStyle(Theme.muted)
                Spacer()
                Text(L.zl(cart.total(in: shop))).font(Theme.head(26)).foregroundStyle(Theme.gold2)
            }
            Text(L.t("cart.weightNote")).font(.footnote).foregroundStyle(Theme.muted)
            NavigationLink(value: "checkout") {
                Text(L.t("cart.checkout"))
            }
            .buttonStyle(GoldButtonStyle())
            .disabled(shop.meta?.ordersPaused == true)
        }
        .panel()
    }
}

struct CartRow: View {
    let product: Product
    let qty: Int
    @Environment(CartStore.self) private var cart
    @Environment(AppSettings.self) private var settings

    var body: some View {
        HStack(spacing: 12) {
            NavigationLink(value: product) {
                ProductImageView(url: product.imageURL)
                    .frame(width: 72, height: 72)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(product.title(settings.lang)).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.text).lineLimit(2)
                HStack(spacing: 4) {
                    Text("\(L.zl(product.price)) / \(product.pieceWeight != nil ? L.t("p.perKg") : L.unit(product.unit))")
                    if let w = product.pieceWeight {
                        Text("· " + L.t("p.piece", ["g": "\(Int((w * 1000).rounded()))"]))
                    }
                }
                .font(.caption).foregroundStyle(Theme.muted)
                HStack {
                    Stepper(value: Binding(get: { qty }, set: { cart.set(product.id, qty: $0) }), in: 0...CartStore.maxQty) {
                        Text("\(qty) \(L.unit(product.unit))").font(Theme.head(17)).foregroundStyle(Theme.text)
                    }
                    .fixedSize()
                    Spacer()
                    Text((product.pieceWeight != nil ? "≈ " : "") + L.zl(product.sum(qty: qty)))
                        .font(Theme.head(18)).foregroundStyle(Theme.gold2)
                }
            }
        }
        .panel(padding: 10)
        .opacity(product.inStock ? 1 : 0.55)
    }
}
