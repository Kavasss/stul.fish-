import SwiftUI
import UIKit
import CoreImage
import CoreImage.CIFilterBuiltins

/// Вкладка «Профиль»: вход и регистрация, или профиль с заказами и безопасностью.
/// Аккаунт общий с сайтом shulfish.pl.
struct AccountView: View {
    @Environment(AccountStore.self) private var account

    var body: some View {
        NavigationStack {
            Group {
                if !account.checked {
                    ProgressView().tint(Theme.gold)
                } else if let user = account.user {
                    ProfileView(user: user)
                } else {
                    AuthView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.background)
            .navigationTitle(L.t("acc.title"))
            .navigationBarTitleDisplayMode(.inline)
        }
        .task { await account.refresh() }
    }
}

// MARK: - Вход и регистрация

struct AuthView: View {
    @Environment(AccountStore.self) private var account
    @Environment(AppSettings.self) private var settings

    @State private var register = false
    @State private var name = ""
    @State private var email = ""
    @State private var phone = ""
    @State private var password = ""
    @State private var consent = false
    @State private var busy = false
    @State private var error: String?
    @State private var ticket: TwofaTicket?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                BrandTitle(size: 30).frame(maxWidth: .infinity)
                Text(L.t("acc.why")).font(.subheadline).foregroundStyle(Theme.muted)

                Picker("", selection: $register) {
                    Text(L.t("auth.login")).tag(false)
                    Text(L.t("auth.register")).tag(true)
                }
                .pickerStyle(.segmented)

                VStack(spacing: 10) {
                    if register {
                        TextField(L.t("f.name"), text: $name).textContentType(.name).inputStyle()
                    }
                    TextField(L.t("f.email"), text: $email)
                        .textContentType(.username).keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never).autocorrectionDisabled().inputStyle()
                    if register {
                        TextField(L.t("f.phone"), text: $phone).textContentType(.telephoneNumber).keyboardType(.phonePad).inputStyle()
                    }
                    SecureField(register ? L.t("auth.pwNew") : L.t("f.password"), text: $password)
                        .textContentType(register ? .newPassword : .password).inputStyle()
                }

                if register {
                    VStack(alignment: .leading, spacing: 6) {
                        Toggle(isOn: $consent) {
                            Text(L.t("co.consent")).font(.subheadline).foregroundStyle(Theme.text)
                        }
                        .tint(Theme.gold)
                        HStack(spacing: 14) {
                            Link(L.t("co.terms"), destination: API.base.appendingPathComponent("terms"))
                            Link(L.t("co.privacy"), destination: API.base.appendingPathComponent("privacy"))
                        }
                        .font(.footnote).foregroundStyle(Theme.gold2)
                    }
                    .panel()
                }

                ErrorLine(error: error)

                Button {
                    Task { await submit() }
                } label: {
                    if busy { ProgressView().tint(.black) } else { Text(register ? L.t("auth.create") : L.t("auth.enter")) }
                }
                .buttonStyle(GoldButtonStyle())
                .disabled(busy)
            }
            .padding(16)
        }
        .scrollDismissesKeyboard(.interactively)
        .onChange(of: register) { _, _ in error = nil }
        .sheet(item: $ticket) { t in
            TwofaLoginView(ticket: t.id) { ticket = nil }
        }
    }

    @MainActor
    private func submit() async {
        error = nil
        if register {
            guard !name.trimmingCharacters(in: .whitespaces).isEmpty else { error = L.t("auth.needName"); return }
            guard password.count >= 8 else { error = L.t("auth.pwShort"); return }
            guard consent else { error = L.t("co.needConsent"); return }
        }
        busy = true
        defer { busy = false }
        do {
            if register {
                try await account.register(name: name, email: email, phone: phone, password: password)
            } else {
                switch try await account.login(email: email, password: password) {
                case .done: break
                case .needCode(let t): ticket = TwofaTicket(id: t); return
                }
            }
            password = ""
            fillCheckout()
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        } catch {
            self.error = error.localizedDescription
            UINotificationFeedbackGenerator().notificationOccurred(.error)
        }
    }

    /// Имя и телефон из аккаунта — в форму заказа, если там пусто
    private func fillCheckout() {
        guard let u = account.user else { return }
        if settings.name.isEmpty { settings.name = u.name }
        if settings.phone.isEmpty, let p = u.phone { settings.phone = p }
        if settings.email.isEmpty { settings.email = u.email }
    }
}

