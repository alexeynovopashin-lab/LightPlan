import Testing
import LightPlanCore
@testable import LightPlanDomain

/// 31.3б (Алексей 24.12: «Исправляй»): пожелания и тревоги судят по облакам, а не по баллу заката.
struct WeatherKindRulesTests {
    private func sky(_ k: WeatherKind, dawn: WeatherKind? = nil, atDawn: Bool = false) -> WishSky {
        // Балл и категория нарочно «отличные»: на пожелания о погоде они влиять не должны.
        WishSky(quality: .excellent, sunsetScore: 86, astroNight: true, moonLevel: 0, moonPercent: 0, moonFraction: 0.9,
                atDawn: atDawn, kind: k, dawnKind: dawn)
    }
    private func snap(_ k: WeatherKind?, _ score: Int? = 60, _ q: DayQuality = .good) -> SkySnap { SkySnap(quality: q, sunset: score, kind: k) }

    @Test("Пожелание сбывается погодой: таблица")
    func wishes() {
        let ok: [Wish: Set<WeatherKind>] = [.clear: [.clear], .cloudy: [.cloudy, .overcast], .fog: [.fog], .rain: [.rain, .snow]]
        for (w, good) in ok {
            for k in WeatherKind.allCases {
                let clash = WishCheck.check(w, sky: sky(k), city: false)
                #expect((clash == nil) == good.contains(k), "\(w) при \(k)")
                if let clash { #expect(clash.kind == k && clash.sky == nil) }
            }
        }
        #expect(WishCheck.check(.sunset, sky: sky(.overcast), city: false) == nil, "«Закат» — по баллу, как было")
        #expect(WishCheck.check(.clear, sky: sky(.clear, dawn: .cloudy, atDawn: true), city: false)?.kind == .cloudy, "утренняя — рассветом")
    }

    @Test("Тревога: соседнее слово — дрожь, через слово — новость, осадки и туман — всегда")
    func gaps() {
        #expect(WeatherShift.gap(snap(.clear), snap(.part)) == 0 && WeatherShift.gap(snap(.cloudy), snap(.overcast)) == 0)
        #expect(WeatherShift.gap(snap(.clear), snap(.cloudy)) == 2 && WeatherShift.gap(snap(.clear), snap(.overcast)) == 3)
        #expect(WeatherShift.gap(snap(.overcast), snap(.rain)) == 3 && WeatherShift.gap(snap(.snow), snap(.rain)) == 0)
        #expect(WeatherShift.gap(snap(.clear, 60, .good), snap(.clear, 45, .plain)) == 0, "балл дрогнул на 15 — не новость")
        #expect(WeatherShift.gap(snap(.clear, 80), snap(.clear, 40)) == 3, "балл рухнул — новость, как было")
    }

    @Test("Пришёл дождь — «испортился», хотя балл вырос; ушёл — «лучше»")
    func rainDecides() {
        let dry = snap(.cloudy, 40), wet = snap(.rain, 70)
        #expect(!WeatherShift.isUp(dry, wet) && WeatherShift.isUp(wet, dry))
        #expect(!WeatherShift.saysScore(dry, wet), "говорим о дожде, не о балле")
        #expect(WeatherShift.isUp(snap(.overcast, nil), snap(.clear, nil)) && !WeatherShift.isUp(snap(.clear, nil), snap(.overcast, nil)))
    }

    @Test("Отметка до 31.3б: без ложной тревоги, молча дописывается; настоящая перемена не теряется")
    func oldMemory() {
        let day = CivilDate(year: 2026, month: 12, day: 25)
        func pass(_ was: SkySnap, _ now: SkySnap) -> WeatherWatch.Pass {
            WeatherWatch.pass(items: [.init(id: "a", day: day, now: now)], alive: ["a"], seen: ["a": was], told: [:])
        }
        let quiet = pass(snap(nil), snap(.overcast))
        #expect(quiet.say.isEmpty && quiet.seed["a"]?.kind == .overcast)
        #expect(pass(snap(nil), snap(.rain, 60, .poor)).say.map(\.gap) == [3])
        #expect(!pass(snap(.clear), snap(.clear)).writes)
    }
}
