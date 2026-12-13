import Foundation
import Observation

/// Каталог и настройки магазина с сервера
@Observable
final class ShopStore {
    var products: [Product] = []
    var meta: Meta?
    var loading = false
    var error: String?
    var loadedAt: Date?

    @MainActor
    func load(force: Bool = false) async {
        if loading { return }
        if !force, let t = loadedAt, Date().timeIntervalSince(t) < 120, !products.isEmpty { return }
        loading = true
        defer { loading = false }
        do {
            async let p = API.products()
            async let m = API.meta()
            let (prods, meta) = try await (p, m)
            products = prods
            self.meta = meta
            loadedAt = Date()
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    func product(_ id: Int) -> Product? { products.first { $0.id == id } }

    /// Разделы, в которых сейчас есть товары
    var categories: [String] {
        let present = Set(products.map(\.category))
        return categoryOrder.filter { present.contains($0) } + present.subtracting(categoryOrder).sorted()
    }

    func categoryName(_ key: String, _ lang: Lang) -> String {
        if lang == .pl, let pl = L.categoriesPl[key] { return pl }
        return meta?.categories[key] ?? products.first { $0.category == key }?.categoryName ?? key
    }
}

struct CartLine: Identifiable {
    let product: Product
    let qty: Int
    var id: Int { product.id }
}

/// Корзина: id товара → количество. Хранится на телефоне.
@Observable
final class CartStore {
    private static let key = "cart.v1"
    private(set) var lines: [Int: Int] = [:] { didSet { save() } }

    init() {
        if let data = UserDefaults.standard.data(forKey: Self.key),
           let saved = try? JSONDecoder().decode([Int: Int].self, from: data) {
            lines = saved
        }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(lines) { UserDefaults.standard.set(data, forKey: Self.key) }
    }

    var count: Int { lines.values.reduce(0, +) }

    func qty(_ id: Int) -> Int { lines[id] ?? 0 }

    /// Максимум позиции для покупателя — как MAX_GUEST_QTY на сервере
    static let maxQty = 100

    func add(_ p: Product, qty: Int = 1) {
        guard !p.priceOnRequest, p.inStock else { return }
        lines[p.id] = min(Self.maxQty, qty + (lines[p.id] ?? 0))
    }

    func set(_ id: Int, qty: Int) {
        if qty <= 0 { lines[id] = nil } else { lines[id] = min(Self.maxQty, qty) }
    }

    func clear() { lines = [:] }

    /// Позиции, которые ещё есть в каталоге
    func items(in shop: ShopStore) -> [CartLine] {
        lines.compactMap { id, q -> CartLine? in
            guard let p = shop.product(id) else { return nil }
            return CartLine(product: p, qty: q)
        }
        .sorted { $0.product.name < $1.product.name }
    }

    func total(in shop: ShopStore) -> Double {
        items(in: shop).reduce(0) { $0 + $1.product.sum(qty: $1.qty) }
    }

    /// В корзине есть поштучный товар — итог примерный
    func approximate(in shop: ShopStore) -> Bool {
        items(in: shop).contains { $0.product.pieceWeight != nil }
    }
}

@Observable
final class FavoritesStore {
    private static let key = "favorites.v1"
    private(set) var ids: Set<Int> = [] { didSet { UserDefaults.standard.set(Array(ids), forKey: Self.key) } }

    init() {
        ids = Set(UserDefaults.standard.array(forKey: Self.key) as? [Int] ?? [])
    }

    func contains(_ id: Int) -> Bool { ids.contains(id) }

    func toggle(_ id: Int) {
        if ids.contains(id) { ids.remove(id) } else { ids.insert(id) }
    }
}

/// Язык и данные покупателя для повторных заказов
@Observable
final class AppSettings {
    var lang: Lang { didSet { UserDefaults.standard.set(lang.rawValue, forKey: "lang"); L.lang = lang } }
    var name: String { didSet { UserDefaults.standard.set(name, forKey: "customer.name") } }
    var phone: String { didSet { UserDefaults.standard.set(phone, forKey: "customer.phone") } }
    var email: String { didSet { UserDefaults.standard.set(email, forKey: "customer.email") } }
    var address: String { didSet { UserDefaults.standard.set(address, forKey: "customer.address") } }
    var area: String { didSet { UserDefaults.standard.set(area, forKey: "customer.area") } }
    var lastOrders: [Int] { didSet { UserDefaults.standard.set(lastOrders, forKey: "orders.ids") } }

    init() {
        let d = UserDefaults.standard
        let saved = d.string(forKey: "lang").flatMap(Lang.init(rawValue:))
        let system: Lang = Locale.preferredLanguages.first?.hasPrefix("pl") == true ? .pl : .ru
        lang = saved ?? system
        name = d.string(forKey: "customer.name") ?? ""
        phone = d.string(forKey: "customer.phone") ?? ""
        email = d.string(forKey: "customer.email") ?? ""
        address = d.string(forKey: "customer.address") ?? ""
        area = d.string(forKey: "customer.area") ?? "warszawa"
        lastOrders = d.array(forKey: "orders.ids") as? [Int] ?? []
        L.lang = lang
    }
}
