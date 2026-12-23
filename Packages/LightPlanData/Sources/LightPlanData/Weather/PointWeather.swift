import Foundation
import Observation
import LightPlanCore

/// Прогноз по точкам съёмки для карточки (веб `ptFetch`, итерация 26, шаг 3):
/// свой, отдельный от прогноза места приложения. Без него погода, свет «плохое
/// небо» и тревоги карточки говорили бы про город, где стоит «Свет», а не про
/// место съёмки (ошибка 6 веба в справке).
///
@MainActor
@Observable
public final class PointWeather {

    public enum State: Sendable, Equatable {
        case flying
        case empty
        case ready(days: [CivilDate: WeatherDay], hourly: [CivilDate: [Int: HourRecord]])
    }

    private var snapshots: [String: State] = [:]
    private var stamps: [String: Date] = [:]
    private let fetcher: WeatherFetcher
    private let lifetime: WeatherLifetime
    private let now: @Sendable () -> Date
    @ObservationIgnored private var jobs: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var timers: [String: Task<Void, Never>] = [:]

    /// Only open cards and forms should ask again. Background watches are one-shot.
    public var onExpiry: (() -> Void)?

    public init(source: any WeatherSource, lifetime: WeatherLifetime = .standard,
                now: @escaping @Sendable () -> Date = { Date() }) {
        self.lifetime = lifetime
        self.now = now
        self.fetcher = WeatherFetcher(source: source, lifetime: lifetime, now: now)
    }

    public static func key(_ p: Place) -> String { WeatherFetcher.key(for: p) }

    private func current(_ k: String) -> State? {
        if let at = stamps[k], !WeatherLifetime.valid(at, at: now(), ttl: lifetime.hourly) { return .empty }
        return snapshots[k]
    }

    public var states: [String: State] {
        Dictionary(uniqueKeysWithValues: snapshots.keys.map { ($0, current($0) ?? .empty) })
    }

    public func state(at p: Place) -> State? { current(Self.key(p)) }

    public func ask(_ p: Place) {
        let k = Self.key(p)
        var renewing = false
        if case .ready = current(k) {
            guard let at = stamps[k], WeatherLifetime.due(at, at: now(), ttl: lifetime.hourly) else { return }
            renewing = true
        }
        guard jobs[k] == nil else { return }
        if !renewing {
            timers[k]?.cancel()
            snapshots[k] = .flying
            stamps[k] = nil
        }
        jobs[k] = Task { [weak self, fetcher] in
            let got = try? await fetcher.hourlyStamped(at: p, force: renewing)
            guard let self else { return }
            jobs[k] = nil
            if let got, WeatherLifetime.valid(got.at, at: now(), ttl: lifetime.hourly) {
                let built = WeatherDay.buildDays(from: got.value, place: p, time: .iau)
                if !built.hourly.isEmpty {
                    stamps[k] = got.at
                    snapshots[k] = .ready(days: built.days, hourly: built.hourly)
                    let left = got.at.addingTimeInterval(lifetime.hourly).timeIntervalSince(now())
                    schedule(k, delay: left, renewAfter: left - WeatherLifetime.lead(lifetime.hourly))
                    return
                }
            }
            // Обновить заранее не вышло, а прежний ответ ещё годен — он остаётся до своего срока.
            if case .ready = current(k) { return }
            snapshots[k] = .empty
            schedule(k, delay: 180)
        }
    }

    /// `renewAfter` — когда напомнить открытым экранам спросить новое; прежний ответ при этом не трогаем.
    private func schedule(_ k: String, delay: TimeInterval, renewAfter: TimeInterval = 0) {
        timers[k]?.cancel()
        timers[k] = Task { [weak self] in
            var left = delay
            if renewAfter > 0 {
                do { try await Task.sleep(for: .seconds(renewAfter)) } catch { return }
                self?.onExpiry?()
                left -= renewAfter
            }
            do { try await Task.sleep(for: .seconds(max(0.001, left))) } catch { return }
            guard let self else { return }
            timers[k] = nil
            snapshots[k] = .empty
            stamps[k] = nil
            onExpiry?()
        }
    }

    public func refresh(_ places: [Place]) async {
        for p in places { ask(p) }
        let pending = places.compactMap { jobs[Self.key($0)] }
        for job in pending { await job.value }
    }

    public func settled() async {
        let pending = Array(jobs.values)
        for job in pending { await job.value }
    }
}
