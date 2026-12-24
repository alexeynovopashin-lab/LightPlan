import Testing
import Foundation
@testable import LightPlanCore

/// 31.3: знак и слово погоды — по облакам, а не по баллу заката.
struct WeatherLookTests {
    private func hour(_ cloud: Double, low: Double = 0, mid: Double = 0, high: Double = 0, code: Int = 3) -> HourRecord {
        HourRecord(cloud: cloud, code: code, temperature: 0, low: low, mid: mid, high: high, humidity: 60, windSpeed: 1,
                   windDirection: nil, windGusts: nil)
    }

    @Test("Облака часа: ясно, переменно, облачно, пасмурно; сплошные перистые — «облачно»")
    func hours() {
        #expect(hour(10, high: 10).look == .excellent && hour(24).look == .excellent)
        #expect(hour(25).look == .plain && hour(54).look == .plain)
        #expect(hour(55).look == .good && hour(91, high: 91).look == .good && hour(100, high: 100).look == .good)
        #expect(hour(100, low: 95).look == .poor && hour(100, mid: 100, high: 71).look == .poor)
    }

    @Test("Красивый балл под облаками — не «ясно», серый балл под чистым небом — не «пасмурно»")
    func scoreDoesNotNameTheWeather() {
        func day(_ q: DayQuality, _ h: HourRecord, precip: Precip? = nil) -> WeatherDay {
            WeatherDay(quality: q, cloud: 50, sunset: 86, layers: h, temperatureBase: 0, wind: 1, windDirection: nil, gust: 1,
                       trend: [], real: true, precip: precip, hours: [17: h])
        }
        let veil = day(.excellent, hour(91, high: 91))
        #expect(veil.look(.sunset) == .good && veil.look(at: 17 * 60) == .good && veil.cloud(at: 17 * 60) == 91)
        #expect(day(.plain, hour(0)).look(.sunset) == .excellent)
        #expect(day(.poor, hour(100, low: 100, code: 73), precip: .snow).look(.sunset) == .poor)
        #expect(day(.fog, hour(0, code: 45)).look(.sunset) == .fog)
        let mock = WeatherDay(quality: .plain, cloud: 60, sunset: nil, layers: nil, temperatureBase: 0, wind: 0, windDirection: nil,
                              gust: 0, trend: [], real: false)
        #expect(mock.look(.sunset) == .plain && mock.look(at: 600) == .plain && mock.cloud(at: 600) == 60)
    }
}
