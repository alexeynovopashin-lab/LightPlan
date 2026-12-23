import Foundation
import LightPlanCore

/// Last verified upstream check. A response may contain the same model run.
public struct WeatherReading<Value: Sendable>: Sendable {
    let value: Value
    var checkedAt: Date?
    var origin: WeatherOrigin = .direct
}

public typealias AirReadings = [CivilDate: [Int: AirSample]]

/// Прогноз погоды за протоколом: приложение говорит с Open-Meteo, тесты — со
/// сценарием (§ 4.6 плана; тот же приём, что `ReverseGeocoding`).
public protocol WeatherSource: Sendable {
    /// Часовой прогноз на 16 суток вперёд и 5 назад.
    func fetchHourly(at place: Place) async throws -> HourlyWeather
    /// Аэрозоль и пыль на 5 суток вперёд, разложенные по суткам и часам
    /// (веб `fetchAir` + сборка `airDay`).
    func fetchAir(at place: Place) async throws -> [CivilDate: [Int: AirSample]]
    func hourlyReading(at place: Place) async throws -> WeatherReading<HourlyWeather>
    func airReading(at place: Place) async throws -> WeatherReading<AirReadings>
}

public extension WeatherSource {
    func hourlyReading(at place: Place) async throws -> WeatherReading<HourlyWeather> {
        WeatherReading(value: try await fetchHourly(at: place))
    }
    func airReading(at place: Place) async throws -> WeatherReading<AirReadings> {
        WeatherReading(value: try await fetchAir(at: place))
    }
}

/// Сырой ответ Open-Meteo `/v1/forecast` — только имена полей, порт JSON без
/// перевода: перевод в `HourlyWeather` — прямое переложение полей, значения
/// не трогаются.
///
/// Час, которого у службы нет, приходит `null` (замер 16 октября 2026: для
/// Москвы и Крыма — индексы 502 и 503 из 504 по всем полям разом; для Томска
/// пустых нет). Ряды `[Double]` роняли весь ответ на первом `null`, и экран
/// говорил «Прогноз недоступен». Теперь ряды читаются с дырами, а
/// `toHourlyWeather` убирает такие часы из всех рядов сразу.
struct OpenMeteoHourlyResponse: Decodable {
    struct Hourly: Decodable {
        let time: [String]
        let cloud_cover: [Double?]
        let cloud_cover_low, cloud_cover_mid, cloud_cover_high: [Double?]?
        let relative_humidity_2m: [Double?]?
        let temperature_2m: [Double?]
        let wind_speed_10m: [Double?]
        let wind_direction_10m, wind_gusts_10m: [Double?]?
        let precipitation: [Double?]
        let weather_code: [Int?]
    }
    let hourly: Hourly
    /// Смещение местного времени ряда от GMT — одно на весь ответ. Нужно, чтобы свести его с точками у горизонта (31.3).
    let utc_offset_seconds: Int?
}

/// Низкие облака точек к закату и рассвету (31.3): Open-Meteo отвечает списком, по ответу на точку, время — GMT.
struct OpenMeteoHorizonResponse: Decodable {
    struct Hourly: Decodable {
        let time: [String]
        let cloud_cover_low: [Double?]
    }
    let hourly: Hourly
}

/// Среднее по точкам на каждый час GMT; часа нет хотя бы у одной точки — его нет вовсе.
struct HorizonLow: Sendable {
    var sunset: [String: Double] = [:]
    var sunrise: [String: Double] = [:]

    init(_ answers: [OpenMeteoHorizonResponse], points: HorizonPoints) throws {
        guard !answers.isEmpty, answers.count == points.all.count else { throw WeatherHTTPError.empty }
        func mean(_ part: ArraySlice<OpenMeteoHorizonResponse>) -> [String: Double] {
            guard let first = part.first else { return [:] }
            var out: [String: Double] = [:]
            for (i, time) in first.hourly.time.enumerated() {
                let values = part.compactMap { p -> Double? in
                    guard i < p.hourly.time.count, p.hourly.time[i] == time, i < p.hourly.cloud_cover_low.count else { return nil }
                    return p.hourly.cloud_cover_low[i]
                }
                if values.count == part.count { out[time] = values.reduce(0, +) / Double(values.count) }
            }
            return out
        }
        sunset = mean(answers.prefix(points.sunset.count))
        sunrise = mean(answers.dropFirst(points.sunset.count))
    }

