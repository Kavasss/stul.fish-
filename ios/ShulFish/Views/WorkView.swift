import SwiftUI
import UIKit

/// Вкладка «Работа» для сотрудников: сборка заказов (менеджеры, администратор) и доставка (курьеры).
/// Как панель управления на сайте — по-русски.
@Observable
final class WorkStore {
    var orders: [StaffOrder] = []
    var route: CourierRoute?
    var loading = false
    var error: String?
    /// Отмеченные при сборке позиции: номер заказа → id позиций. Хранятся на телефоне.
    var picked: [Int: Set<Int>] = [:]

    private func savePicked() {
        let raw = picked.reduce(into: [String: [Int]]()) { $0[String($1.key)] = Array($1.value) }
        UserDefaults.standard.set(raw, forKey: "work.picked")
    }

    init() {
        let raw = UserDefaults.standard.dictionary(forKey: "work.picked") as? [String: [Int]] ?? [:]
        picked = raw.reduce(into: [:]) { acc, kv in if let id = Int(kv.key) { acc[id] = Set(kv.value) } }
    }

    @MainActor
    func reload(orders loadOrders: Bool, route loadRoute: Bool) async {
        if loading { return }
        loading = true
        defer { loading = false }
        do {
            if loadOrders { orders = try await API.staffOrders() }
            if loadRoute { route = try await API.courierRoute() }
            error = nil
            // выполненные и отменённые заказы больше не нужны в списке сборки
            let active = Set(orders.filter { !["done", "cancelled"].contains($0.status) }.map(\.id))
            if loadOrders, picked.keys.contains(where: { !active.contains($0) }) {
                picked = picked.filter { active.contains($0.key) }
                savePicked()
            }
        } catch {
            self.error = error.localizedDescription
        }
    }

    func order(_ id: Int) -> StaffOrder? { orders.first { $0.id == id } }

    @MainActor
    func replace(_ o: StaffOrder) {
        if let i = orders.firstIndex(where: { $0.id == o.id }) { orders[i] = o } else { orders.insert(o, at: 0) }
    }

    func toggle(order: Int, item: Int) {
        var s = picked[order] ?? []
        if s.contains(item) { s.remove(item) } else { s.insert(item) }
        picked[order] = s
        savePicked()
    }
}

struct WorkView: View {
    let user: User
    @Environment(WorkStore.self) private var store
    @State private var section: Section = .orders

    enum Section: Hashable { case orders, delivery }

    private var sections: [Section] { (user.canManageOrders ? [.orders] : []) + [.delivery] }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if sections.count > 1 {
                    Picker("", selection: $section) {
                        Text("Заказы").tag(Section.orders)
                        Text("Доставка").tag(Section.delivery)
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal, 16).padding(.vertical, 8)
                }
                if section == .orders && user.canManageOrders {
                    OrdersListView()
                } else {
                    CourierView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.background)
            .navigationTitle("Работа")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: Int.self) { OrderDetailView(orderID: $0) }
        }
        .onAppear { if !user.canManageOrders { section = .delivery } }
        .task(id: PushManager.shared.ordersChanged) { await refresh() }
        // пока вкладка открыта — обновляем раз в минуту
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))
                await refresh()
            }
        }
    }

    @MainActor
    private func refresh() async {
        await store.reload(orders: user.canManageOrders, route: true)
    }
}

// MARK: - Заказы

struct OrdersListView: View {
    @Environment(WorkStore.self) private var store
    @State private var filter: Filter = .new

    enum Filter: String, CaseIterable, Identifiable {
        case new, work, delivering, closed, all
        var id: String { rawValue }
        var title: String {
            switch self {
            case .new: "Новые"
            case .work: "В работе"
            case .delivering: "В доставке"
            case .closed: "Завершённые"
            case .all: "Все"
            }
        }
        func matches(_ s: String) -> Bool {
            switch self {
            case .new: s == "new"
            case .work: s == "confirmed" || s == "assembling"
            case .delivering: s == "delivering"
            case .closed: s == "done" || s == "cancelled"
            case .all: true
            }
        }
    }

