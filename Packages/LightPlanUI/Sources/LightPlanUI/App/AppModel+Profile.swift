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

    /// Номер владельца как хранится: строка, как её показали.
    public var myPhone: String {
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
    public var myAppId: String { TelFormat.appId(myPhone, country: telCountry) }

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

    /// Поле номера правят: хранится сразу, цепочка ID сдвигается на фиксации.
    public func setMyPhone(_ stored: String) {
        if telSnap == nil { telSnap = myPhone }
        setMe("phone", stored.isEmpty ? nil : .string(stored))
        persist()
    }

    /// Фиксация номера: уход из поля, с экрана или в фон (веб `myTelCommit`). Настоящая
    /// смена сдвигает цепочку прежних ID и ставит отметку времени.
    /// Вопрос «сначала копия» перед сменой — итерация 31 (копия) и 12 (файл).
    public func commitMyPhone() {
        let before = telSnap ?? myPhone, after = myPhone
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
        guard was != myPhone || country != snapshot.extra["telCountry"] else { return }
        setMe("phone", was.isEmpty ? nil : .string(was))
        snapshot.extra["telCountry"] = country
        persist()
    }

    /// Поле номера: национальная часть; вставка с кодом другой страны переставляет и блок кода.
    public func typeMyNational(_ v: String) {
        let r = TelFormat.natIn(v, country: telCountry)
        if let c = r.country { setTelCountry(c) }
        setMyPhone(TelFormat.join(national: r.national, country: r.country ?? telCountry))
        followCountryOfPhone()
    }

    /// Выбор в листе «Код страны»: цифры поля (без прежнего кода) остаются и переразбиваются по новой стране.
    /// Раньше брались все цифры с прежним кодом и снимался код той страны, где номер мобильный; номер, набранный
    /// при чужом «+7» до выбора своей страны, мобильным нигде не был, и «7» прилипала к нему (30ж.2).
    public func pickTelCountry(_ c: TelCountry) {
        let national = TelFormat.digits(TelFormat.national(of: myPhone, country: telCountry))
        setTelCountry(c)
        if !national.isEmpty { setMyPhone(TelFormat.join(national: national, country: c)) }
    }

    /// Страна идёт за номером молча, когда ответ один по коду (веб `telCcFollow`).
    public func followCountryOfPhone() {
        let fit = TelFormat.countriesFitting(myPhone)
        guard !fit.isEmpty, !fit.contains(telCountry), Set(fit.map(\.cc)).count == 1 else { return }
        setTelCountry(fit[0])
    }
}
