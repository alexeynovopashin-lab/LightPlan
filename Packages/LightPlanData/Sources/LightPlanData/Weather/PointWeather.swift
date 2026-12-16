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
        if case .ready = state(at: p) { return }
        let k = Self.key(p)
        guard jobs[k] == nil else { return }
        timers[k]?.cancel()
        snapshots[k] = .flying
        stamps[k] = nil
        jobs[k] = Task { [weak self, fetcher] in
            let got = try? await fetcher.hourlyStamped(at: p)
            guard let self else { return }
            jobs[k] = nil
            if let got, WeatherLifetime.valid(got.at, at: now(), ttl: lifetime.hourly) {
                let built = WeatherDay.buildDays(from: got.value, place: p, time: .iau)
                if !built.hourly.isEmpty {
                    stamps[k] = got.at
                    snapshots[k] = .ready(days: built.days, hourly: built.hourly)
                    schedule(k, delay: got.at.addingTimeInterval(lifetime.hourly).timeIntervalSince(now()))
                    return
                }
            }
            snapshots[k] = .empty
            schedule(k, delay: 180)
        }
    }

    private func schedule(_ k: String, delay: TimeInterval) {
        timers[k] = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(max(0.001, delay))) } catch { return }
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
