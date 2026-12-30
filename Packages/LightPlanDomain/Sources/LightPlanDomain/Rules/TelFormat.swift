import Foundation

/// Страна телефонной нумерации: код, магистральный префикс, длины национального номера, образец разрядов
/// и образец мобильного. 27 строк веба (`TEL_CC`, L25306–25334) — `web`, как были; остальные страны мира —
/// `google`, из данных Google libphonenumber (`TelCountries.generated.swift`, шаг 30ж.2).
public struct TelCountry: Sendable, Hashable {
    public let iso: String
    public let cc: String
    public let trunk: String
    /// Допустимые длины национального номера; пусто — не меряется (DE, IT).
    public let nsn: [Int]
    /// Самый длинный национальный номер, где длины не меряются (`nsn` пуст); нет — 11, как у веба.
    public let longest: Int?
    /// Образец разрядов: «#» — цифра, остальное печатается как есть.
    public let format: String
    /// Регулярное выражение мобильного национального номера (с якорями).
    public let mobile: String
    /// Образец местного мобильного — пример под списком стран.
    public let example: String

    init(iso: String, cc: String, trunk: String, nsn: [Int], longest: Int? = nil, format: String, mobile: String, example: String) {
        self.iso = iso; self.cc = cc; self.trunk = trunk; self.nsn = nsn; self.longest = longest
        self.format = format; self.mobile = mobile; self.example = example
    }

    /// Все страны: сначала 27 веба в его порядке (первая подошедшая выигрывает в `natIn`), за ними остальные.
    public static let all: [TelCountry] = web + google

    /// Строки веба. Не править под данные Google: расхождения с ними перечислены в отчёте 30ж.2.
    public static let web: [TelCountry] = [
        .init(iso: "RU", cc: "7", trunk: "8", nsn: [10], format: "### ###-##-##", mobile: "^9\\d{9}$", example: "9261234567"),
        .init(iso: "KZ", cc: "7", trunk: "8", nsn: [10], format: "### ###-##-##", mobile: "^7\\d{9}$", example: "7011234567"),
        .init(iso: "BY", cc: "375", trunk: "80", nsn: [9], format: "## ###-##-##", mobile: "^(25|29|33|44)\\d{7}$", example: "291234567"),
        .init(iso: "UA", cc: "380", trunk: "0", nsn: [9], format: "## ###-##-##", mobile: "^(39|50|63|66|67|68|9[1-9])\\d{7}$", example: "671234567"),
        .init(iso: "UZ", cc: "998", trunk: "8", nsn: [9], format: "## ### ## ##", mobile: "^(9[0-9]|33|77|88)\\d{7}$", example: "901234567"),
        .init(iso: "GE", cc: "995", trunk: "0", nsn: [9], format: "### ## ## ##", mobile: "^5\\d{8}$", example: "555123456"),
        .init(iso: "AM", cc: "374", trunk: "0", nsn: [8], format: "## ## ## ##", mobile: "^(4[139]|55|77|9[1-9])\\d{6}$", example: "77123456"),
        .init(iso: "AZ", cc: "994", trunk: "0", nsn: [9], format: "## ###-##-##", mobile: "^(10|5[015]|7[07]|99)\\d{7}$", example: "501234567"),
        .init(iso: "US", cc: "1", trunk: "1", nsn: [10], format: "### ###-####", mobile: "^[2-9]\\d{9}$", example: "2125550123"),
        .init(iso: "CA", cc: "1", trunk: "1", nsn: [10], format: "### ###-####", mobile: "^[2-9]\\d{9}$", example: "4165550123"),
        .init(iso: "GB", cc: "44", trunk: "0", nsn: [10], format: "#### ######", mobile: "^7[1-9]\\d{8}$", example: "7911123456"),
        .init(iso: "ES", cc: "34", trunk: "", nsn: [9], format: "### ### ###", mobile: "^[67]\\d{8}$", example: "612345678"),
        .init(iso: "PT", cc: "351", trunk: "", nsn: [9], format: "### ### ###", mobile: "^9[1236]\\d{7}$", example: "912345678"),
        .init(iso: "FR", cc: "33", trunk: "0", nsn: [9], format: "# ## ## ## ##", mobile: "^[67]\\d{8}$", example: "612345678"),
        .init(iso: "DE", cc: "49", trunk: "0", nsn: [], format: "### #######", mobile: "^1[5-7]\\d{7,9}$", example: "1512345678"),
        .init(iso: "IT", cc: "39", trunk: "", nsn: [], format: "### ### ####", mobile: "^3\\d{8,9}$", example: "3121234567"),
        .init(iso: "PL", cc: "48", trunk: "", nsn: [9], format: "### ### ###", mobile: "^[45-8]\\d{8}$", example: "512345678"),
        .init(iso: "NL", cc: "31", trunk: "0", nsn: [9], format: "# ########", mobile: "^6\\d{8}$", example: "612345678"),
        .init(iso: "TR", cc: "90", trunk: "0", nsn: [10], format: "### ### ## ##", mobile: "^5\\d{9}$", example: "5321234567"),
        .init(iso: "AE", cc: "971", trunk: "0", nsn: [9], format: "## ### ####", mobile: "^5[0245689]\\d{7}$", example: "501234567"),
        .init(iso: "IL", cc: "972", trunk: "0", nsn: [9], format: "##-###-####", mobile: "^5\\d{8}$", example: "501234567"),
        .init(iso: "TH", cc: "66", trunk: "0", nsn: [9], format: "## ### ####", mobile: "^[689]\\d{8}$", example: "812345678"),
        .init(iso: "IN", cc: "91", trunk: "0", nsn: [10], format: "##### #####", mobile: "^[6-9]\\d{9}$", example: "9812345678"),
        .init(iso: "CN", cc: "86", trunk: "", nsn: [11], format: "### #### ####", mobile: "^1[3-9]\\d{9}$", example: "13812345678"),
        .init(iso: "JP", cc: "81", trunk: "0", nsn: [10], format: "##-####-####", mobile: "^[789]0\\d{8}$", example: "9012345678"),
        .init(iso: "BR", cc: "55", trunk: "0", nsn: [10, 11], format: "## #####-####", mobile: "^\\d{2}9\\d{8}$", example: "11912345678"),
        .init(iso: "MX", cc: "52", trunk: "0", nsn: [10], format: "## #### ####", mobile: "^[1-9]\\d{9}$", example: "5512345678"),
    ]

