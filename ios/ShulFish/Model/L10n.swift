import Foundation

enum Lang: String, CaseIterable, Identifiable {
    case ru, pl
    var id: String { rawValue }
    var label: String { self == .ru ? "Русский" : "Polski" }
}

/// Тексты интерфейса на русском и польском (те же формулировки, что на сайте)
enum L {
    nonisolated(unsafe) static var lang: Lang = .ru

    static func t(_ key: String, _ args: [String: String] = [:]) -> String {
        var s = (lang == .pl ? pl[key] : ru[key]) ?? ru[key] ?? key
        for (k, v) in args { s = s.replacingOccurrences(of: "{\(k)}", with: v) }
        return s
    }

    static func zl(_ v: Double) -> String {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.locale = Locale(identifier: "pl_PL")
        f.minimumFractionDigits = v.rounded() == v ? 0 : 2
        f.maximumFractionDigits = 2
        return (f.string(from: NSNumber(value: v)) ?? "\(v)") + " zł"
    }

    static func unit(_ u: String) -> String {
        guard lang == .pl else { return u }
        return ["кг": "kg", "шт": "szt.", "банка": "słoik", "уп": "opak."][u] ?? u
    }

    /// «пн–сб» / «pon.–sob.» из списка дней 1…7
    static func days(_ d: [Int]) -> String {
        let names = lang == .pl ? ["", "pon.", "wt.", "śr.", "czw.", "pt.", "sob.", "niedz."] : ["", "пн", "вт", "ср", "чт", "пт", "сб", "вс"]
        let s = d.sorted().filter { (1...7).contains($0) }
        if s.count == 7 { return t("hours.daily") }
        guard let first = s.first, let last = s.last else { return "" }
        if s.count > 2, last - first + 1 == s.count { return "\(names[first])–\(names[last])" }
        return s.map { names[$0] }.joined(separator: ", ")
    }

    static let categoriesPl: [String: String] = [
        "fresh": "Świeże ryby", "smoked": "Ryby wędzone", "cured": "Ryby suszone", "dried": "Przekąski rybne",
        "salted": "Lekko solone", "caviar": "Ikra i kawior", "seafood": "Owoce morza", "frozen": "Mrożonki", "sets": "Zestawy",
    ]

