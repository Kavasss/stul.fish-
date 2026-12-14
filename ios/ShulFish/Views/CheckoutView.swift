import SwiftUI
import UIKit

struct CheckoutView: View {
    /// Вернуться к корзине после успешного заказа
    let onDone: () -> Void

    @Environment(ShopStore.self) private var shop
    @Environment(CartStore.self) private var cart
    @Environment(AppSettings.self) private var settings
    @Environment(AccountStore.self) private var account

    @State private var delivery = "courier"
    @State private var comment = ""
    @State private var consent = false
    @State private var quote: DeliveryQuote?
    @State private var quoteError: String?
    @State private var quoting = false
    @State private var sending = false
    @State private var error: String?
    @State private var done: Order?
    @FocusState private var focus: Field?

    private enum Field { case name, phone, email, address, comment }

    var body: some View {
        @Bindable var s = settings
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                OrderHoursBanner()

                section(L.t("co.contact")) {
                    field(L.t("f.name"), text: $s.name, field: .name, content: .name)
                    field(L.t("f.phone"), text: $s.phone, field: .phone, content: .telephoneNumber, keyboard: .phonePad)
                    field(L.t("f.email"), text: $s.email, field: .email, content: .emailAddress, keyboard: .emailAddress)
                }

                section(L.t("co.delivery")) {
                    Picker("", selection: $delivery) {
                        Text(L.t("co.courier")).tag("courier")
                        Text(L.t("co.pickup")).tag("pickup")
                    }
                    .pickerStyle(.segmented)
                    if delivery == "courier" {
                        Picker(L.t("co.area"), selection: $s.area) {
                            ForEach(areaKeys, id: \.self) { k in Text(areaName(k)).tag(k) }
                        }
                        .tint(Theme.gold2)
                        field(L.t("co.address"), text: $s.address, field: .address, content: .fullStreetAddress)
                            .onSubmit { Task { await requestQuote() } }
                        Text(L.t("co.courierNote")).font(.footnote).foregroundStyle(Theme.muted)
                    } else {
                        Text(L.t("co.pickupNote")).font(.footnote).foregroundStyle(Theme.muted)
                    }
                }

                section(L.t("co.comment")) {
                    TextField(L.t("co.commentPh"), text: $comment, axis: .vertical)
                        .lineLimit(2...5)
                        .focused($focus, equals: .comment)
                        .inputStyle()
                }

                totals

                consentRow

                if let error {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .font(.subheadline)
                        .foregroundStyle(Theme.danger)
                }

                Button {
                    Task { await submit() }
                } label: {
                    if sending { ProgressView().tint(.black) } else { Text(L.t("co.order")) }
                }
                .buttonStyle(GoldButtonStyle())
                .disabled(sending || shop.meta?.ordersPaused == true)

                Text(L.t("co.payNote")).font(.footnote).foregroundStyle(Theme.muted)
            }
            .padding(16)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Theme.background)
        .navigationTitle(L.t("co.title"))
        .navigationBarTitleDisplayMode(.inline)
        .task {
            // Вошли в аккаунт — имя, телефон и e-mail из профиля, если поля пустые
            if let u = account.user {
                if settings.name.isEmpty { settings.name = u.name }
                if settings.phone.isEmpty, let p = u.phone { settings.phone = p }
                if settings.email.isEmpty { settings.email = u.email }
            }
            await shop.load(force: true)
        }
        .onChange(of: settings.area) { _, _ in quote = nil; quoteError = nil }
        .onChange(of: settings.address) { _, _ in quote = nil; quoteError = nil }
        .onChange(of: focus) { old, _ in
            if old == .address { Task { await requestQuote() } }
        }
        .sheet(item: $done) { order in
            OrderDoneView(order: order) {
                done = nil
                onDone()
            }
        }
    }

    private var areaMap: [String: String] { shop.meta?.deliveryAreas ?? ["warszawa": "Warszawa"] }

    /// Варшава первой, остальные по алфавиту
    private var areaKeys: [String] {
        let rest = areaMap.keys.filter { $0 != "warszawa" }.sorted { areaName($0) < areaName($1) }
        return (areaMap["warszawa"] != nil ? ["warszawa"] : []) + rest
    }

    private func areaName(_ key: String) -> String { areaMap[key] ?? key }

    // MARK: итог

    private var feeText: String {
        if delivery == "pickup" { return L.t("co.dFree") }
        if quoting { return L.t("co.dCalc") }
        if let quoteError { return quoteError }
        guard let q = quote else { return L.t("co.dEnter") }
        guard let fee = q.fee, let km = q.distanceKm else { return L.t("co.dUnknown") }
        return "\(L.t("co.dKm", ["km": String(format: "%.1f", km)])) · \(L.zl(fee))"
    }

    private var totals: some View {
        let goods = cart.total(in: shop)
        let fee = delivery == "pickup" ? 0 : (quote?.fee ?? 0)
        return VStack(spacing: 8) {
            row(L.t("cart.goods"), L.zl(goods))
            row(L.t("co.deliveryRow"), feeText)
            Divider().overlay(Theme.line)
            HStack {
                Text(L.t("cart.total")).font(Theme.head(18)).foregroundStyle(Theme.text)
                Spacer()
                Text(L.zl(goods + fee)).font(Theme.head(26)).foregroundStyle(Theme.gold2)
            }
        }
        .panel()
    }

    private func row(_ l: String, _ r: String) -> some View {
        HStack(alignment: .top) {
            Text(l).foregroundStyle(Theme.muted)
            Spacer()
            Text(r).foregroundStyle(Theme.text).multilineTextAlignment(.trailing)
        }
        .font(.subheadline)
    }

    private var consentRow: some View {
        VStack(alignment: .leading, spacing: 6) {
            Toggle(isOn: $consent) {
                Text(L.t("co.consent")).font(.subheadline).foregroundStyle(Theme.text)
            }
            .tint(Theme.gold)
            HStack(spacing: 14) {
                Link(L.t("co.terms"), destination: API.base.appendingPathComponent("terms"))
                Link(L.t("co.privacy"), destination: API.base.appendingPathComponent("privacy"))
            }
            .font(.footnote)
            .foregroundStyle(Theme.gold2)
        }
        .panel()
    }

    // MARK: поля

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(Theme.head(16)).textCase(.uppercase).foregroundStyle(Theme.gold)
            content()
        }
        .panel()
    }

    private func field(_ placeholder: String, text: Binding<String>, field: Field, content: UITextContentType, keyboard: UIKeyboardType = .default) -> some View {
        TextField(placeholder, text: text)
            .textContentType(content)
            .keyboardType(keyboard)
            .autocorrectionDisabled(field != .address)
            .textInputAutocapitalization(field == .email ? .never : .words)
            .focused($focus, equals: field)
            .inputStyle()
    }

    // MARK: действия

    @MainActor
    private func requestQuote() async {
        guard delivery == "courier" else { return }
        let address = settings.address.trimmingCharacters(in: .whitespaces)
        guard address.count >= 3, quote == nil, !quoting else { return }
        quoting = true
        defer { quoting = false }
        do {
            quote = try await API.quote(area: settings.area, address: address)
            quoteError = nil
        } catch {
            quoteError = error.localizedDescription
        }
    }

    @MainActor
    private func submit() async {
        error = nil
        let name = settings.name.trimmingCharacters(in: .whitespaces)
        let phone = settings.phone.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty, phone.range(of: #"^[+\d][\d\s()-]{6,}$"#, options: .regularExpression) != nil else {
            error = L.t("co.needName"); return
        }
        if delivery == "courier", settings.address.trimmingCharacters(in: .whitespaces).isEmpty {
            error = L.t("co.needAddress"); return
        }
        guard consent else { error = L.t("co.needConsent"); return }

        let items = cart.items(in: shop).map { OrderItemRequest(productId: $0.product.id, qty: $0.qty) }
        let req = OrderRequest(
            items: items, customerName: name, phone: phone, email: settings.email.trimmingCharacters(in: .whitespaces),
            delivery: delivery, area: settings.area, address: delivery == "courier" ? settings.address : "",
            comment: "[iPhone] " + comment, lang: settings.lang.rawValue, consent: true
        )
        sending = true
        defer { sending = false }
        do {
            let order = try await API.placeOrder(req)
            settings.lastOrders = Array(([order.id] + settings.lastOrders).prefix(20))
            cart.clear()
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            done = order
            await shop.load(force: true)
        } catch {
            self.error = error.localizedDescription
            UINotificationFeedbackGenerator().notificationOccurred(.error)
        }
    }
}