struct TwofaTicket: Identifiable { let id: String }

/// Второй шаг входа: код из приложения-аутентификатора или резервный код
struct TwofaLoginView: View {
    let ticket: String
    let close: () -> Void

    @Environment(AccountStore.self) private var account
    @State private var code = ""
    @State private var busy = false
    @State private var error: String?
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 14) {
                Image(systemName: "lock.shield.fill").font(.system(size: 44)).foregroundStyle(Theme.goldGradient)
                    .frame(maxWidth: .infinity)
                Text(L.t("tf.loginText")).foregroundStyle(Theme.muted)
                CodeField(placeholder: L.t("tf.codeOrBackup"), code: $code, allowBackup: true)
                    .focused($focused)
                ErrorLine(error: error)
                Button {
                    Task { await verify() }
                } label: {
                    if busy { ProgressView().tint(.black) } else { Text(L.t("tf.confirm")) }
                }
                .buttonStyle(GoldButtonStyle())
                .disabled(busy || code.count < 6)
                Spacer()
            }
            .padding(16)
            .background(Theme.background)
            .navigationTitle(L.t("tf.loginTitle"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(L.t("cancel"), action: close) } }
            .onAppear { focused = true }
            // Код из приложения «Пароли» iOS подставляет сам: 6 цифр — сразу отправляем
            .onChange(of: code) { _, c in
                if c.range(of: #"^\d{6}$"#, options: .regularExpression) != nil, !busy { Task { await verify() } }
            }
        }
        .presentationDetents([.medium, .large])
    }

    @MainActor
    private func verify() async {
        error = nil
        busy = true
        defer { busy = false }
        do {
            try await account.verify(ticket: ticket, code: code)
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            close()
        } catch {
            self.error = error.localizedDescription
            code = ""
            UINotificationFeedbackGenerator().notificationOccurred(.error)
        }
    }
}

// MARK: - Профиль

struct ProfileView: View {
    let user: User

    @Environment(AccountStore.self) private var account
    @Environment(AppSettings.self) private var settings