    static let ru: [String: String] = [
        "tab.catalog": "Каталог", "tab.favorites": "Избранное", "tab.cart": "Корзина", "tab.shop": "Магазин",
        "tagline": "Копчёная, вяленая, сушёная рыба и икра", "premium": "PREMIUM QUALITY",
        "all": "Всё", "search": "Поиск по каталогу", "featured": "Хиты", "empty.search": "Ничего не нашлось",
        "p.inStock": "В наличии", "p.out": "Нет в наличии", "p.add": "В корзину", "p.added": "Добавлено в корзину",
        "p.priceAsk": "Цена по запросу", "p.call": "Позвонить", "p.askNote": "Цену и наличие уточните по телефону — сразу примем заказ.",
        "p.perKg": "кг", "p.piece": "1 шт ≈ {g} г", "p.stepPiece": "продаётся поштучно, ~{g} г; цена за кг, точная сумма по весу",
        "p.stepKg": "упаковками по 1 кг", "p.qty": "Количество", "p.inCart": "В корзине: {n}", "p.share": "Поделиться",
        "fav.empty": "Здесь появятся товары, которые вы отметите сердечком",
        "cart.empty": "Корзина пуста", "cart.toCatalog": "Перейти в каталог", "cart.goods": "Товары ≈", "cart.total": "Итого ≈",
        "cart.checkout": "Оформить заказ", "cart.clear": "Очистить", "cart.weightNote": "Поштучные товары и упаковки весят немного по-разному. Точную сумму по фактическому весу менеджер сообщит при подтверждении заказа.",
        "cart.paused": "Приём заказов временно приостановлен. Каталог можно смотреть, а оформить заказ получится чуть позже. Вопросы — по телефону +48 690 769 815.",
        "cart.closed": "Заказы принимаются {days} с {from} до {to}. Сейчас приём закрыт — корзина сохранится. Вопросы — по телефону +48 690 769 815.",
        "hours.bar": "Приём заказов: {days}, {from}–{to}", "hours.open": "сейчас принимаем", "hours.closed": "сейчас закрыто", "hours.daily": "ежедневно",
        "co.title": "Оформление заказа", "co.contact": "Контакты", "f.name": "Имя", "f.phone": "Телефон", "f.email": "E-mail (необязательно)",
        "co.delivery": "Получение", "co.courier": "Курьер", "co.pickup": "Самовывоз", "co.area": "Район", "co.address": "Улица, дом, квартира",
        "co.comment": "Комментарий", "co.commentPh": "Удобное время, домофон…", "co.dCalc": "считаем…", "co.dEnter": "укажите адрес",
        "co.dFree": "бесплатно", "co.dUnknown": "уточнит менеджер", "co.dKm": "{km} км", "co.deliveryRow": "Доставка",
        "co.pickupNote": "Самовывоз — Bazar Trocka, павильон 36 (Таргувек). Время согласуем по телефону.",
        "co.courierNote": "Курьером в день заказа — в радиусе 7 км от Bazaru Trocka. 2 zł/км, минимум 10 zł.",
        "co.consent": "Принимаю правила магазина и политику конфиденциальности", "co.terms": "Правила магазина", "co.privacy": "Политика конфиденциальности",
        "co.order": "Заказать с обязательством оплаты", "co.payNote": "Оплата при получении — наличными или картой.",
        "co.needName": "Укажите имя и корректный телефон", "co.needAddress": "Укажите адрес доставки", "co.needConsent": "Нужно принять правила магазина и политику конфиденциальности",
        "done.title": "Заказ принят!", "done.text": "Номер заказа: №{id}. Менеджер позвонит вам для подтверждения.", "done.sum": "Сумма ≈ {sum}", "done.ok": "Готово",
        "shop.title": "Магазин", "shop.address": "Адрес", "shop.addressText": "Bazar Trocka, павильон 36\nul. Trocka, Warszawa (Targówek)",
        "shop.hours": "Режим работы", "shop.hoursText": "Пн–Пт: 7:00–18:30\nСб: 7:00–15:30\nВс: выходной",
        "shop.route": "Маршрут", "shop.call": "Позвонить", "shop.write": "Написать в Telegram", "shop.social": "Мы в соцсетях",
        "shop.delivery": "Доставка", "shop.deliveryText": "Курьером в день заказа — в радиусе 7 км от Bazaru Trocka.\n2 zł за км, минимум 10 zł. Самовывоз — бесплатно.",
        "shop.lang": "Язык", "shop.site": "Сайт shulfish.pl", "shop.legal": "Документы",
        "err.network": "Нет связи с магазином. Проверьте интернет и попробуйте ещё раз.", "err.server": "Сервер магазина не ответил. Попробуйте позже или позвоните нам.",
        "retry": "Повторить", "loading": "Загружаем каталог…",
    ]

