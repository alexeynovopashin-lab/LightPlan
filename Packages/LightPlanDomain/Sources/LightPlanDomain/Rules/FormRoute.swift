import Foundation
import LightPlanCore

/// Место съёмки, каким его держит форма (веб `sessionPlace`): производное от
/// первой точки дня. В записи оно лежит своими полями (`place`, `placeTown`,
/// `placeAddr`, `placeLat/Lon`, `placeCity`) — на них смотрят карточка, свет и
/// погода, которым незачем разбирать маршрут.
public struct FormPlace: Equatable, Sendable {
    public var name = ""
    public var town = ""
    public var address = ""
    public var latitude: Double?
    public var longitude: Double?
    /// Рядом город — засветка: звёздам это помеха.
    public var isCity = false
    /// Город набран руками — геокодер его больше не перебивает (веб `townTyped`).
    public var townTyped = false

    public init(name: String = "", town: String = "", address: String = "",
                latitude: Double? = nil, longitude: Double? = nil, isCity: Bool = false) {
        self.name = name
        self.town = town
        self.address = address
        self.latitude = latitude
        self.longitude = longitude
        self.isCity = isCity
    }

    /// Город в запись — только у названного места (веб `placeTownOut`).
    var townOut: String {
        latitude != nil || townTyped || !name.trimmingCharacters(in: .whitespaces).isEmpty ? town : ""
    }
}

/// Слова дня для подсказок в пустых точках (веб `GENRE_SCENES`, `SCENES_DEFAULT`):
/// ключи `scene.*` словаря. Порядок — порядок дня; точек больше — идут по кругу.
public enum SceneHints {
    public static func keys(_ g: Genre) -> [String] {
        switch g {
        case .wedding: ["gathering", "registry", "walk", "banquet", "dance", "fireworks"]
        case .party: ["guestsArrive", "toasts", "table", "cake", "dancing"]
        case .lovestory: ["meeting", "walk", "cafe", "sunset"]
        case .family: ["gathering", "walk", "play", "groupShot"]
        case .portrait: ["start", "changeLook", "street", "finale"]
        case .animals: ["start", "play", "street", "finale"]
        case .report: ["guestsArrive", "opening", "mainPart", "finale"]
        case .product: ["unboxing", "shooting", "changeBg", "details"]
        case .ad: ["prep", "heroShot", "changeScene", "takes"]
        case .architecture: ["wideShot", "facade", "interior", "eveningLight"]
        case .landscape: ["departure", "viewpoint", "goldenHour", "blueHour"]
        case .street: ["route", "point", "light", "finale"]
        }
    }

    /// Подсказка точки `i`.
    public static func key(_ g: Genre, _ i: Int) -> String {
        let k = keys(g)
        return k[i % k.count]
    }
}

// MARK: - Точки дня в форме

extension EventForm {
    /// Предел точек (веб `#fRouteAdd`: `fRoute.length >= 10`).
    public static let maxStops = 10

    /// Три пустых точки жанра дня (веб `seedRoute`): в них только подсказки,
    /// и нетронутые при сохранении отбрасываются.
    static func seededRoute() -> [RoutePoint] {
        Array(repeating: RoutePoint(start: nil, name: ""), count: 3)
    }

    /// Точка без часа и без имени, без места — пустая (веб `routeFromEditor`, фильтр).
    static func kept(_ r: RoutePoint) -> Bool {
        (r.start != nil && !r.name.isEmpty) || r.spotId != nil || r.studioId != nil || !r.placeText.isEmpty
    }

    /// Маршрут в запись: имена и места обрезаны, пустые точки отброшены. Порядок — фотографа.
    public var routeOut: [RoutePoint] {
        route.map { r in
            var o = r
            o.name = r.name.trimmingCharacters(in: .whitespacesAndNewlines)
            o.placeText = r.placeText.trimmingCharacters(in: .whitespacesAndNewlines)
            if o.spotId?.isEmpty == true { o.spotId = nil }
            if o.studioId?.isEmpty == true { o.studioId = nil }
            if o.hallId?.isEmpty == true { o.hallId = nil }
            return o
        }.filter(Self.kept)
    }