    @State private var name = ""
    @State private var phone = ""
    @State private var oldPassword = ""
    @State private var newPassword = ""
    @State private var saving = false
    @State private var message: String?
    @State private var error: String?
    @State private var setupOpen = false
    @State private var confirmKind: TwofaConfirmView.Kind?
    @State private var deleteOpen = false
    @State private var pushResult: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                if user.needsTwofa {
                    Label(L.t("tf.requiredApp"), systemImage: "lock.trianglebadge.exclamationmark")
                        .font(.subheadline).foregroundStyle(Theme.warn).panel()
                }
                security
                if !user.needsTwofa { ordersBlock }
                profileForm
                Button(L.t("acc.logout"), role: .destructive) { Task { await account.logout() } }
                    .buttonStyle(OutlineButtonStyle())
                if user.role == "customer" {
                    Button(L.t("acc.delete")) { deleteOpen = true }
                        .font(.footnote).foregroundStyle(Theme.muted).frame(maxWidth: .infinity)
                }
            }
            .padding(16)
        }
        .scrollDismissesKeyboard(.interactively)
        .refreshable {
            await account.refresh()
            await account.loadOrders()
        }
        .task {
            name = user.name
            phone = user.phone ?? ""
            await account.loadOrders()
        }
        .sheet(isPresented: $setupOpen) { TwofaSetupView { setupOpen = false } }
        .sheet(item: $confirmKind) { kind in TwofaConfirmView(kind: kind) { confirmKind = nil } }
        .sheet(isPresented: $deleteOpen) { DeleteAccountView { deleteOpen = false } }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(user.name).font(Theme.head(26)).foregroundStyle(Theme.text)
                Spacer()
                Text(L.t("role.\(user.role)")).font(.caption.weight(.bold)).textCase(.uppercase)
                    .padding(.horizontal, 10).padding(.vertical, 4)
                    .background(Theme.gold.opacity(0.18), in: Capsule())
                    .foregroundStyle(Theme.gold2)
            }
            Text(user.email).foregroundStyle(Theme.muted)
            if user.isStaff && !user.needsTwofa {
                Link(L.t("acc.adminWeb"), destination: API.base.appendingPathComponent("admin"))
                    .font(.footnote).foregroundStyle(Theme.gold2).padding(.top, 4)
                Button {
                    Task {
                        pushResult = nil
                        await PushManager.shared.activate()
                        do {
                            let r = try await API.pushTest()
                            pushResult = r.sent > 0 ? "Уведомление отправлено — должно прийти через пару секунд" : "Apple не принял уведомление, проверьте ключ APNs на сервере"
                        } catch { pushResult = error.localizedDescription }
                    }
                } label: { Label("Проверить уведомления", systemImage: "bell.badge") }
                .font(.footnote).foregroundStyle(Theme.gold2)
                if let pushResult { Text(pushResult).font(.caption).foregroundStyle(Theme.muted) }
            }
        }
    }

    private var security: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label(L.t("tf.title"), systemImage: "lock.shield").font(.headline).foregroundStyle(Theme.text)
                Spacer()
                Text(user.twofaOn ? L.t("tf.on") : L.t("tf.off"))
                    .font(.caption.weight(.bold))
                    .foregroundStyle(user.twofaOn ? Theme.ok : Theme.danger)
            }
            Text(L.t("tf.intro")).font(.footnote).foregroundStyle(Theme.muted)
            if user.twofaOn {
                Text(L.t("tf.backupLeft", ["n": "\(user.twofaBackupLeft ?? 0)"])).font(.footnote).foregroundStyle(Theme.text)
                HStack(spacing: 10) {
                    Button(L.t("tf.newBackup")) { confirmKind = .backup }
                        .buttonStyle(GoldButtonStyle(small: true))
                    if user.twofaRequired != true {
                        Button(L.t("tf.disable")) { confirmKind = .disable }
                            .font(.subheadline).foregroundStyle(Theme.muted)
                    }
                }
            } else {
                Button(L.t("tf.enable")) { setupOpen = true }.buttonStyle(GoldButtonStyle())
            }
        }
        .panel()
        .overlay(RoundedRectangle(cornerRadius: Theme.radius).stroke(user.needsTwofa ? Theme.gold : .clear, lineWidth: 1.2))
    }

    private var ordersBlock: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(L.t("acc.orders")).font(Theme.head(16)).textCase(.uppercase).foregroundStyle(Theme.gold)
            if account.orders.isEmpty {
                Text(L.t("acc.noOrders")).foregroundStyle(Theme.muted).panel()
            } else {
                ForEach(account.orders) { MyOrderRow(order: $0) }
            }
        }
    }

    private var profileForm: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(L.t("acc.profile")).font(Theme.head(16)).textCase(.uppercase).foregroundStyle(Theme.gold)
            TextField(L.t("f.name"), text: $name).textContentType(.name).inputStyle()
            TextField(L.t("f.phone"), text: $phone).textContentType(.telephoneNumber).keyboardType(.phonePad).inputStyle()
            SecureField(L.t("acc.oldPw"), text: $oldPassword).textContentType(.password).inputStyle()
            SecureField(L.t("acc.newPw"), text: $newPassword).textContentType(.newPassword).inputStyle()
            ErrorLine(error: error)
            if let message { Label(message, systemImage: "checkmark.circle.fill").font(.subheadline).foregroundStyle(Theme.ok) }
            Button {
                Task { await save() }
            } label: {
                if saving { ProgressView().tint(.black) } else { Text(L.t("save")) }
            }
            .buttonStyle(GoldButtonStyle(small: true))
            .disabled(saving)
        }
    }

    @MainActor
    private func save() async {
        error = nil; message = nil
        if !newPassword.isEmpty && newPassword.count < 8 { error = L.t("auth.pwShort"); return }
        saving = true
        defer { saving = false }
        do {
            try await account.save(name: name, phone: phone, oldPassword: oldPassword, newPassword: newPassword)
            oldPassword = ""; newPassword = ""
            settings.name = name
            settings.phone = phone
            message = L.t("saved")
        } catch {
            self.error = error.localizedDescription
        }
    }
}

