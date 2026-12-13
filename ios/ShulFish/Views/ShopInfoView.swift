import SwiftUI
import MapKit

struct ShopInfoView: View {
    @Environment(AppSettings.self) private var settings

    /// Bazar Trocka — точка, от которой считается доставка (DELIVERY_CENTER на сервере)
    private static let shopCoord = CLLocationCoordinate2D(latitude: 52.2765, longitude: 21.0560)

    private struct Social: Identifiable {
        let name: String
        let icon: String
        let url: String
        var id: String { name }
    }

    private let socials = [
        Social(name: "TikTok", icon: "play.rectangle.fill", url: "https://www.tiktok.com/@shul.fish"),
        Social(name: "Instagram", icon: "camera.fill", url: "https://www.instagram.com/shul.fish/"),
        Social(name: "Telegram", icon: "paperplane.fill", url: "https://t.me/shulfish"),
        Social(name: "Facebook", icon: "person.2.fill", url: "https://www.facebook.com/profile.php?id=100051750821650"),
    ]

    var body: some View {
        @Bindable var s = settings
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(spacing: 4) {
                        BrandTitle(size: 36)
                        Text(L.t("premium")).font(Theme.head(13)).tracking(3).foregroundStyle(Theme.gold)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)

                    Map(initialPosition: .region(MKCoordinateRegion(center: Self.shopCoord, latitudinalMeters: 1200, longitudinalMeters: 1200))) {
                        Marker("SHUL.FISH", systemImage: "fish.fill", coordinate: Self.shopCoord).tint(Theme.gold)
                    }
                    .frame(height: 190)
                    .clipShape(RoundedRectangle(cornerRadius: Theme.radius))
                    .overlay(RoundedRectangle(cornerRadius: Theme.radius).stroke(Theme.line))
                    .allowsHitTesting(false)

                    block(L.t("shop.address"), L.t("shop.addressText"))
                    block(L.t("shop.hours"), L.t("shop.hoursText"))
                    block(L.t("shop.delivery"), L.t("shop.deliveryText"))
                    OrderHoursBanner()

                    HStack(spacing: 10) {
                        Link(destination: URL(string: "tel:\(API.phone)")!) {
                            Label(L.t("shop.call"), systemImage: "phone.fill")
                        }
                        .buttonStyle(GoldButtonStyle())
                        Button { openRoute() } label: {
                            Label(L.t("shop.route"), systemImage: "map.fill")
                        }
                        .buttonStyle(OutlineButtonStyle())
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        Text(L.t("shop.social")).font(Theme.head(16)).textCase(.uppercase).foregroundStyle(Theme.gold)
                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                            ForEach(socials) { item in
                                Link(destination: URL(string: item.url)!) {
                                    Label(item.name, systemImage: item.icon)
                                        .font(.subheadline.weight(.semibold))
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 10)
                                        .foregroundStyle(Theme.gold2)
                                        .overlay(Capsule().stroke(Theme.gold.opacity(0.7)))
                                }
                            }
                        }
                    }
                    .panel()

                    VStack(alignment: .leading, spacing: 10) {
                        Text(L.t("shop.lang")).font(Theme.head(16)).textCase(.uppercase).foregroundStyle(Theme.gold)
                        Picker("", selection: $s.lang) {
                            ForEach(Lang.allCases) { Text($0.label).tag($0) }
                        }
                        .pickerStyle(.segmented)
                    }
                    .panel()

                    VStack(alignment: .leading, spacing: 8) {
                        Text(L.t("shop.legal")).font(Theme.head(16)).textCase(.uppercase).foregroundStyle(Theme.gold)
                        Link(L.t("co.terms"), destination: API.base.appendingPathComponent("terms"))
                        Link(L.t("co.privacy"), destination: API.base.appendingPathComponent("privacy"))
                        Link(L.t("shop.site"), destination: API.base)
                    }
                    .font(.subheadline)
                    .foregroundStyle(Theme.gold2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .panel()

                    Text("© SHUL.FISH · Warszawa · v\(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0")")
                        .font(.caption)
                        .foregroundStyle(Theme.muted)
                        .frame(maxWidth: .infinity)
                }
                .padding(16)
            }
            .background(Theme.background)
            .navigationTitle(L.t("shop.title"))
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private func block(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(Theme.head(16)).textCase(.uppercase).foregroundStyle(Theme.gold)
            Text(text).font(.subheadline).foregroundStyle(Theme.text.opacity(0.9))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .panel()
    }

    private func openRoute() {
        let item = MKMapItem(placemark: MKPlacemark(coordinate: Self.shopCoord))
        item.name = "SHUL.FISH — Bazar Trocka, pawilon 36"
        item.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeDefault])
    }
}