    /// Маршрут из записи в порядке фотографа, с точками без часа (веб L30437–30463).
    /// Запись, заведённая до того, как место стало первой точкой, держит его
    /// своими полями — оно встаёт первым пунктом дня с часами аренды или съёмки.
    mutating func loadRoute(_ s: Session) {
        route = s.route
        sessionPlace = FormPlace(name: s.place, town: s.placeTown, address: s.placeAddress,
                                 latitude: s.latitude, longitude: s.longitude, isCity: s.placeIsCity)
        if !s.place.isEmpty || s.studioId != nil || s.latitude != nil {
            let head = route.first?.placeText ?? ""
            let already = !head.isEmpty && !s.place.isEmpty && head.hasPrefix(s.place)
            if !already {
                let h0 = s.rentFrom ?? s.start
                let h1 = s.rentTo ?? s.end ?? (s.start + (s.duration ?? 60))
                route.insert(RoutePoint(start: h0, end: h1, name: "", placeText: s.place,
                                        studioId: s.studioId, hallId: s.hallId), at: 0)
            }
        }
    }

    /// Новая точка в конце (веб `#fRouteAdd`); `false` — предел.
    @discardableResult
    public mutating func addStop() -> Bool {
        guard route.count < Self.maxStops else { return false }
        route.append(RoutePoint(start: nil, name: ""))
        return true
    }

    /// Точку убрали крестиком; первая — место съёмки пересчитывается.
    public mutating func removeStop(_ i: Int, spots: [Spot], studios: [Studio], home: RepeatHome? = nil) {
        guard route.indices.contains(i) else { return }
        route.remove(at: i)
        routeSeeded = false
        if i == 0 { syncHeadPlace(spots: spots, studios: studios, home: home) }
    }

    /// Правка точки руками: точки перестают быть «нашими».
    public mutating func editStop(_ i: Int, spots: [Spot] = [], studios: [Studio] = [], home: RepeatHome? = nil,
                                   _ change: (inout RoutePoint) -> Void) {
        guard route.indices.contains(i) else { return }
        change(&route[i])
        routeSeeded = false
        if i == 0 { syncHeadPlace(spots: spots, studios: studios, home: home) }
    }

    /// Час, на который встаёт колесо пустой клетки (веб `stopTimeSeed`): начало —
    /// через полчаса после конца (или начала) предыдущей точки, у первой — начало
    /// съёмки; конец — час после начала.
    public func stopTimeSeed(_ i: Int, end: Bool, step: Int = 5) -> Int {
        if end { return (route.indices.contains(i) ? route[i].start : nil).map { $0 + 60 } ?? stopTimeSeed(i, end: false, step: step) + 60 }
        var j = i - 1
        while j >= 0 {
            if let e = route[j].end { return Self.snap(e + 30, step: step) }
            if let s = route[j].start { return Self.snap(s + 30, step: step) }
            j -= 1
        }
        return start
    }

    /// Час клетки назначен колесом. Имени у точки нет — оно берётся у подсказки:
    /// точка с часом, но без имени, при сохранении пропала бы.
    public mutating func setStopTime(_ i: Int, end: Bool, minute m: Int, hint: String) {
        guard route.indices.contains(i) else { return }
        if end { route[i].end = m } else { route[i].start = m }
        route[i].hoursAuto = false
        if route[i].name.trimmingCharacters(in: .whitespaces).isEmpty { route[i].name = hint }
        routeSeeded = false
    }

    /// Часы, по которым ходит колесо точки (веб `fillStopHours`): через все дни
    /// съёмки и ещё по суткам с краёв; `lo...hi` — часы самой съёмки, остальные
    /// видны приглушёнными и не выбираются.
    public var stopHours: (all: ClosedRange<Int>, lo: Int, hi: Int) {
        let lo = start / 60, hi = (start + duration) / 60
        let days = (start + duration) / 1440 + 1
        return (-24...((days + 1) * 24 - 1), lo, hi)
    }

    /// Место с листа «Где снимаем» пришло в точку (веб `#locDone`, `locTarget === "stop"`).
    public mutating func setStopPlace(_ i: Int, spot: Spot, spots: [Spot], studios: [Studio]) {
        editStop(i, spots: spots, studios: studios) {
            $0.spotId = spot.id; $0.studioId = nil; $0.hallId = nil; $0.placeText = spot.name
            $0.hoursAuto = false
        }
    }