    /// Час GMT для местного часа ряда; получасовые пояса — к ближайшему часу.
    static func utcKey(_ local: String, offset: Int) -> String? {
        guard let (date, hour) = WeatherDay.parse(local) else { return nil }
        let h = Int((Double(hour) - Double(offset) / 3600).rounded())
        let days = Int((Double(h) / 24).rounded(.down))
        let d = date.adding(days: days)
        return String(format: "%04d-%02d-%02dT%02d:00", d.year, d.month, d.day, h - days * 24)
    }

    func fill(_ w: inout HourlyWeather, offset: Int) {
        let keys = w.time.map { Self.utcKey($0, offset: offset) }
        w.lowToSunset = keys.map { $0.flatMap { sunset[$0] } }
        w.lowToSunrise = keys.map { $0.flatMap { sunrise[$0] } }
    }
}

extension OpenMeteoHourlyResponse.Hourly {
    /// Пустой час (`null` в любом из полученных рядов) в прогноз не попадает и
    /// числом не подменяется («без имитации», Алексей, 02.10): он уходит из
    /// всех рядов разом, ряды остаются одной длины на `time`. Хвост из пустых
    /// часов — это «прогноз до последнего полного часа»; дыра в середине —
    /// просто отсутствующий час, потребители ищут часы по строке времени.
    func toHourlyWeather() -> HourlyWeather {
        func has<T>(_ row: [T?]?, _ i: Int) -> Bool {
            guard let row else { return true }          // ряда нет вовсе — это не пустой час
            return i < row.count && row[i] != nil
        }
        let keep = time.indices.filter { i in
            has(cloud_cover, i) && has(temperature_2m, i) && has(wind_speed_10m, i)
                && has(precipitation, i) && has(weather_code, i)
                && has(cloud_cover_low, i) && has(cloud_cover_mid, i) && has(cloud_cover_high, i)
                && has(relative_humidity_2m, i) && has(wind_direction_10m, i) && has(wind_gusts_10m, i)
        }
        func pick<T>(_ row: [T?]) -> [T] { keep.map { row[$0]! } }
        func pick<T>(_ row: [T?]?) -> [T]? { row.map { pick($0) as [T] } }
        return HourlyWeather(time: keep.map { time[$0] }, cloud: pick(cloud_cover),
                             cloudLow: pick(cloud_cover_low), cloudMid: pick(cloud_cover_mid),
                             cloudHigh: pick(cloud_cover_high), humidity: pick(relative_humidity_2m),
                             temperature: pick(temperature_2m), windSpeed: pick(wind_speed_10m),
                             windDirection: pick(wind_direction_10m), windGusts: pick(wind_gusts_10m),
                             precipitation: pick(precipitation), weatherCode: pick(weather_code))
    }
}

/// Сырой ответ `air-quality-api` — та же логика, разложенная по суткам и часам.
struct OpenMeteoAirResponse: Decodable {
    struct Hourly: Decodable {
        let time: [String]
        // Часы, которых у службы нет, приходят `null` (замер 23 сентября 2026:
        // 4 из 120). `[Double]` ронял весь ответ, и дым выпадал из балла.
        let aerosol_optical_depth: [Double?]?
        let dust: [Double?]?
    }
    let hourly: Hourly
}

extension OpenMeteoAirResponse.Hourly {
    func byDay() -> [CivilDate: [Int: AirSample]] {
        var out: [CivilDate: [Int: AirSample]] = [:]
        for i in 0..<time.count {
            guard let (date, hour) = WeatherDay.parse(time[i]) else { continue }
            out[date, default: [:]][hour] = AirSample(aod: aerosol_optical_depth.flatMap { i < $0.count ? $0[i] : nil },
                                                      dust: dust.flatMap { i < $0.count ? $0[i] : nil })
        }
        return out
    }
}