    var body: some View {
        let list = store.orders.filter { filter.matches($0.status) }
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(Filter.allCases) { f in
                            let n = store.orders.filter { f.matches($0.status) }.count
                            Button { filter = f } label: {
                                Text(f == .all || f == .closed ? f.title : "\(f.title) · \(n)")
                                    .font(.subheadline.weight(.semibold))
                                    .padding(.horizontal, 12).padding(.vertical, 7)
                                    .background(filter == f ? Theme.gold : Theme.bg2, in: Capsule())
                                    .foregroundStyle(filter == f ? Color.black : Theme.text)
                            }
                        }
                    }
                }
                if let e = store.error { ErrorLine(error: e) }
                if list.isEmpty {
                    Text(store.loading ? "Загрузка…" : "Заказов нет").foregroundStyle(Theme.muted)
                        .frame(maxWidth: .infinity).padding(.vertical, 40)
                }
                ForEach(list) { o in
                    NavigationLink(value: o.id) { StaffOrderRow(order: o) }.buttonStyle(.plain)
                }
            }
            .padding(16)
        }
        .refreshable { await store.reload(orders: true, route: false) }
    }
}

struct StaffOrderRow: View {
    let order: StaffOrder
    @Environment(WorkStore.self) private var store

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("№\(order.id)").font(.headline).foregroundStyle(Theme.text)
                if order.isTest == 1 { Text("ТЕСТ").font(.caption2.bold()).foregroundStyle(Theme.warn) }
                Text(Work.time(order.createdAt)).font(.caption).foregroundStyle(Theme.muted)
                Spacer()
                StatusPill(status: order.status)
            }
            Text(order.customerName).foregroundStyle(Theme.text)
            HStack(alignment: .top) {
                Label(order.delivery == "pickup" ? "Самовывоз" : order.address,
                      systemImage: order.delivery == "pickup" ? "bag" : "box.truck")
                    .font(.footnote).foregroundStyle(Theme.muted).lineLimit(2)
                Spacer()
                Text(L.zl(order.grandTotal)).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.gold2)
            }
            if ["confirmed", "assembling"].contains(order.status) {
                let done = store.picked[order.id]?.count ?? 0
                ProgressView(value: Double(done), total: Double(max(order.items.count, 1)))
                    .tint(done == order.items.count ? Theme.ok : Theme.gold)
            }
        }
        .panel()
    }
}

struct OrderDetailView: View {
    let orderID: Int
    @Environment(WorkStore.self) private var store
    @Environment(\.openURL) private var openURL

    @State private var totalText = ""
    @State private var feeText = ""
    @State private var busy = false
    @State private var error: String?
    @State private var confirmCancel = false

    var body: some View {
        if let o = store.order(orderID) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        Text("Заказ №\(o.id)").font(Theme.head(26)).foregroundStyle(Theme.text)
                        Spacer()
                        StatusPill(status: o.status)
                    }
                    Text(Work.time(o.createdAt) + (o.managerName.map { $0.isEmpty ? "" : " · \($0)" } ?? ""))
                        .font(.footnote).foregroundStyle(Theme.muted)

                    if let next = Work.next(o) {
                        Button { Task { await setStatus(o, next.status) } } label: {
                            if busy { ProgressView().tint(.black) } else { Text(next.title) }
                        }
                        .buttonStyle(GoldButtonStyle())
                        .disabled(busy)
                    }

                    customer(o)
                    items(o)
                    totals(o)
                    if o.delivery == "courier" || o.paidMethod != nil { payment(o) }

                    ErrorLine(error: error)

