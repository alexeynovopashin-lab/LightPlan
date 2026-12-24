import Foundation
import LightPlanCore
import LightPlanDomain
import LightPlanData

/// Реплика блока «Свет»: знак, слова, плохое ли небо (терракотовый свет по
/// периметру) и синий ли знак.
struct CardSay: Hashable {
    enum Kind: Hashable { case golden, stars, moon }
    let kind: Kind
    let icon: String
    let text: String
    let bad: Bool
}

/// Колонка панели часов (`renderWxPane`): время, знак неба, градус, облачность
/// и знак света; `aside` — час до или после съёмки по краям.
struct WxColumn: Hashable {
    let minute: Int
    let aside: Bool
    /// `nil` — прогноз в пути: место под знак пустое, числа — прочерки.
    let sky: String?
    let temp: String
    let cloud: String
    /// Знак света в минуту точки (`pointLight`) и синий ли он.
    let light: String?
    let blue: Bool
}

enum CardWeather: Hashable {
    case columns([WxColumn])
    /// До съёмки дальше, чем видит прогноз, или служба не ответила ничем:
    /// честная строка вместо выдуманной погоды (Алексей 29.09).
    case noData
}

// MARK: - Свет и погода карточки (итерация 26, шаг 3)

extension AppModel {

    // MARK: Место и солнце точки

    /// Сутки съёмки, в которые попадает минута шкалы (деление с округлением вниз).
    private func dayIndex(_ t: Int) -> Int { t >= 0 ? t / 1440 : -((-t + 1439) / 1440) }

    /// Место с поясом: точка съёмки, без неё — место приложения.
    func cardPlace(_ p: GeoPoint?) -> Place {
        guard let p else { return place.place }
        return Place(latitude: p.latitude, longitude: p.longitude,
                     zone: place.zones.zoneOrEstimate(at: GeoCoordinate(latitude: p.latitude, longitude: p.longitude)))
    }

    func cardSun(_ p: GeoPoint?, _ d: CivilDate) -> SolarDay { SolarDay(date: d, place: cardPlace(p)) }

    func anchor(_ s: Session) -> GeoPoint? { Stops.skyPoint(of: s, spots: snapshot.spots, studios: snapshot.studios) }

    /// Точки дня «что во сколько» у работы; у встречи и события — нет.
    private func lightRoute(_ s: Session) -> [RoutePoint] { s.kind.isWork ? s.timedRoute : [] }

    // MARK: Прогноз точек

    /// Видит ли прогноз эти сутки (веб `ptReach`: от −5 до +15 дней от сегодня).
    func forecastReaches(_ d: CivilDate) -> Bool {
        let k = d.ordinal - today.ordinal
        return k >= -5 && k <= 15
    }

    /// Refresh only visible points after expiry, foregrounding or reconnection.
    func refreshVisiblePoints() {
        guard sceneActive else { return }
        if let card { askCardWeather(card) }
        askFormWeather()
    }

    /// Спросить прогноз якоря и первых шести точек маршрута (веб `cardWxPts`).
    /// Запись без места прогноза не ждёт; после съёмки не спрашивается.
    func askCardWeather(_ s: Session) {
        guard phase(of: s) != .after, let a = anchor(s), forecastReaches(s.day) else { return }
        pointWeather.ask(cardPlace(a))
        for r in lightRoute(s).prefix(6) {
            if let p = Stops.place(of: r, spots: snapshot.spots, studios: snapshot.studios)?.point {
                pointWeather.ask(cardPlace(p))
            }
        }
    }

    /// Настоящий прогноз точки в эти сутки; выдумки нет: вне окна прогноза,
    /// в пути или без ответа — `nil`.
    func pointDay(_ p: GeoPoint?, _ d: CivilDate) -> (day: WeatherDay, hours: [Int: HourRecord])? {
        guard let p, forecastReaches(d), case .ready(let days, let hourly)? = pointWeather.state(at: cardPlace(p)),
              let day = days[d] else { return nil }
        return (day, hourly[d] ?? [:])
    }

