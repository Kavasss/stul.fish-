import SwiftUI
import UIKit

/// Цвета и шрифты — те же, что на сайте shulfish.pl (public/css/style.css)
enum Theme {
    static let bg = Color(hex: 0x0B0B0C)
    static let bg2 = Color(hex: 0x121214)
    static let panel = Color(hex: 0x161619)
    static let line = Color(red: 212 / 255, green: 168 / 255, blue: 75 / 255).opacity(0.28)
    static let lineSoft = Color.white.opacity(0.08)
    static let gold = Color(hex: 0xD4A84B)
    static let gold2 = Color(hex: 0xF3D27A)
    static let gold3 = Color(hex: 0xA8802F)
    static let caviar = Color(hex: 0xE2391B)
    static let text = Color(hex: 0xF4EFE6)
    static let muted = Color(hex: 0xA39F98)
    static let ok = Color(hex: 0x7FCF8E)
    static let warn = Color(hex: 0xF2B84B)
    static let danger = Color(hex: 0xFF5A4A)
    static let radius: CGFloat = 14

    static let goldGradient = LinearGradient(colors: [gold2, gold, gold3], startPoint: .top, endPoint: .bottom)

    /// Фон экранов: тёмный с мягким тёплым пятном, как на сайте
    static var background: some View {
        ZStack {
            bg
            RadialGradient(colors: [Color(hex: 0x26232A), .clear], center: .init(x: 0.5, y: 0.25), startRadius: 0, endRadius: 520)
        }
        .ignoresSafeArea()
    }

    /// Заголовки — узкий жирный шрифт (на сайте Oswald)
    static func head(_ size: CGFloat) -> Font {
        .system(size: size, weight: .bold).width(.condensed)
    }

    static func configureAppearance() {
        let gold = UIColor(red: 212 / 255, green: 168 / 255, blue: 75 / 255, alpha: 1)
        let nav = UINavigationBarAppearance()
        nav.configureWithOpaqueBackground()
        nav.backgroundColor = UIColor(red: 11 / 255, green: 11 / 255, blue: 12 / 255, alpha: 0.96)
        nav.shadowColor = gold.withAlphaComponent(0.25)
        nav.titleTextAttributes = [.foregroundColor: UIColor(red: 244 / 255, green: 239 / 255, blue: 230 / 255, alpha: 1)]
        nav.largeTitleTextAttributes = [.foregroundColor: gold]
        UINavigationBar.appearance().standardAppearance = nav
        UINavigationBar.appearance().scrollEdgeAppearance = nav
        UINavigationBar.appearance().compactAppearance = nav

        let tab = UITabBarAppearance()
        tab.configureWithOpaqueBackground()
        tab.backgroundColor = UIColor(red: 11 / 255, green: 11 / 255, blue: 12 / 255, alpha: 0.98)
        tab.shadowColor = gold.withAlphaComponent(0.25)
        UITabBar.appearance().standardAppearance = tab
        UITabBar.appearance().scrollEdgeAppearance = tab
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}

/// Карточка-панель с золотой рамкой
struct Panel: ViewModifier {
    var padding: CGFloat = 14
    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(Theme.panel.opacity(0.9), in: RoundedRectangle(cornerRadius: Theme.radius))
            .overlay(RoundedRectangle(cornerRadius: Theme.radius).stroke(Theme.line, lineWidth: 1))
    }
}

extension View {
    func panel(padding: CGFloat = 14) -> some View { modifier(Panel(padding: padding)) }
}

/// Золотая кнопка, как .btn на сайте
struct GoldButtonStyle: ButtonStyle {
    var small = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.head(small ? 15 : 18))
            .textCase(.uppercase)
            .foregroundStyle(Color.black)
            .padding(.vertical, small ? 9 : 14)
            .padding(.horizontal, small ? 14 : 20)
            .frame(maxWidth: small ? nil : .infinity)
            .background(Theme.goldGradient, in: RoundedRectangle(cornerRadius: 12))
            .shadow(color: Theme.gold.opacity(configuration.isPressed ? 0.2 : 0.45), radius: 10)
            .opacity(configuration.isPressed ? 0.85 : 1)
    }
}

/// Прозрачная кнопка с золотой рамкой
struct OutlineButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.head(16))
            .textCase(.uppercase)
            .foregroundStyle(Theme.gold2)
            .padding(.vertical, 12)
            .padding(.horizontal, 18)
            .frame(maxWidth: .infinity)
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.gold, lineWidth: 1.2))
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}