                    if o.status != "cancelled" {
                        Menu {
                            ForEach(Work.statusOrder.filter { $0 != o.status && $0 != "cancelled" }, id: \.self) { s in
                                Button(Work.statusName(s)) { Task { await setStatus(o, s) } }
                            }
                        } label: {
                            Label("Другой статус", systemImage: "arrow.triangle.2.circlepath").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(OutlineButtonStyle())
                        Button("Отменить заказ", role: .destructive) { confirmCancel = true }
                            .font(.subheadline).frame(maxWidth: .infinity).padding(.top, 4)
                    }
                }
                .padding(16)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Theme.background)
            .navigationTitle("№\(o.id)")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                totalText = o.totalFinal.map { Work.num($0) } ?? ""
                feeText = o.deliveryFee.map { Work.num($0) } ?? ""
            }
            .confirmationDialog("Отменить заказ №\(o.id)?", isPresented: $confirmCancel, titleVisibility: .visible) {
                Button("Отменить заказ", role: .destructive) { Task { await setStatus(o, "cancelled") } }
            } message: {
                Text("Отменённый заказ нельзя вернуть в работу.")
            }
        } else {
            Text("Заказ не найден").foregroundStyle(Theme.muted)
        }
    }

    private func customer(_ o: StaffOrder) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(o.customerName).font(.headline).foregroundStyle(Theme.text)
            HStack(spacing: 10) {
                Button { if let u = URL(string: "tel:" + o.phone.filter { $0.isNumber || $0 == "+" }) { openURL(u) } } label: {
                    Label(o.phone, systemImage: "phone.fill")
                }
                .buttonStyle(GoldButtonStyle(small: true))
                if let email = o.email, !email.isEmpty {
                    Text(email).font(.footnote).foregroundStyle(Theme.muted).lineLimit(1)
                }
            }
            if o.delivery == "pickup" {
                Label("Самовывоз — Bazar Trocka", systemImage: "bag").foregroundStyle(Theme.text)
            } else {
                Button { openURL(Work.mapsURL(o.address)) } label: {
                    Label(o.address + (o.distanceKm.map { " · \(Work.num($0)) км" } ?? ""), systemImage: "mappin.and.ellipse")
                        .multilineTextAlignment(.leading)
                }
                .foregroundStyle(Theme.gold2)
            }
            if let c = o.comment, !c.isEmpty {
                Text("«\(c)»").font(.subheadline).foregroundStyle(Theme.text).italic()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .panel()
    }

    private func items(_ o: StaffOrder) -> some View {
        let picking = ["confirmed", "assembling"].contains(o.status)
        let picked = store.picked[o.id] ?? []
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(picking ? "Сборка" : "Состав").font(Theme.head(16)).textCase(.uppercase).foregroundStyle(Theme.gold)
                Spacer()
                if picking { Text("\(picked.count) из \(o.items.count)").font(.footnote).foregroundStyle(picked.count == o.items.count ? Theme.ok : Theme.muted) }
            }
            ForEach(o.items) { it in
                Button {
                    if picking {
                        store.toggle(order: o.id, item: it.id)
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    }
                } label: {
                    HStack(alignment: .top, spacing: 10) {
                        if picking {
                            Image(systemName: picked.contains(it.id) ? "checkmark.circle.fill" : "circle")
                                .font(.title3).foregroundStyle(picked.contains(it.id) ? Theme.ok : Theme.muted)
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text(it.name).foregroundStyle(Theme.text).strikethrough(picking && picked.contains(it.id))
                            if let w = it.pieceWeight {
                                Text("≈ \(Int((w * 1000).rounded())) г/шт · \(Work.num(it.price)) zł/кг").font(.caption).foregroundStyle(Theme.muted)
                            }
                        }
                        Spacer()
                        Text("× \(Work.num(it.qty)) \(it.unit)").font(.headline).foregroundStyle(Theme.gold2)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .panel()
    }

    private func totals(_ o: StaffOrder) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Сумма").font(Theme.head(16)).textCase(.uppercase).foregroundStyle(Theme.gold)
            row("Предварительно", L.zl(o.total))
            HStack {
                Text("По весу, zł").foregroundStyle(Theme.muted)
                Spacer()
                TextField(Work.num(o.total), text: $totalText).keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing).frame(width: 110).inputStyle()
            }
            if o.delivery == "courier" {
                HStack {
                    Text("Доставка, zł").foregroundStyle(Theme.muted)
                    Spacer()
                    TextField("—", text: $feeText).keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing).frame(width: 110).inputStyle()
                }
            }
            row("Итого", L.zl(o.grandTotal))
            Button("Сохранить суммы") { Task { await saveTotals(o) } }
                .buttonStyle(GoldButtonStyle(small: true))
                .disabled(busy || o.status == "cancelled")
        }
        .panel()
    }

    private func payment(_ o: StaffOrder) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Оплата").font(Theme.head(16)).textCase(.uppercase).foregroundStyle(Theme.gold)
            PaymentButtons(current: o.paidMethod) { m in Task { await pay(o, m) } }
            if let by = o.paidBy, !by.isEmpty, o.paidMethod != nil {
                Text("Отметил: \(by)").font(.caption).foregroundStyle(Theme.muted)
            }
        }
        .panel()
    }

    private func row(_ l: String, _ r: String) -> some View {
        HStack { Text(l).foregroundStyle(Theme.muted); Spacer(); Text(r).foregroundStyle(Theme.text).fontWeight(.semibold) }
    }

    @MainActor
    private func setStatus(_ o: StaffOrder, _ status: String) async {
        error = nil; busy = true
        defer { busy = false }
        do {
            store.replace(try await API.setStatus(o.id, status))
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        } catch { self.error = error.localizedDescription }
    }

    @MainActor
    private func saveTotals(_ o: StaffOrder) async {
        error = nil; busy = true
        defer { busy = false }
        do {
            store.replace(try await API.setTotals(o.id, total: totalText, deliveryFee: o.delivery == "courier" ? feeText : nil))
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        } catch { self.error = error.localizedDescription }
    }

    @MainActor
    private func pay(_ o: StaffOrder, _ method: String?) async {
        error = nil
        do {
            try await API.setPayment(o.id, method)
            await store.reload(orders: true, route: false)
        } catch { self.error = error.localizedDescription }
    }
}