    /// Прогноз суток у места записи — им судят небо и карточка («плохое небо», «Ожидался …»), и форма (31.6б: пожелания).
    /// Места у записи нет — `nil`: карточка без места о погоде молчит, а форма берёт место приложения (`formDay`).
    func shootDay(_ s: Session, _ d: CivilDate) -> WeatherDay? { pointDay(anchor(s), d)?.day }

    /// Небо ночи для «Звёзд» — одно на форму и карточку: облака часов самой съёмки (`timed`, 31.6б) или, если время не называл
    /// человек, часов ночи `StarNightHours` (31.6в, Алексей «1Б»: окно Млечного Пути этой ночи, нет окна — темнота ниже −18°).
    /// Оценка — `MilkyWaySky` («Небо» группы «Млечный Путь» на «Карте»). Место — якорь записи, прогноз точки (без воздуха, как у
    /// карточки); якоря нет — место приложения. `nil` — не темнеет (белые ночи, полярный день) или прогноза на эти часы нет.
    /// `night` (31.8) — чья ночь, если время поставило правило: форма, перенесённая за полночь, стоит на D+1, а судит ночь D.
    func starSky(_ s: Session, timed: Bool, night: CivilDate? = nil) -> MilkyWaySky? {
        let a = anchor(s)
        let d = timed ? s.day : night ?? s.day
        let spans: [ClosedRange<Minutes>] = timed ? [Double(s.start)...Double(max(s.start, s.endMinute))]
            : starHours(d, cardPlace(a))
        guard !spans.isEmpty else { return nil }
        // Место приложения — его прогноз (с воздухом), как у формы (`formDay(at:)`): одна функция, форма и карточка не расходятся.
        guard let a, !sameAsAppPlace(a) else { return light.weather.milkyWaySky(for: d, spans: spans) }
        guard forecastReaches(d), case .ready(_, let hourly)? = pointWeather.state(at: cardPlace(a)) else { return nil }
        return MilkyWaySky.over(date: d, spans: spans, hourly: hourly, air: [:])
    }

    /// Облачность ночи, о которой говорят «Звёзды» (31.6в): оценка `starSky`, кроме «прозрачно». Один порог на плашку формы и
    /// строку карточки «Ожидались звёзды. Прогноз на эту ночь — …».
    func starClouds(_ s: Session, timed: Bool, night: CivilDate? = nil) -> DayQuality? {
        guard let q = starSky(s, timed: timed, night: night)?.look, q != .excellent else { return nil }
        return q
    }

    /// Часы ночи «Звёзд» места в эти сутки — `StarNightHours`, с кэшем (окно Млечного Пути считается шагом 5 мин).
    func starHours(_ d: CivilDate, _ pl: Place) -> [ClosedRange<Minutes>] {
        let key = "\(PointWeather.key(pl))|\(d)"
        if let hit = starHoursCache[key] { return hit }
        let h = StarNightHours.hours(date: d, place: pl)
        starHoursCache[key] = h
        return h
    }

    /// Темнеет ли в ночь этих суток (31.6в) — одно правило на «недостаточно темно» формы и карточки: есть темнота ниже −18°
    /// от полудня до полудня (`StarNightHours.dark`), а не вечерний переход −18° и не утро самих суток.
    func starNightIsDark(_ d: CivilDate, _ pl: Place) -> Bool { starDark(d, pl) != nil }

    /// Темнота ночи этих суток (`StarNightHours.dark`, шкала суток `d`), с кэшем; не темнеет — `nil`.
    func starDark(_ d: CivilDate, _ pl: Place) -> ClosedRange<Minutes>? {
        let key = "\(PointWeather.key(pl))|\(d)"
        if let hit = starDarkCache[key] { return hit }
        let v = StarNightHours.dark(date: d, place: pl)
        starDarkCache[key] = v
        return v
    }

