import Foundation
import Observation
import LightPlanCore

/// Прогноз для места: настоящий или никакого. Выдумки нет (слово Алексея
/// 02.10, 28ж): пока прогноза нет, экраны пишут об этом и показывают одну
/// астрономию.
///
/// Правила веба (`fetchWeather`, `fetchAir`, `wxTimer`), перенесённые как есть:
/// - место меняется — сеть спрашивается не на каждом кадре карты, а после
///   паузы (веб 500 мс: `clearTimeout` + `setTimeout`);
/// - тот же адрес уже настоящий — второй раз в сеть не идём (`WeatherFetcher`);
/// - ответ про место, откуда карту уже увели, не должен ничего менять — как у
///   `CurrentPlace`, сверка места, а не только отмена задачи.
///
/// Отличия от веба:
/// - погода и воздух там — два независимых глобальных кэша с ручной сверкой
///   ключа; здесь оба идут через `WeatherFetcher`, сверка одна;
/// - сбой не вечный (веб и первый натив молчали и больше не спрашивали): повтор
///   при возврате приложения на экран (`resume`) и по таймеру 3, 4, 5, 5… минут,
///   пока не удастся и прогноз, и воздух;
/// - воздух не ждёт прогноза: оба вопроса уходят вместе, сбой одного не мешает
///   другому;
/// - прогноз живёт час, воздух три (как у сервера): по истечении срока
///   скрываем истёкшую часть независимо от исхода нового запроса;
/// - сеть вернулась (`NetworkReachability`: была «нет», стала «есть») и прогноза
///   нет или он просрочен — спрашиваем сразу, мимо таймера;
/// - принудительная загрузка (`refreshNow`, тап по надписи погоды в шапке):
///   обходим кэш, прежний ответ виден только в пределах его срока.
///   И она, и возврат сети — не чаще раза в 10 секунд и не поверх
///   идущего запроса;
/// - ушли в другое место — прогноз прежнего места не остаётся: он не про это
///   место.
@MainActor
@Observable
public final class WeatherStore {
    /// Паузы между повторами: 3, 4, 5 минут, дальше — по пять (слово ТЗ 28ж).
    public static let retryDelays: [Duration] = [.seconds(180), .seconds(240), .seconds(300)]

    public private(set) var place: Place
    private var lastStatus: WeatherStatus = .loading
    public var status: WeatherStatus {
        if case .live = lastStatus, needsHourly { return .unavailable }
        return lastStatus
    }

    /// A persisted rating also depends on the optional air correction.
    public var forecastDeadline: Date? {
        guard !needsHourly, let hourlyAt else { return nil }
        let end = hourlyAt.addingTimeInterval(lifetime.hourly)
        guard !needsAir, !air.isEmpty, let airAt else { return end }
        return min(end, airAt.addingTimeInterval(lifetime.air))
    }

    public var onReconnect: (() -> Void)?
    private var expiryTask: Task<Void, Never>?
    /// Настоящий прогноз загружен и относится к текущему месту.
    public var isLive: Bool { if case .live = status { true } else { false } }

    private var real: [CivilDate: WeatherDay] = [:]
    private var hourlyByDay: [CivilDate: [Int: HourRecord]] = [:]
    private var air: [CivilDate: [Int: AirSample]] = [:]
    private var rawHourly: HourlyWeather?
    /// Когда получены показанные прогноз и воздух; `nil` — ничего нет.
    private var hourlyAt: Date?
    private var airAt: Date?

    private let fetcher: WeatherFetcher
    private let lifetime: WeatherLifetime
    private let now: @Sendable () -> Date
    private let debounce: Duration
    private let retryDelays: [Duration]
    private var refreshTask: Task<Void, Never>?
    private var retryTask: Task<Void, Never>?
    private var failures = 0
    /// Номер идущей попытки; `nil` — никто сейчас не спрашивает.
    private var activeAttempt: Int?
    private var attemptCounter = 0
    /// Паузы между «внеочередными» запросами (сеть вернулась, тап).
    private let forceInterval: TimeInterval
    private var lastForcedAt: Date?
    private var lastNetworkUp: Bool?
    private var networkTask: Task<Void, Never>?

    public init(place: Place, source: any WeatherSource, debounce: Duration = .milliseconds(500),
                retryDelays: [Duration] = WeatherStore.retryDelays,
                lifetime: WeatherLifetime = .standard, now: @escaping @Sendable () -> Date = { Date() },
                reachability: (any NetworkReachability)? = nil, forceInterval: TimeInterval = 10) {
        self.place = place
        self.forceInterval = forceInterval
        self.lifetime = lifetime
        self.now = now
        self.fetcher = WeatherFetcher(source: source, lifetime: lifetime, now: now)
        self.debounce = debounce
        self.retryDelays = retryDelays.isEmpty ? Self.retryDelays : retryDelays
        start(debounced: true)
        if let reachability { watch(reachability) }
    }

