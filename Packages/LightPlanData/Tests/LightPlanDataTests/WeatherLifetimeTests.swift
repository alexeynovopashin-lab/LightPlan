import Testing
import Foundation
@testable import LightPlanData
@testable import LightPlanCore

/// Часы, которыми тест двигает «сейчас» сам; сеть не нужна.
private final class Clock: @unchecked Sendable {
    private let lock = NSLock()
    private var t: Date
    init() { t = Date(timeIntervalSince1970: 1_000_000_000) }
    var date: Date { lock.lock(); defer { lock.unlock() }; return t }
    func advance(_ seconds: TimeInterval) { lock.lock(); t = t.addingTimeInterval(seconds); lock.unlock() }
    var now: @Sendable () -> Date { { [self] in date } }
}

/// Источник с выключателем, счётчиками вопросов и «ответом в пути».
/// Облачность = широта + `bump`: по ней видно, какой ответ показан.
private actor Source: WeatherSource {
    struct Down: Error {}
    private(set) var hourlyCalls = 0
    private(set) var airCalls = 0
    private var hourlyUp = true
    private var airUp = true
    private var bump = 0.0
    private var held = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func set(hourly: Bool? = nil, air: Bool? = nil, bump: Double? = nil) {
        if let hourly { hourlyUp = hourly }
        if let air { airUp = air }
        if let bump { self.bump = bump }
    }
    func hold() { held = true }
    func release() { held = false; waiters.forEach { $0.resume() }; waiters = [] }

    func fetchHourly(at place: Place) async throws -> HourlyWeather {
        hourlyCalls += 1
        if held { await withCheckedContinuation { waiters.append($0) } }
        guard hourlyUp else { throw Down() }
        let time = (0..<24).map { "2026-06-10T" + String(format: "%02d", $0) + ":00" }
        return HourlyWeather(time: time, cloud: Array(repeating: place.latitude + bump, count: 24),
                             temperature: Array(repeating: 10, count: 24), windSpeed: Array(repeating: 2, count: 24),
                             precipitation: Array(repeating: 0, count: 24), weatherCode: Array(repeating: 0, count: 24))
    }

    func fetchAir(at place: Place) async throws -> [CivilDate: [Int: AirSample]] {
        airCalls += 1
        guard airUp else { throw Down() }
        let d = CivilDate(year: 2026, month: 6, day: 10)
        return [d: Dictionary(uniqueKeysWithValues: (0..<24).map { ($0, AirSample(aod: 0.5, dust: 0)) })]
    }
}

private let june10 = CivilDate(year: 2026, month: 6, day: 10)
private let a = Place(latitude: 20, longitude: 30, zone: ZoneID(fixedOffsetHours: 3))
private let b = Place(latitude: 40, longitude: 50, zone: ZoneID(fixedOffsetHours: 3))
private let hour = 3600.0

@MainActor private func until(_ cond: () async -> Bool) async -> Bool {
    for _ in 0..<200 { if await cond() { return true }; try? await Task.sleep(for: .milliseconds(10)) }
    return false
}

@MainActor private func makeStore(_ source: Source, _ clock: Clock, place: Place = a) -> WeatherStore {
    WeatherStore(place: place, source: source, debounce: .zero, retryDelays: [.seconds(600)], now: clock.now)
}

struct WeatherFetcherLifetimeTests {

    @Test("Прогноз: за секунду до срока — из кэша, ровно в срок — заново")
    func hourlyExpiresExactlyAtTheLifetime() async throws {
        let source = Source(), clock = Clock()
        let fetcher = WeatherFetcher(source: source, now: clock.now)
        _ = try await fetcher.hourly(at: a)
        clock.advance(hour - 1)
        _ = try await fetcher.hourly(at: a)
        #expect(await source.hourlyCalls == 1, "за секунду до срока — кэш")
        clock.advance(1)
        _ = try await fetcher.hourly(at: a)
        #expect(await source.hourlyCalls == 2, "ровно срок — уже старый")
    }

    @Test("Воздух живёт три часа: на часе ещё кэш, за секунду до трёх — кэш, ровно три — заново")
    func airExpiresExactlyAtThreeHours() async throws {
        let source = Source(), clock = Clock()
        let fetcher = WeatherFetcher(source: source, now: clock.now)
        _ = try await fetcher.air(at: a)
        clock.advance(hour)
        _ = try await fetcher.air(at: a)
        clock.advance(2 * hour - 1)
        _ = try await fetcher.air(at: a)
        #expect(await source.airCalls == 1)
        clock.advance(1)
        _ = try await fetcher.air(at: a)
        #expect(await source.airCalls == 2)
    }