/// Загрузка байтов по запросу — за протоколом, чтобы вид запроса (адрес,
/// заголовок ключа) проверялся без сети.
public protocol HTTPLoading: Sendable {
    func load(_ request: URLRequest) async throws -> Data
    func reading(_ request: URLRequest, ttl: TimeInterval) async throws -> WeatherReading<Data>
}

public extension HTTPLoading {
    func reading(_ request: URLRequest, ttl: TimeInterval) async throws -> WeatherReading<Data> {
        WeatherReading(value: try await load(request))
    }
}

public enum WeatherHTTPError: Error, Equatable { case status(Int), expired, empty }

/// Живая сеть. Ответ не из 2xx — сбой: тело ошибки (`403`, `502`, `429` прокси
/// или `400` Open-Meteo) прогнозом не является и разбираться не должно.
public struct URLSessionLoader: HTTPLoading {
    public init() {}
    public func load(_ request: URLRequest) async throws -> Data {
        try await reading(request, ttl: WeatherLifetime.standard.hourly).value
    }

    public func reading(_ request: URLRequest, ttl: TimeInterval) async throws -> WeatherReading<Data> {
        var request = request
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
        let sent = Date()
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw WeatherHTTPError.expired }
        let at = try Self.checkedAt(http, proxy: request.value(forHTTPHeaderField: "X-LP-Key") != nil,
                                    sent: sent, now: Date(), ttl: ttl)
        return WeatherReading(value: data, checkedAt: at)
    }

    static func checkedAt(_ http: HTTPURLResponse, proxy: Bool, sent: Date, now: Date, ttl: TimeInterval) throws -> Date {
        guard http.statusCode == 200 else { throw WeatherHTTPError.status(http.statusCode) }
        func header(_ name: String) -> String? {
            http.value(forHTTPHeaderField: name)?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        }
        let state = header("X-LP-Cache")
        guard (header("X-LP-Stale") ?? "0") == "0", state != "stale",
              !proxy || state == "miss" || state == "hit",
              let age = Double(header("Age") ?? "0"), age.isFinite, age >= 0 else { throw WeatherHTTPError.expired }
        var at = min(sent, now.addingTimeInterval(-age))
        if let raw = header("Date") {
            let format = DateFormatter()
            format.locale = Locale(identifier: "en_US_POSIX")
            format.dateFormat = "EEE, dd MMM yyyy HH:mm:ss z"
            if let date = format.date(from: raw) { at = min(at, date) }
        }
        if let stamp = header("X-LP-Fetched-At") {
            guard let ms = Int64(stamp), ms > 0 else { throw WeatherHTTPError.expired }
            let checked = Date(timeIntervalSince1970: Double(ms) / 1000)
            // Часы телефона чуть отстают от сервера — не повод бросать ответ: `min` не даст сроку вырасти.
            at = min(at, checked)
        } else if state == "hit" {
            // Legacy hits have no verifiable age. A miss made a new upstream request.
            throw WeatherHTTPError.expired
        }
        guard now.timeIntervalSince(at) < ttl else { throw WeatherHTTPError.expired }
        return at
    }
}

/// Open-Meteo — прогноз остаётся основным (docs/17 § 11, план § 4.6): ярусы
/// облаков и влажность по часам, 16 суток вперёд и 5 назад, без ключа и квоты,
/// одинаково на всех платформах. WeatherKit заводится за тем же протоколом,
/// но проверка на бесплатной команде невозможна (docs/17 §12, измерено
/// 19 сентября 2026: «Personal development teams … do not support the …
/// capability» — тот же отказ, что и у iCloud и Push).
///
/// Путь (28ж): `.direct` — сам Open-Meteo; `.proxy` — наша функция в Yandex
/// Cloud (`kind=forecast|air&lat=&lon=`, ключ в `X-LP-Key`). Форма ответа у
/// обоих одна, разбор общий. Какой путь пробовать и когда — решает
/// `RoutedWeatherSource`, не этот тип.
public struct OpenMeteoSource: WeatherSource {
    public enum Endpoint: Sendable, Equatable {
        case direct
        case proxy(URL, key: String)
    }

    /// Сколько ждать один ответ; дольше — сбой этого пути.
    static let requestTimeout: TimeInterval = 20