struct MyOrderRow: View {
    let order: MyOrder
    @Environment(AppSettings.self) private var settings

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("№\(order.id)").font(.headline).foregroundStyle(Theme.text)
                Spacer()
                Text(L.t("st.\(order.status)")).font(.caption.weight(.bold))
                    .foregroundStyle(order.status == "cancelled" ? Theme.danger : order.status == "done" ? Theme.ok : Theme.gold2)
            }
            if let items = order.items, !items.isEmpty {
                Text(items.map { "\($0.title(settings.lang)) × \(qty($0.qty)) \(L.unit($0.unit))" }.joined(separator: ", "))
                    .font(.footnote).foregroundStyle(Theme.muted).lineLimit(3)
            }
            HStack {
                Text(date(order.createdAt)).font(.caption).foregroundStyle(Theme.muted)
                Spacer()
                Text(L.zl(order.grandTotal ?? order.total)).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.gold2)
            }
        }
        .panel()
    }

    private func qty(_ q: Double) -> String { q.rounded() == q ? String(Int(q)) : String(format: "%.2f", q) }

    /// «2026-12-14 10:05:00» (UTC) → местное время
    private func date(_ s: String?) -> String {
        guard let s else { return "" }
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        f.timeZone = TimeZone(identifier: "UTC")
        guard let d = f.date(from: s) else { return s }
        let out = DateFormatter()
        out.dateStyle = .medium
        out.timeStyle = .short
        out.locale = Locale(identifier: settings.lang == .pl ? "pl_PL" : "ru_RU")
        return out.string(from: d)
    }
}

// MARK: - Включение 2FA

struct TwofaSetupView: View {
    let close: () -> Void

    @Environment(AccountStore.self) private var account
    @Environment(\.openURL) private var openURL