    @Test("Сбой при обновлении просроченного: кэш старого не отдаётся")
    func anExpiredEntryIsNotServedWhenTheRefreshFails() async throws {
        let source = Source(), clock = Clock()
        let fetcher = WeatherFetcher(source: source, now: clock.now)
        _ = try await fetcher.hourly(at: a)
        clock.advance(hour)
        await source.set(hourly: false)
        await #expect(throws: Source.Down.self) { _ = try await fetcher.hourly(at: a) }
    }
}

@MainActor
struct WeatherStoreLifetimeTests {

    @Test("Возврат на экран за секунду до срока ничего не спрашивает, ровно в срок — спрашивает и показывает новое")
    func returningBeforeAndAtTheLifetime() async {
        let source = Source(), clock = Clock()
        let store = makeStore(source, clock)
        await store.settled()
        #expect(store.day(for: june10)?.cloud == 20)
        clock.advance(hour - 1)
        store.resume(); await store.settled()
        #expect(await source.hourlyCalls == 1, "срок не прошёл — вопроса нет")
        await source.set(bump: 5)
        clock.advance(1)
        store.resume(); await store.settled()
        #expect(await source.hourlyCalls == 2)
        #expect(store.day(for: june10)?.cloud == 25)
        #expect(await source.airCalls == 1, "воздух живёт три часа — на часе его не трогаем")
    }

    @Test("Граница часа без запроса, затем медленное обновление и сбой")
    func deadlineWithoutResume() async {
        let source = Source(), clock = Clock()
        let store = makeStore(source, clock)
        await store.settled()
        clock.advance(hour - 1)
        #expect(store.day(for: june10)?.cloud == 20)
        clock.advance(1)
        #expect(store.day(for: june10) == nil)
        #expect(!store.isLive)
        await source.set(hourly: false)
        await source.hold()
        store.resume()
        _ = await until { await source.hourlyCalls == 2 }
        #expect(store.day(for: june10) == nil)
        await source.release()
        await store.settled()
        #expect(store.status == .unavailable)
        #expect(store.day(for: june10) == nil)
    }

    @Test("Точка съёмки теряет прогноз без запроса, сбой не продлевает срок")
    func openPointExpires() async {
        let source = Source(), clock = Clock()
        let points = PointWeather(source: source, now: clock.now)
        points.ask(a)
        await points.settled()
        clock.advance(hour - 1)
        if case .ready = points.state(at: a) {} else { Issue.record("too early") }
        clock.advance(1)
        #expect(points.state(at: a) == .empty)
        await source.set(hourly: false)
        await points.refresh([a])
        #expect(points.state(at: a) == .empty)
        await source.set(hourly: true, bump: 8)
        await points.refresh([a])
        guard case .ready(let days, _) = points.state(at: a) else { Issue.record("no recovery"); return }
        #expect(days[june10]?.cloud == 28)
        #expect(await source.hourlyCalls == 3)
    }

    @Test func timerDropsEvenWhenAirFailedAndRetryIsFarAway() async {
        let source = Source()
        await source.set(air: false)
        let store = WeatherStore(place: a, source: source, debounce: .zero,
                                 retryDelays: [.seconds(600)], lifetime: WeatherLifetime(hourly: 0.3))
        await store.settled()
        #expect(store.isLive)
        await source.hold()
        let expired = await until { store.day(for: june10) == nil }
        #expect(expired)
        await source.release()
    }

    @Test("После «недоступно» следующий успех возвращает прогноз")
    func recoveryAfterUnavailable() async {
        let source = Source(), clock = Clock()
        let store = makeStore(source, clock)
        await store.settled()
        await source.set(hourly: false)
        clock.advance(6 * hour)
        store.resume(); await store.settled()
        #expect(store.status == .unavailable)
        await source.set(hourly: true, bump: 3)
        store.resume(); await store.settled()
        #expect(store.status == .live(.direct))
        #expect(store.day(for: june10)?.cloud == 23)
    }

    @Test("Вернулись через шесть часов и больше: пока спрашиваем, старого на экране нет")
    func aVeryOldForecastIsNotShownWhileAsking() async {
        let source = Source(), clock = Clock()
        let store = makeStore(source, clock)
        await store.settled()
        clock.advance(10 * hour)
        await source.hold()
        store.resume()
        _ = await until { await source.hourlyCalls == 2 }
        #expect(store.day(for: june10) == nil)
        #expect(store.status == .loading)
        await source.release(); await store.settled()
        #expect(store.status == .live(.direct))
    }