    static let pl: [String: String] = [
        "tab.catalog": "Katalog", "tab.favorites": "Ulubione", "tab.cart": "Koszyk", "tab.shop": "Sklep",
        "tagline": "Ryby wędzone, suszone i kawior", "premium": "PREMIUM QUALITY",
        "all": "Wszystko", "search": "Szukaj w katalogu", "featured": "Hity", "empty.search": "Nic nie znaleziono",
        "p.inStock": "Dostępne", "p.out": "Brak w magazynie", "p.add": "Do koszyka", "p.added": "Dodano do koszyka",
        "p.priceAsk": "Cena na zapytanie", "p.call": "Zadzwoń", "p.askNote": "Cenę i dostępność potwierdzisz telefonicznie — od razu przyjmiemy zamówienie.",
        "p.perKg": "kg", "p.piece": "1 szt. ≈ {g} g", "p.stepPiece": "sprzedawane na sztuki, ~{g} g; cena za kg, dokładna kwota wg wagi",
        "p.stepKg": "opakowania po 1 kg", "p.qty": "Ilość", "p.inCart": "W koszyku: {n}", "p.share": "Udostępnij",
        "fav.empty": "Tutaj pojawią się produkty oznaczone serduszkiem",
        "cart.empty": "Koszyk jest pusty", "cart.toCatalog": "Przejdź do katalogu", "cart.goods": "Produkty ≈", "cart.total": "Razem ≈",
        "cart.checkout": "Złóż zamówienie", "cart.clear": "Wyczyść", "cart.weightNote": "Produkty na sztuki i opakowania różnią się nieco wagą. Dokładną kwotę wg rzeczywistej wagi konsultant poda przy potwierdzeniu zamówienia.",
        "cart.paused": "Przyjmowanie zamówień jest tymczasowo wstrzymane. Katalog można przeglądać, a zamówienie złożyć nieco później. Pytania — pod numerem +48 690 769 815.",
        "cart.closed": "Zamówienia przyjmujemy {days} w godz. {from}–{to}. Teraz jest zamknięte — koszyk zostanie zapisany. Pytania — pod numerem +48 690 769 815.",
        "hours.bar": "Przyjmujemy zamówienia: {days}, {from}–{to}", "hours.open": "teraz otwarte", "hours.closed": "teraz zamknięte", "hours.daily": "codziennie",
        "co.title": "Składanie zamówienia", "co.contact": "Kontakt", "f.name": "Imię", "f.phone": "Telefon", "f.email": "E-mail (opcjonalnie)",
        "co.delivery": "Odbiór", "co.courier": "Kurier", "co.pickup": "Odbiór osobisty", "co.area": "Miejscowość", "co.address": "Ulica, numer domu, mieszkanie",
        "co.comment": "Komentarz", "co.commentPh": "Dogodna godzina, domofon…", "co.dCalc": "liczymy…", "co.dEnter": "podaj adres",
        "co.dFree": "bezpłatnie", "co.dUnknown": "poda konsultant", "co.dKm": "{km} km", "co.deliveryRow": "Dostawa",
        "co.pickupNote": "Odbiór osobisty — Bazar Trocka, pawilon 36 (Targówek). Godzinę ustalimy telefonicznie.",
        "co.courierNote": "Kurierem w dniu zamówienia — w promieniu 7 km od Bazaru Trocka. 2 zł/km, minimum 10 zł.",
        "co.consent": "Akceptuję regulamin sklepu i politykę prywatności", "co.terms": "Regulamin sklepu", "co.privacy": "Polityka prywatności",
        "co.order": "Zamawiam z obowiązkiem zapłaty", "co.payNote": "Płatność przy odbiorze — gotówką lub kartą.",
        "co.needName": "Podaj imię i poprawny numer telefonu", "co.needAddress": "Podaj adres dostawy", "co.needConsent": "Zaakceptuj regulamin sklepu i politykę prywatności",
        "done.title": "Zamówienie przyjęte!", "done.text": "Numer zamówienia: nr {id}. Konsultant zadzwoni, aby je potwierdzić.", "done.sum": "Kwota ≈ {sum}", "done.ok": "Gotowe",
        "shop.title": "Sklep", "shop.address": "Adres", "shop.addressText": "Bazar Trocka, pawilon 36\nul. Trocka, Warszawa (Targówek)",
        "shop.hours": "Godziny pracy", "shop.hoursText": "Pon.–pt.: 7:00–18:30\nSob.: 7:00–15:30\nNiedz.: nieczynne",
        "shop.route": "Trasa", "shop.call": "Zadzwoń", "shop.write": "Napisz na Telegramie", "shop.social": "Jesteśmy w social media",
        "shop.delivery": "Dostawa", "shop.deliveryText": "Kurierem w dniu zamówienia — w promieniu 7 km od Bazaru Trocka.\n2 zł za km, minimum 10 zł. Odbiór osobisty — bezpłatnie.",
        "shop.lang": "Język", "shop.site": "Strona shulfish.pl", "shop.legal": "Dokumenty",
        "err.network": "Brak połączenia ze sklepem. Sprawdź internet i spróbuj ponownie.", "err.server": "Serwer sklepu nie odpowiedział. Spróbuj później lub zadzwoń do nas.",
        "retry": "Spróbuj ponownie", "loading": "Ładujemy katalog…",
    ]
}
