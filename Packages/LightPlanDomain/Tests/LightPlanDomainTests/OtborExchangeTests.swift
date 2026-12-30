import Testing
import Foundation
import LightPlanCore
@testable import LightPlanDomain

/// Обмен с Отбором (31.16): что уходит, кому и когда не уходит ничего.
struct OtborExchangeTests {
    typealias X = OtborExchange
    let me = "id70000000001", other = "id70000000002"
    let today = CivilDate(year: 2026, month: 12, day: 30)

    func body(_ title: String = "Свадьба") -> X.Body { var b = X.Body(); b.title = title; return b }
    func shoot(_ id: String, _ title: String = "Свадьба", day: CivilDate? = nil) -> X.Shoot { .init(id: id, day: day ?? today, body: body(title)) }
    func merged(_ old: X.PlanFile?, theirs: String?, me: String? = nil, was: Set<String> = [], _ shoots: [X.Shoot],
                deleted: Set<String> = [], now: String = "T") -> X.PlanFile? {
        X.merged(previous: old, theirs: theirs, myId: me ?? self.me, myIds: was, shoots: shoots, deleted: deleted, today: today, now: now)
    }
    func context(name: String = "", zone: String? = nil) -> X.Context {
        .init(title: { _ in "Т" }, clientName: { _ in name }, zone: { _ in zone }, deadline: { _ in nil })
    }

    @Test func nothingLeavesUntilIdsMatch() {
        for theirs in [nil, "", other] {
            #expect(merged(nil, theirs: theirs, [shoot("a")]) == X.PlanFile(ownerId: me))
        }
        #expect(merged(nil, theirs: "", me: "", [shoot("a")]) == nil)
        #expect(merged(nil, theirs: me, [shoot("a")])?.plans.map(\.shootId) == ["a"])
    }

    @Test func mismatchChangesOnlyTheHeader() {
        let old = merged(nil, theirs: me, [shoot("a")])!
        let new = merged(old, theirs: me, me: other, was: [me], [shoot("a", "Правка")])!
        #expect(new.ownerId == other)
        #expect(new.plans == old.plans)
        #expect(merged(old, theirs: me, me: "", [])!.ownerId == "")
        // Номер сменили и там: своя запись узнаётся по прежнему ID и переписывается под новым.
        let both = merged(new, theirs: other, me: other, was: [me], [shoot("a", "Правка")])!
        #expect(both.plans.map(\.ownerId) == [other])
        #expect(both.plans.map(\.revision) == [2])
    }

    @Test func anotherPersonsRecordsStay() {
        let theirs = merged(nil, theirs: me, [shoot("a"), shoot("b")])!
        let new = merged(theirs, theirs: other, me: other, [shoot("a", "Чужое"), shoot("c")], deleted: ["b"])!
        #expect(new.plans.filter { $0.ownerId == me } == theirs.plans)
        #expect(new.plans.filter { $0.ownerId == other }.map(\.shootId) == ["c"])
    }

    @Test func revisionGrowsOnlyWithAnEdit() {
        let a = merged(nil, theirs: me, [shoot("a")])!
        #expect(merged(a, theirs: me, [shoot("a")]) == a)
        #expect(merged(a, theirs: me, [shoot("a", "Другое")])!.plans[0].revision == 2)
    }

    @Test func onlyTheBinCancels() {
        let a = merged(nil, theirs: me, [shoot("a")])!
        #expect(merged(a, theirs: me, []) == a)     // приложение переставили, данных ещё нет
        let gone = merged(a, theirs: me, [], deleted: ["a"])!.plans[0]
        #expect(gone.body.cancelled && gone.body.title == nil && gone.body.people.isEmpty && gone.revision == 2)
        let back = merged(merged(a, theirs: me, [], deleted: ["a"]), theirs: me, [shoot("a")])!.plans[0]
        #expect(!back.body.cancelled && back.revision == 3)
    }

