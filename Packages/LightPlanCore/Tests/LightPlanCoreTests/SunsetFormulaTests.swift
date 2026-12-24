import Testing
import Foundation
@testable import LightPlanCore

/// Формула 31.3 (Алексей 23.12: «Ставим новую»), проверка — `docs/sunset_formula_2026-12-23.md` в Light_Plan.
struct SunsetFormulaTests {
    private let tomsk = Place(latitude: 56.46, longitude: 84.97, zone: ZoneID(fixedOffsetHours: 7))

    @Test("Томск 17.11.2026: над городом сплошь, у горизонта окно — 36, а не 0")
    func tomskEvening() {
        // Архив Open-Meteo, 10:00 UTC: над местом 100/85/100, низкие на 50/100/150 км — 33/0/0.
        #expect(SunsetScore.score(low: 100, horizon: 11, mid: 85, high: 100) == 36)
        #expect(SunsetScore.score(low: 100, mid: 85, high: 100) < 10, "без ответа о горизонте судим по облакам над местом")
        #expect(SunsetScore.webScore(low: 100, mid: 85, high: 100, humidity: 79) == 0)
    }

    @Test("Сплошные высокие облака слабее половинных, но не пустое небо; окно у горизонта балл не снижает никогда")
    func shape() {
        // Алексей 24.12: «Смягчай». 50 % — 78, 100 % — 58 («с цветом»), пусто — 33.
        #expect([0, 50, 100].map { SunsetScore.score(low: 0, mid: 0, high: $0) } == [33, 78, 58])
        // Томск 24.12, рассвет: высоких 91 %, аэрозоль 0,09 — «с цветом», а не «обещает быть красивым» (было 86; веб — 45).
        let dawn = SunsetScore.score(low: 0, mid: 0, high: 91, air: AirSample(aod: 0.09, dust: 0))
        #expect(dawn == 70 && SunsetScore.category(dawn) == .good)
        for low in stride(from: 0.0, through: 100, by: 10) {
            for horizon in stride(from: 0.0, through: 100, by: 10) {
                #expect(SunsetScore.score(low: low, horizon: horizon, mid: 45, high: 50) >= SunsetScore.score(low: low, mid: 45, high: 50))
            }
        }
    }

    /// Числа — независимым расчётом Python по таблице исследования (Томск, 17 ноября: азимут заката 235°).
    @Test("Точки: закат на юго-западе, рассвет на юго-востоке, 50/100/150 км")
    func points() {
        let p = HorizonPoints(place: tomsk, date: CivilDate(year: 2026, month: 11, day: 17))
        #expect(p.sunset.map(\.latitude) == [56.2, 55.9, 55.7] && p.sunset.map(\.longitude) == [84.3, 83.6, 83.0])
        #expect(p.sunrise.count == 3 && p.sunrise.allSatisfy { $0.latitude < 56.46 && $0.longitude > 84.97 })
    }

    @Test("Через 180° долгота не выходит за край; полярная ночь — точек нет")
    func edges() {
        let fiji = Place(latitude: -17.0, longitude: 179.9, zone: ZoneID(fixedOffsetHours: 12))
        let p = HorizonPoints(place: fiji, date: CivilDate(year: 2026, month: 12, day: 24))
        #expect(p.all.count == 6 && p.all.allSatisfy { (-180...180).contains($0.longitude) })
        #expect(p.sunrise.allSatisfy { $0.longitude < -178 })
        let tromso = Place(latitude: 69.65, longitude: 18.96, zone: ZoneID(fixedOffsetHours: 1))
        #expect(HorizonPoints(place: tromso, date: CivilDate(year: 2026, month: 12, day: 24)).all.isEmpty)
    }

    @Test("День: закат и рассвет берут каждый свой горизонт, цвет неба — за баллом")
    func day() throws {
        let date = CivilDate(year: 2026, month: 11, day: 17)
        let times = (0..<24).map { String(format: "2026-11-17T%02d:00", $0) }
        func row(_ v: Double) -> [Double] { Array(repeating: v, count: 24) }
        var h = HourlyWeather(time: times, cloud: row(100), cloudLow: row(100), cloudMid: row(85), cloudHigh: row(100),
                              humidity: row(60), temperature: row(0), windSpeed: row(1), precipitation: row(0),
                              weatherCode: Array(repeating: 3, count: 24))
        h.lowToSunset = Array(repeating: 11, count: 24)
        h.lowToSunrise = Array(repeating: 100, count: 24)
        let d = try #require(WeatherDay.buildDays(from: h, place: tomsk, time: .iau).days[date])
        #expect(d.sunset == 36 && d.quality == .plain)
        #expect(try #require(d.sunrise) < 10 && d.dawnQuality == .poor)
        #expect(try #require(SkyPalette(weather: d)).life > 0.1)
        #expect(try #require(SkyPalette(weather: d, event: .dawn)).life == 0)
    }
}
