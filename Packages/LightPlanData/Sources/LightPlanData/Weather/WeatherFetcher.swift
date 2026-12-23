import Foundation
import LightPlanCore

/// Maximum age of an upstream check, including any proxy cache time.
public struct WeatherLifetime: Sendable, Equatable {
    public var hourly: TimeInterval
    public var air: TimeInterval
    public init(hourly: TimeInterval = 3600, air: TimeInterval = 3 * 3600) {
        self.hourly = hourly
        self.air = air
    }

    /// Новый ответ спрашиваем за пять минут до конца срока (у коротких сроков — за 1/12):
    /// старый ещё годен и держится на экране, пока новый в пути.
    static func due(_ stamp: Date, at now: Date, ttl: TimeInterval) -> Bool {
        !valid(stamp, at: now, ttl: ttl - lead(ttl))
    }
    static func lead(_ ttl: TimeInterval) -> TimeInterval { min(300, ttl / 12) }

    static func valid(_ stamp: Date, at now: Date, ttl: TimeInterval) -> Bool {
        stamp <= now && now < stamp.addingTimeInterval(ttl)
    }

    public static let standard = WeatherLifetime()
}

/// Прогноз и воздух по месту — с кэшем, чтобы то же место дважды не шло в
/// сеть (веб `wxKey === key && wxLive`, `airKey === key`). Ключ — три знака
/// после запятой, как везде в продукте (`GeoCoordinate.nameKey`), но здесь
/// свой: слой Data не тянет `Place` в `LightPlanCore` ради строки.
/// Кэш с сроком: ответ старше срока (ровно срок — уже старый) не отдаётся,
/// спрашивается заново. Часы приходят снаружи.
/// Сбой в кэш не попадает: повтор дойдёт до сети.
public actor WeatherFetcher {
    private let source: any WeatherSource
    private let now: @Sendable () -> Date
    private let lifetime: WeatherLifetime
    private var hourlyCache: [String: (value: HourlyWeather, origin: WeatherOrigin, at: Date)] = [:]
    private var airCache: [String: (value: [CivilDate: [Int: AirSample]], at: Date)] = [:]

    public init(source: any WeatherSource, lifetime: WeatherLifetime = .standard,
                now: @escaping @Sendable () -> Date = { Date() }) {
        self.source = source
        self.lifetime = lifetime
        self.now = now
    }

    static func key(for place: Place) -> String {
        String(format: "%.3f,%.3f", place.latitude, place.longitude)
    }

    /// Часовой прогноз; тот же адрес и не старше срока — из кэша, без сети.
    public func hourly(at place: Place) async throws -> HourlyWeather {
        try await hourlyWithOrigin(at: place).0
    }

    /// То же и каким путём он получен (источник без путей — прямой).
    public func hourlyWithOrigin(at place: Place) async throws -> (HourlyWeather, WeatherOrigin) {
        let got = try await hourlyStamped(at: place)
        return (got.value, got.origin)
    }

    /// Время проверки у источника, включая возраст ответа на прокси.
    /// `force` — принудительная загрузка (тап по надписи): срок кэша не смотрим.
    public func hourlyStamped(at place: Place, force: Bool = false) async throws -> (value: HourlyWeather, origin: WeatherOrigin, at: Date) {
        let key = Self.key(for: place)
        if !force, let hit = hourlyCache[key], WeatherLifetime.valid(hit.at, at: now(), ttl: lifetime.hourly) { return hit }
        let sent = now()
        let fetched = try await source.hourlyReading(at: place)
        try Task.checkCancellation()
        let at = fetched.checkedAt ?? sent
        guard WeatherLifetime.valid(at, at: now(), ttl: lifetime.hourly) else { throw WeatherHTTPError.expired }
        guard !fetched.value.time.isEmpty else { throw WeatherHTTPError.empty }
        let got = (value: fetched.value, origin: fetched.origin, at: at)
        hourlyCache[key] = got
        return got
    }

    /// Воздух; тот же адрес и не старше срока — из кэша, без сети.
    public func air(at place: Place) async throws -> [CivilDate: [Int: AirSample]] {
        try await airStamped(at: place).value
    }

    public func airStamped(at place: Place, force: Bool = false) async throws -> (value: [CivilDate: [Int: AirSample]], at: Date) {
        let key = Self.key(for: place)
        if !force, let hit = airCache[key], WeatherLifetime.valid(hit.at, at: now(), ttl: lifetime.air) { return hit }
        let sent = now()
        let fetched = try await source.airReading(at: place)
        try Task.checkCancellation()
        let at = fetched.checkedAt ?? sent
        guard WeatherLifetime.valid(at, at: now(), ttl: lifetime.air) else { throw WeatherHTTPError.expired }
        let got = (value: fetched.value, at: at)
        airCache[key] = got
        return got
    }
}