    @State private var password = ""
    @State private var setup: TwofaSetup?
    @State private var code = ""
    @State private var codes: [String]?
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let codes {
                        BackupCodesView(codes: codes, close: close)
                    } else if let setup {
                        Text(L.t("tf.step2App")).foregroundStyle(Theme.muted)
                        Button {
                            if let url = URL(string: setup.uri) { openURL(url) }
                        } label: { Label(L.t("tf.openApp"), systemImage: "key.viewfinder") }
                        .buttonStyle(GoldButtonStyle())
                        if let qr = qrImage(setup.uri) {
                            Image(uiImage: qr).interpolation(.none).resizable().scaledToFit()
                                .frame(width: 190, height: 190).padding(10)
                                .background(Color.white, in: RoundedRectangle(cornerRadius: 12))
                                .frame(maxWidth: .infinity)
                        }
                        Text(L.t("tf.key")).font(.footnote).foregroundStyle(Theme.muted)
                        HStack {
                            Text(grouped(setup.secret)).font(.system(.callout, design: .monospaced)).foregroundStyle(Theme.text)
                                .textSelection(.enabled)
                            Spacer()
                            Button { UIPasteboard.general.string = setup.secret } label: { Image(systemName: "doc.on.doc") }
                                .foregroundStyle(Theme.gold2)
                        }
                        .inputStyle()
                        CodeField(placeholder: L.t("tf.code"), code: $code, allowBackup: false)
                        ErrorLine(error: error)
                        Button {
                            Task { await enable() }
                        } label: {
                            if busy { ProgressView().tint(.black) } else { Text(L.t("tf.confirm")) }
                        }
                        .buttonStyle(GoldButtonStyle())
                        .disabled(busy || code.count < 6)
                    } else {
                        Image(systemName: "lock.shield.fill").font(.system(size: 44)).foregroundStyle(Theme.goldGradient)
                            .frame(maxWidth: .infinity)
                        Text(L.t("tf.intro")).font(.subheadline).foregroundStyle(Theme.muted)
                        Text(L.t("tf.step1")).foregroundStyle(Theme.text)
                        SecureField(L.t("f.password"), text: $password).textContentType(.password).inputStyle()
                        ErrorLine(error: error)
                        Button {
                            Task { await start() }
                        } label: {
                            if busy { ProgressView().tint(.black) } else { Text(L.t("tf.next")) }
                        }
                        .buttonStyle(GoldButtonStyle())
                        .disabled(busy || password.isEmpty)
                    }
                }
                .padding(16)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Theme.background)
            .navigationTitle(codes == nil ? L.t("tf.title") : L.t("tf.backupTitle"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if codes == nil {
                    ToolbarItem(placement: .cancellationAction) { Button(L.t("cancel"), action: close) }
                }
            }
        }
        // резервные коды показываются один раз — случайно смахнуть окно нельзя
        .interactiveDismissDisabled(codes != nil)
    }

    @MainActor
    private func start() async {
        error = nil
        busy = true
        defer { busy = false }
        do { setup = try await API.twofaSetup(password: password); password = "" }
        catch { self.error = error.localizedDescription }
    }

    @MainActor
    private func enable() async {
        error = nil
        busy = true
        defer { busy = false }
        do {
            codes = try await account.enableTwofa(code: code)
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        } catch {
            self.error = error.localizedDescription
            code = ""
        }
    }

    private func grouped(_ s: String) -> String {
        stride(from: 0, to: s.count, by: 4).map { i -> String in
            let a = s.index(s.startIndex, offsetBy: i)
            let b = s.index(a, offsetBy: min(4, s.count - i))
            return String(s[a..<b])
        }.joined(separator: " ")
    }

    private func qrImage(_ text: String) -> UIImage? {
        let f = CIFilter.qrCodeGenerator()
        f.message = Data(text.utf8)
        f.correctionLevel = "M"
        guard let img = f.outputImage?.transformed(by: CGAffineTransform(scaleX: 8, y: 8)),
              let cg = CIContext().createCGImage(img, from: img.extent) else { return nil }
        return UIImage(cgImage: cg)
    }
}

/// Резервные коды: показываются один раз после включения 2FA или по запросу новых
struct BackupCodesView: View {
    let codes: [String]
    let close: () -> Void

    private var text: String { "SHUL.FISH — \(L.t("tf.backupTitle"))\n\n" + codes.joined(separator: "\n") }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(L.t("tf.backupText")).foregroundStyle(Theme.text)
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                ForEach(codes, id: \.self) { c in
                    Text(c).font(.system(.body, design: .monospaced)).foregroundStyle(Theme.text)
                        .frame(maxWidth: .infinity).padding(.vertical, 8)
                        .background(Theme.bg2, in: RoundedRectangle(cornerRadius: 8))
                }
            }
            HStack(spacing: 10) {
                Button { UIPasteboard.general.string = text } label: { Label(L.t("tf.copy"), systemImage: "doc.on.doc") }
                    .buttonStyle(OutlineButtonStyle())
                ShareLink(item: text) { Label(L.t("tf.save"), systemImage: "square.and.arrow.up") }
                    .buttonStyle(OutlineButtonStyle())
            }
            Button(L.t("tf.saved"), action: close).buttonStyle(GoldButtonStyle())
        }
    }
}