    /// Касаются ли часы съёмки темноты (31.8): ночи своих суток (вечер и за полночь) или хвоста прошлой ночи утром. Нет — съёмка
    /// днём или в сумерки, и строка «Ожидались звёзды» говорит о часах съёмки, а не «на эту ночь».
    func shootTouchesDark(_ s: Session) -> Bool {
        let pl = cardPlace(anchor(s))
        let hours = Double(s.start)...Double(max(s.start, s.endMinute))
        let tonight = starDark(s.day, pl)
        let lastNight = starDark(s.day.adding(days: -1), pl).map { ($0.lowerBound - 1440)...($0.upperBound - 1440) }
        return [tonight, lastNight].contains { $0?.overlaps(hours) == true }
    }

    /// Плохое ли небо (дождь, туман) у якоря в эти сутки — только по прогнозу. `event` — чьё небо: заката (категория дня) или
    /// рассвета (`dawnQuality`, 31.6).
    private func skyIsBad(_ s: Session, _ d: CivilDate, _ event: SkyEvent = .sunset) -> Bool {
        guard let q = shootDay(s, d)?.quality(event) else { return false }
        return q == .poor || q == .fog
    }

    // MARK: Свет

    /// Золотой час (веб `lightCase`, только «Закат» — Алексей 29.09; 31.6 — и «Рассвет», утренним окном).
    func cardLightCase(_ s: Session, phase: EventPhase) -> LightCase? { cardLight(s, phase: phase)?.light }

    /// Свет записи и чьё это окно. Пожелали и закат, и рассвет — первым спрашивается событие самой съёмки (`shootsAtDawn`):
    /// утренняя — о рассвете, остальные — о закате; молчит первое — говорит второе.
    func cardLight(_ s: Session, phase: EventPhase) -> (light: LightCase, event: SkyEvent)? {
        guard phase != .after else { return nil }
        let route = lightRoute(s)
        func ask(_ e: SkyEvent) -> LightCase? {
            switch e {
            case .sunset:
                LightCase.of(s, route: route, spots: snapshot.spots, studios: snapshot.studios,
                             evening: { p, d in let sun = self.cardSun(p, d); return EveningLight(goldenB: sun.goldenB, blueB: sun.blueB) },
                             skyIsBad: { self.skyIsBad(s, $0) })
            case .dawn:
                LightCase.ofDawn(s, route: route, spots: snapshot.spots, studios: snapshot.studios,
                                 morning: { p, d in let sun = self.cardSun(p, d); return MorningLight(blueA: sun.blueA, goldenA: sun.goldenA) },
                                 skyIsBad: { self.skyIsBad(s, $0, .dawn) })
            }
        }
        let order: [SkyEvent] = s.wishes.contains(.sunrise) && shootsAtDawn(s) ? [.dawn, .sunset] : [.sunset, .dawn]
        for e in order { if let c = ask(e) { return (c, e) } }
        return nil
    }

    private func starNight(_ p: GeoPoint?, _ d: CivilDate) -> StarNight {
        let pl = cardPlace(p)
        let key = "\(PointWeather.key(pl))|\(d)"
        if let hit = nightCache[key] { return hit }
        let w = MilkyWayWindow(date: d, place: pl)
        let moon = MoonVsStars(date: d, place: pl)
        // Причины «не будет видно» (30г.10, Алексей 11.11 «Все причины»), каждая по уже принятой оценке: луна — закрыла
        // годную минуту окна или «засветит» по той же оценке, что в своде «Карты» и в форме (`MoonVsStars.level`);
        // ядро — в тёмное время годных по высоте минут не было, а без темноты — не поднимается на рабочую высоту вовсе.
        // «Недостаточно темно» — по ночи этих суток (31.6в, `starNightIsDark`), тем же правилом, что у плашки формы.
        let n = StarNight(spans: w.spans.map { Int($0.from.rounded())...Int($0.to.rounded()) }, dark: starNightIsDark(d, pl),
                          moonBlocks: w.moonBlocks,
                          moonPercent: moon.percent, moonWash: w.moonBlocks || moon.level == .blocking,
                          coreLow: w.dark ? !w.moonBlocks : w.best.altitude < MilkyWay.workLow)
        nightCache[key] = n
        return n
    }