    /// Прогноз этого дня; `nil` — настоящего нет (ещё грузится, не удалось, день
    /// за окном 16 суток вперёд и 5 назад). Выдумка не подставляется.
    public func day(for date: CivilDate) -> WeatherDay? {
        guard !needsHourly else { return nil }
        if needsAir, !air.isEmpty, let rawHourly {
            return WeatherDay.buildDays(from: rawHourly, place: place, time: .iau).days[date]
        }
        return real[date]
    }

    /// Погода над окном Млечного Пути этой ночи; `nil` — нет ни прогноза на
    /// эти часы, ни окна вовсе (веб `mwSkyAt`).
    public func milkyWaySky(for date: CivilDate, window: MilkyWayWindow) -> MilkyWaySky? {
        guard !needsHourly else { return nil }
        return MilkyWaySky.over(date: date, window: window, hourly: hourlyByDay, air: needsAir ? [:] : air)
    }

    /// То же небо над отрезками минут этих суток (31.6б: часы съёмки «Звёзд» в форме).
    public func milkyWaySky(for date: CivilDate, spans: [ClosedRange<Minutes>]) -> MilkyWaySky? {
        guard !needsHourly else { return nil }
        return MilkyWaySky.over(date: date, spans: spans, hourly: hourlyByDay, air: needsAir ? [:] : air)
    }

    /// Аэрозоль и пыль в час `hour` этих суток; `nil` — на этот час данных
    /// нет (веб `airAt`). Экран «Свет» (итерация 19) зовёт это для строки
    /// «Воздух» — единственный, кроме `milkyWaySky`, читатель воздуха снаружи.
    public func airSample(for date: CivilDate, hour: Int) -> AirSample? {
        guard !needsAir else { return nil }
        return Weather.nearHour(air[date] ?? [:], hour)
    }

    /// Дождаться, пока первый вопрос о погоде решится (для тестов и для
    /// экранов, которым нужно закрыть спиннер). Повторы не ждёт.
    public func settled() async { await refreshTask?.value }

    /// Место сменилось: карту отпустили, выбрали закладку, набрали координаты.
    /// Тот же адрес до тысячной градуса — тот же прогноз, ничего не трогаем.
    public func move(to newPlace: Place) {
        let same = WeatherFetcher.key(for: newPlace) == WeatherFetcher.key(for: place)
        place = newPlace
        if same { rebuild(); return }
        expiryTask?.cancel()
        rawHourly = nil
        real = [:]
        hourlyByDay = [:]
        air = [:]
        hourlyAt = nil
        airAt = nil
        lastStatus = .loading
        failures = 0
        start(debounced: true)
    }

    /// Приложение вернулось на экран: если прогноза или воздуха всё ещё нет либо
    /// их срок прошёл и никто сейчас не спрашивает — спросить сразу, не дожидаясь
    /// таймера.
    public func resume() {
        dropExpired()
        guard needsHourly || needsAir, activeAttempt == nil else { return }
        failures = 0
        start(debounced: false)
    }

    /// Принудительная загрузка: спросить сейчас, срок кэша не смотрим. Не чаще
    /// раза в 10 секунд и не поверх идущего запроса; `false` — не началась. Старый
    /// прогноз на экране не трогаем; надпись «загружается» — только там, где
    /// сейчас «недоступно».
    @discardableResult
    public func refreshNow() -> Bool {
        guard activeAttempt == nil, forceWindowOpen else { return false }
        beginOutOfTurn(force: true)
        return true
    }

    // MARK: - Сеть

    private func watch(_ reachability: any NetworkReachability) {
        let stream = reachability.updates()
        networkTask = Task { [weak self] in
            for await up in stream {
                guard let self else { return }
                self.networkChanged(up: up)
            }
        }
    }

    /// Сеть появилась (после «нет» стало «есть») — если прогноза нет или он
    /// просрочен, спросить сразу. Первое значение потока — только точка отсчёта.
    private func networkChanged(up: Bool) {
        let was = lastNetworkUp
        lastNetworkUp = up
        guard up, was == false else { return }
        onReconnect?()
        guard needsHourly || needsAir, activeAttempt == nil, forceWindowOpen else { return }
        beginOutOfTurn(force: false)
    }

    private var forceWindowOpen: Bool { lastForcedAt.map { age(of: $0) >= forceInterval } ?? true }

    private func beginOutOfTurn(force: Bool) {
        lastForcedAt = now()
        failures = 0
        if status == .unavailable { lastStatus = .loading }
        start(debounced: false, force: force)
    }

    // MARK: - Вопрос и повторы

    private func age(of stamp: Date) -> TimeInterval { now().timeIntervalSince(stamp) }
    /// Ровно срок — уже старый (кэш `WeatherFetcher` считает так же).
    private var needsHourly: Bool { hourlyAt.map { !WeatherLifetime.valid($0, at: now(), ttl: lifetime.hourly) } ?? true }
    private var needsAir: Bool { airAt.map { !WeatherLifetime.valid($0, at: now(), ttl: lifetime.air) } ?? true }

