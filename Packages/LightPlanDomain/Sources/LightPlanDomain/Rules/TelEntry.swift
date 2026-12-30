import Foundation

/// Набор номера: страна отдельно, номер отдельно (Алексей 30.12, правило всей платформы — `platform_hub:CONTRACTS/phone_id.md`).
/// Помнит всё, что нажал человек, и каждый раз судит по всему набранному: по одной цифре и целиком выходит один ответ
/// (автозаполнение iOS отдаёт номер по цифре). Чужому номеру свой код не приписывает (решения про ID, 27.08).
public struct TelEntry: Sendable, Equatable {
    /// Страна по умолчанию: своя у фотографа.
    public let home: TelCountry
    /// Страна, которая стоит слева от номера сейчас.
    public private(set) var country: TelCountry
    /// Цифры номера без кода страны; у `pending` — всё, что набрано после «+».
    public private(set) var national = ""
    /// Набран «+» и ещё не ясно, какая это страна: «+», «+3».
    public private(set) var pending = false

    /// Набранное: цифры, впереди может стоять «+». `base` — страна, при которой начали набирать.
    private var raw = ""
    private var base: TelCountry

    /// Записанный номер: с «+» — страна по коду; без него — своя.
    public init(stored: String, home: TelCountry) {
        self.home = home; country = home; base = home
        let d = TelFormat.digits(stored)
        if d.isEmpty { return }
        let plus = stored.drop(while: \.isWhitespace).hasPrefix("+")
        if !plus, d.hasPrefix("00") {
            raw = d
            settle()
            if complete { return }
        }
        raw = "+" + (plus ? d : TelFormat.isComplete(stored, country: home) ? TelFormat.full(stored, country: home) : home.cc + d)
        settle()
    }

    /// Весь набранный текст разом: вставка, автозаполнение поверх прежнего номера.
    public mutating func type(_ text: String) {
        base = country
        raw = Self.clean(text)
        settle()
    }

    /// Дописали в конец.
    public mutating func append(_ text: String) {
        let t = Self.clean(text)
        if t.hasPrefix("+") { type(t) } else { raw += t; settle() }
    }

    /// Стёрли последнюю цифру.
    public mutating func backspace() {
        guard !raw.isEmpty else { return }
        let was = shown
        raw.removeLast()
        settle()
        // «8 900…» и «900…» показаны одинаково: стирание всегда видно, а пустое поле начинает набор заново.
        if national.isEmpty, !pending, !was.isEmpty { base = country; raw = "" }
    }

    /// Правка в середине: номер теперь такой, страна прежняя.
    public mutating func put(_ digits: String) {
        let t = Self.clean(digits)
        if t.isEmpty { base = country; raw = "" }
        else if t.hasPrefix("+") || pending { raw = t }
        else { base = country; raw = "+" + country.cc + t }
        settle()
    }

    /// Страну выбрали руками: набранное читается заново уже по ней, её код в начале уходит, а не удваивается.
    public mutating func pick(_ c: TelCountry) {
        if raw.hasPrefix("+") { raw = national }
        base = c
        settle()
    }

    /// Что стоит в поле справа от кода.
    public var shown: String { pending ? "+" + national : TelFormat.nationalFormatted(national, country: country) }

    /// Номер дописан.
    public var complete: Bool {
        guard !pending else { return false }
        if !country.nsn.isEmpty { return country.nsn.contains(national.count) }
        // Длина гуляет (Германия, Италия, Токелау): хватает пяти цифр или целого мобильного.
        return country.nsnFits(national) && (national.count >= 5 || country.isMobileNational(national))
    }

    /// Такого номера в этой стране нет: длиннее её номеров или код после «+» ничей.
    public var unfit: Bool { pending ? national.count > 3 : !country.nsnFits(national) }

    /// Запись: с «+» и кодом страны. Пока номер не дописан или стране не подходит, свой код не приписываем;
    /// чужой, который назвал сам человек, остаётся.
    public var stored: String {
        if pending { return "+" + national }
        if national.isEmpty { return "" }
        if !unfit, complete || country.cc != home.cc || country.nsn.isEmpty { return coded }
        return shown
    }

    /// Свой номер в «Профиле»: код страны выбран явно, поэтому стоит и у недописанного.
    public var own: String { pending || national.isEmpty ? "" : unfit ? shown : coded }

    /// ID приложения — только у дописанного мобильного.
    public var id: String { complete ? TelFormat.appId(coded, country: country) : "" }

    /// Каким странам набранное подошло бы (вопрос «Какая страна?»).
    public var fitting: [TelCountry] {
        let d = raw.hasPrefix("+") ? national : raw
        return TelFormat.countriesFitting(pending ? "+" + d : d).filter { $0 != country }
    }

    private var coded: String { TelFormat.format("+" + country.cc + national, country: country) }

    private static func clean(_ s: String) -> String {
        let d = TelFormat.digits(s)
        return s.contains("+") ? "+" + TelFormat.digits(String(s[s.firstIndex(of: "+")!...])) : d
    }

    private mutating func settle() {
        pending = false
        country = base
        var d = TelFormat.digits(raw)
        guard raw.hasPrefix("+") || d.hasPrefix("00") else {
            national = Self.local(d, base)
            return refine()
        }
        if !raw.hasPrefix("+") { d = String(d.dropFirst(2)) }
        // Коды стран не начинаются один с другого: сошлось начало — страна известна.
        guard let c = d.hasPrefix(base.cc) ? base : TelCountry.all.first(where: { d.hasPrefix($0.cc) }) else {
            pending = true
            national = d
            return
        }
        country = c
        national = Self.afterCode(String(d.dropFirst(c.cc.count)), c)
        refine()
    }

    /// Общий код у нескольких стран (+7, +1, +44): называем ту, где номер мобильный.
    private mutating func refine() {
        guard complete, !country.isMobileNational(national) else { return }
        let n = national, cc = country.cc
        if let c = TelCountry.all.first(where: { $0.cc == cc && $0.nsnOk(n) && $0.isMobileNational(n) }) { country = c }
    }

    /// Набрано без «+»: лишняя «8», «0» или код своей страны уходят.
    private static func local(_ d: String, _ sp: TelCountry) -> String {
        // Одна «8» в пустом поле пропадает сразу (Алексей 15.11).
        if d == sp.trunk { return "" }
        // У узбекских «88 123 45 67» восьмёрка — часть номера.
        if sp.nsn.contains(d.count), sp.isMobileNational(d) { return d }
        if !sp.trunk.isEmpty, d.hasPrefix(sp.trunk) {
            let cut = String(d.dropFirst(sp.trunk.count))
            if sp.nsnFits(cut) { return cut }
        }
        if d.hasPrefix(sp.cc) {
            let cut = String(d.dropFirst(sp.cc.count))
            if sp.nsnOk(cut) { return cut }
        }
        return d
    }

    /// Набрано после кода страны: «+7 8 900…» и «+44 (0)79…» — голова лишняя.
    private static func afterCode(_ d: String, _ sp: TelCountry) -> String {
        for head in [sp.trunk, sp.cc] where !head.isEmpty && d.hasPrefix(head) {
            let cut = String(d.dropFirst(head.count))
            if sp.nsn.isEmpty ? head == sp.trunk : !sp.nsnFits(d) && sp.nsnOk(cut) { return cut }
        }
        return d
    }
}