    private func moonArcs(_ p: GeoPoint?, _ d: CivilDate) -> [ClosedRange<Int>] {
        let pl = cardPlace(p)
        let key = "\(PointWeather.key(pl))|\(d)"
        if let hit = moonCache[key] { return hit }
        let arcs = MoonDay(date: d, place: pl).arcs.map { Int($0.rise.rounded())...Int($0.set.rounded()) }
        moonCache[key] = arcs
        return arcs
    }

    /// Окно Млечного Пути блока «Свет» — только со «Звёздами» (30г.7, опись № 146, ответ 4): пожелание в записи остаётся,
    /// его не показывают. Вместе с ним уходит и строка «Млечного Пути не будет видно. …» (`noStarsLine`; до 30г.10 —
    /// «…солнце не уходит ниже −18°»).
    func cardStars(_ s: Session, phase: EventPhase) -> NightLight? {
        guard phase != .after, seesStars else { return nil }
        return NightLight.stars(s, route: lightRoute(s), spots: snapshot.spots, studios: snapshot.studios,
                                night: starNight)
    }

    /// Строки луны блока «Свет» — только с «Луной» (30г.6, опись № 145): пожелание в записи остаётся, его не показывают.
    func cardMoon(_ s: Session, phase: EventPhase) -> NightLight? {
        guard phase != .after, seesMoon else { return nil }
        return moonAnswer(s)
    }

    /// Ответ строки «Луна» без условий показа — его берёт и форма (30г.12): одно правило на карточку и плашку формы.
    func moonAnswer(_ s: Session) -> NightLight? {
        NightLight.moon(s, route: lightRoute(s), spots: snapshot.spots, studios: snapshot.studios,
                               arcs: moonArcs,
                               lit: { p, d, t in
                                   let pl = self.cardPlace(p)
                                   let f = MoonPhase(date: d, minutes: Double(t), utcOffsetHours: pl.zone.utcOffsetHours(on: d)).fraction
                                   return Int((f * 100).rounded())
                               })
    }

    /// «Млечного Пути не будет видно. Недостаточно темно, луна засветит небо (91%), точка в черте города.» — одна строка,
    /// все причины через запятую в порядке `StarsBlock` (Алексей 11.11); первая — с заглавной буквы. Одна причина даёт
    /// прежние две короткие фразы. Слова и разделитель — `light.noStars.*` (`Tools/lang_native.json`).
    func noStarsLine(_ why: [StarsBlock]) -> String {
        let w = noStarsWords(why)
        return lexicon.t("light.noStars.line", ["head": w.head, "why": w.why])
    }

    /// Две фразы строки «не будет видно» порознь: `head` — «Млечного Пути не будет видно» (заголовок плашки формы),
    /// `why` — «Недостаточно темно, …, точка в черте города.» (её текст). Карточка ставит их в одну строку
    /// (`light.noStars.line`), форма (30г.11) — в две строки плашки: слова и порядок одни.
    func noStarsWords(_ why: [StarsBlock]) -> (head: String, why: String) {
        let parts = why.map { r -> String in
            switch r {
            case .notDark: lexicon.t("light.noStars.dark")
            // 31.6б: небо ночи — словом «Карты» для той же оценки («затянуто», «местами облачно», «дымка»), не словом дня
            // («дождь» у ночи с облачностью ≥ 70 % был бы неправдой).
            case .clouds(let q): lexicon.t("light.noStars.clouds", ["sky": lexicon.t("mwSky." + q.rawValue).lowercased()])
            case .moon(let pct): lexicon.t("light.noStars.moon", ["p": "\(pct)"])
            case .coreLow: lexicon.t("light.noStars.low")
            case .city: lexicon.t("light.noStars.city")
            }
        }
        let sep = lexicon.t("light.noStars.sep")
        let joined = parts.joined(separator: sep == "," ? ", " : sep)
        return (lexicon.t("light.noStars.head"), lexicon.t("light.noStars.why", ["why": joined.prefix(1).uppercased() + joined.dropFirst()]))
    }

