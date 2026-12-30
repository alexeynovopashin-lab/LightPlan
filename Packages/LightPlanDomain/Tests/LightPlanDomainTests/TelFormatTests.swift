import Foundation
import Testing
import LightPlanDomain

/// Телефон сверяется с вебом строка в строку: `Fixtures/tel.json` собирает
/// `Tools/parity/tel.js` (`make tel`), вырезая разбор номера из `beta/index.html`.
@Suite struct TelFormatTests {
    struct Row: Decodable { let c: String, v: String, f: String, p: String, full: String, mob: Bool, id: String, real: Bool, fit: [String], nat: String, join: String, `in`: NatIn }
    struct NatIn: Decodable { let cc: String?, nat: String }
    struct File: Decodable { let rows: [Row] }

    static let rows: [Row] = {
        var u = URL(fileURLWithPath: #filePath)
        for _ in 0..<5 { u.deleteLastPathComponent() }
        let url = u.appendingPathComponent("Fixtures/tel.json")
        do { return try JSONDecoder().decode(File.self, from: Data(contentsOf: url)).rows }
        catch { fatalError("нет \(url.path): \(error). Собрать: make tel") }
    }()

    static let webIsos = Set(TelCountry.web.map(\.iso))

    @Test func matchesWebOnEveryRow() {
        var bad: [String] = []
        for r in Self.rows {
            let sp = TelCountry.of(r.c)!
            let f = TelFormat.format(r.v, country: sp), p = TelFormat.format(r.v, country: sp, pasted: true)
            let full = TelFormat.full(r.v, country: sp), mob = TelFormat.isMobile(r.v, country: sp)
            let id = TelFormat.appId(r.v, country: sp)
            // Веб знает 27 стран: с «+» полная таблица прибавляет к его ответу соседей по коду (+44 7911… — ещё и Гернси).
            let fit = TelFormat.countriesFitting(r.v).map(\.iso).filter(Self.webIsos.contains), nat = TelFormat.national(of: r.v, country: sp)
            let join = TelFormat.join(national: r.v, country: sp), real = TelFormat.isReal(r.v, country: sp)
            let nin = TelFormat.natIn(r.v, country: sp)
            // 30и.12, намеренно не как веб: одна голова («8») в пустом поле пропадает сразу (веб оставляет «8»).
            let loneTrunk = !sp.trunk.isEmpty && TelFormat.digits(r.v) == sp.trunk && !r.v.contains("+") && nin.national.isEmpty
            if fit != r.fit || nat != r.nat || join != r.join || real != r.real
                || (!loneTrunk && (nin.national != r.in.nat || nin.country?.iso != r.in.cc)) {
                bad.append("\(r.c) «\(r.v)» nat: web fit=\(r.fit) nat=\(r.nat) join=\(r.join) real=\(r.real) in=\(r.in) swift fit=\(fit) nat=\(nat) join=\(join) real=\(real) in=\(nin)")
            }
            if f != r.f || p != r.p || full != r.full || mob != r.mob || id != r.id {
                bad.append("\(r.c) «\(r.v)»: web \(r.f)|\(r.p)|\(r.full)|\(r.mob)|\(r.id) swift \(f)|\(p)|\(full)|\(mob)|\(id)")
            }
        }
        #expect(bad.isEmpty, "\(bad.count) из \(Self.rows.count): \(bad.prefix(8))")
    }

    @Test func idChain() {
        let ru = TelCountry.of("RU")!
        var (l, real) = MyIdChain.retire([], from: "8 916 111-11-11", to: "8 916 222-22-22", country: ru, at: "t1")
        #expect(real && l.map(\.was) == ["id79161111111"])
        (l, real) = MyIdChain.retire(l, from: "8 916 222-22-22", to: "8 916 333-33-33", country: ru, at: "t2")
        #expect(l.map(\.was) == ["id79161111111", "id79162222222"])
        // Вернулись к прежнему: цепочка срезается, кольца нет
        (l, real) = MyIdChain.retire(l, from: "8 916 333-33-33", to: "+7 916 111-11-11", country: ru, at: "t3")
        #expect(real && l.isEmpty)
        // Пустое поле и тот же номер иначе — не смена
        #expect(!MyIdChain.retire([], from: "8 916 111-11-11", to: "", country: ru, at: "t").real)
        #expect(!MyIdChain.retire([], from: "8 916 111-11-11", to: "+7 916 111-11-11", country: ru, at: "t").real)
        // Городской прежний номер: смена настоящая, хранить нечего
        let city = MyIdChain.retire([], from: "8 495 123-45-67", to: "8 916 111-11-11", country: ru, at: "t")
        #expect(city.real && city.list.isEmpty)
    }

    /// Что считается номером для планировщика (30ж.1): только тот, из которого получается ID приложения.
    @Test func opensPlannerOnlyWithAnIdNumber() {
        let ru = TelCountry.of("RU")!, kz = TelCountry.of("KZ")!, gb = TelCountry.of("GB")!
        for good in ["+7 900 000-00-00", "8 900 000-00-00", "900 000-00-00", "79000000000"] {
            #expect(TelFormat.opensPlanner(good, country: ru), "\(good)")
        }
        #expect(TelFormat.opensPlanner("+44 7911 000000", country: gb))
        #expect(TelFormat.opensPlanner("+7 700 000-00-00", country: kz))
        #expect(!TelFormat.opensPlanner("", country: ru))
        #expect(!TelFormat.opensPlanner("+7 90", country: ru), "обрывок")
        #expect(!TelFormat.opensPlanner("+7 900 000-00", country: ru), "не хватает цифр")
        #expect(!TelFormat.opensPlanner("+7 495 000-00-00", country: ru), "городской")
        #expect(!TelFormat.opensPlanner("+12", country: ru), "чужой код и две цифры: ID вышел бы, а это не номер")
        #expect(TelFormat.isComplete("+7 495 000-00-00", country: ru))
        #expect(!TelFormat.isComplete("+7 495 000", country: ru))
        #expect(!TelFormat.isComplete("", country: ru))
    }

    @Test func countriesCount() { #expect(TelCountry.web.count == 27 && TelCountry.all.count == 244) }

    /// Набор по одной цифре — так же отдаёт номер автозаполнение iOS.
    private func byDigit(_ s: String, _ sp: TelCountry) -> String {
        s.reduce("") { TelFormat.card($0 + String($1), country: sp) }
    }

    @Test func cardNumberAlwaysGetsTheCountryCode() {
        let ru = TelCountry.of("RU")!
        for v in ["89005550123", "79005550123", "+79005550123", "9005550123", "8 (900) 555-01-23", "+7 8 900 555 01 23", "0079005550123"] {
            #expect(TelFormat.card(v, country: ru) == "+7 900 555-01-23", "разом \(v)")
            #expect(byDigit(v, ru) == "+7 900 555-01-23", "по цифре \(v)")
            #expect(TelFormat.full(byDigit(v, ru), country: ru) == "79005550123")
        }
        // Городские: голова решается на последней цифре, цифры не съезжают.
        for v in ["84950000000", "74950000000", "4950000000"] { #expect(byDigit(v, ru) == "+7 495 000-00-00", "\(v)") }
        #expect(byDigit("88120000000", ru) == "+7 812 000-00-00")
        #expect(byDigit("88000000000", ru) == "+7 800 000-00-00")
        // «812…» без кода неотличим от недописанного «8 12…»: в поле ждёт, но ключ и показ верные.
        #expect(TelFormat.digits(byDigit("8120000000", ru)) == "8120000000")
        #expect(TelFormat.shown(byDigit("8120000000", ru), country: ru) == "+7 812 000-00-00")
    }

    /// Каждая страна: свой мобильный с местным префиксом, с кодом и без ничего, по цифре и разом — один номер.
    @Test func cardNumberInEveryCountry() {
        var bad: [String] = []
        for sp in TelCountry.all {
            let want = "+" + sp.cc + sp.example
            for v in [sp.trunk + sp.example, want] {
                for got in [TelFormat.card(v, country: sp), byDigit(v, sp)] where "+" + TelFormat.full(got, country: sp) != want {
                    bad.append("\(sp.iso) \(v) → \(got)")
                }
            }
        }
        #expect(bad.isEmpty, "\(bad.count): \(bad.prefix(12))")
        let kz = TelCountry.of("KZ")!
        for v in ["87010000000", "77010000000"] { #expect(byDigit(v, kz) == "+7 701 000-00-00") }
        #expect(TelFormat.shown(byDigit("7010000000", kz), country: kz) == "+7 701 000-00-00")
    }

    @Test func cardNumberCanBeErased() {
        let ru = TelCountry.of("RU")!
        for start in ["+7 900 555-01-23", "8 900 555-01-23", "8 495 000-00-00", "79005550123"] {
            var t = start, steps = 0
            while !t.isEmpty, steps < 40 { t = TelFormat.card(String(t.dropLast()), country: ru); steps += 1 }
            #expect(t.isEmpty, "\(start) не стирается: «\(t)»")
        }
    }

    @Test func shownKeepsWhatIsNotAFullNumber() {
        let ru = TelCountry.of("RU")!
        #expect(TelFormat.shown("8 900 555-01-23", country: ru) == "+7 900 555-01-23")
        #expect(TelFormat.shown("900 555-01-23", country: ru) == "+7 900 555-01-23")
        #expect(TelFormat.shown("+375 29 000-00-00", country: ru) == "+375 29 000-00-00")
        for v in ["", "112", "+"] { #expect(TelFormat.shown(v, country: ru) == v) }
        // Разобранное один раз второй раз не меняется: поле показывает то же, что записано.
        for v in ["8", "89", "7900555012", "8495000000", "+7", "+7 900 555-01-23", "112"] {
            let once = TelFormat.card(v, country: ru)
            #expect(TelFormat.card(once, country: ru) == once, "\(v)")
        }
    }
}