private struct InputStyle: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(12)
            .foregroundStyle(Theme.text)
            .background(Theme.bg2, in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.lineSoft, lineWidth: 1))
    }
}

extension View {
    func inputStyle() -> some View { modifier(InputStyle()) }
}

struct OrderDoneView: View {
    let order: Order
    let close: () -> Void

    var body: some View {
        VStack(spacing: 18) {
            Spacer()
            Image(systemName: "checkmark.seal.fill").font(.system(size: 72)).foregroundStyle(Theme.goldGradient)
            Text(L.t("done.title")).font(Theme.head(34)).foregroundStyle(Theme.text)
            Text(L.t("done.text", ["id": "\(order.id)"]))
                .multilineTextAlignment(.center)
                .foregroundStyle(Theme.muted)
            Text(L.t("done.sum", ["sum": L.zl(order.grandTotal)])).font(Theme.head(22)).foregroundStyle(Theme.gold2)
            Spacer()
            Link(destination: URL(string: "tel:\(API.phone)")!) {
                Label(API.phoneDisplay, systemImage: "phone.fill")
            }
            .buttonStyle(OutlineButtonStyle())
            Button(L.t("done.ok"), action: close).buttonStyle(GoldButtonStyle())
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.background)
        .interactiveDismissDisabled()
    }
}