    public static func of(_ iso: String) -> TelCountry? { byIso[iso] }
    private static let byIso: [String: TelCountry] = Dictionary(all.map { ($0.iso, $0) }, uniquingKeysWith: { a, _ in a })
    public static let fallback = all[0]

    /// Догадка по часовому поясу, потом по региону языка, иначе Россия
    /// (веб `guessTelCountry`, L25344–25370).
    public static func guess(zoneId: String, region: String? = nil) -> TelCountry {
        let byZone: [String: String] = [
            "Europe/London": "GB", "Europe/Madrid": "ES", "Atlantic/Canary": "ES",
            "Europe/Lisbon": "PT", "Europe/Paris": "FR", "Europe/Berlin": "DE",
            "Europe/Rome": "IT", "Europe/Warsaw": "PL", "Europe/Amsterdam": "NL",
            "Europe/Istanbul": "TR", "Europe/Minsk": "BY", "Europe/Kiev": "UA",
            "Europe/Kyiv": "UA", "Asia/Tbilisi": "GE", "Asia/Yerevan": "AM",
            "Asia/Baku": "AZ", "Asia/Tashkent": "UZ", "Asia/Samarkand": "UZ",
            "Asia/Almaty": "KZ", "Asia/Aqtobe": "KZ", "Asia/Atyrau": "KZ",
            "Asia/Dubai": "AE", "Asia/Jerusalem": "IL", "Asia/Bangkok": "TH",
            "Asia/Kolkata": "IN", "Asia/Calcutta": "IN", "Asia/Shanghai": "CN",
            "Asia/Tokyo": "JP", "America/Sao_Paulo": "BR", "America/Mexico_City": "MX",
            "America/Toronto": "CA", "America/Vancouver": "CA", "America/Edmonton": "CA",
            "America/Winnipeg": "CA", "America/Halifax": "CA",
        ]
        if let iso = byZone[zoneId], let c = of(iso) { return c }
        let ru = "^(Europe/(Moscow|Kaliningrad|Samara|Volgograd|Saratov|Astrakhan|Ulyanovsk|Kirov)|Asia/(Yekaterinburg|Omsk|Novosibirsk|Krasnoyarsk|Irkutsk|Yakutsk|Vladivostok|Magadan|Kamchatka|Sakhalin|Barnaul|Tomsk|Novokuznetsk|Chita|Khandyga|Ust-Nera|Srednekolymsk|Anadyr))$"
        if zoneId.range(of: ru, options: .regularExpression) != nil { return of("RU")! }
        if zoneId.hasPrefix("America/") { return of("US")! }
        if let region, let c = of(region) { return c }
        return fallback
    }