    /// Студия в точку: зал сбрасывается, у безымянной точки имя — «Фотостудия».
    /// Точка без своих часов берёт часы съёмки целиком — начало и конец (слово
    /// Алексея, 14.10: съёмка 13:00–14:00 → студия 13:00–14:00). Часы, которые
    /// фотограф уже поставил, не трогаются; по-разному — правит он сам.
    public mutating func setStopStudio(_ i: Int, studio: Studio, studioWord: String, spots: [Spot], studios: [Studio]) {
        let window = (start, start + duration)
        editStop(i, spots: spots, studios: studios) {
            $0.studioId = studio.id; $0.spotId = nil; $0.hallId = nil; $0.placeText = studio.name
            if $0.name.trimmingCharacters(in: .whitespaces).isEmpty { $0.name = studioWord }
            if $0.start == nil && $0.end == nil { $0.start = window.0; $0.end = window.1; $0.hoursAuto = true }
        }
    }

    /// Съёмку подвинули — точки со студией, чьи часы поставило само приложение
    /// (`hoursAuto`), едут следом: они и были «время съёмки». Часы, которые поставил
    /// фотограф, остаются, даже если равны окну съёмки до минуты; точки по брони
    /// (часы даёт студия) тоже. Вызывается после правки начала или конца с прежним окном.
    mutating func carryStudioStops(from old: (start: Int, end: Int)) {
        guard bookingRef == nil else { return }
        let new = (start: start, end: start + duration)
        guard new != old else { return }
        // Едет точка с признаком «часы автоматические» и обоими краями на старом окне:
        // совпадение чисел само по себе ничего не говорит о том, кто их поставил (шаг 29.11б).
        for i in route.indices where route[i].studioId != nil && route[i].hoursAuto
            && route[i].start == old.start && route[i].end == old.end {
            route[i].start = new.start
            route[i].end = new.end
        }
    }

    /// Зал колесом (веб `onHallWheel`): строка места едет за колесом — «Люмен, зал Белый».
    /// `hall == nil` — просто студия.
    public mutating func setStopHall(_ i: Int, hall: Studio.Hall?, label: (String, String) -> String,
                                     spots: [Spot], studios: [Studio]) {
        guard route.indices.contains(i), let st = Stops.studio(route[i].studioId, in: studios) else { return }
        editStop(i, spots: spots, studios: studios) {
            $0.hallId = hall?.id
            $0.placeText = hall.map { label(st.name, $0.name) } ?? st.name
        }
    }

    /// Место съёмки за первой точкой (веб `syncHeadPlace`). Точку стёрли — места
    /// нет: имя и адрес пусты, координаты — опоры (`home`), город остаётся.
    public mutating func syncHeadPlace(spots: [Spot], studios: [Studio], home: RepeatHome? = nil) {
        let r = route.first
        let pl = r.flatMap { Stops.place(of: $0, spots: spots, studios: studios) }
        guard let r, pl != nil || !r.placeText.trimmingCharacters(in: .whitespaces).isEmpty else {
            sessionPlace.name = ""; sessionPlace.address = ""
            sessionPlace.latitude = home?.latitude; sessionPlace.longitude = home?.longitude
            return
        }
        if let pl, sessionPlace.latitude != pl.point.latitude || sessionPlace.longitude != pl.point.longitude {
            sessionPlace.latitude = pl.point.latitude
            sessionPlace.longitude = pl.point.longitude
            sessionPlace.name = r.placeText.isEmpty ? pl.name : r.placeText
            sessionPlace.address = pl.address
            if let sp = Stops.spot(r.spotId, in: spots), !sp.town.isEmpty { sessionPlace.town = sp.town }
            if let st = Stops.studio(r.studioId, in: studios), !st.town.isEmpty { sessionPlace.town = st.town }
            return
        }
        // Координаты те же — сменилось имя: зал выбрали или строку поправили.
        sessionPlace.name = r.placeText.isEmpty ? (pl?.name ?? "") : r.placeText
        if let pl { sessionPlace.address = pl.address }
    }

    /// Студия первой точки (веб `headStudio`): её зал и часы — поля записи.
    func headStudio(studios: [Studio]) -> (id: String, hall: String?, from: Int?, to: Int?)? {
        guard let r = route.first, let st = Stops.studio(r.studioId, in: studios) else { return nil }
        return (st.id, r.hallId, r.start, r.end)
    }