    /// Реплики блока «Свет» сверху вниз: золотой час, звёзды, луна.
    func cardSays(_ s: Session, phase: EventPhase) -> [CardSay] {
        let f = PlannerFacts(app: self, dark: false)
        func name(_ p: LightPoint?) -> String { p?.name ?? lexicon.t("card.shootPoint") }
        func range(_ w: ClosedRange<Int>) -> String { f.range(Double(w.lowerBound), Double(w.upperBound)) }
        var out: [CardSay] = []
        let light = cardLight(s, phase: phase)
        switch light?.light {
        case .badSky(let p, let d)?:
            guard let day = pointDay(anchor(s), d)?.day else { break }
            let dawn = light?.event == .dawn
            // Имя — как у веба: en/es/ja/zh начинают с {name}, ru его не пишет (DECISIONS «Строка света»).
            // 31.6: у «Рассвета» — «Ожидался рассвет, а …», небо рассвета.
            out.append(CardSay(kind: .golden, icon: "warn", text: lexicon.t(dawn ? "light.waitedSunrise" : "light.waitedSunset", [
                "name": name(p),
                "cond": lexicon.t(dawn ? day.dawnCondKey : day.condKey).lowercased(),
                "cloud": "\(day.cloud)"]), bad: true))
        case .inGolden(let p, let w)?:
            out.append(CardSay(kind: .golden, icon: "sun", text: lexicon.t("light.inGolden", [
                "name": name(p), "range": f.range(w.start, w.end)]), bad: false))
        case .nearGolden(let p, let w, let gap)?:
            out.append(CardSay(kind: .golden, icon: "sun", text: lexicon.t("light.missGolden", [
                "name": name(p), "range": f.range(w.start, w.end), "gap": f.durLabel(gap)]), bad: false))
        case nil: break
        }
        if let n = cardStars(s, phase: phase) {
            let text: String
            switch n {
            case .starsIn(let p, let w): text = lexicon.t("light.inStars", ["name": name(p), "range": range(w)])
            case .starsNear(let p, let w, let gap):
                text = lexicon.t("light.missStars", ["name": name(p), "range": range(w), "gap": f.durLabel(gap)])
            case .starsNone(let why): text = noStarsLine(why)
            default: text = ""
            }
            if !text.isEmpty { out.append(CardSay(kind: .stars, icon: "stars", text: text, bad: false)) }
        }
        if let n = cardMoon(s, phase: phase) {
            out.append(CardSay(kind: .moon, icon: "moon", text: moonWords(n), bad: false))
        }
        return out
    }

    /// Слова строки «Луна» карточки; те же слова говорит плашка формы, когда луны в съёмку нет (30г.12).
    func moonWords(_ n: NightLight) -> String {
        let f = PlannerFacts(app: self, dark: false)
        func name(_ p: LightPoint?) -> String { p?.name ?? lexicon.t("card.shootPoint") }
        func range(_ w: ClosedRange<Int>) -> String { f.range(Double(w.lowerBound), Double(w.upperBound)) }
        switch n {
        case .moonUp(let p, let a, let pct):
            return lexicon.t("light.inMoon", ["name": name(p), "range": range(a), "p": "\(pct)"])
        case .moonNear(let p, let a, let gap):
            return lexicon.t("light.missMoon", ["name": name(p), "range": range(a), "gap": f.durLabel(gap)])
        default: return lexicon.t("light.moonNone")
        }
    }

    /// Высота солнца в минуту точки (минуты от полуночи первого дня) над местом съёмки — для «ночь ли» у луны (30г.12).
    /// Место — точка неба записи (`anchor`): точки маршрута одного дня рядом, солнце над ними одно с точностью до долей градуса.
    func sunAltitude(_ s: Session, at t: Int) -> Double {
        let k = dayIndex(t), m = t - k * 1440
        return cardSun(anchor(s), s.date(ofDay: k)).elevation(at: Double(m))
    }

