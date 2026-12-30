import LightPlanData
import Foundation
import LightPlanCore
import LightPlanDomain

/// Профиль владельца (итерация 23): «Мой телефон», «ID приложения», «Прежние ID».
/// Лежат в `me` снимка: `phone`, `ids` (старые первыми), `telAt`, и `telCountry` рядом.
extension AppModel {

    private var meObject: [String: JSONValue] {
        if case .object(let o)? = snapshot.extra["me"] { return o }
        return [:]
    }

    private func setMe(_ key: String, _ value: JSONValue?) {
        var me = meObject
        me[key] = value
        snapshot.extra["me"] = .object(me)
    }

    /// Что стоит в поле своего номера: набранное, а если ничего не набирают — записанный номер.
    public var myPhone: String { telDraft ?? ownPhone }

    /// Записанный номер владельца. Принимается только мобильный (Алексей 31.12, `platform_hub:CONTRACTS/phone_id.md`).
    public var ownPhone: String {
        if case .string(let p)? = meObject["phone"] { return p }
        return ""
    }

    /// Имя владельца (30и.11): `me.name`, как написал человек; пусто — не задано. Нужно шапке настроек и, позже, ядру.
    public var myName: String {
        if case .string(let n)? = meObject["name"] { return n }
        return ""
    }

    public func setMyName(_ v: String) {
        // Как набрано (пробел в конце — часть набора); пустое и из одних пробелов — «не задано».
        setMe("name", v.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : .string(v))
        persist()
    }

    /// Инициалы для заглушки аватара: первые буквы первых двух слов имени; пусто, если имени нет.
    public var myInitials: String { Self.initials(of: myName) }

    nonisolated static func initials(of name: String) -> String {
        name.split(whereSeparator: { $0.isWhitespace }).prefix(2).compactMap { $0.first.map { String($0).uppercased() } }.joined()
    }

    /// ID приложения: «id» и международные цифры мобильного; пусто — номера нет или он не мобильный.
    public var myAppId: String { TelFormat.appId(ownPhone, country: telCountry) }

    /// Прежние ID, новые первыми — так их читает человек (в снимке они старые первыми).
    public var myPreviousIds: [MyIdEntry] { storedIds.reversed() }

    private var storedIds: [MyIdEntry] {
        guard case .array(let a)? = meObject["ids"] else { return [] }
        return a.compactMap { v in
            guard case .object(let o) = v, case .string(let was)? = o["was"] else { return nil }
            if case .string(let at)? = o["at"] { return MyIdEntry(was: was, at: at) }
            return MyIdEntry(was: was, at: "")
        }
    }

    /// Есть свой номер — страна номеров записана, а не угадывается каждый раз заново (в вебе она хранится всегда).
    static func pinTelCountry(in snapshot: inout Snapshot, language: String) {
        guard snapshot.extra["telCountry"] == nil, case .object(let me)? = snapshot.extra["me"], case .string(let mine)? = me["phone"] else { return }
        let c = telCountry(of: snapshot, language: language)
        if !TelFormat.appId(mine, country: c).isEmpty { snapshot.extra["telCountry"] = .string(c.iso) }
    }

    public func setTelCountry(_ c: TelCountry) {
        snapshot.extra["telCountry"] = .string(c.iso)
        persist()
    }

    /// Поле номера правят: мобильный хранится сразу, остальное ждёт в `telDraft`; цепочка ID сдвигается на фиксации.
    public func setMyPhone(_ stored: String) {
        guard TelFormat.opensPlanner(stored, country: telCountry) else { telDraft = stored; return }
        if telSnap == nil { telSnap = ownPhone }
        telDraft = nil
        setMe("phone", .string(stored))
        persist()
    }

    /// Набрали и ушли: пустое поле стирает номер, не мобильный не принимается — возвращается прежний и его страна.
    private func settleMyDraft() {
        guard let draft = telDraft else { return }
        telDraft = nil
        if draft.isEmpty {
            if telSnap == nil { telSnap = ownPhone }
            setMe("phone", nil)
        } else if ownPhone.hasPrefix("+") {
            snapshot.extra["telCountry"] = .string(TelEntry(stored: ownPhone, home: telCountry).country.iso)
        }
        persist()
    }

    /// Фиксация номера: уход из поля, с экрана или в фон (веб `myTelCommit`). Настоящая
    /// смена сдвигает цепочку прежних ID и ставит отметку времени.
    /// Вопрос «сначала копия» перед сменой — итерация 31 (копия) и 12 (файл).
    /// `leaving: false` — человек ещё на экране: набранное остаётся в поле вместе с подсказкой.
    public func commitMyPhone(leaving: Bool = true) {
        if leaving { settleMyDraft() }
        let before = telSnap ?? ownPhone, after = ownPhone
        telSnap = after
        if snapshot.extra["telCountry"] == nil {
            Self.pinTelCountry(in: &snapshot, language: language)
            if snapshot.extra["telCountry"] != nil { persist() }
        }
        let iso = ISO8601DateFormatter().string(from: now())
        let r = MyIdChain.retire(storedIds, from: before, to: after, country: telCountry, at: iso)
        guard r.real else { return }
        setMe("ids", .array(r.list.map { .object(["was": .string($0.was), "at": .string($0.at)]) }))
        setMe("telAt", .string(iso))
        persist()
    }

    /// Крестик листа «Ваш номер»: поле и страна снова те, что были до листа, смены номера не было.
    func restoreMyPhone(_ was: String, country: JSONValue?) {
        telSnap = nil
        telDraft = nil
        guard was != ownPhone || country != snapshot.extra["telCountry"] else { return }
        setMe("phone", was.isEmpty ? nil : .string(was))
        snapshot.extra["telCountry"] = country
        persist()
    }

    /// Набранное в поле своего номера: страна и номер вместе.
    func takeMyNumber(_ e: TelEntry) {
        if e.country != telCountry { setTelCountry(e.country) }
        setMyPhone(e.pending ? e.stored : e.own)   // «+3» — ещё не пустое поле
    }

    /// Номер вписан в поле целиком; код другой страны переставляет и блок кода.
    public func typeMyNational(_ v: String) {
        var e = TelEntry(stored: "", home: telCountry)
        e.type(v)
        takeMyNumber(e)
    }

    /// Выбор страны: набранные цифры остаются и читаются по новой стране.
    public func pickTelCountry(_ c: TelCountry) {
        var e = TelEntry(stored: myPhone, home: telCountry)
        e.pick(c)
        setTelCountry(c)
        takeMyNumber(e)
    }

    /// Поля телефона: своя страна и слова.
    var telBook: TelBook { TelBook(country: telCountry, lexicon: lexicon) }

    /// Страна идёт за номером молча, когда ответ один по коду (веб `telCcFollow`).
    public func followCountryOfPhone() {
        let fit = TelFormat.countriesFitting(myPhone)
        guard !fit.isEmpty, !fit.contains(telCountry), Set(fit.map(\.cc)).count == 1 else { return }
        setTelCountry(fit[0])
    }
}