    private let hourlyVariables = "cloud_cover,cloud_cover_low,cloud_cover_mid,cloud_cover_high,"
        + "relative_humidity_2m,temperature_2m,wind_speed_10m,wind_direction_10m,wind_gusts_10m,"
        + "precipitation,weather_code"
    private let endpoint: Endpoint
    private let loader: any HTTPLoading

    /// Сколько ждать облака у горизонта после того, как сам прогноз уже пришёл. Не успели — балл по облакам над местом.
    static let horizonGrace: Duration = .seconds(2)

    public init(endpoint: Endpoint = .direct, loader: any HTTPLoading = URLSessionLoader()) {
        self.endpoint = endpoint
        self.loader = loader
    }

    static func horizonPoints(at place: Place, now: Date = Date()) -> HorizonPoints {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = .gmt   // для азимута день в день не важен
        let c = cal.dateComponents([.year, .month, .day], from: now)
        let day = CivilDate(year: c.year!, month: c.month!, day: c.day!)
        let middle = HorizonPoints(place: place, date: day.adding(days: 5))
        // У края полярного дня или ночи в середине окна заката может не быть, а сегодня он есть.
        return middle.all.isEmpty ? HorizonPoints(place: place, date: day) : middle
    }

    func horizonRequest(_ points: HorizonPoints) -> URLRequest {
        let lat = points.all.map { String(format: "%.1f", $0.latitude) }
        let lon = points.all.map { String(format: "%.1f", $0.longitude) }
        switch endpoint {
        case .direct:
            return Self.get("https://api.open-meteo.com/v1/forecast", [
                URLQueryItem(name: "latitude", value: lat.joined(separator: ",")),
                URLQueryItem(name: "longitude", value: lon.joined(separator: ",")),
                URLQueryItem(name: "hourly", value: "cloud_cover_low"),
                URLQueryItem(name: "forecast_days", value: "16"),
                URLQueryItem(name: "past_days", value: "5"),
                URLQueryItem(name: "timezone", value: "GMT"),
            ])
        case .proxy(let url, let key):
            var request = Self.get(url.absoluteString, [
                URLQueryItem(name: "kind", value: "horizon"),
                URLQueryItem(name: "lat", value: lat.joined(separator: ",")),
                URLQueryItem(name: "lon", value: lon.joined(separator: ",")),
            ])
            request.setValue(key, forHTTPHeaderField: "X-LP-Key")
            return request
        }
    }

    /// `nil` — точек нет, сеть или сервер не ответили: прогноз от этого не страдает.
    private func horizonReading(at place: Place) async -> WeatherReading<HorizonLow>? {
        let points = Self.horizonPoints(at: place)
        guard !points.all.isEmpty,
              let data = try? await loader.reading(horizonRequest(points), ttl: WeatherLifetime.standard.hourly),
              let answers = try? JSONDecoder().decode([OpenMeteoHorizonResponse].self, from: data.value),
              let low = try? HorizonLow(answers, points: points) else { return nil }
        return WeatherReading(value: low, checkedAt: data.checkedAt)
    }

    /// Ответ, если он успел за `horizonGrace`; опоздавший запрос отменяется.
    private static func soon(_ ask: Task<WeatherReading<HorizonLow>?, Never>) async -> WeatherReading<HorizonLow>? {
        await withTaskGroup(of: WeatherReading<HorizonLow>?.self) { group in
            group.addTask { await ask.value }
            group.addTask { try? await Task.sleep(for: horizonGrace); return nil }
            let first = await group.next() ?? nil
            ask.cancel()
            group.cancelAll()
            return first
        }
    }

    func hourlyRequest(at place: Place) -> URLRequest {
        switch endpoint {
        case .direct:
            return Self.get("https://api.open-meteo.com/v1/forecast", [
                URLQueryItem(name: "latitude", value: String(place.latitude)),
                URLQueryItem(name: "longitude", value: String(place.longitude)),
                URLQueryItem(name: "hourly", value: hourlyVariables),
                URLQueryItem(name: "forecast_days", value: "16"),
                URLQueryItem(name: "past_days", value: "5"),
                URLQueryItem(name: "timezone", value: "auto"),
                URLQueryItem(name: "windspeed_unit", value: "ms"),
            ])
        case .proxy(let url, let key):
            return Self.proxy(url, key: key, kind: "forecast", place: place)
        }
    }