    private var dueHourly: Bool { hourlyAt.map { WeatherLifetime.due($0, at: now(), ttl: lifetime.hourly) } ?? true }
    private var dueAir: Bool { airAt.map { WeatherLifetime.due($0, at: now(), ttl: lifetime.air) } ?? true }

    private func start(debounced: Bool, force: Bool = false) {
        refreshTask?.cancel()
        retryTask?.cancel()
        retryTask = nil
        let requested = place
        refreshTask = Task { [weak self, debounce] in
            if debounced {
                do { try await Task.sleep(for: debounce) } catch { return }   // отменено следующим move — новый вопрос уже назначен
            }
            await self?.attempt(for: requested, force: force)
        }
    }

    private func attempt(for requested: Place, force: Bool = false) async {
        attemptCounter += 1
        let mine = attemptCounter
        activeAttempt = mine
        defer { if activeAttempt == mine { activeAttempt = nil } }
        dropExpired()
        await withTaskGroup(of: Void.self) { group in
            group.addTask { await self.loadHourly(for: requested, force: force) }
            group.addTask { await self.loadAir(for: requested, force: force) }
        }
        guard !Task.isCancelled, sameSpot(requested) else { return }
        dropExpired()
        // Пришёл ответ, которому самому скоро срок (кэш прокси), — это пауза повтора, а не круг без остановки.
        if dueHourly || dueAir {
            scheduleRetry(for: requested)
        } else {
            failures = 0
            scheduleRefresh(for: requested)
        }
    }

    /// Всё свежо — следующий вопрос незадолго до ближайшего срока, чтобы прогноз не мигал.
    private func scheduleRefresh(for requested: Place) {
        let left = [hourlyAt.map { lifetime.hourly - WeatherLifetime.lead(lifetime.hourly) - age(of: $0) },
                    airAt.map { lifetime.air - WeatherLifetime.lead(lifetime.air) - age(of: $0) }]
            .compactMap { $0 }.min() ?? 0
        let delay = Duration.seconds(max(left, 0.001))
        retryTask = Task { [weak self] in
            do { try await Task.sleep(for: delay) } catch { return }
            await self?.attempt(for: requested)
        }
    }

    /// Independent of retry backoff and of either request hanging.
    private func scheduleExpiry() {
        expiryTask?.cancel()
        let deadlines = [hourlyAt?.addingTimeInterval(lifetime.hourly), airAt?.addingTimeInterval(lifetime.air)]
        guard let end = deadlines.compactMap({ $0 }).min() else { return }
        let delay = max(0.001, end.timeIntervalSince(now()))
        expiryTask = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(delay)) } catch { return }
            self?.dropExpired()
            self?.scheduleExpiry()
        }
    }

    private func dropExpired() {
        if hourlyAt != nil && needsHourly {
            dropHourly()
            lastStatus = .loading
        }
        if airAt != nil && needsAir { dropAir() }
    }

    private func dropHourly() {
        rawHourly = nil
        real = [:]
        hourlyByDay = [:]
        hourlyAt = nil
    }

    private func dropAir() {
        air = [:]
        airAt = nil
        rebuild()
    }

    private func scheduleRetry(for requested: Place) {
        var delay = retryDelays[min(failures, retryDelays.count - 1)]
        if !needsHourly, let hourlyAt { delay = min(delay, .seconds(max(0.001, lifetime.hourly - age(of: hourlyAt)))) }
        if !needsAir, let airAt { delay = min(delay, .seconds(max(0.001, lifetime.air - age(of: airAt)))) }
        failures += 1
        retryTask = Task { [weak self] in
            do { try await Task.sleep(for: delay) } catch { return }
            await self?.attempt(for: requested)
        }
    }

    private func sameSpot(_ requested: Place) -> Bool {
        WeatherFetcher.key(for: requested) == WeatherFetcher.key(for: place)
    }

    private func loadHourly(for requested: Place, force: Bool) async {
        guard force || dueHourly else { return }
        do {
            let got = try await fetcher.hourlyStamped(at: requested, force: force || hourlyAt != nil)
            guard !Task.isCancelled, sameSpot(requested) else { return }   // место уже другое — ответ не актуален
            rawHourly = got.value
            hourlyAt = got.at
            lastStatus = .live(got.origin)
            rebuild()
            scheduleExpiry()
        } catch {
            guard !Task.isCancelled, sameSpot(requested) else { return }
            if !needsHourly { return }
            dropHourly()
            lastStatus = .unavailable
        }
    }

    private func loadAir(for requested: Place, force: Bool) async {
        guard force || dueAir else { return }
        do {
            let got = try await fetcher.airStamped(at: requested, force: force || airAt != nil)
            guard !Task.isCancelled, sameSpot(requested) else { return }
            air = got.value
            airAt = got.at
            rebuild()
            scheduleExpiry()
        } catch {
            guard !Task.isCancelled, sameSpot(requested) else { return }
            if needsAir { dropAir() }
        }
    }

    private func rebuild() {
        guard let hourly = rawHourly else { return }
        let built = WeatherDay.buildDays(from: hourly, place: place, air: air, time: .iau)
        real = built.days
        hourlyByDay = built.hourly
    }
}
