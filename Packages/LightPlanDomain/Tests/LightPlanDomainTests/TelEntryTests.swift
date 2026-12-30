import Foundation
import Testing
@testable import LightPlanDomain

/// Общее правило номера: `Fixtures/phone_id.json` — копия `platform_hub:CONTRACTS/examples/phone_id.json`.
@Suite struct TelEntryTests {
    struct File: Decodable { let cases: [Case]; let picks: [Pick] }
    struct Case: Decodable { let country: String, typed: String, countryAfter: String, number: String?, id: String? }
    struct Pick: Decodable { let country: String, typed: String, pick: String, number: String, id: String }

    static let file: File = {
        var u = URL(fileURLWithPath: #filePath)
        for _ in 0..<5 { u.deleteLastPathComponent() }
        return try! JSONDecoder().decode(File.self, from: Data(contentsOf: u.appendingPathComponent("Fixtures/phone_id.json")))
    }()

    private func whole(_ s: String, _ c: TelCountry) -> TelEntry { var e = TelEntry(stored: "", home: c); e.type(s); return e }
    private func keyed(_ s: String, _ c: TelCountry) -> TelEntry { var e = TelEntry(stored: "", home: c); for k in s { e.append(String(k)) }; return e }
    private func number(_ e: TelEntry) -> String? { e.complete ? "+" + e.country.cc + e.national : nil }

    @Test func platformExamples() {
        #expect(Self.file.cases.count >= 30 && Self.file.picks.count >= 4)
        for x in Self.file.cases {
            for (how, e) in [("целиком", whole(x.typed, .of(x.country)!)), ("по цифре", keyed(x.typed, .of(x.country)!))] {
                #expect(e.country.iso == x.countryAfter && number(e) == x.number && (e.id.isEmpty ? nil : e.id) == x.id,
                        "\(x.country) «\(x.typed)» \(how): \(e.country.iso) \(number(e) ?? "—") \(e.id)")
            }
        }
        for x in Self.file.picks {
            var e = keyed(x.typed, .of(x.country)!)
            e.pick(.of(x.pick)!)
            #expect(e.country.iso == x.pick && number(e) == x.number && e.id == x.id, "\(x.country) «\(x.typed)» → \(x.pick): \(e)")
        }
    }

    /// Все страны × 10 своих: набор по цифре равен набору целиком, запись открывается той же, ключ не чужой.
    @Test func everyCountryTypedKeyByKey() {
        var bad: [String] = [], n = 0
        for home in ["RU", "KZ", "BY", "UZ", "GB", "DE", "IT", "ES", "US", "JP"].compactMap(TelCountry.of) {
            for c in TelCountry.all {
                for v in ["+" + c.cc + c.example, "00" + c.cc + c.example, c.cc + c.example, c.trunk + c.example, c.example] {
                    let a = whole(v, home), b = keyed(v, home)
                    n += 1
                    if a.stored != b.stored || a.country != b.country { bad.append("по цифре \(home.iso) \(v): \(a.stored) / \(b.stored)") }
                    let again = TelEntry(stored: a.stored, home: home)
                    if again.stored != a.stored || again.shown != a.shown { bad.append("открыть \(home.iso) \(v): \(a.stored) → \(again.stored)") }
                    if v.hasPrefix("+") || v.hasPrefix("00"), a.id != "id" + c.cc + c.example { bad.append("чужой \(home.iso) \(v): \(a.id)") }
                    if a.unfit, a.stored.hasPrefix("+") || !a.id.isEmpty { bad.append("приписан код \(home.iso) \(v): \(a.stored)") }
                }
            }
        }
        #expect(bad.isEmpty, "\(bad.count) из \(n): \(bad.prefix(12))")
    }

    @Test func typedAgainstTheSelectedCountry() {
        let ru = TelCountry.of("RU")!
        #expect(keyed("+", ru).shown == "+" && keyed("+3", ru).shown == "+3" && keyed("+3", ru).id.isEmpty)
        let es = keyed("+34", ru)
        #expect(es.country.iso == "ES" && es.shown.isEmpty && es.stored.isEmpty)
        #expect(keyed("+34612", ru).stored == "+34 612")
        let foreign = keyed("34612345678", ru)
        #expect(foreign.unfit && foreign.stored == "346 123-45-678" && foreign.fitting.map(\.iso).contains("ES"))
        #expect(keyed("900123", ru).stored == "900 123" && keyed("900123", ru).own == "+7 900 123")
        #expect(keyed("+7010000000".replacingOccurrences(of: "+", with: "+7"), ru).country.iso == "KZ")
        #expect(keyed("881234567", .of("UZ")!).id == "id998881234567", "8 — часть номера")
        #expect(keyed("+99900", ru).unfit)
    }

    @Test func eraseAndFixInTheMiddle() {
        let ru = TelCountry.of("RU")!
        for s in ["89000000001", "79000000001", "9000000001", "+79000000001"] {
            var e = keyed(s, ru), steps = 0
            #expect(e.shown == "900 000-00-01")
            while !e.shown.isEmpty, steps < 20 { e.backspace(); steps += 1 }
            #expect(e.stored.isEmpty && steps <= 11, "\(s): \(steps)")
            for k in "89000000002" { e.append(String(k)) }
            #expect(e.stored == "+7 900 000-00-02")
        }
        var e = TelEntry(stored: "+34 612 345 678", home: ru)
        e.put("612345679")
        #expect(e.country.iso == "ES" && e.stored == "+34 612 345 679")
        e.pick(ru)
        #expect(e.country == ru && !e.stored.hasPrefix("+"))
        // Записано раньше, как набрали.
        #expect(TelEntry(stored: "8 900 000-00-01", home: ru).stored == "+7 900 000-00-01")
        #expect(TelEntry(stored: "900 000-00-01", home: ru).stored == "+7 900 000-00-01")
    }
}