// MARK: - Доставка (курьер)

struct CourierView: View {
    @Environment(WorkStore.self) private var store
    @Environment(\.openURL) private var openURL

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if let e = store.error { ErrorLine(error: e) }
                if let r = store.route {
                    summary(r)
                    if r.stops.isEmpty && r.unlocated.isEmpty {
                        Text("Заказов к доставке нет").foregroundStyle(Theme.muted).frame(maxWidth: .infinity).padding(.vertical, 30)
                    }
                    ForEach(r.stops) { StopCard(stop: $0) }
                    if !r.unlocated.isEmpty {
                        Text("Адрес не найден на карте").font(Theme.head(16)).textCase(.uppercase).foregroundStyle(Theme.warn)
                        ForEach(r.unlocated) { StopCard(stop: $0) }
                    }
                } else {
                    Text(store.loading ? "Загрузка…" : "").foregroundStyle(Theme.muted).frame(maxWidth: .infinity).padding(.vertical, 30)
                }
            }
            .padding(16)
        }
        .refreshable { await store.reload(orders: false, route: true) }
    }

    private func summary(_ r: CourierRoute) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("\(r.stops.count + r.unlocated.count) адр.", systemImage: "shippingbox")
                if let km = r.totalKm { Label("\(Work.num(km)) км", systemImage: "road.lanes") }
                if let m = r.totalMin { Label("~\(m) мин", systemImage: "clock") }
            }
            .font(.subheadline).foregroundStyle(Theme.text)
            if let c = r.collected, c.count > 0 {
                Text("Сегодня получено: \(c.count) · наличные \(L.zl(c.cash)) · карта \(L.zl(c.card))")
                    .font(.footnote).foregroundStyle(Theme.ok)
            }
            ForEach(r.linksMobile ?? [], id: \.url) { l in
                Button {
                    if let u = URL(string: l.url) { openURL(u) }
                } label: {
                    Label((r.linksMobile?.count ?? 0) > 1 ? "Маршрут в Google Maps: \(l.from)–\(l.to)" : "Маршрут в Google Maps",
                          systemImage: "map")
                }
                .buttonStyle(GoldButtonStyle(small: true))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .panel()
    }
}

struct StopCard: View {
    let stop: CourierRoute.Stop
    @Environment(WorkStore.self) private var store
    @Environment(\.openURL) private var openURL
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top) {
                if let n = stop.n {
                    Text("\(n)").font(Theme.head(20)).foregroundStyle(.black)
                        .frame(width: 32, height: 32).background(Theme.goldGradient, in: Circle())
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(stop.address).font(.headline).foregroundStyle(Theme.text)
                    HStack(spacing: 6) {
                        Text("№\(stop.id)")
                        if let km = stop.legKm { Text("+\(Work.num(km)) км") }
                        if let m = stop.legMin { Text("\(m) мин") }
                        StatusPill(status: stop.status)
                    }
                    .font(.caption).foregroundStyle(Theme.muted)
                }
                Spacer()
            }
            Text(stop.customerName).foregroundStyle(Theme.text)
            Text(stop.items.map { "\($0.name) × \(Work.num($0.qty)) \($0.unit)" }.joined(separator: ", "))
                .font(.footnote).foregroundStyle(Theme.muted)
            if let c = stop.comment, !c.isEmpty { Text("«\(c)»").font(.footnote).italic().foregroundStyle(Theme.text) }
            HStack {
                Text("К оплате").foregroundStyle(Theme.muted)
                Spacer()
                Text(L.zl(stop.grandTotal)).font(.title3.weight(.bold)).foregroundStyle(Theme.gold2)
            }
            HStack(spacing: 8) {
                Button { if let u = URL(string: "tel:" + stop.phone.filter { $0.isNumber || $0 == "+" }) { openURL(u) } } label: {
                    Label("Позвонить", systemImage: "phone.fill").frame(maxWidth: .infinity)
                }
                .buttonStyle(OutlineButtonStyle())
                Button { openURL(Work.navigateURL(stop)) } label: {
                    Label("Навигация", systemImage: "location.fill").frame(maxWidth: .infinity)
                }
                .buttonStyle(OutlineButtonStyle())
            }
            PaymentButtons(current: stop.paidMethod) { m in
                Task {
                    error = nil
                    do {
                        try await API.setPayment(stop.id, m)
                        UINotificationFeedbackGenerator().notificationOccurred(.success)
                        await store.reload(orders: false, route: true)
                    } catch { self.error = error.localizedDescription }
                }
            }
            ErrorLine(error: error)
        }
        .panel()
    }
}

