import Foundation

/// Сервер магазина. Приложение работает с тем же API, что и сайт: товары, цены и заказы общие.
enum API {
    static let base = URL(string: "https://shulfish.pl")!
    static let phone = "+48690769815"
    static let phoneDisplay = "+48 690 769 815"

    struct Failure: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    private struct ErrorBody: Decodable { let error: String }

    static func absolute(_ path: String) -> URL? {
        if path.hasPrefix("http") { return URL(string: path) }
        return URL(string: path, relativeTo: base)?.absoluteURL
    }

    private static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.keyDecodingStrategy = .convertFromSnakeCase
        return d
    }()

    private static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.keyEncodingStrategy = .convertToSnakeCase
        return e
    }()

    private static let session: URLSession = {
        let c = URLSessionConfiguration.default
        c.timeoutIntervalForRequest = 25
        c.httpShouldSetCookies = false
        c.requestCachePolicy = .reloadRevalidatingCacheData
        return URLSession(configuration: c)
    }()

    private static func send<T: Decodable>(_ path: String, method: String = "GET", body: Data? = nil) async throws -> T {
        var req = URLRequest(url: base.appendingPathComponent(path))
        req.httpMethod = method
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body {
            req.httpBody = body
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: req)
        } catch {
            throw Failure(message: L.t("err.network"))
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            if let e = try? decoder.decode(ErrorBody.self, from: data) { throw Failure(message: e.error) }
            throw Failure(message: L.t("err.server"))
        }
        return try decoder.decode(T.self, from: data)
    }

    static func products() async throws -> [Product] {
        let r: ProductsResponse = try await send("api/products")
        return r.products
    }

    static func meta() async throws -> Meta {
        try await send("api/meta")
    }

    static func quote(area: String, address: String) async throws -> DeliveryQuote {
        let body = try JSONSerialization.data(withJSONObject: ["area": area, "address": address])
        return try await send("api/delivery/quote", method: "POST", body: body)
    }

    static func placeOrder(_ order: OrderRequest) async throws -> Order {
        let r: OrderResponse = try await send("api/orders", method: "POST", body: try encoder.encode(order))
        return r.order
    }
}