    /// Съёмки пробы 30.12 уходят из Отбора один раз; защита от переустановки остаётся (31.18).
    @Test func trialShootsAreCancelledOnce() throws {
        let night = "2026-12-30T12:00:00Z", first = "2026-12-30T18:48:20Z", later = "2027-01-02T09:00:00Z"
        var old = merged(nil, theirs: me, [shoot("проба1"), shoot("проба2")], now: night)!
        old.plans.append(.init(revision: 4, updatedAt: night, shootId: "чужая", ownerId: other, body: body()))
        let real = ["a", "b", "c"].map { shoot($0) }

        #expect(merged(old, theirs: me, [], now: later) == old, "данных нет: ничего не отменяем")
        #expect(merged(old, theirs: other, real, now: later)!.plans == old.plans, "ID разошлись")

        let new = merged(old, theirs: me, real, now: first)!
        let by = Dictionary(uniqueKeysWithValues: new.plans.map { ($0.shootId, $0) })
        for id in ["проба1", "проба2"] {
            let p = try #require(by[id])
            #expect(p.body == .gone && p.revision == 2 && p.updatedAt == first)
        }
        #expect(by["чужая"] == old.plans.last)
        for s in real { #expect(by[s.id]?.body == s.body && by[s.id]?.revision == 1) }

        #expect(merged(new, theirs: me, real, now: later) == new, "второй раз — без правок")
        // Настоящие съёмки записаны после пробы: пропали из приложения — в Отборе остаются.
        #expect(merged(new, theirs: me, [], now: later) == new)
        #expect(merged(new, theirs: me, [real[0]], now: later) == new)
    }

    @Test func aYearBackAndAllAhead() {
        let days = [-366, -365, 4000]
        let f = merged(nil, theirs: me, days.map { shoot("d\($0)", day: today.adding(days: $0)) })!
        #expect(Set(f.plans.map(\.shootId)) == ["d-365", "d4000"])
    }

    @Test func bodyKeepsTheRouteAndDropsWhatIsPrivate() throws {
        var s = Session(id: "a", day: today, start: 480, genre: .wedding)
        s.contact = "Ольга"; s.clientPhone = "+7 000 000-00-01"
        s.persons = [Person(name: "Ольга Тестова", phone: ""), Person(name: "", phone: "")]
        s.notes = "СЕКРЕТ"; s.brief = "СЕКРЕТ"; s.placeAddress = "СЕКРЕТ"; s.rate = 777_123; s.prepay = 777_123
        s.docs = [Attachment(source: .link, name: "СЕКРЕТ", url: "https://secret.example")]
        s.route = [RoutePoint(start: nil, name: "Сборы"), RoutePoint(start: 600, end: 20_000, name: "ЗАГС", hoursAuto: true)]
        let b = X.body(of: s, context(name: "Ольга"))
        #expect(b.stages.map(\.name) == ["Сборы", "ЗАГС"])
        #expect(b.stages[0].start == nil && b.stages[1].end == nil && b.stages[1].hoursAuto)
        #expect(b.end == 570 && b.endKnown == false)
        #expect(b.zone == nil && b.genre == "wedding" && b.day == "2026-12-30")
        #expect(b.people.map(\.role) == [.client, .pair])
        let text = String(decoding: try X.encoder().encode(b), as: UTF8.self)
        #expect(!text.contains("СЕКРЕТ") && !text.contains("secret") && !text.contains("777"))
    }

    @Test(arguments: [("Ольга +7 913 000-00-01", "Ольга"), ("8 (913) 000 00 01", nil), ("Анна и Иван", "Анна и Иван"),
                      ("Студия 24", "Студия 24"), ("", nil)] as [(String, String?)])
    func folderNameHasNoPhone(raw: String, want: String?) { #expect(X.folderName(raw) == want) }

    @Test func draftHasNoFolderName() {
        var s = Session(id: "a", day: today, start: 480)
        s.fromCalendar = "Встреча у Ольги"
        #expect(X.body(of: s, context(name: "Встреча у Ольги")).clientName == nil)
    }

    func delivery(_ id: String, rev: Int = 1, owner: String? = nil, state: String = "ready", link: String? = "https://a.example/x") -> X.Delivery {
        .init(revision: rev, updatedAt: "T", shootId: id, ownerId: owner ?? me, state: state, link: link)
    }

    @Test func newsAreMineKnownAndNewer() {
        let all = [delivery("a", rev: 2), delivery("b"), delivery("c", owner: other), delivery("нет")]
        let f = X.DeliveryFile(ownerId: me, deliveries: all)
        #expect(X.news(f, myId: me, seen: ["b": 1], known: ["a", "b", "c"]).map(\.shootId) == ["a"])
        #expect(X.news(f, myId: other, seen: [:], known: ["c"]).isEmpty)
        #expect(X.news(f, myId: "", seen: [:], known: ["a"]).isEmpty)
    }

    @Test func onlyReadyHttpsLinkCounts() {
        #expect(delivery("a").readyLink == "https://a.example/x")
        #expect(delivery("a", state: "culled").readyLink == nil)
        #expect(delivery("a", link: "http://a.example/x").readyLink == nil)
        #expect(delivery("a", link: nil).readyLink == nil)
    }

    @Test func oneBrokenRecordDoesNotHideOthers() throws {
        let json = #"{"schema":1,"ownerId":"\#(me)","new":1,"deliveries":[{"shootId":5},{"schema":1,"revision":1,"updatedAt":"T","shootId":"a","ownerId":"\#(me)","state":"later","x":[]}]}"#
        let f = try JSONDecoder().decode(X.DeliveryFile.self, from: Data(json.utf8))
        #expect(f.deliveries.map(\.shootId) == ["a"] && f.deliveries[0].readyLink == nil)
    }

    @Test func planFileReadsBack() throws {
        var s = Session(id: "a", day: today, start: 480, genre: .wedding)
        s.route = [RoutePoint(start: 480, name: "Сборы")]
        let f = merged(nil, theirs: me, [.init(id: "a", day: today, body: X.body(of: s, context(name: "Ольга", zone: "Asia/Tomsk")))])!
        #expect(try JSONDecoder().decode(X.PlanFile.self, from: X.encoder().encode(f)) == f)
    }
}