/// Отметка оплаты: наличными / картой; повторное нажатие снимает отметку
struct PaymentButtons: View {
    let current: String?
    let set: (String?) -> Void

    var body: some View {
        HStack(spacing: 8) {
            option("cash", "Наличными", "banknote")
            option("card", "Картой", "creditcard")
        }
    }

    private func option(_ m: String, _ title: String, _ icon: String) -> some View {
        let on = current == m
        return Button { set(on ? nil : m) } label: {
            Label(on ? "\(title) ✓" : title, systemImage: icon)
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity).padding(.vertical, 10)
                .background(on ? Theme.ok.opacity(0.25) : Theme.bg2, in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(on ? Theme.ok : Theme.lineSoft, lineWidth: 1))
                .foregroundStyle(on ? Theme.ok : Theme.text)
        }
        .buttonStyle(.plain)
    }
}

struct StatusPill: View {
    let status: String
    var body: some View {
        Text(Work.statusName(status))
            .font(.caption2.weight(.bold)).textCase(.uppercase)
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(Work.statusColor(status).opacity(0.18), in: Capsule())
            .foregroundStyle(Work.statusColor(status))
    }
}

/// Общие справочники и форматирование для «Работы»
enum Work {
    static let statusOrder = ["new", "confirmed", "assembling", "delivering", "done", "cancelled"]
    static func statusName(_ s: String) -> String {
        ["new": "Новый", "confirmed": "Подтверждён", "assembling": "Собирается", "delivering": "В доставке",
         "done": "Выполнен", "cancelled": "Отменён"][s] ?? s
    }
    static func statusColor(_ s: String) -> Color {
        switch s {
        case "new": Theme.warn
        case "confirmed", "assembling": Theme.gold2
        case "delivering": Color(hex: 0x7FB8FF)
        case "done": Theme.ok
        default: Theme.danger
        }
    }
    /// Главная кнопка: следующий шаг заказа
    static func next(_ o: StaffOrder) -> (status: String, title: String)? {
        switch o.status {
        case "new": ("confirmed", "Подтвердить заказ")
        case "confirmed": ("assembling", "Начать сборку")
        case "assembling": o.delivery == "courier" ? ("delivering", "Собран — передать курьеру") : ("done", "Собран и выдан")
        case "delivering": ("done", "Доставлен")
        default: nil
        }
    }
    static func num(_ v: Double) -> String {
        v.rounded() == v ? String(Int(v)) : String(format: "%.2f", v).replacingOccurrences(of: ".", with: ",")
    }
    /// «2026-12-14 10:05:00» (UTC) → «14.12 11:05»
    static func time(_ s: String?) -> String {
        guard let s else { return "" }
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        f.timeZone = TimeZone(identifier: "UTC")
        guard let d = f.date(from: s) else { return s }
        let out = DateFormatter()
        out.dateFormat = "dd.MM HH:mm"
        out.timeZone = TimeZone(identifier: "Europe/Warsaw")
        return out.string(from: d)
    }
    static func mapsURL(_ address: String) -> URL {
        var c = URLComponents(string: "https://maps.apple.com/")!
        c.queryItems = [URLQueryItem(name: "q", value: address)]
        return c.url!
    }
    /// Навигация до точки: Google Maps, если есть координаты — по ним
    static func navigateURL(_ s: CourierRoute.Stop) -> URL {
        var c = URLComponents(string: "https://www.google.com/maps/dir/")!
        let dest = s.lat.flatMap { lat in s.lon.map { "\(lat),\($0)" } } ?? s.maps ?? s.address
        c.queryItems = [URLQueryItem(name: "api", value: "1"), URLQueryItem(name: "destination", value: dest),
                        URLQueryItem(name: "travelmode", value: "driving")]
        return c.url!
    }
}