    /// Раскрыт ли ряд трёх путей к месту (веб `renderRouteHead`): у первой точки
    /// без места — всегда, у другой — пока её о месте спросили.
    public func placeWaysShown(askedStop: Int?) -> Bool {
        guard mode != .meet else { return false }
        if let a = askedStop, route.indices.contains(a) { return true }
        guard let head = route.first else { return true }
        return head.spotId == nil && head.studioId == nil && head.placeText.trimmingCharacters(in: .whitespaces).isEmpty
    }

    /// Город набран руками (веб `#fCity`): съёмка в другом городе, а точки ещё нет.
    public mutating func setCity(_ v: String) {
        sessionPlace.town = v.trimmingCharacters(in: .whitespaces)
        sessionPlace.townTyped = true
    }

    // MARK: - Пожелания

    /// Чип пожелания (веб `renderWishes`): «Неважно» — пустой список, остальные — сами по себе.
    public mutating func toggle(wish w: Wish) {
        if w == .any { wishes = []; return }
        if let i = wishes.firstIndex(of: w) { wishes.remove(at: i) } else { wishes.append(w) }
    }

    public func wishOn(_ w: Wish) -> Bool { w == .any ? wishes.isEmpty : wishes.contains(w) }
}

// MARK: - Замысел против прогноза

/// Небо дня для проверки пожеланий: всё, что веб спрашивает у `qualityOf`,
/// `dayWeather`, `computeSun`, `moonPhase` и `moonVsStars`.
public struct WishSky: Sendable, Equatable {
    /// Категория неба дня; `nil` — настоящего прогноза нет (28ж: выдумка не
    /// подставляется), и пожелания про погоду не проверяются вовсе.
    public var quality: DayQuality?
    /// Закатный балл прогноза; `nil` — прогноза нет.
    public var sunsetScore: Int?
    /// Есть астрономическая ночь (солнце ниже −18°).
    public var astroNight: Bool
    /// Помеха луны звёздам: 0, 1, 2 и процент освещённости.
    public var moonLevel: Int?
    public var moonPercent: Int?
    /// Освещённая доля диска в 22:00 (веб `moonPhase(d, 1320)`).
    public var moonFraction: Double
    /// Луна во время самой съёмки (30г.12); `nil` — времени нет, и «Луна» проверяется по-вебовски, фазой в 22:00.
    public var shootMoon: ShootMoon?
    /// Туман в окне рассвета (31.4, `WeatherDay.dawnFog`): категория дня судит туман у заката, а пожелание «Туман» сбывается и утром.
    public var dawnFog: Bool
    /// Рассветный балл (31.5, `WeatherDay.sunrise`): пожелание «Рассвет» судится им, как «Закат» — закатным. `nil` — рассвета
    /// в прогнозе нет.
    public var sunriseScore: Int?
    /// Небо рассвета (31.5, `WeatherDay.dawnQuality`: туман и осадки в окне ±2 ч у восхода); `nil` — как `quality`.
    public var dawnQuality: DayQuality?
    /// Съёмка утренняя (31.6): начинается до конца утреннего золотого часа — правило карточки (`AppModel.shootsAtDawn`), одно на
    /// форму и карточку. Тогда «Ясно», «Облачно», «Туман», «Дождь» и облака под «Луной» судятся небом рассвета, как строка
    /// «Ожидался …» карточки; иначе — небом заката.
    public var atDawn: Bool
    /// Небо ночи для «Звёзд» (31.6б): облака часов съёмки или, если время не назвал человек, часов ночи `StarNightHours` (31.6в:
    /// окно Млечного Пути, нет окна — темнота ниже −18°) — оценка `MilkyWaySky.look`, та же, что строка «Небо» группы «Млечный Путь»
    /// на «Карте» и строка «Ожидались звёзды» карточки. `nil` — прогноза на эти часы нет (или не темнеет): облачность не называется.
    /// До 31.6б «Звёзды» судились небом заката (`quality`).
    public var nightSky: DayQuality?

    /// Погода по облакам у заката и рассвета (31.3б): ею судятся «Ясно», «Облачно», «Туман», «Осадки» и облака под «Луной».
    /// `nil` — не дали: по-старому, категорией балла (`shootSky`).
    public var kind: WeatherKind?
    public var dawnKind: WeatherKind?
    public var shootKind: WeatherKind? { atDawn ? (dawnKind ?? kind) : kind }