    @Test("Воздух упал при обновлении: старый убран через три часа, прогноз цел")
    func staleAirIsDroppedAtThreeHours() async {
        let source = Source(), clock = Clock()
        let store = makeStore(source, clock)
        await store.settled()
        await source.set(hourly: true, air: false)
        clock.advance(3 * hour)
        store.resume(); await store.settled()
        #expect(store.airSample(for: june10, hour: 19) == nil, "три часа — воздух убран")
        clock.advance(3 * hour)
        store.resume(); await store.settled()
        #expect(store.airSample(for: june10, hour: 19) == nil, "шесть часов — воздух убран")
        #expect(store.isLive)
    }

    @Test("Смена места во время обновления: ответ про прежнее место не просачивается")
    func movingDuringARefreshShowsTheNewPlace() async {
        let source = Source(), clock = Clock()
        let store = makeStore(source, clock)
        await store.settled()
        clock.advance(hour)
        await source.set(bump: 5)
        await source.hold()
        store.resume()
        _ = await until { await source.hourlyCalls == 2 }
        store.move(to: b)
        #expect(store.day(for: june10) == nil)
        await source.release()
        let came = await until { store.isLive }
        #expect(came)
        #expect(store.place == b)
        #expect(store.day(for: june10)?.cloud == 45, "ответ про B (40 + 5), не про A (25)")
    }

    @Test("Таймер: без возврата на экран прогноз обновляется сам, когда истёк срок")
    func theTimerRefreshesWithoutReturning() async {
        let source = Source()
        let store = WeatherStore(place: a, source: source, debounce: .zero, retryDelays: [.seconds(600)],
                                 lifetime: WeatherLifetime(hourly: 0.1, air: 0.1))
        await store.settled()
        await source.set(bump: 5)
        let came = await until { store.day(for: june10)?.cloud == 25 }
        #expect(came, "таймер не обновил прогноз")
        #expect(await source.hourlyCalls >= 2)
    }

    @Test("Новый прогноз спрошен до конца срока: пока он в пути, прежний на экране")
    func renewalStartsBeforeExpiryWithoutABlink() async {
        let source = Source()
        let store = WeatherStore(place: a, source: source, debounce: .zero, retryDelays: [.seconds(600)],
                                 lifetime: WeatherLifetime(hourly: 6))
        await store.settled()
        await source.set(bump: 5)
        await source.hold()
        var asked = false
        for _ in 0..<700 where !asked { asked = await source.hourlyCalls == 2; try? await Task.sleep(for: .milliseconds(10)) }
        #expect(asked)
        #expect(store.day(for: june10)?.cloud == 20, "прежний прогноз не мигнул")
        #expect(store.isLive)
        await source.release()
        #expect(await until { store.day(for: june10)?.cloud == 25 })
    }

    @Test("Точка съёмки обновляется заранее: прежний прогноз на месте, сбой его не стирает")
    func pointRenewsBeforeExpiry() async {
        let source = Source(), clock = Clock()
        let points = PointWeather(source: source, now: clock.now)
        points.ask(a); await points.settled()
        clock.advance(hour - 301)
        points.ask(a); await points.settled()
        #expect(await source.hourlyCalls == 1, "рано — вопроса нет")
        clock.advance(1)
        await source.set(hourly: false)
        points.ask(a)
        if case .ready = points.state(at: a) {} else { Issue.record("мигнул") }
        await points.settled()
        #expect(await source.hourlyCalls == 2)
        if case .ready = points.state(at: a) {} else { Issue.record("сбой стёр годный прогноз") }
        await source.set(hourly: true, bump: 8)
        points.ask(a); await points.settled()
        clock.advance(300)
        guard case .ready(let days, _) = points.state(at: a) else { Issue.record("срок не продлён"); return }
        #expect(days[june10]?.cloud == 28)
    }

    @Test("Ответ с почти вышедшим сроком не запускает вопросы по кругу")
    func anAlmostExpiredAnswerDoesNotSpin() async {
        let clock = Clock()
        let proxy = CachedProxy(checked: clock.date)
        clock.advance(hour - 200)
        let store = WeatherStore(place: a, source: proxy, debounce: .zero, now: clock.now)
        await store.settled()
        try? await Task.sleep(for: .milliseconds(200))
        #expect(await proxy.source.hourlyCalls == 1)
        #expect(store.isLive)
    }

    @Test("Таймер не плодит вопросов, пока срок не истёк")
    func theTimerStaysQuietBeforeExpiry() async {
        let source = Source()
        let store = WeatherStore(place: a, source: source, debounce: .zero, retryDelays: [.seconds(600)])
        await store.settled()
        try? await Task.sleep(for: .milliseconds(200))
        let (h, air) = (await source.hourlyCalls, await source.airCalls)
        #expect(h == 1 && air == 1)
        _ = store
    }
}

struct WeatherHTTPFreshnessTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private func check(_ headers: [String: String], proxy: Bool = true, age: Double = 0,
                       ttl: Double = 3600) throws -> Date {
        let http = HTTPURLResponse(url: URL(string: "https://example.com")!, statusCode: 200,
                                   httpVersion: nil, headerFields: headers)!
        let t = now.addingTimeInterval(age)
        return try URLSessionLoader.checkedAt(http, proxy: proxy, sent: t, now: t, ttl: ttl)
    }

    @Test func staleAndUnknown200() {
        for headers in [["x-lp-stale": "1", "X-LP-Cache": "miss"], ["X-LP-Cache": "Stale"],
                        ["X-LP-Cache": "hit"], ["X-LP-Cache": "unknown"], [:]] {
            #expect(throws: WeatherHTTPError.expired) { try check(headers) }
        }
        #expect(throws: WeatherHTTPError.expired) { try check(["Age": "3600"], proxy: false) }
        #expect(throws: WeatherHTTPError.expired) {
            try check(["Date": "Sun, 06 Nov 1994 08:49:37 GMT"], proxy: false)
        }
    }

    @Test func cacheHitsNeverRestartLifetime() throws {
        let hit = ["X-LP-Cache": "hit", "X-LP-Fetched-At": "1800000000000"]
        #expect(try check(hit, age: 3599) == now)
        #expect(throws: WeatherHTTPError.expired) { try check(hit, age: 3600) }
        #expect(try check(hit, age: 10799, ttl: 10800) == now)
        #expect(throws: WeatherHTTPError.expired) { try check(hit, age: 10800, ttl: 10800) }
        #expect(try check(["X-LP-Cache": "miss"]) == now)
        #expect(try check(["X-LP-Cache": "miss", "X-LP-Fetched-At": "1800000005000"]) == now, "часы телефона отстают на 5 с")
        #expect(try check(["Age": "55"], proxy: false) == now.addingTimeInterval(-55))
    }
}

struct PartialForecastTests {
    @Test func nightOnlyIsNotFiftyPercentOrCalm() {
        let hours = HourlyWeather(time: ["2026-06-10T02:00", "2026-06-11T12:00"],
                                  cloud: [95, 0], temperature: [-1, 0], windSpeed: [8, 0],
                                  precipitation: [0, 0], weatherCode: [3, 0])
        let built = WeatherDay.buildDays(from: hours, place: a, time: .iau)
        #expect(built.hourly[june10]?[2]?.cloud == 95)
        #expect(built.days[june10] == nil)
        let next = built.days[june10.adding(days: 1)]
        #expect(next?.cloud == 0 && next?.wind == 0)
        #expect(next?.temperature(at: 720) == 0)
        #expect(next?.trend.isEmpty == true)
    }
}

private struct CachedProxy: WeatherSource {
    let checked: Date
    let source = Source()

    func fetchHourly(at p: Place) async throws -> HourlyWeather { try await source.fetchHourly(at: p) }
    func fetchAir(at p: Place) async throws -> AirReadings { try await source.fetchAir(at: p) }
    func hourlyReading(at p: Place) async throws -> WeatherReading<HourlyWeather> {
        WeatherReading(value: try await fetchHourly(at: p), checkedAt: checked)
    }
    func airReading(at p: Place) async throws -> WeatherReading<AirReadings> {
        WeatherReading(value: try await fetchAir(at: p), checkedAt: checked.addingTimeInterval(-2 * hour))
    }
}

@MainActor
struct RoutedExpiryTests {
    @Test func forced200ThroughRouterCannotRenewTheProxyStamp() async {
        let clock = Clock(), direct = Source()
        await direct.set(hourly: false, air: false)
        let proxy = CachedProxy(checked: clock.date)
        let route = RoutedWeatherSource(direct: direct, proxy: proxy)
        clock.advance(hour - 1)
        let store = WeatherStore(place: a, source: route, debounce: .zero, now: clock.now)
        await store.settled()
        #expect(store.status == .live(.proxy))
        #expect(store.airSample(for: june10, hour: 14)?.dust == 0)
        #expect(store.refreshNow())
        await store.settled()
        #expect(store.forecastDeadline == clock.date.addingTimeInterval(1))
        clock.advance(1)
        #expect(store.day(for: june10) == nil)
        #expect(store.airSample(for: june10, hour: 14) == nil)
        store.resume()
        await store.settled()
        #expect(store.status == .unavailable)
    }
}