    /// Точка «Золотой» на ленте плитки дня (веб `lanePoints`): свет есть и не
    /// «плохой», начало вечернего золотого часа в [первая − 60, последняя + 60]
    /// и ни одна точка не ближе 20 минут к нему.
    func laneGolden(_ s: Session, route: [RoutePoint], phase: EventPhase) -> Int? {
        guard let first = route.first?.start, let last = route.last?.start else { return nil }
        let w: GoldenWindow
        switch cardLightCase(s, phase: phase) {
        case .inGolden(_, let x)?, .nearGolden(_, let x, _)?: w = x
        default: return nil
        }
        let g = Int(w.start.rounded())
        guard g >= first - 60, g <= last + 60, !route.contains(where: { abs(($0.start ?? .max) - g) < 20 }) else { return nil }
        return g
    }

    // MARK: Свет у точки (`pointLight`)

    /// Код света в минуту `t` у точки `p`, если он «отлично» (веб `pointLight`):
    /// золотой час, рассвет, закат, синий час. Вечер в пределах `goldB − 10` —
    /// уже золотой. Утро, день и ночь молчат.
    func pointLightCode(_ s: Session, _ p: GeoPoint?, _ t: Int) -> LightCode? {
        let k = dayIndex(t), m = t - k * 1440
        let sun = cardSun(p, s.date(ofDay: k))
        if let b = sun.goldenB, Double(m) >= b - LightCase.goldEarly, Double(m) < b { return .golden }
        let st = sun.state(at: Double(m))
        return st.tone == .excellent ? st.code : nil
    }

    /// Знак света в минуту `t` (от полуночи первого дня) у точки `p`: говорит
    /// только тон «отлично».
    func pointLight(_ s: Session, _ p: GeoPoint?, _ t: Int) -> (icon: String, blue: Bool)? {
        guard let code = pointLightCode(s, p, t) else { return nil }
        switch code {
        case .golden: return ("golden", false)
        case .dawn, .dawning: return ("sunrise", false)
        case .blue:
            // 31.6: утренний синий час — знак рассвета (веб рисовал закат и утром).
            let k = dayIndex(t)
            let morning = Double(t - k * 1440) < cardSun(p, s.date(ofDay: k)).solarNoon
            return (morning ? "sunrise" : "sunset", true)
        default: return ("sunset", false)
        }
    }

    // MARK: Погода

    /// Панель часов (веб `renderWxPane`): колонки — точки маршрута (первые
    /// шесть, у каждой своё место), без маршрута — часы съёмки у якоря. Меньше
    /// двух — блока нет; меньше трёх — по краям час до и после. Запись без
    /// места прогноза не ждёт — блока нет (DECISIONS 29.09, шаг 1).
    func cardWeather(_ s: Session, phase: EventPhase) -> CardWeather? {
        guard phase != .after, let a = anchor(s) else { return nil }
        var cols: [(t: Int, p: GeoPoint, aside: Bool, own: Bool)]
        let route = lightRoute(s)
        if route.isEmpty {
            cols = LightCase.hours(of: s).map { ($0, a, false, false) }
        } else {
            cols = route.prefix(6).map { r in
                let own = Stops.place(of: r, spots: snapshot.spots, studios: snapshot.studios)?.point
                return (r.start ?? 0, own ?? a, false, own != nil)
            }
        }
        guard cols.count >= 2 else { return nil }
        if cols.count < 3 {
            cols = [(cols[0].t - 60, cols[0].p, true, cols[0].own)] + cols
                + [(cols[cols.count - 1].t + 60, cols[cols.count - 1].p, true, cols[cols.count - 1].own)]
        }
        guard forecastReaches(s.day) else { return .noData }
        let fahrenheit = settings.tempUnit == .f
        let out = cols.map { c -> WxColumn in
            let k = dayIndex(c.t)
            let light = pointLight(s, c.p, c.t)
            // Точка со своими координатами ждёт своего прогноза и якорь не берёт:
            // чужая погода под своим временем врала бы (ревью GPT к шагу 3).
            let h = min(23, Int((Double(c.t - k * 1440) / 60).rounded()))
            guard let (_, hours) = pointDay(c.p, s.date(ofDay: k)) ?? (c.own ? nil : pointDay(a, s.date(ofDay: k))),
                  let rec = hours[h] else {
                return WxColumn(minute: c.t, aside: c.aside, sky: nil, temp: "—", cloud: "—",
                                light: light?.icon, blue: light?.blue ?? false)
            }
            let cloud = Int(rec.cloud.rounded())
            let code = rec.code
            let sky = Precip.of(code: code) == .snow ? "snow" : code >= 51 ? "rain"
                : (code == 45 || code == 48) ? "cloud" : cloud >= 55 ? "cloud" : cloud >= 25 ? "part" : "sun"
            // Часа нет — «—», а не средняя за сутки (31.2: средняя за час не выдаётся).
            let temp = "\(LightTelemetry.degrees(rec.temperature, fahrenheit))°"
            return WxColumn(minute: c.t, aside: c.aside, sky: sky, temp: temp, cloud: "\(cloud)%",
                            light: light?.icon, blue: light?.blue ?? false)
        }
        if out.allSatisfy({ $0.sky == nil }), pointWeather.state(at: cardPlace(a)) != .flying { return .noData }
        return .columns(out)
    }

