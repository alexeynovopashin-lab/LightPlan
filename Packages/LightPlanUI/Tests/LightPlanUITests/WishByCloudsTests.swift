import Testing
import Foundation
@testable import LightPlanUI
import LightPlanCore
import LightPlanData
import LightPlanDomain

/// 31.3б: «Ясно» под сплошными перистыми 91 % (Томск 24.12) — балл хороший, а небо не ясное: и форма, и карточка говорят об этом.
@MainActor
@Suite(.enabled(if: catalogCompiled, "каталог не скомпилирован: запускать через xcodebuild test"))
struct WishByCloudsTests {
    private typealias T = DawnRestTests

    private func say(_ wish: Wish, veil: Double) async throws -> (form: String?, card: String?, snap: SkySnap?) {
        let app = T.app(T.Rain(wet: 0...0, veil: veil), wishes: [wish])
        await app.light.weather.settled()
        app.openForm(day: T.day, start: 360, fromLight: false)
        app.form?.wishes = [wish]
        await app.pointWeather.settled()
        let f = try #require(app.form)
        #expect(app.pointWeather.states.values.contains { if case .ready = $0 { true } else { false } })
        let form = app.formWishWarning(f)?.message
        app.closeForm()
        app.openCard(id: "am")
        await app.pointWeather.settled()
        let s = try #require(app.sessions.first { $0.id == "am" })
        return (form, app.cardWishMissed(s, phase: .before), app.cardSkySnap(s))
    }

    @Test("«Ясно» при перистых 91 %: предупреждают форма и карточка; «Облачно» — молчат")
    func veil() async throws {
        let clear = try await say(.clear, veil: 91)
        #expect(clear.form?.contains(T.lexicon.t("qualSky.good").lowercased()) == true, "\(String(describing: clear.form))")
        #expect(clear.card?.contains(T.lexicon.t("qualCond.good").lowercased()) == true, "\(String(describing: clear.card))")
        #expect(clear.snap?.kind == .cloudy && (clear.snap?.sunset ?? 0) >= 50, "\(String(describing: clear.snap))")
        let cloudy = try await say(.cloudy, veil: 91)
        #expect(cloudy.form == nil && cloudy.card == nil)
    }

    @Test("«Ясно» под чистым небом: балл средний, но небо ясное — оба молчат; «Облачно» — форма предупреждает")
    func clean() async throws {
        let clear = try await say(.clear, veil: 5)
        #expect(clear.form == nil && clear.card == nil && clear.snap?.kind == .clear)
        #expect(try await say(.cloudy, veil: 5).form?.contains(T.lexicon.t("qualSky.excellent").lowercased()) == true)
    }
}
