import Foundation

/// Товар — как его отдаёт GET /api/products (shapeProduct в server.js)
struct Product: Codable, Identifiable, Hashable {
    let id: Int
    let sku: String
    let name: String
    let category: String
    let categoryName: String
    let description: String?
    let namePl: String?
    let descriptionPl: String?
    /// Цена в злотых. Для товаров с pieceWeight — цена за 1 кг
    let price: Double
    let unit: String
    let inStock: Bool
    let priceOnRequest: Bool
    let featured: Bool
    let badge: String?
    /// Примерный вес 1 шт. в кг: товар заказывается в штуках, цена за кг
    let pieceWeight: Double?
    let images: [ProductImage]

    var imageURL: URL? { images.first.flatMap { API.absolute($0.url) } }

    func title(_ lang: Lang) -> String {
        if lang == .pl, let pl = namePl, !pl.isEmpty { return pl }
        return name
    }

    func text(_ lang: Lang) -> String {
        if lang == .pl, let pl = descriptionPl, !pl.isEmpty { return pl }
        return description ?? ""
    }

    /// Примерная стоимость qty единиц товара
    func sum(qty: Int) -> Double {
        (price * Double(qty) * (pieceWeight ?? 1) * 100).rounded() / 100
    }
}

struct ProductImage: Codable, Hashable {
    let id: Int
    let url: String
}

struct ProductsResponse: Codable {
    let products: [Product]
}

/// GET /api/meta — нужны только поля для покупателя
struct Meta: Codable {
    struct Hours: Codable {
        let from: String
        let to: String
        let days: [Int]
    }

    let ordersPaused: Bool
    let orderHours: Hours?
    let ordersOpenNow: Bool
    let categories: [String: String]
    let deliveryAreas: [String: String]
    let deliveryRadiusKm: Double
    let deliveryPricePerKm: Double
}

struct OrderItemRequest: Codable {
    let productId: Int
    let qty: Int
}

/// Тело POST /api/orders
struct OrderRequest: Codable {
    let items: [OrderItemRequest]
    let customerName: String
    let phone: String
    let email: String
    let delivery: String
    let area: String
    let address: String
    let comment: String
    let lang: String
    let consent: Bool
}

struct Order: Codable, Identifiable {
    let id: Int
    let total: Double
    let deliveryFee: Double?
    let grandTotal: Double
    let delivery: String
    let createdAt: String?
}

struct OrderResponse: Codable {
    let order: Order
}

struct DeliveryQuote: Codable {
    let distanceKm: Double?
    let fee: Double?
    let pricePerKm: Double
    let minFee: Double
}

// MARK: аккаунт

/// Пользователь — publicUser в server.js
struct User: Codable, Equatable {
    let id: Int
    let email: String
    let name: String
    let phone: String?
    let role: String
    let twofa: Bool?
    let twofaRequired: Bool?
    let twofaBackupLeft: Int?

    var isStaff: Bool { role != "customer" }
    var twofaOn: Bool { twofa ?? false }
    /// Сотрудник ещё не включил обязательную 2FA
    var needsTwofa: Bool { (twofaRequired ?? false) && !twofaOn }
}

struct MeResponse: Codable { let user: User? }
struct OkResponse: Codable { let ok: Bool? }

/// Ответ входа: либо сразу пользователь, либо нужен код 2FA (ticket)
struct AuthResponse: Codable {
    let user: User?
    let twofaRequired: Bool?
    let ticket: String?
}

struct TwofaSetup: Codable {
    let secret: String
    let uri: String
}

struct TwofaCodesResponse: Codable {
    let user: User?
    let backupCodes: [String]
}

/// Заказ в кабинете покупателя — GET /api/orders/my
struct MyOrder: Codable, Identifiable {
    struct Item: Codable, Identifiable {
        let id: Int
        let name: String
        let namePl: String?
        let unit: String
        let qty: Double
        func title(_ lang: Lang) -> String {
            if lang == .pl, let pl = namePl, !pl.isEmpty { return pl }
            return name
        }
    }
    let id: Int
    let status: String
    let statusName: String?
    let grandTotal: Double?
    let total: Double
    let createdAt: String?
    let delivery: String
    let items: [Item]?
}

struct MyOrdersResponse: Codable { let orders: [MyOrder] }

/// Порядок разделов — как в меню сайта
let categoryOrder = ["fresh", "smoked", "cured", "dried", "salted", "caviar", "seafood", "frozen", "sets"]
