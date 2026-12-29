import Testing
import Foundation
@testable import LightPlanDomain
import LightPlanCore

/// 31.15: ссылка на готовую съёмку — что считается ссылкой, как показана, какой чат берёт готовый текст, где хранится.
struct HandoverLinkTests {

    @Test func linkIsTakenFromWhatWasPasted() {
        #expect(HandoverLink.parse("https://disk.yandex.ru/d/AbC-1?x=1&y=2") == "https://disk.yandex.ru/d/AbC-1?x=1&y=2")
        #expect(HandoverLink.parse("  wfolio.pro/olga \n") == "https://wfolio.pro/olga")
        #expect(HandoverLink.parse("Ваши фото: https://wfolio.pro/olga. Спасибо!") == "https://wfolio.pro/olga")
        #expect(HandoverLink.parse("Пишите a@b.ru или сюда wfolio.pro/olga") == "https://wfolio.pro/olga")
        #expect(HandoverLink.parse("http://old.example.com/a") == "http://old.example.com/a")
    }

    @Test(arguments: ["", "   ", "Ольга", "a@b.ru", "+7 916 123-45-67", "12.5", "ftp://site.ru/a", "javascript://x.ru", "https://", "wfolio.", "готово. спасибо", "и/или потом", "24/7 на связи"])
    func notALink(_ raw: String) { #expect(HandoverLink.parse(raw) == nil) }

    @Test func shownWithoutScheme() {
        #expect(HandoverLink.shown("https://www.wfolio.pro/olga/") == "wfolio.pro/olga")
        #expect(HandoverLink.shown("https://olga.wfolio.pro") == "olga.wfolio.pro")
    }

    /// Ссылка с `&`, `?`, `#` и `+` доходит до чата целой.
    @Test func chatKeepsTheWholeText() throws {
        let text = "Готово: https://a.ru/d?x=1&y=2+3#z"
        for (raw, key) in [("https://t.me/olga_foto", "text"), ("https://t.me/+79161234567", "text"), ("https://wa.me/79161234567", "text")] {
            let u = try #require(HandoverLink.chat(URL(string: raw)!, text: text))
            #expect(u.absoluteString.hasPrefix(raw + "?"))
            #expect(URLComponents(url: u, resolvingAgainstBaseURL: false)?.queryItems == [URLQueryItem(name: key, value: text)])
        }
        let sms = try #require(HandoverLink.chat(URL(string: "sms:+79161234567")!, text: text))
        #expect(sms.absoluteString.hasPrefix("sms:+79161234567&body="))
        #expect(sms.absoluteString.components(separatedBy: "&body=").last?.removingPercentEncoding == text)
    }

    @Test(arguments: ["https://vk.me/olga", "https://ig.me/m/olga", "https://max.ru/u/abc"])
    func otherChatsTakeNoText(_ raw: String) { #expect(HandoverLink.chat(URL(string: raw)!, text: "x") == nil) }

    @Test func recordKeepsTheLinkAndCopyDoesNot() throws {
        var s = Session(id: "a", day: CivilDate(year: 2026, month: 12, day: 30), start: 600)
        #expect(!String(decoding: try JSONEncoder().encode(s), as: UTF8.self).contains("delvUrl"))
        s.deliveryLink = "https://wfolio.pro/olga"
        let back = try JSONDecoder().decode(Session.self, from: JSONEncoder().encode(s))
        #expect(back.deliveryLink == s.deliveryLink && back.extra.isEmpty)
        let next = Repeats.copy(s, id: "b", day: CivilDate(year: 2027, month: 1, day: 6), info: Repeat(group: "g", rule: .week, index: 2, count: 3),
                                blocks: Set(RepeatBlock.allCases), home: RepeatHome(town: "Томск", latitude: 56.48, longitude: 84.95))
        #expect(next.deliveryLink == nil)
    }
}
