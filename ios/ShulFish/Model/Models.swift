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
    let permissions: [String]?

    var isStaff: Bool { role != "customer" }
    var canManageOrders: Bool { (permissions ?? []).contains("orders.manage") }
    var isCourier: Bool { role == "courier" }
    /// Раздел «Работа»: сборка заказов и/или доставка
    var hasWork: Bool { isStaff && !needsTwofa && (canManageOrders || isCourier) }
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

// MARK: работа сотрудников

/// Заказ целиком — getOrder в server.js
struct StaffOrder: Codable, Identifiable, Hashable {
    struct Item: Codable, Hashable, Identifiable {
        let id: Int
        let name: String
        let unit: String
        let price: Double
        let qty: Double
        let pieceWeight: Double?
    }
    let id: Int
    let status: String
    let statusName: String?
    let customerName: String
    let phone: String
    let email: String?
    let address: String
    let delivery: String
    let comment: String?
    let total: Double
    let totalFinal: Double?
    let deliveryFee: Double?
    let grandTotal: Double
    let distanceKm: Double?
    let createdAt: String?
    let paidMethod: String?
    let paidBy: String?
    let managerName: String?
    let isTest: Int?
    let items: [Item]
}

struct StaffOrdersResponse: Codable { let orders: [StaffOrder] }
struct StaffOrderResponse: Codable { let order: StaffOrder }

/// Маршрут курьера — GET /api/courier/route
struct CourierRoute: Codable {
    struct Item: Codable, Hashable {
        let name: String
        let qty: Double
        let unit: String
        let pieceWeight: Double?
    }
    struct Stop: Codable, Identifiable, Hashable {
        let n: Int?
        let legKm: Double?
        let legMin: Int?
        let id: Int
        let status: String
        let statusName: String?
        let customerName: String
        let phone: String
        let address: String
        let comment: String?
        let grandTotal: Double
        let totalFinal: Double?
        let paidMethod: String?
        let paidBy: String?
        let items: [Item]
        let lat: Double?
        let lon: Double?
        let maps: String?
    }
    struct Link: Codable, Hashable {
        let from: Int
        let to: Int
        let url: String
    }
    struct Collected: Codable {
        let count: Int
        let cash: Double
        let card: Double
    }
    let stops: [Stop]
    let unlocated: [Stop]
    let totalKm: Double?
    let totalMin: Int?
    let linksMobile: [Link]?
    let collected: Collected?
}

struct PushRegisterResponse: Codable { let ok: Bool?; let configured: Bool? }
struct PushTestResponse: Codable { let sent: Int; let devices: Int }

/// Порядок разделов — как в меню сайта
let categoryOrder = ["fresh", "smoked", "cured", "dried", "salted", "caviar", "seafood", "frozen", "sets"]
