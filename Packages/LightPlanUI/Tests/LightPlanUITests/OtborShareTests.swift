import Testing
import Foundation
@testable import LightPlanUI
import LightPlanCore
import LightPlanData
import LightPlanDomain

/// Обмен с Отбором через общую папку (31.16): настоящие файлы, приложение с одной стороны, запись Отбора руками с другой.
@MainActor
struct OtborShareTests {
    typealias X = OtborExchange

    private struct NoWeather: WeatherSource {
        struct Offline: Error {}
        func fetchHourly(at place: Place) async throws -> HourlyWeather { throw Offline() }
        func fetchAir(at place: Place) async throws -> [CivilDate: [Int: AirSample]] { throw Offline() }
    }
    private struct SilentGeocoder: ReverseGeocoding {
        func answer(for c: GeoCoordinate) async throws -> GeocodeAnswer {
            GeocodeAnswer(locality: nil, region: nil, country: nil, zoneIdentifier: nil)
        }
    }
    private struct NoCities: CityLookup { func cities(matching query: String) async throws -> [CityHit] { [] } }
    private final class NoLocator: DeviceLocating {
        var isAlreadyAuthorized: Bool { false }
        func currentFix() async -> DeviceFix { .unavailable }
    }

    private let dir: URL
    init() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("otbor-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    private func wedding() -> Session {
        var s = Session(id: "w", day: CivilDate(year: 2026, month: 12, day: 30), start: 480, end: 1560, genre: .wedding)
        s.persons = [Person(name: "Анна", phone: "+7 900 000-00-01")]
        return s
    }

    private func model(_ snap: Snapshot) -> AppModel {
        let now = ISO8601DateFormatter().date(from: "2026-12-30T12:00:00+07:00")!
        let app = AppModel(snapshot: snap, store: nil, language: "ru", zone: TimeZone(identifier: "Asia/Tomsk")!,
                           locator: NoLocator(), geocoder: SilentGeocoder(), cityLookup: NoCities(),
                           weatherSource: NoWeather(), now: { now })
        app.setTelCountry(TelCountry.of("RU")!)
        app.setMyPhone("+7 900 000-00-09")
        app.otbor = OtborShare(dir: dir)
        return app
    }

    private func settle(_ app: AppModel) async {
        app.syncOtbor()
        while let t = app.otborSync { await t.value; if app.otborSync == t { break } }
    }

    private func write(_ f: X.DeliveryFile) throws {
        try X.encoder().encode(f).write(to: dir.appendingPathComponent(X.deliveryFile), options: .atomic)
    }
    private func plan() -> X.PlanFile? {
        (try? Data(contentsOf: dir.appendingPathComponent(X.planFile))).flatMap { try? JSONDecoder().decode(X.PlanFile.self, from: $0) }
    }
    private func ready(_ app: AppModel, _ rev: Int, _ link: String?, state: String = "ready", owner: String? = nil) -> X.DeliveryFile {
        let id = owner ?? app.myAppId
        return X.DeliveryFile(ownerId: id, deliveries: [.init(revision: rev, updatedAt: "T", shootId: "w", ownerId: id, state: state, link: link)])
    }
    private func link(_ app: AppModel) -> String? { app.sessions.first { $0.id == "w" }?.deliveryLink }

    @Test func planGoesOutOnlyToTheSameOwner() async throws {
        var snap = Snapshot(); snap.sessions = [wedding()]
        let app = model(snap)
        await settle(app)
        #expect(plan() == X.PlanFile(ownerId: "id79000000009"))
        try write(X.DeliveryFile(ownerId: "id79000000008"))
        await settle(app)
        #expect(plan()?.plans.isEmpty == true)
        try write(X.DeliveryFile(ownerId: app.myAppId))
        await settle(app)
        #expect(plan()?.plans.first?.body.clientName == "Анна")
        #expect(plan()?.plans.first?.revision == 1)
    }