    // MARK: Строка под листом (`#cdWarn`)

    /// «Ожидался закат. Прогноз на этот день — дождь.» — только по настоящему
    /// прогнозу якоря. Молчит при «Неважно» и когда прогноз совпал с
    /// пожеланием (туман ↔ туман, осадки ↔ дождь) — ошибка 13 веба.
    /// Без «Луны» (30г.6, опись № 147) «Ожидалась луна» не говорится, без «Звёзд» (30г.7) — «Ожидались звёзды»:
    /// пожелание остаётся в записи, но молчит.
    /// Утренняя съёмка (31.5): начинается до конца утреннего золотого часа у своего якоря (`SkyEvent.at`, то же правило, что верх
    /// «Света»). Её судят небом рассвета: строка «Ожидался …» карточки и тревога «прогноз сменился» (31.5б).
    func shootsAtDawn(_ s: Session) -> Bool {
        SkyEvent.at(Double(s.start), sun: cardSun(anchor(s), s.day)) == .dawn
    }

    /// «Звёзды» (31.6в, Алексей «2А») — своей строкой, облаками ночи той же функцией, что плашка формы (`starClouds`): «Ожидались
    /// звёзды. Прогноз на эту ночь — затянуто.» Небо дня их больше не судит; плохой закат и затянутая ночь — две строки.
    func cardWishMissed(_ s: Session, phase: EventPhase) -> String? {
        guard phase != .after else { return nil }
        let lines = [cardDayWishMissed(s), cardStarsMissed(s)].compactMap { $0 }
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }

    /// Строка «Ожидались звёзды. Прогноз на эту ночь — …»: время карточки всегда названо — облака часов съёмки, как у формы
    /// со временем человека. `nil` — «Звёзд» нет (или не видны), ночь ясная, не темнеет или прогноза нет.
    func cardStarsMissed(_ s: Session) -> String? {
        // 31.8 («Б»): время поставило правило формы — ночь, что судила форма; время человека — часы съёмки, и съёмка мимо
        // темноты (днём, в сумерки) говорит «Прогноз на время съёмки», а не «на эту ночь».
        let rule = s.nightByRule
        guard shownWishes(s.wishes).contains(.stars), let q = starClouds(s, timed: rule == nil, night: rule) else { return nil }
        return lexicon.t(rule != nil || shootTouchesDark(s) ? "card.starsMissed" : "card.starsMissedShoot", ["wish": lexicon.t("wish.was.stars"), "cond": lexicon.t("mwSky." + q.rawValue).lowercased()])
    }