    /// Остаток похож на местный национальный номер: длина сошлась (у DE и IT — образец мобильного).
    func nsnOk(_ n: String) -> Bool {
        if !nsn.isEmpty { return nsn.contains(n.count) }
        return isMobileNational(n)
    }
    /// «Ещё влезает» — для поля, где номер набирается по цифре.
    func nsnFits(_ n: String) -> Bool { n.count <= (nsn.max() ?? longest ?? 11) }

    /// Национальная часть проходит образец мобильного. Образец собирается один раз на страну:
    /// `countriesFitting` с плюсом прогоняет до 25 стран кода +1 на каждую цифру.
    func isMobileNational(_ n: String) -> Bool {
        TelCountry.regex(mobile).firstMatch(in: n, range: NSRange(n.startIndex..., in: n)) != nil
    }

    private static let compiled = RegexCache()
    static func regex(_ p: String) -> NSRegularExpression { compiled.get(p) }
}

/// Собранные образцы мобильного по тексту образца.
private final class RegexCache: @unchecked Sendable {
    private var map: [String: NSRegularExpression] = [:]
    private let lock = NSLock()
    func get(_ p: String) -> NSRegularExpression {
        lock.lock(); defer { lock.unlock() }
        if let r = map[p] { return r }
        // Образцы из таблицы проверены тестом `everyMobileRuleCompilesAndTakesItsExample`.
        let r = try! NSRegularExpression(pattern: p)
        map[p] = r
        return r
    }
}

/// Телефон: разряды при вводе, международный вид, ID приложения — то же, что
/// `formatTel`, `telFull`, `telMobile`, `appId` веба (L25442–25705). Хранится
/// строка, как её показали, — ключом служит `full`, не строка.
public enum TelFormat {

    /// Разбить набранное по образцу страны. `pasted` — номер пришёл разом
    /// (автозаполнение, буфер) или вырос без «+»: тогда недостающая
    /// ведущая часть возвращается на место.
    public static func format(_ value: String, country sp: TelCountry, pasted: Bool = false) -> String {
        let plus = value.drop(while: { $0 == " " || $0 == "\t" }).hasPrefix("+")
        var d = digits(value)
        if d.isEmpty { return plus ? "+" : "" }
        let head = plus ? sp.cc : (sp.trunk.isEmpty ? sp.cc : sp.trunk)
        if pasted, sp.nsnOk(d), !d.hasPrefix(head) { d = head + d }
        var lead = "", rest = d
        if plus {
            if !d.hasPrefix(sp.cc) { return "+" + d }
            lead = "+" + sp.cc + " "
            rest = String(d.dropFirst(sp.cc.count))
        } else if !sp.trunk.isEmpty, d.hasPrefix(sp.trunk) {
            lead = sp.trunk + (sp.trunk == "0" ? "" : " ")
            rest = String(d.dropFirst(sp.trunk.count))
        } else if d.hasPrefix(sp.cc), sp.nsnFits(String(d.dropFirst(sp.cc.count))) {
            lead = sp.cc + " "
            rest = String(d.dropFirst(sp.cc.count))
        }
        var out = lead + groups(rest, sp.format)
        while out.last?.isWhitespace == true { out.removeLast() }
        return out
    }