    @Test func linkComesChangesAndLeaves() async throws {
        var snap = Snapshot(); snap.sessions = [wedding()]
        let app = model(snap)
        try write(ready(app, 1, "https://a.example/1", owner: "id79000000008"))
        await settle(app)
        #expect(link(app) == nil)                       // чужой
        try write(ready(app, 1, "https://a.example/1"))
        await settle(app)
        #expect(link(app) == "https://a.example/1")
        #expect(app.sessions[0].delivered == false)     // «сдана» ставит человек
        app.setDeliveryLink("", for: "w")
        await settle(app)
        #expect(link(app) == nil)                       // та же правка второй раз не приходит
        try write(ready(app, 2, "https://a.example/2"))
        await settle(app)
        try write(ready(app, 3, nil, state: "culled"))
        await settle(app)
        #expect(link(app) == nil)                       // отозвана
    }

    @Test func withdrawalKeepsTheLinkPastedByHand() async throws {
        var snap = Snapshot(); snap.sessions = [wedding()]
        let app = model(snap)
        try write(ready(app, 1, "https://a.example/1"))
        await settle(app)
        app.setDeliveryLink("https://own.example/x", for: "w")
        try write(ready(app, 2, nil, state: "culled"))
        await settle(app)
        #expect(link(app) == "https://own.example/x")
    }

    @Test func brokenOrDamagedFilesAreNotOverwritten() async throws {
        var snap = Snapshot(); snap.sessions = [wedding()]
        let app = model(snap)
        try write(X.DeliveryFile(ownerId: app.myAppId))
        let url = dir.appendingPathComponent(X.planFile)
        try Data("мусор".utf8).write(to: url)
        await settle(app)
        #expect(try Data(contentsOf: url) == Data("мусор".utf8))
        try FileManager.default.removeItem(at: url)
        app.storeFrozen = true
        await settle(app)
        #expect(plan() == nil)
    }

    /// Выдуманные съёмки тестовых копий в Отбор не попадают; обмен — у основного приложения (Алексей 31.12).
    @Test func onlyTheMainAppExchanges() {
        #expect(OtborShare.allowed(bundleID: "Novopashin.LightPlan"))
        for id in ["Novopashin.LightPlan.slotA", "Novopashin.LightPlan.slotB", "Novopashin.LightPlan.Widget", nil] {
            #expect(!OtborShare.allowed(bundleID: id) && OtborShare.live(bundleID: id) == nil, "\(id ?? "nil")")
        }
    }

    /// Общий пример для обеих сторон: свадьба засева на 12 точек, телефоны выдуманные. `LP_WRITE_OTBOR=1` переписывает файл.
    @Test func sharedExampleIsWhatWeWrite() async throws {
        var snap = try #require(TestSeed.snapshot(now: ISO8601DateFormatter().date(from: "2026-12-30T12:00:00+07:00")!))
        snap.sessions = snap.sessions.filter { $0.id == "sd_today_wed" }
        snap.trashed = []
        snap.sessions[0].clientPhone = "+7 900 000-00-01"
        for i in snap.sessions[0].persons.indices { snap.sessions[0].persons[i].phone = "+7 900 000-00-0\(i + 1)" }
        snap.extra["zones"] = .object([ZoneEstimate.cacheKey(GeoCoordinate(latitude: 56.472, longitude: 84.97)): .string("Asia/Tomsk")])
        let app = model(snap)
        try write(X.DeliveryFile(ownerId: app.myAppId))
        await settle(app)
        let got = try #require(plan())
        #expect(got.plans.first?.body.stages.count == 12)
        #expect(got.plans.first?.body.zone == "Asia/Tomsk")
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../../../Fixtures/otbor_plan.json").standardized
        if ProcessInfo.processInfo.environment["LP_WRITE_OTBOR"] != nil { try X.encoder().encode(got).write(to: url) }
        #expect(try JSONDecoder().decode(X.PlanFile.self, from: Data(contentsOf: url)) == got)
    }
}