    private func cardDayWishMissed(_ s: Session) -> String? {
        let wishes = shownWishes(s.wishes).filter { $0 != .any && $0 != .stars }
        guard !wishes.isEmpty, let day = shootDay(s, s.day) else { return nil }
        // 31.5: съёмка, начатая до конца утреннего золотого часа, судится небом рассвета (окно ±2 ч у восхода), остальные — заката.
        let dawn = shootsAtDawn(s)
        let q = dawn ? day.dawnQuality : day.quality
        // 31.3б: «Ясно», «Облачно», «Туман», «Осадки» судятся облаками, а не баллом: под сплошными перистыми балл хорош, а небо не
        // ясное. «Переменно» карточка по-прежнему не укоряет (форма — предупреждает).
        let k = day.kind(dawn ? .dawn : .sunset)
        // 31.4: туман у рассвета сбывает пожелание «Туман», хотя категория дня (окно заката) — уже не туман.
        if wishes.contains(.fog) && (k == .fog || day.dawnFog) { return nil }
        if wishes.contains(.rain) && k.isWet { return nil }
        let missed = wishes.filter { w in
            switch w {
            case .clear: k != .clear && k != .part
            case .cloudy, .fog: k.isWet || k == .fog || (w == .fog && k == .overcast)
            case .rain: k == .fog
            default: q == .poor || q == .fog
            }
        }
        guard !missed.isEmpty else { return nil }
        let words = missed.enumerated().map { i, w in
            let x = lexicon.t("wish.was." + w.rawValue)
            return i == 0 ? x : x.lowercased()
        }
        return lexicon.t("card.wishMissed", ["wish": words.joined(separator: ", "),
                                             "cond": lexicon.t(dawn ? day.dawnCondKey : day.condKey).lowercased()])
    }

    // MARK: Сдвиг времени (`#cdMoved`)

    /// «Было 18:00 – 19:30, стало 18:30 – 20:00.» — пока время на ленте не
    /// вернули как было и крестик не нажат. Все фазы.
    func cardMoved(_ s: Session) -> (from: String, to: String)? {
        guard let m = s.dayMoved, !(m.start == s.start && m.end == s.endMinute && (m.day ?? s.day) == s.day) else { return nil }
        let f = PlannerFacts(app: self, dark: false)
        // Подвинули на другой день (Календарь iPhone, 30.4) — у «было» и «стало» стоит дата.
        let moved = m.day != nil && m.day != s.day
        func text(_ a: Int, _ b: Int, _ day: CivilDate) -> String {
            (moved ? f.dates.dMonShort(f.date(day)) + " " : "") + f.range(Double(a), Double(b))
        }
        return (text(m.start, m.end, m.day ?? s.day), text(s.start, s.endMinute, s.day))
    }

    /// Строка «Время сдвинуто в календаре. Было …, стало …» у занятого времени, подвинутого в Календаре iPhone (30.4);
    /// `nil` — не сдвигали или вернули как было.
    func blockMovedText(_ b: Block) -> String? {
        guard let m = b.movedFrom, !m.matches(b) else { return nil }
        let f = PlannerFacts(app: self, dark: false)
        func day(_ d: CivilDate) -> String { f.dates.dMonShort(f.date(d)) }
        func text(from: CivilDate, allDay: Bool, days: Int, start: Int?, duration: Int?, other: CivilDate) -> String {
            if allDay || start == nil {
                return days > 1 ? day(from) + " – " + day(from.adding(days: days - 1)) : day(from)
            }
            let s = start ?? 0
            return (from == other ? "" : day(from) + " ") + f.range(Double(s), Double(s + (duration ?? 120)))
        }
        let from = text(from: m.from, allDay: m.allDay, days: m.days, start: m.start, duration: m.duration, other: b.from)
        let to = text(from: b.from, allDay: b.allDay, days: b.days, start: b.start, duration: b.duration, other: m.from)
        return lexicon.t("card.movedT") + ". " + lexicon.t("card.movedM", ["from": from, "to": to])
    }

    /// Крестик у занятого времени: отметка стирается.
    public func clearBlockMoved(id: String) {
        guard let i = snapshot.blocks.firstIndex(where: { $0.id == id }), snapshot.blocks[i].movedFrom != nil else { return }
        snapshot.blocks[i].movedFrom = nil
        snapshot.blocks[i].modifiedAt = nowMs
        persist()
    }

    /// Крестик строки сдвига: `dayMoved` стирается, строка гаснет.
    public func clearDayMoved(id: String) {
        guard let i = snapshot.sessions.firstIndex(where: { $0.id == id }), snapshot.sessions[i].dayMoved != nil else { return }
        snapshot.sessions[i].dayMoved = nil
        snapshot.sessions[i].modifiedAt = nowMs
        persist()
    }
}