    /// Номер в поле карточки и формы: код страны с плюсом, как бы его ни ввели — «8 900…», «7 900…», «900…»
    /// (Алексей 30.12, отход от веба: там ведущий знак оставался, как набран). Зависит только от самого текста:
    /// автозаполнение iOS отдаёт номер по цифре, и счёт прибавившихся цифр сдвигал «7 900…» в «8 790…».
    /// Пока цифр столько, что голова может оказаться и кодом, и началом номера («8 495 123-45-6»), ждём следующую.
    public static func card(_ value: String, country sp: TelCountry) -> String {
        var d = digits(value)
        if d.isEmpty || value.drop(while: { $0.isWhitespace }).hasPrefix("+") {
            // «+7» уже стоит, а следом пришёл номер с восьмёркой.
            let rest = d.hasPrefix(sp.cc) ? String(d.dropFirst(sp.cc.count)) : ""
            if !sp.trunk.isEmpty, rest.hasPrefix(sp.trunk), !sp.nsnFits(rest), sp.nsnOk(String(rest.dropFirst(sp.trunk.count))) {
                d = sp.cc + rest.dropFirst(sp.trunk.count)
                return format("+" + d, country: sp)
            }
            return grouped(value, home: sp)
        }
        if d.count > 2, d.hasPrefix("00") { return grouped("+" + d.dropFirst(2), home: sp) }
        let trunk = !sp.trunk.isEmpty && d.hasPrefix(sp.trunk)
        // «8 9…» — уже мобильный: ждать остальных цифр незачем. Где длина гуляет (DE, IT), ждём: городской там
        // остаётся без кода (решение про ID, 27.08).
        if trunk, !sp.nsn.isEmpty, let head = sp.example.first, d.dropFirst(sp.trunk.count).first == head, sp.nsnFits(String(d.dropFirst(sp.trunk.count))) {
            return format("+" + sp.cc + d.dropFirst(sp.trunk.count), country: sp)
        }
        if sp.nsnOk(d), trunk || d.hasPrefix(sp.cc) { return format(value, country: sp) }
        return shown(value, country: sp)
    }

    /// Записанный номер для показа: полный — с кодом страны и плюсом, обрывок — как записан. Данные не меняются.
    public static func shown(_ value: String, country sp: TelCountry) -> String {
        guard !value.drop(while: { $0.isWhitespace }).hasPrefix("+") else { return grouped(value, home: sp) }
        return isComplete(value, country: sp) ? format("+" + full(value, country: sp), country: sp) : format(value, country: sp)
    }

    /// Номер с «+» разбивается по образцу той страны, чей это код.
    private static func grouped(_ value: String, home: TelCountry) -> String {
        let d = digits(value)
        if d.isEmpty || d.hasPrefix(home.cc) { return format(value, country: home) }
        return format(value, country: TelCountry.all.first { d.hasPrefix($0.cc) } ?? home)
    }

    /// Международные цифры номера (`telFull`): «8 916 123-45-67», «+7 916 …»
    /// и «916 123-45-67» — один номер.
    public static func full(_ value: String, country sp: TelCountry) -> String {
        let d = digits(value)
        if d.isEmpty { return "" }
        if value.drop(while: { $0 == " " }).hasPrefix("+") { return d }
        if d.count > 2, d.hasPrefix("00") { return String(d.dropFirst(2)) }
        if !sp.trunk.isEmpty, d.count > sp.trunk.count, d.hasPrefix(sp.trunk) {
            let cut = String(d.dropFirst(sp.trunk.count))
            if sp.nsnOk(cut) { return sp.cc + cut }
        }
        if sp.nsnOk(d) { return sp.cc + d }
        return d
    }

    public static func e164(_ value: String, country: TelCountry) -> String {
        let d = full(value, country: country)
        return d.isEmpty ? "" : "+" + d
    }