    func airRequest(at place: Place) -> URLRequest {
        switch endpoint {
        case .direct:
            return Self.get("https://air-quality-api.open-meteo.com/v1/air-quality", [
                URLQueryItem(name: "latitude", value: String(place.latitude)),
                URLQueryItem(name: "longitude", value: String(place.longitude)),
                URLQueryItem(name: "hourly", value: "aerosol_optical_depth,dust"),
                URLQueryItem(name: "forecast_days", value: "5"),
                URLQueryItem(name: "timezone", value: "auto"),
            ])
        case .proxy(let url, let key):
            return Self.proxy(url, key: key, kind: "air", place: place)
        }
    }

    public func fetchHourly(at place: Place) async throws -> HourlyWeather {
        try await hourlyReading(at: place).value
    }

    public func fetchAir(at place: Place) async throws -> AirReadings {
        try await airReading(at: place).value
    }

    public func hourlyReading(at place: Place) async throws -> WeatherReading<HourlyWeather> {
        let ask = Task { await horizonReading(at: place) }
        defer { ask.cancel() }
        let data = try await loader.reading(hourlyRequest(at: place), ttl: WeatherLifetime.standard.hourly)
        let response = try JSONDecoder().decode(OpenMeteoHourlyResponse.self, from: data.value)
        let result = response.hourly
        if data.checkedAt != nil {
            // Never manufacture layers or humidity in a live forecast.
            guard result.cloud_cover_low != nil, result.cloud_cover_mid != nil,
                  result.cloud_cover_high != nil, result.relative_humidity_2m != nil,
                  result.wind_gusts_10m != nil else { throw WeatherHTTPError.empty }
        }
        var hourly = result.toHourlyWeather()
        try Self.checkCoverage(hourly.time, at: data.checkedAt, place: place)
        guard let offset = response.utc_offset_seconds, let low = await Self.soon(ask) else {
            return WeatherReading(value: hourly, checkedAt: data.checkedAt)
        }
        low.value.fill(&hourly, offset: offset)
        // Балл не свежее самой старой из двух частей.
        let at = [data.checkedAt, low.checkedAt].compactMap { $0 }.min()
        return WeatherReading(value: hourly, checkedAt: at)
    }

    public func airReading(at place: Place) async throws -> WeatherReading<AirReadings> {
        let data = try await loader.reading(airRequest(at: place), ttl: WeatherLifetime.standard.air)
        let result = try JSONDecoder().decode(OpenMeteoAirResponse.self, from: data.value).hourly
        try Self.checkCoverage(result.time, at: data.checkedAt, place: place)
        return WeatherReading(value: result.byDay(), checkedAt: data.checkedAt)
    }

    // Coverage is independent of the model issue time (not provided).
    private static func checkCoverage(_ times: [String], at stamp: Date?, place: Place) throws {
        guard let stamp else { return } // Undated local fixtures.
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: place.zone.identifier) ?? .gmt
        let c = cal.dateComponents([.year, .month, .day], from: stamp)
        let day = CivilDate(year: c.year!, month: c.month!, day: c.day!)
        guard times.contains(where: { WeatherDay.parse($0)?.date == day }) else { throw WeatherHTTPError.empty }
    }

    private static func get(_ base: String, _ items: [URLQueryItem]) -> URLRequest {
        var comps = URLComponents(string: base)!
        comps.queryItems = items
        var request = URLRequest(url: comps.url!)
        request.timeoutInterval = requestTimeout
        return request
    }

    /// Точка уходит на наш сервер с двумя знаками (~1 км): функция всё равно
    /// округляет до двух, а лишнее ей знать незачем.
    private static func proxy(_ url: URL, key: String, kind: String, place: Place) -> URLRequest {
        var request = get(url.absoluteString, [
            URLQueryItem(name: "kind", value: kind),
            URLQueryItem(name: "lat", value: String(format: "%.2f", place.latitude)),
            URLQueryItem(name: "lon", value: String(format: "%.2f", place.longitude)),
        ])
        request.setValue(key, forHTTPHeaderField: "X-LP-Key")
        return request
    }
}
