import Testing
import Foundation
@testable import LightPlanData
@testable import LightPlanCore

/// 31.3: второй лёгкий запрос — низкие облака к закату и рассвету. Он не должен ни ронять, ни задерживать прогноз.
private let tomsk = Place(latitude: 56.46, longitude: 84.97, zone: ZoneID(fixedOffsetHours: 7))
private let base = """
{"utc_offset_seconds":25200,"hourly":{"time":["2026-11-17T06:00","2026-11-17T17:00"],"cloud_cover":[100,100],
"cloud_cover_low":[100,100],"cloud_cover_mid":[85,85],"cloud_cover_high":[100,100],"relative_humidity_2m":[79,79],
"temperature_2m":[0,0],"wind_speed_10m":[1,1],"wind_gusts_10m":[2,2],"precipitation":[0,0],"weather_code":[3,3]}}
"""

private struct TwoAnswers: HTTPLoading {
    let horizon: @Sendable () async throws -> Data
    func load(_ request: URLRequest) async throws -> Data {
        let q = request.url!.query!
        return q.contains("kind=horizon") || q.contains("timezone=GMT") ? try await horizon() : Data(base.utf8)
    }
}

/// Шесть точек, часы 23:00 GMT 16-го (06:00 в Томске) и 10:00 GMT 17-го (17:00).
private func answer(_ low: [[String]]) -> Data {
    Data(("[" + low.map { "{\"hourly\":{\"time\":[\"2026-11-16T23:00\",\"2026-11-17T10:00\"],\"cloud_cover_low\":[\($0.joined(separator: ","))]}}" }
        .joined(separator: ",") + "]").utf8)
}

struct HorizonWeatherTests {
    @Test("Среднее трёх точек попадает в свой местный час, закат и рассвет не путаются; пустой час остаётся пустым")
    func fills() async throws {
        let body = answer([["1", "33"], ["2", "0"], ["3", "0"], ["10", "90"], ["20", "null"], ["30", "90"]])
        for endpoint in [OpenMeteoSource.Endpoint.direct, .proxy(URL(string: "https://functions.example/abc")!, key: "k")] {
            let got = try await OpenMeteoSource(endpoint: endpoint, loader: TwoAnswers { body }).fetchHourly(at: tomsk)
            #expect(got.lowToSunset == [2, 11])
            #expect(got.lowToSunrise == [20, nil])
        }
    }

    @Test("Второй запрос упал или пришёл не тем — прогноз цел, горизонта нет")
    func failureIsHarmless() async throws {
        let answers: [Data?] = [nil, Data("{}".utf8), answer([["1", "2"]])]
        for body in answers {
            let got = try await OpenMeteoSource(loader: TwoAnswers {
                guard let body else { throw WeatherHTTPError.status(400) }
                return body
            }).fetchHourly(at: tomsk)
            #expect(got.time.count == 2 && got.lowToSunset == nil && got.lowToSunrise == nil)
        }
    }

    @Test("Второй запрос висит — прогноз приходит без него", .timeLimit(.minutes(1)))
    func slowIsHarmless() async throws {
        let got = try await OpenMeteoSource(loader: TwoAnswers { try await Task.sleep(for: .seconds(600)); return Data() }).fetchHourly(at: tomsk)
        #expect(got.time.count == 2 && got.lowToSunset == nil)
    }

    @Test("Запрос на сервер: шесть точек с одним знаком, ключ только в заголовке")
    func request() {
        let points = HorizonPoints(place: tomsk, date: CivilDate(year: 2026, month: 11, day: 17))
        let r = OpenMeteoSource(endpoint: .proxy(URL(string: "https://functions.example/abc")!, key: "SECRET")).horizonRequest(points)
        let q = URLComponents(url: r.url!, resolvingAgainstBaseURL: false)!.queryItems!
        #expect(q.first { $0.name == "kind" }?.value == "horizon")
        #expect(q.first { $0.name == "lat" }?.value?.split(separator: ",").count == 6)
        #expect(r.value(forHTTPHeaderField: "X-LP-Key") == "SECRET" && !r.url!.absoluteString.contains("SECRET"))
    }

    @Test("Часы GMT: сутки назад и вперёд, получасовой пояс")
    func keys() {
        #expect(HorizonLow.utcKey("2026-11-17T06:00", offset: 25200) == "2026-11-16T23:00")
        #expect(HorizonLow.utcKey("2026-12-31T20:00", offset: -18000) == "2027-01-01T01:00")
        #expect(HorizonLow.utcKey("2026-11-17T17:00", offset: 19800)?.hasPrefix("2026-11-17T1") == true)
    }
}