/// Отключение 2FA или новые резервные коды: пароль + текущий код
struct TwofaConfirmView: View {
    enum Kind: String, Identifiable { case disable, backup; var id: String { rawValue } }
    let kind: Kind
    let close: () -> Void

    @Environment(AccountStore.self) private var account
    @State private var password = ""
    @State private var code = ""
    @State private var codes: [String]?
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let codes {
                        BackupCodesView(codes: codes, close: close)
                    } else {
                        Text(L.t("tf.confirmText")).foregroundStyle(Theme.muted)
                        SecureField(L.t("f.password"), text: $password).textContentType(.password).inputStyle()
                        CodeField(placeholder: L.t("tf.codeOrBackup"), code: $code, allowBackup: true)
                        ErrorLine(error: error)
                        Button {
                            Task { await run() }
                        } label: {
                            if busy { ProgressView().tint(.black) } else { Text(L.t("tf.confirm")) }
                        }
                        .buttonStyle(GoldButtonStyle())
                        .disabled(busy || password.isEmpty || code.count < 6)
                    }
                }
                .padding(16)
            }
            .background(Theme.background)
            .navigationTitle(kind == .disable ? L.t("tf.disable") : L.t("tf.newBackup"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if codes == nil {
                    ToolbarItem(placement: .cancellationAction) { Button(L.t("cancel"), action: close) }
                }
            }
        }
        .interactiveDismissDisabled(codes != nil)
    }

    @MainActor
    private func run() async {
        error = nil
        busy = true
        defer { busy = false }
        do {
            if kind == .disable {
                try await account.disableTwofa(password: password, code: code)
                close()
            } else {
                codes = try await account.newBackupCodes(password: password, code: code)
            }
        } catch {
            self.error = error.localizedDescription
        }
    }
}

/// Удаление аккаунта прямо в приложении (требование App Store)
struct DeleteAccountView: View {
    let close: () -> Void
    @Environment(AccountStore.self) private var account
    @State private var password = ""
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 14) {
                Text(L.t("acc.delText")).foregroundStyle(Theme.text)
                SecureField(L.t("acc.delPw"), text: $password).textContentType(.password).inputStyle()
                ErrorLine(error: error)
                Button(role: .destructive) {
                    Task {
                        error = nil
                        busy = true
                        defer { busy = false }
                        do { try await account.deleteAccount(password: password); close() }
                        catch { self.error = error.localizedDescription }
                    }
                } label: {
                    Text(L.t("acc.delBtn")).font(Theme.head(17)).textCase(.uppercase).frame(maxWidth: .infinity).padding(.vertical, 12)
                        .foregroundStyle(.white).background(Theme.danger, in: RoundedRectangle(cornerRadius: 12))
                }
                .disabled(busy || password.isEmpty)
                Spacer()
            }
            .padding(16)
            .background(Theme.background)
            .navigationTitle(L.t("acc.delTitle"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(L.t("cancel"), action: close) } }
        }
    }
}

// MARK: - Общие элементы

/// Поле для 6-значного кода; iOS сама подставляет код из приложения «Пароли»
struct CodeField: View {
    let placeholder: String
    @Binding var code: String
    let allowBackup: Bool

    var body: some View {
        TextField(placeholder, text: $code)
            .textContentType(.oneTimeCode)
            .keyboardType(allowBackup ? .asciiCapable : .numberPad)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .font(.system(.title3, design: .monospaced))
            .multilineTextAlignment(.center)
            .inputStyle()
            .onChange(of: code) { _, v in
                let limit = allowBackup ? 9 : 6
                let clean = allowBackup ? String(v.lowercased().filter { $0.isLetter || $0.isNumber || $0 == "-" }) : String(v.filter(\.isNumber))
                let cut = String(clean.prefix(limit))
                if cut != v { code = cut }
            }
    }
}

struct ErrorLine: View {
    let error: String?
    var body: some View {
        if let error {
            Label(error, systemImage: "exclamationmark.triangle.fill").font(.subheadline).foregroundStyle(Theme.danger)
        }
    }
}