    /// Небо самой съёмки: рассвета у утренней, заката у остальных.
    public var shootSky: DayQuality? { atDawn ? (dawnQuality ?? quality) : quality }

    public init(quality: DayQuality?, sunsetScore: Int?, astroNight: Bool, moonLevel: Int?,
                moonPercent: Int?, moonFraction: Double, shootMoon: ShootMoon? = nil, dawnFog: Bool = false,
                sunriseScore: Int? = nil, dawnQuality: DayQuality? = nil, atDawn: Bool = false,
                nightSky: DayQuality? = nil, kind: WeatherKind? = nil, dawnKind: WeatherKind? = nil) {
        self.kind = kind
        self.dawnKind = dawnKind
        self.atDawn = atDawn
        self.nightSky = nightSky
        self.dawnFog = dawnFog
        self.sunriseScore = sunriseScore
        self.dawnQuality = dawnQuality
        self.quality = quality
        self.sunsetScore = sunsetScore
        self.astroNight = astroNight
        self.moonLevel = moonLevel
        self.moonPercent = moonPercent
        self.moonFraction = moonFraction
        self.shootMoon = shootMoon
    }
}

/// Луна во время съёмки для пожелания «Луна» (30г.12, Алексей 12.11: «луну можно снимать и днем»; вариант А): тот же
/// ответ, что строка «Луна» карточки (`NightLight.moon`), чтобы форма и карточка не расходились.
public enum ShootMoon: Sendable, Equatable {
    /// Луна на небе в точку съёмки, освещена на `percent` %; `night` — солнце там ниже −6° (кончился синий час).
    case up(percent: Int, night: Bool)
    /// Луны на небе в съёмку нет: ответ карточки — `moonNear` (когда она на небе и насколько мимо) или `moonNone`.
    case away(NightLight)

    /// Солнце ниже этой высоты — ночь: луну там ждут как свет, и почти новая его не даст. Выше — день и сумерки,
    /// где месяц снимают сам по себе. −6° — конец синего часа (`SolarDay.civilB`), та же граница, что `SunTrack.visibleFrom`.
    public static let nightBelow = -6.0

    /// Днём и в сумерках «почти новая» — только у луны, которую не увидеть вовсе: меньше 3 % диска, сутки-двое у
    /// новолуния, рядом с солнцем. Порог исполнителя 30г.12, не слова Алексея; ночью — прежние веба 25 %.
    public static let unseenBelow = 3

    /// Из ответа строки карточки; `sunAltitude` — высота солнца в точке и минуте `moonUp`. `nil` — у карточки ответа нет.
    public static func make(_ card: NightLight?, sunAltitude: (LightPoint?) -> Double) -> ShootMoon? {
        switch card {
        case .moonUp(let p, _, let pct)?: .up(percent: pct, night: sunAltitude(p) < nightBelow)
        case let n? where n.isMoonAway: .away(n)
        default: nil
        }
    }
}

/// Предупреждение ключами словаря: `wc.<key>T` — заголовок, `wc.<key>M` — текст.
public struct WishClash: Sendable, Equatable {
    public var key: String
    public var params: [String: String]
    /// Слово неба в тексте: `qualSky.<q>` строчными.
    public var sky: DayQuality?
    /// Погода по облакам (31.3б); есть — слово берётся из неё, а не из `sky`.
    public var kind: WeatherKind?
    /// Слово пожелания в тексте: `wish.<w>` строчными.
    public var wish: Wish?
    /// «Луна» (30г.12): луны в съёмку нет — плашка говорит словами строки карточки (`moonNear` / `moonNone`).
    public var moon: NightLight?
    /// «Звёзды» (30г.11): все причины, почему Млечного Пути не будет видно, в порядке `StarsBlock`; плашка говорит их
    /// словами строки карточки, а не ключом `key`. Пусто — обычная плашка по ключу.
    public var stars: [StarsBlock] = []
}

public enum WishCheck {
    /// Чего ждёт пожелание от неба (веб `WANT`).
    static let want: [Wish: DayQuality] = [.clear: .excellent, .cloudy: .good, .fog: .fog]

