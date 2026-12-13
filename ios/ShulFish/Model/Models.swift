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

/// Порядок разделов — как в меню сайта
let categoryOrder = ["fresh", "smoked", "cured", "dried", "salted", "caviar", "seafood", "frozen", "sets"]