    /// Мобильный ли номер: только такой даёт ID (`telMobile`).
    public static func isMobile(_ value: String, country sp: TelCountry) -> Bool {
        let d = full(value, country: sp)
        if d.isEmpty { return false }
        if d.hasPrefix(sp.cc) {
            return sp.isMobileNational(String(d.dropFirst(sp.cc.count)))
        }
        return value.drop(while: { $0 == " " }).hasPrefix("+") || digits(value).hasPrefix("00")
    }

    /// ID приложения: «id» и международные цифры; пусто, если номер не мобильный (`appId`).
    public static func appId(_ value: String, country: TelCountry) -> String {
        let d = full(value, country: country)
        return (!d.isEmpty && isMobile(value, country: country)) ? "id" + d : ""
    }

    public static func digits(_ s: String) -> String { s.filter { $0.isASCII && $0.isNumber } }

    /// Разложить цифры по образцу; кончились цифры — обрываем без хвоста разделителей.
    static func groups(_ d: String, _ fmt: String) -> String {
        var out = "", pend = ""
        var it = d.makeIterator()
        var used = 0
        for ch in fmt {
            if used >= d.count { break }
            if ch == "#" { if let c = it.next() { out += pend + String(c); pend = ""; used += 1 } }
            else { pend.append(ch) }
        }
        return out + String(d.dropFirst(used))
    }
}

// MARK: - Национальная часть и цепочка прежних ID (профиль)

extension TelFormat {

    /// Короче пяти цифр — не номер, а обрывок (`telReal`).
    public static func isReal(_ value: String, country: TelCountry) -> Bool { full(value, country: country).count >= 5 }

    /// Набран целиком: национальная часть по длине страны, без кода — подсказка о городском номере не лезет под руку на третьей цифре.
    public static func isComplete(_ value: String, country sp: TelCountry) -> Bool {
        let f = full(value, country: sp)
        return f.hasPrefix(sp.cc) && sp.nsnOk(String(f.dropFirst(sp.cc.count)))
    }

    /// Номер, с которым открывается планировщик (Алексей 05.11, шаг 30ж.1): из него получается ID приложения.
    /// Обрывок и городской не годятся: по ним студия и организатор ничего не свяжут.
    public static func opensPlanner(_ value: String, country: TelCountry) -> Bool {
        isReal(value, country: country) && !appId(value, country: country).isEmpty
    }

    /// Страны, при которых введённое выходит мобильным (`telCcFit`). Городской номер сюда не попадает.
    /// С «+» — все страны мира: коды стран не начинаются один с другого, так что ответ один по коду
    /// (кроме общих кодов: +1, +7, +44 …). Без «+» — только 27 стран веба, как было: десять цифр без кода
    /// мобильны в десятках стран сразу, и российский номер «8 916 …» не должен уводить в чужую страну (30ж.2).
    public static func countriesFitting(_ raw: String) -> [TelCountry] {
        var d = digits(raw)
        if d.isEmpty { return [] }
        let plus = raw.drop(while: { $0 == " " }).hasPrefix("+") || d.hasPrefix("00")
        if d.hasPrefix("00") { d = String(d.dropFirst(2)) }
        return (plus ? TelCountry.all : TelCountry.web).filter { sp in
            let n: String
            if plus {
                guard d.hasPrefix(sp.cc) else { return false }
                n = String(d.dropFirst(sp.cc.count))
            } else if !sp.trunk.isEmpty, d.count > sp.trunk.count, d.hasPrefix(sp.trunk) {
                n = String(d.dropFirst(sp.trunk.count))
            } else if d.hasPrefix(sp.cc), sp.nsnOk(String(d.dropFirst(sp.cc.count))) {
                n = String(d.dropFirst(sp.cc.count))
            } else {
                n = d
            }
            return sp.nsnOk(n) && sp.isMobileNational(n)
        }
    }

