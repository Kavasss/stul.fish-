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
        // Cookie сессии ведём сами: токен в Связке ключей, заголовок Cookie — в send()
        c.httpShouldSetCookies = false
        c.httpCookieAcceptPolicy = .never
        c.httpCookieStorage = nil
        c.requestCachePolicy = .reloadRevalidatingCacheData
        return URLSession(configuration: c)
    }()

    /// Токен сессии (cookie sid). nil — вход не выполнен.
    nonisolated(unsafe) private(set) static var token: String? = Keychain.get()
    static var hasSession: Bool { token != nil }
    static func forgetSession() {
        token = nil
        Keychain.set(nil)
    }

    private static func send<T: Decodable>(_ path: String, method: String = "GET", body: Data? = nil) async throws -> T {
        var req = URLRequest(url: base.appendingPathComponent(path))
        req.httpMethod = method
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if let token { req.setValue("sid=\(token)", forHTTPHeaderField: "Cookie") }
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
        let http = response as? HTTPURLResponse
        let status = http?.statusCode ?? 0
        // Сервер выдал новую сессию (вход, регистрация, смена пароля) или закрыл её (выход)
        if let cookie = http?.value(forHTTPHeaderField: "Set-Cookie"),
           let r = cookie.range(of: #"sid=([a-f0-9]*)"#, options: .regularExpression) {
            let value = String(cookie[r].dropFirst(4))
            if value.isEmpty { forgetSession() } else { token = value; Keychain.set(value) }
        }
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

    // MARK: аккаунт

    private static func json(_ dict: [String: Any]) throws -> Data {
        try JSONSerialization.data(withJSONObject: dict)
    }

    static func me() async throws -> User? {
        let r: MeResponse = try await send("api/me")
        return r.user
    }

    static func login(email: String, password: String) async throws -> AuthResponse {
        try await send("api/auth/login", method: "POST", body: try json(["email": email, "password": password]))
    }

    static func register(name: String, email: String, phone: String, password: String) async throws -> AuthResponse {
        try await send("api/auth/register", method: "POST", body: try json([
            "name": name, "email": email, "phone": phone, "password": password, "consent": true,
        ]))
    }

    static func twofaLogin(ticket: String, code: String) async throws -> AuthResponse {
        try await send("api/auth/2fa", method: "POST", body: try json(["ticket": ticket, "code": code]))
    }

    static func logout() async {
        let _: OkResponse? = try? await send("api/auth/logout", method: "POST", body: try json([:]))
        forgetSession()
    }

    static func updateProfile(name: String, phone: String, oldPassword: String, newPassword: String) async throws -> User? {
        var body: [String: Any] = ["name": name, "phone": phone]
        if !newPassword.isEmpty { body["old_password"] = oldPassword; body["new_password"] = newPassword }
        let r: MeResponse = try await send("api/me", method: "PUT", body: try json(body))
        return r.user
    }

    static func deleteAccount(password: String) async throws {
        let _: OkResponse = try await send("api/me/delete", method: "POST", body: try json(["password": password]))
        forgetSession()
    }

    static func myOrders() async throws -> [MyOrder] {
        let r: MyOrdersResponse = try await send("api/orders/my")
        return r.orders
    }

    static func twofaSetup(password: String) async throws -> TwofaSetup {
        try await send("api/me/2fa/setup", method: "POST", body: try json(["password": password]))
    }

    static func twofaEnable(code: String) async throws -> TwofaCodesResponse {
        try await send("api/me/2fa/enable", method: "POST", body: try json(["code": code]))
    }

    static func twofaDisable(password: String, code: String) async throws -> User? {
        let r: MeResponse = try await send("api/me/2fa/disable", method: "POST", body: try json(["password": password, "code": code]))
        return r.user
    }

    static func twofaNewBackup(password: String, code: String) async throws -> [String] {
        let r: TwofaCodesResponse = try await send("api/me/2fa/backup", method: "POST", body: try json(["password": password, "code": code]))
        return r.backupCodes
    }

    static func placeOrder(_ order: OrderRequest) async throws -> Order {
        let r: OrderResponse = try await send("api/orders", method: "POST", body: try encoder.encode(order))
        return r.order
    }
}
