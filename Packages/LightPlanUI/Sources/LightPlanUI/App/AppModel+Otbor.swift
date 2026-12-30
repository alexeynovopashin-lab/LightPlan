import Foundation
import LightPlanCore
import LightPlanData
import LightPlanDomain

/// Общая папка Light Plan и Отбора на одном iPhone (31.16, до iCloud). Чужой файл только читается, свой пишется целиком.
/// Работа с диском идёт вне главного потока, по одной за раз.
actor OtborShare {
    private let dir: URL
    init(dir: URL) { self.dir = dir }

    /// Только у основного приложения (Алексей 31.12): съёмки тестовых «LP …» выдуманы, в Отборе им не место.
    static func allowed(bundleID: String?) -> Bool { bundleID == "Novopashin.LightPlan" }

    static func live(bundleID: String? = Bundle.main.bundleIdentifier) -> OtborShare? {
        #if os(iOS)
        guard allowed(bundleID: bundleID),
              let dir = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: OtborExchange.group)
        else { return nil }
        return OtborShare(dir: dir)
        #else
        return nil
        #endif
    }

    func delivery() -> OtborExchange.DeliveryFile? { read(OtborExchange.deliveryFile) }

    func plan() -> OtborExchange.PlanFile? { read(OtborExchange.planFile) }

    /// `true` — файл переписан. Свой файл есть, но не прочитался — не трогаем: иначе номера правок начались бы заново, и
    /// Отбор перестал бы их принимать.
    @discardableResult
    func publish(_ make: @Sendable (OtborExchange.PlanFile?) -> OtborExchange.PlanFile?) -> Bool {
        let url = dir.appendingPathComponent(OtborExchange.planFile)
        let old = plan()
        if old == nil, FileManager.default.fileExists(atPath: url.path) { return false }
        guard let new = make(old), new != old, let data = try? OtborExchange.encoder().encode(new) else { return false }
        return (try? data.write(to: url, options: .atomic)) != nil
    }

    private func read<T: Decodable>(_ name: String) -> T? {
        (try? Data(contentsOf: dir.appendingPathComponent(name))).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
    }
}

extension AppModel {
    /// Что помним о сдаче: последняя виденная правка съёмки и ссылка, которую поставил Отбор. Лежит в снимке, рядом с самой
    /// ссылкой: сохранились или потерялись они вместе.
    private struct OtborSeen: Equatable {
        var revision: Int
        var link: String?
    }

    private static let otborKey = "otborSeen"

    private var otborSeen: [String: OtborSeen] {
        guard case .object(let all)? = snapshot.extra[Self.otborKey] else { return [:] }
        return all.compactMapValues { v in
            guard case .object(let o) = v, case .number(let r)? = o["r"] else { return nil }
            var link: String?
            if case .string(let l)? = o["l"] { link = l }
            return OtborSeen(revision: Int(r), link: link)
        }
    }

    /// Прочитать сдачу и обновить план: при запуске, возврате на экран и каждой записи данных. Новая сверка сменяет
    /// незаконченную. Поверх повреждённых или только что восстановленных данных не работаем: их съёмкам верить нельзя.
    func syncOtbor() {
        guard let otbor, dataDamage == nil, !storeFrozen else { return }
        otborSync?.cancel()
        otborSync = Task { [weak self] in
            let file = await otbor.delivery()
            guard !Task.isCancelled, let self else { return }
            if self.takeOtborDelivery(file) { return }      // запись данных уже позвала сверку снова
            let theirs = file?.ownerId, id = self.myAppId, ids = Set(self.myPreviousIds.map(\.was))
            // Пока ID не совпал, съёмки даже не собираем.
            let shoots = OtborExchange.sameOwner(id, theirs) ? self.otborShoots() : []
            let deleted = Set(self.snapshot.trashed.map(\.record.id)), today = self.today
            let now = ISO8601DateFormatter().string(from: self.now())
            await otbor.publish {
                OtborExchange.merged(previous: $0, theirs: theirs, myId: id, myIds: ids, shoots: shoots, deleted: deleted,
                                     today: today, now: now)
            }
        }
    }

    func otborShoots() -> [OtborExchange.Shoot] {
        let words = PlannerWords(lexicon: lexicon, orgs: snapshot.orgs)
        let context = OtborExchange.Context(
            title: { self.calendarTitle(of: $0) },
            clientName: { words.clientName($0) },
            zone: { s in
                Stops.skyPoint(of: s, spots: self.snapshot.spots, studios: self.snapshot.studios)
                    .flatMap { self.place.zones.zone(at: GeoCoordinate(latitude: $0.latitude, longitude: $0.longitude)) }?.identifier
            },
            deadline: { Delivery.deadline(for: $0, setting: self.snapshot.delivery, prefs: self.snapshot.genrePrefs) })
        return snapshot.sessions.filter { $0.kind == .shoot }
            .map { OtborExchange.Shoot(id: $0.id, day: $0.day, body: OtborExchange.body(of: $0, context)) }
    }

    /// Готовая ссылка встаёт в карточку, отозванная уходит. Последнее действие фотографа сильнее: передал из Отбора —
    /// ссылка сменилась; вставил после этого свою руками — отзыв в Отборе её не тронет. `true` — данные изменились.
    @discardableResult
    func takeOtborDelivery(_ file: OtborExchange.DeliveryFile?) -> Bool {
        var seen = otborSeen
        let news = OtborExchange.news(file, myId: myAppId, seen: seen.mapValues(\.revision),
                                      known: Set(snapshot.sessions.filter { $0.kind == .shoot }.map(\.id)))
        guard !news.isEmpty else { return false }
        for d in news {
            guard let i = snapshot.sessions.firstIndex(where: { $0.id == d.shootId }) else { continue }
            let link = d.readyLink, now = snapshot.sessions[i].deliveryLink
            if link != nil || now == seen[d.shootId]?.link, now != link {
                snapshot.sessions[i].deliveryLink = link
                snapshot.sessions[i].modifiedAt = nowMs
            }
            seen[d.shootId] = OtborSeen(revision: d.revision, link: link)
        }
        snapshot.extra[Self.otborKey] = .object(seen.mapValues { s in
            var o: [String: JSONValue] = ["r": .number(Double(s.revision))]
            if let l = s.link { o["l"] = .string(l) }
            return .object(o)
        })
        persist()
        return true
    }
}