    /// Разбор входящего в поле без кода страны (`telNatIn`): лишнюю голову снимаем;
    /// если она называет другую страну — переставляем и блок кода.
    public static func natIn(_ str: String, international: Bool = false, country sp: TelCountry) -> (country: TelCountry?, national: String) {
        var d = digits(str)
        let plus = international || str.drop(while: { $0 == " " }).hasPrefix("+") || d.hasPrefix("00")
        if d.hasPrefix("00") { d = String(d.dropFirst(2)) }
        if plus {
            if d.hasPrefix(sp.cc), sp.nsnFits(String(d.dropFirst(sp.cc.count))) { return (nil, String(d.dropFirst(sp.cc.count))) }
            if let fit = countriesFitting("+" + d).first { return (fit, String(d.dropFirst(fit.cc.count))) }
            return (nil, d)
        }
        // 30и.12: голова одна, и больше в поле ничего нет — это «8» (или «0») из привычки, а не цифра номера:
        // она пропадает сразу, не дожидаясь второй цифры (Алексей 15.11: «иначе не понятно удалять ее или нет»).
        if !sp.trunk.isEmpty, d == sp.trunk { return (nil, "") }
        if !sp.trunk.isEmpty, d.count > sp.trunk.count, d.hasPrefix(sp.trunk), sp.nsnFits(String(d.dropFirst(sp.trunk.count))) {
            return (nil, String(d.dropFirst(sp.trunk.count)))
        }
        if d.hasPrefix(sp.cc), sp.nsnOk(String(d.dropFirst(sp.cc.count))) { return (nil, String(d.dropFirst(sp.cc.count))) }
        return (nil, d)
    }

    /// Национальная часть, разложенная по образцу страны (`telNatFmt`).
    public static func nationalFormatted(_ d: String, country sp: TelCountry) -> String { groups(digits(d), sp.format) }

    /// Из хранимой международной записи — то, что стоит в поле (`telNatOf`).
    public static func national(of value: String, country sp: TelCountry) -> String {
        let f = full(value, country: sp)
        if f.isEmpty { return "" }
        return nationalFormatted(f.hasPrefix(sp.cc) ? String(f.dropFirst(sp.cc.count)) : f, country: sp)
    }

    /// Хранимый номер из блока кода и поля (`telJoin`).
    public static func join(national: String, country sp: TelCountry) -> String {
        let d = digits(national)
        return d.isEmpty ? "" : format("+" + sp.cc + d, country: sp)
    }
}

/// Прежний ID владельца: ID, а не номер — наружу уходил ID, его и держат чужие системы.
public struct MyIdEntry: Sendable, Hashable {
    public var was: String
    /// ISO 8601, как пишет веб.
    public var at: String
    public init(was: String, at: String) { self.was = was; self.at = at }
}

/// Цепочка прежних ID владельца, старые первыми (веб `myIdRetire`).
public enum MyIdChain {
    public static let maxLength = 12

    /// Смена номера: пустое поле и тот же номер, записанный иначе, сменой не считаются.
    public static func swapped(from before: String, to after: String, country: TelCountry) -> Bool {
        TelFormat.isReal(before, country: country) && TelFormat.isReal(after, country: country)
            && TelFormat.full(before, country: country) != TelFormat.full(after, country: country)
    }

    /// Новая цепочка и признак настоящей смены. Вернулись к номеру, которым уже были, —
    /// цепочка срезается до этой точки, колец A→Б→A нет. Прежний номер не мобильный —
    /// хранить нечего, но смена настоящая.
    public static func retire(_ list: [MyIdEntry], from before: String, to after: String,
                              country: TelCountry, at now: String) -> (list: [MyIdEntry], real: Bool) {
        guard swapped(from: before, to: after, country: country) else { return (list, false) }
        let nk = TelFormat.full(after, country: country)
        if let i = list.firstIndex(where: { TelFormat.full($0.was, country: country) == nk }) {
            return (Array(list[..<i]), true)
        }
        let wasId = TelFormat.appId(before, country: country)
        guard !wasId.isEmpty else { return (list, true) }
        var out = list + [MyIdEntry(was: wasId, at: now)]
        if out.count > maxLength { out = Array(out.suffix(maxLength)) }
        return (out, true)
    }
}