    /// Сбылась ли погода пожелания (31.3б). Сплошные облака — тоже «Облачно»; снег — тоже «Осадки».
    public static func meets(_ w: Wish, _ k: WeatherKind, dawnFog: Bool) -> Bool {
        switch w {
        case .clear: k == .clear
        case .cloudy: k == .cloudy || k == .overcast
        case .fog: k == .fog || dawnFog
        case .rain: k.isWet
        default: true
        }
    }

    /// Сходится ли пожелание с прогнозом (веб `wishCheck`). `nil` — сходится.
    public static func check(_ w: Wish, sky: WishSky, city: Bool) -> WishClash? {
        let q = sky.quality
        switch w {
        case .any: return nil
        case .stars:
            // Все сработавшие причины сразу (30г.11, Алексей 12.11 «сделать форму как карточку»), условия — прежние веба:
            // белая ночь, небо не ясное по прогнозу, луна засветит (уровень 2), точка в черте города. Небо — ночное (31.6б).
            let why = StarsBlock.ordered(notDark: !sky.astroNight, clouds: sky.nightSky.flatMap { $0 == .excellent ? nil : $0 },
                                         moonPercent: sky.moonLevel == 2 ? (sky.moonPercent ?? 0) : nil,
                                         coreLow: false, city: city)
            if !why.isEmpty { return WishClash(key: "starsNone", params: [:], stars: why) }
            // «Луна помешает» — не причина «не будет видно» (снимать можно), поэтому только одна, как у веба.
            if sky.moonLevel == 1 { return WishClash(key: "moonDim", params: ["pct": String(sky.moonPercent ?? 0)]) }
            return nil
        case .sunset:
            if let s = sky.sunsetScore {
                if s < 50 { return WishClash(key: "dullSunset", params: ["score": String(s)]) }
            } else if q == .poor { return WishClash(key: "noSunset", params: [:], sky: q) }
            return nil
        case .sunrise:
            // 31.5: рассвет наравне с закатом — тот же порог балла и небо в окне рассвета, а не у заката.
            let dq = sky.dawnQuality ?? q
            if let s = sky.sunriseScore {
                if s < 50 { return WishClash(key: "dullSunrise", params: ["score": String(s)]) }
            } else if dq == .poor { return WishClash(key: "noSunrise", params: [:], sky: dq) }
            return nil
        case .rain:
            if let k = sky.shootKind { return k.isWet ? nil : WishClash(key: "noRain", params: [:], kind: k) }
            guard let q = sky.shootSky else { return nil }
            return q != .poor ? WishClash(key: "noRain", params: [:], sky: q) : nil
        case .moon:
            // Время съёмки известно (30г.12): сначала — будет ли луна на небе, как в строке карточки; «почти новая —
            // света не даст» только ночью, днём и в сумерках месяц снимают сам по себе. Без времени — как веб.
            switch sky.shootMoon {
            case .away(let n)?: return WishClash(key: "moonAway", params: [:], moon: n)
            case .up(let pct, let night)?:
                if pct < (night ? 25 : ShootMoon.unseenBelow) { return WishClash(key: "newMoon", params: ["pct": String(pct)]) }
            case nil:
                if sky.moonFraction < 0.25 {
                    return WishClash(key: "newMoon", params: ["pct": String(Int((sky.moonFraction * 100).rounded()))])
                }
            }
            if let k = sky.shootKind {
                return k.isWet || k == .overcast ? WishClash(key: "moonCloud", params: [:], kind: k) : nil
            }
            let mq = sky.shootSky
            return mq == .poor ? WishClash(key: "moonCloud", params: [:], sky: mq) : nil
        case .clear, .cloudy, .fog:
            if let k = sky.shootKind { return meets(w, k, dawnFog: sky.dawnFog) ? nil : WishClash(key: "wrongWx", params: [:], kind: k, wish: w) }
            guard let q = sky.shootSky else { return nil }
            // 31.4: туман у рассвета — тоже туман (веб считал «Туманом» весь день по туману 5–9 ч).
            if w == .fog && sky.dawnFog { return nil }
            return q != want[w] ? WishClash(key: "wrongWx", params: [:], sky: q, wish: w) : nil
        }
    }

    /// Первое несбывшееся пожелание (веб `wishesCheck`).
    public static func first(_ wishes: [Wish], sky: WishSky, city: Bool) -> WishClash? {
        for w in wishes { if let c = check(w, sky: sky, city: city) { return c } }
        return nil
    }
}
