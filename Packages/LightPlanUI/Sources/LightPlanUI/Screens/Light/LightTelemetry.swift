import Foundation
import LightPlanCore
import LightPlanData

/// Данные экрана «Свет» на одну минуту одних суток: порт `renderToday` и
/// `renderPro` из `light_plan:Light_Plan/beta/index.html` в чистую функцию —
/// без DOM, без SwiftUI, без побочных эффектов. `LightScreenModel` зовёт
/// `build(...)` на каждую минуту, `LightScreenView` только рисует то, что
/// вышло.
///
/// Слова приходят из словаря (`Lexicon`, итерация 14) уже готовыми строками —
/// `ProRow` хранит только текст, не ключ: единственное исключение, строка
/// астрономической ночи, разбирается прямо в строителе (`proAstroNight`).
public struct LightTelemetry: Equatable, Sendable {

    // MARK: - Шапка

    public struct Header: Equatable, Sendable {
        /// Погода шапки — виджет Apple: знак, градусы, состояние, мин/макс.
        public struct Weather: Equatable, Sendable {
            public let iconName: String
            public let temperature: String
            public let condition: String
            public let low: String
            public let high: String
        }
        public let locationName: String
        public let dateLabel: String
        public let note: String
        /// `nil` — настоящего прогноза на этот день нет: вместо погоды экран
        /// пишет `forecastNote`. Выдумка (28ж, слово Алексея 02.10) не рисуется.
        public let weather: Weather?
    }

    // MARK: - Показание купола (только для солнца — веб не трогает эти узлы
    // в лунном режиме, оставляя прежний текст; нативный `View` строится
    // заново каждый раз, поэтому честнее скрыть показание целиком, чем
    // держать текст солнца под изображением луны).

    public struct Readout: Equatable, Sendable {
        public let time: String
        public let phase: String
        public let sense: String
    }

    // MARK: - Тон состояния (делит цвет между «Условиями» и «что дальше»)

    public enum Gauge: Equatable, Sendable { case level(Int), stars }

    public struct Condition: Equatable, Sendable {
        public let gauge: Gauge
        public let text: String
    }

    public enum SunsetTone: Equatable, Sendable { case brass, green, ink, blue, muted }

    /// Оценка события наверху (31.5: рассвет до конца утреннего золотого часа, дальше — закат; `LightTelemetry.event`).
    public struct Sunset: Equatable, Sendable {
        public let text: String
        public let tone: SunsetTone
        /// 30з.6: короткое слово балла («с цветом», «спокойный») — подпись у времени события на дуге. `nil` — прогноза нет.
        public var word: String? = nil
    }

    public struct SkyRow: Equatable, Sendable {
        public let iconName: String
        public let text: String
    }

    public struct NextLightInfo: Equatable, Sendable {
        public let label: String
        public let value: String
        /// Тренд облачности — из прогноза; без прогноза `nil`, искры и слова нет.
        public let trend: [Double]?
        public let trendWord: String?
    }

    public struct ProRow: Equatable, Sendable {
        public let label: String
        public let value: String   // «—» или текст уже подставлен строителем
    }

    /// Плашка палитры предсказанного неба (`skySwatch` веба): градиент от зенита
    /// к горизонту и слово балла заката. Стоит над группой «Прогноз заката» и
    /// есть ровно тогда, когда есть сама группа: у обеих одно условие веба —
    /// у дня настоящий балл заката и ярусы облаков, время суток не смотрится.
    public struct Swatch: Equatable, Sendable {
        public let palette: SkyPalette
        public let word: String
    }

    public struct ProGroup: Equatable, Sendable {
        public let iconName: String
        public let title: String
        public let rows: [ProRow]
        public let swatch: Swatch?

        public init(iconName: String, title: String, swatch: Swatch? = nil, rows: [ProRow]) {
            self.iconName = iconName
            self.title = title
            self.rows = rows
            self.swatch = swatch
        }
    }

    public let header: Header
    public let readout: Readout?
    /// Тон состояния света уже с поправкой на непогоду (веб: пасмурно топит
    /// экспонометр в самый низ) — общий для «Условий» и «что дальше».
    public let tone: LightTone
    /// Цвет состояния — тот же `st.c`, каким купол красит зарево; для
    /// «отличного» тона именно он идёт в качестве акцента строк.
    public let stateColor: SkyColor
    public let condition: Condition
    /// Событие наверху на эту минуту (31.5, `SkyEvent.at`); `nil` — полярные сутки: ни восхода, ни заката.
    public let event: SkyEvent?
    /// Оценка события наверху — рассвета утром, заката после утреннего золотого часа (имя поля — с тех пор, как был один закат).
    public let sunset: Sunset
    /// Подпись строки золотого часа: «Рассвет · ср 18 нояб» / «Закат · ср 18 нояб» (31.5); полярные сутки — «Золотой час».
    public let goldenLabel: String
    /// «08:52 · золотой 08:13–09:21»: время восхода (заката) и золотой час этого события; полярные сутки — «—».
    public let golden: String
    public let light: String
    public let shadow: String
    /// Строки неба и ветра — из прогноза; без него `nil`, строк на экране нет.
    public let sky: SkyRow?
    public let wind: String?
    /// «Прогноз недоступен» / «Прогноз загружается…»; `nil`, пока у дня есть прогноз.
    public let forecastNote: String?
    /// `nil` скрывает строку «Воздух» целиком — прозрачный воздух не новость.
    public let air: String?
    public let next: NextLightInfo
    public let actionSubtitle: String
    public let proGroups: [ProGroup]

    // MARK: - Сборка

    /// - Parameters:
    ///   - moon: снимок луны на эту минуту — нужен только для первой группы
    ///     спойлера в лунном режиме (веб: спойлер отвечает тому же вопросу,
    ///     что и купол). `nil` в солнечном режиме — луну спойлер не показывает
    ///     вовсе, как и веб.
    public static func build(
        sun: SolarDay, t: Minutes, moon moonMode: Bool, moonSnapshot: MoonSnapshot?,
        weather: WeatherDay?, weatherStatus: WeatherStatus, air: AirSample?,
        headerLocationName: String, headerDateLabel: String, headerNote: String,
        lexicon: Lexicon, clock: ClockText, fahrenheit: Bool = false, terms: Bool = true,
        azimuths: Bool = true, eventDateLabel: String? = nil
    ) -> LightTelemetry {
        let raw = sun.state(at: t)
        // Небо минуты (31.2): осадки — в окне вокруг неё, не за сутки (снег ночью не закрывает вечер).
        let quality = weather?.quality(at: t)
        // Прогноза нет — одна астрономия; об этом пишем словами, а не рисуем выдуманное.
        let forecastNote: String? = weather == nil
            ? lexicon.t(weatherStatus == .loading ? "wx.loading" : "wx.unavailable") : nil

        // Плохая погода перебивает свет: небо закрыто — экспонометр падает в
        // самый низ (веб: `if (q === "poor") st = {...}`). Веб заменяет объект
        // `st` целиком, а не поле за полем — вместе с рекомендацией, делением
        // и тоном пропадает и `stars`: даже ночью в тумане прибор показывает
        // деления, а не звёздный знак. Цвет и слово состояния не задеты.
        let tone: LightTone = quality == .poor ? .neutral : raw.tone
        let stars = quality == .poor ? false : raw.stars
        let level = quality == .poor ? 1 : (raw.level ?? 1)
        let recText = quality == .poor ? lexicon.t("sun.overcast.rec") : lexicon.t("sun.\(raw.code.rawValue).rec")

        let gauge: Gauge = stars ? .stars : .level(level)
        let condition = Condition(gauge: gauge, text: recText)

        // Заголовок: как виджет Apple — иконка, температура, состояние, мин/макс.
        let header = Header(
            locationName: headerLocationName, dateLabel: headerDateLabel, note: headerNote,
            weather: weather.map { w in
                // Градусы — из часов прогноза (31.2): на минуту — по прямой между часами, ↓/↑ — минимум и максимум часов суток.
                let range = w.temperatureRange
                return Header.Weather(
                    iconName: w.signIconName(at: t),
                    temperature: "\(degreesText(w.temperature(at: t), fahrenheit))°",
                    condition: lexicon.t(w.condKey(at: t)),
                    low: "↓ \(degreesText(range?.low, fahrenheit))°",
                    high: "↑ \(degreesText(range?.high, fahrenheit))°")
            }
        )

        let readout: Readout? = moonMode ? nil : Readout(
            time: clock.fmt(t),
            phase: lexicon.t(phaseKey(raw.code, terms: terms)),
            sense: lexicon.t("sun.\(raw.code.rawValue).sense")
        )

        // Событие наверху (31.5, Алексей 18.11: «закаты и рассветы равнозначны»): до конца утреннего золотого часа — рассвет,
        // дальше — закат тех же суток. Полярные сутки — ни того, ни другого: оценки нет, строка — «Золотой час —», как было.
        let event = SkyEvent.at(t, sun: sun)
        let sunset: Sunset
        if let event, let score = weather?.score(event) {
            let word = sunsetWord(score, short: true, lexicon: lexicon)
            sunset = Sunset(text: "\(word) · \(score) / 100",
                            tone: score >= 75 ? .brass : score >= 50 ? .green : score >= 28 ? .ink : .blue, word: word)
        } else {
            // Прогноза нет вовсе — честная надпись; прогноз есть, а часа события в нём нет — «нет данных на этот день».
            sunset = Sunset(text: forecastNote ?? lexicon.t("card.noDataDay"), tone: .muted)
        }

        // Строка золотого часа — о том же событии: «Рассвет · ср 18 нояб  08:52 · золотой 08:13–09:21» (даты просил Алексей,
        // «чтобы люди не путались»). Золотой час утром — от −4° до +6° (`blueA…goldenA`), вечером — от +6° до −4°
        // (`goldenB…blueB`); солнце не поднимается до +6° — край золотого часа у полудня. Полярные сутки — «Золотой час —».
        let goldenLabel: String
        let golden: String
        switch event {
        case .dawn?:
            goldenLabel = eventLabel("tele.dawnOn", "tele.sunrise", eventDateLabel, lexicon)
            golden = lexicon.t("tele.eventGolden", ["t": clock.fmt(sun.rise),
                                                    "range": tightRange(sun.blueA, sun.goldenA ?? sun.solarNoon, clock)])
        case .sunset?:
            goldenLabel = eventLabel("tele.sunsetOn", "tele.sunset", eventDateLabel, lexicon)
            golden = lexicon.t("tele.eventGolden", ["t": clock.fmt(sun.set),
                                                    "range": tightRange(sun.goldenB ?? sun.solarNoon, sun.blueB, clock)])
        case nil:
            goldenLabel = lexicon.t("tele.golden")
            golden = "—"
        }

        let sky = weather.map {
            SkyRow(iconName: $0.signIconName(at: t), text: "\(lexicon.t($0.skyKey(at: t))) · \($0.cloud(at: t))%")
        }
        let wind = weather.map { windLine($0, lexicon: lexicon) }

        let next = buildNextLight(sun: sun, t: t, event: event, weather: weather, lexicon: lexicon)

        // Подпись под «Запланировать съёмку» (31.6б) — золотой час того же события, что строка сводки: утром до конца утреннего
        // золотого часа — утренний, дальше — вечерний. До 31.6б она всегда была вечерней. Полярные сутки — как было.
        let actionSubtitle: String = tone == .stars
            ? (sun.astroB != nil ? clock.range(sun.astroB, (sun.astroA ?? 0) + 1440) : lexicon.t("sun.whiteNight"))
            : event == .dawn ? clock.range(sun.blueA, sun.goldenA ?? sun.solarNoon)
            : event == .sunset ? clock.range(sun.goldenB ?? sun.solarNoon, sun.blueB)
            : clock.range(sun.goldenB, sun.blueB)

        let proGroups = buildProGroups(
            sun: sun, t: t, event: event, weather: weather, weatherStatus: weatherStatus,
            moonSnapshot: moonMode ? moonSnapshot : nil, lexicon: lexicon, clock: clock,
            fahrenheit: fahrenheit, terms: terms, azimuths: azimuths
        )

        return LightTelemetry(
            header: header, readout: readout, tone: tone, stateColor: raw.color, condition: condition,
            event: event, sunset: sunset, goldenLabel: goldenLabel, golden: golden, light: lexicon.t("sun.\(raw.code.rawValue).light"),
            shadow: lexicon.t("shadow.\(sun.shadowWord(at: t).rawValue)"), sky: sky, wind: wind,
            forecastNote: forecastNote,
            air: weather == nil ? nil : Weather.airWord(air).map { lexicon.t($0.rawValue) },
            next: next, actionSubtitle: actionSubtitle, proGroups: proGroups
        )
    }

    /// Слово фазы под временем на куполе. Без терминов (ответ 6 Алексея, 31.10) астрономические сумерки — «Глубокие сумерки»
    /// (то же слово, что у навигационных, `sun.deepDusk.label`), астрономическая ночь — «Ночь»; остальные слова и так простые.
    static func phaseKey(_ code: LightCode, terms: Bool) -> String {
        guard !terms else { return "sun.\(code.rawValue).label" }
        switch code {
        case .astroDawn, .astroDusk: return "sun.deepDusk.label"
        case .astroNight: return "sun.night.label"
        default: return "sun.\(code.rawValue).label"
        }
    }

    // MARK: - «Что дальше» и спарклайн тренда

    private static func buildNextLight(sun: SolarDay, t: Minutes, event: SkyEvent?, weather: WeatherDay?, lexicon: Lexicon) -> NextLightInfo {
        let nl = sun.nextLight(at: t)
        let label = lexicon.t("next.\(nl.key.rawValue)")
        let value: String
        if let minutes = nl.minutes {
            value = durShort(minutes, lexicon: lexicon)
        } else {
            value = lexicon.t(sun.polar == .day ? "sun.noSet" : "sun.noRise")
        }
        guard let weather else { return NextLightInfo(label: label, value: value, trend: nil, trendWord: nil) }
        // 31.6: тренд — к окну события наверху (утром — часы вокруг восхода), а не всегда 16…21.
        let trend = weather.trend(event ?? .sunset)
        guard let c0 = trend.first, let c1 = trend.last else {
            return NextLightInfo(label: label, value: value, trend: nil, trendWord: nil)
        }
        let trendWord = c1 < c0 - 12 ? lexicon.t("trend.clearing")
            : c1 > c0 + 12 ? lexicon.t("trend.closing") : lexicon.t("trend.same")
        return NextLightInfo(label: label, value: value, trend: trend, trendWord: trendWord)
    }

    // MARK: - Спойлер «Подробно»

    private static func buildProGroups(
        sun: SolarDay, t: Minutes, event: SkyEvent?, weather: WeatherDay?, weatherStatus: WeatherStatus,
        moonSnapshot: MoonSnapshot?, lexicon: Lexicon, clock: ClockText, fahrenheit: Bool, terms: Bool,
        azimuths: Bool
    ) -> [ProGroup] {
        var groups: [ProGroup] = []

        // Градусы направления и высоты — переключатель «Азимуты» (опись 30г.2 № 66 и § 2): без него строк азимута и высоты нет,
        // у восхода, полудня и заката остаётся одно время.
        func at(_ m: Minutes, _ deg: String) -> String { azimuths ? "\(clock.fmt(m)) · \(deg)°" : clock.fmt(m) }

        if let mo = moonSnapshot {
            var rows = [ProRow(label: lexicon.t("pro.phase"),
                               value: "\(lexicon.t(mo.phase.name.rawValue)) · \(Int((mo.phase.fraction * 100).rounded()))%")]
            if azimuths {
                rows.append(ProRow(label: lexicon.t("pro.azimuth"), value: "\(deg1(mo.azimuth))° · \(dirOf(mo.azimuth, lexicon: lexicon))"))
                rows.append(ProRow(label: lexicon.t("pro.altitude"), value: signedDeg1(mo.altitude)))
            }
            rows += [
                ProRow(label: lexicon.t("pro.rise"), value: mo.arc.map { at($0.rise, deg0(mo.riseAzimuth ?? 0)) } ?? "—"),
                ProRow(label: lexicon.t("pro.set"), value: mo.arc.map { at($0.set, deg0(mo.setAzimuth ?? 0)) } ?? "—"),
                ProRow(label: lexicon.t("pro.distance"), value: lexicon.t("pro.distKm", ["n": groupedNumber(mo.distance)])),
            ]
            groups.append(ProGroup(iconName: "moon", title: lexicon.t("pro.moonNow"), rows: rows))
        }

        let e = sun.elevation(at: t)
        let az = sun.azimuth(at: t)
        let shadow = sun.shadowRatio(at: t)
        let shadowRow = ProRow(label: lexicon.t("pro.shadowLen"),
                               value: shadow.map { lexicon.t("pro.shadowOf", ["n": $0 < 10 ? String(format: "%.2f", $0) : String(format: "%.1f", $0)]) } ?? "—")
        // Длина тени — не градусы, остаётся и без «Азимутов» (опись № 60).
        groups.append(ProGroup(iconName: "sun", title: lexicon.t("pro.sunNow"), rows: azimuths ? [
            ProRow(label: lexicon.t("pro.azimuth"), value: "\(deg1(az))° · \(dirOf(az, lexicon: lexicon))"),
            ProRow(label: lexicon.t("pro.altitude"), value: signedDeg1(e)),
            shadowRow,
        ] : [shadowRow]))

        let dayLenParts = sun.rise.flatMap { rise in sun.set.map { set in clock.fmt(set - rise) } }?.split(separator: ":") ?? []
        let dayLenH = dayLenParts.first.map(String.init) ?? "0"
        let dayLenM = dayLenParts.count > 1 ? String(dayLenParts[1]) : "00"
        groups.append(ProGroup(iconName: "clock", title: lexicon.t("pro.dayCourse"), rows: [
            ProRow(label: lexicon.t("pro.rise"), value: sun.rise.map { at($0, deg0(sun.azimuth(at: $0))) } ?? "—"),
            ProRow(label: lexicon.t("pro.solarNoon"), value: at(sun.solarNoon, String(format: "%.1f", sun.maxElevation))),
            ProRow(label: lexicon.t("pro.sunset"), value: sun.set.map { at($0, deg0(sun.azimuth(at: $0))) } ?? "—"),
            ProRow(label: lexicon.t("pro.dayLen"), value: lexicon.t("pro.dayLenFmt", ["h": dayLenH, "m": dayLenM])),
        ]))

        groups.append(ProGroup(iconName: "sunset", title: lexicon.t("pro.goldenBlue"), rows: [
            ProRow(label: lexicon.t("pro.goldenAM"), value: clock.range(sun.blueA, sun.goldenA)),
            ProRow(label: lexicon.t("pro.goldenPM"), value: clock.range(sun.goldenB, sun.blueB)),
            ProRow(label: lexicon.t("pro.blueAM"), value: clock.range(sun.civilA, sun.blueA)),
            ProRow(label: lexicon.t("pro.bluePM"), value: clock.range(sun.blueB, sun.civilB)),
        ]))

        // Астрономическая ночь: прочерк с особым словом «белая ночь», а не
        // просто «—» — единственная строка спойлера, где отсутствие значения
        // говорит не «нет данных», а «у этих суток нет темноты вовсе».
        // Группа целиком — термины (опись 30г.2 № 67): без переключателя её нет.
        let astroNightValue: String
        if let astB = sun.astroB { astroNightValue = clock.range(astB, (sun.astroA ?? 0) + 1440) }
        else { astroNightValue = lexicon.t("pro.whiteNight") }
        if terms { groups.append(ProGroup(iconName: "moon", title: lexicon.t("pro.twilight"), rows: [
            ProRow(label: lexicon.t("pro.civil"), value: clock.range(sun.set, sun.civilB)),
            ProRow(label: lexicon.t("pro.nautical"), value: clock.range(sun.civilB, sun.nauticalB)),
            ProRow(label: lexicon.t("pro.astro"),
                   value: sun.astroB != nil ? clock.range(sun.nauticalB, sun.astroB) : clock.range(sun.nauticalB, (sun.nauticalA ?? 0) + 1440)),
            ProRow(label: lexicon.t("pro.astroNight"), value: astroNightValue),
        ])) }

        // «Источник» говорит честно, откуда прогноз: сам Open-Meteo, наш сервер или «нет прогноза».
        let sourceRow = ProRow(label: lexicon.t("pro.source"), value: lexicon.t(Self.sourceKey(weather == nil ? .unavailable : weatherStatus)))
        if let weather {
            groups.append(ProGroup(iconName: "cloud", title: lexicon.t("pro.weather"), rows: [
                ProRow(label: lexicon.t("pro.sky"), value: lexicon.t(weather.skyKey(at: t))),
                ProRow(label: lexicon.t("pro.cloud"), value: "\(weather.cloud(at: t))%"),
                // Спойлер пишет единицу буквой («°C»), не голым знаком градуса —
                // в шапке и телеметрии её нет, там единица подразумевается,
                // здесь веб называет её явно (`tempOut(...) + " " + unitLabel()`).
                ProRow(label: lexicon.t("pro.temp"), value: "\(degreesText(weather.temperature(at: t), fahrenheit)) \(fahrenheit ? "°F" : "°C")"),
                ProRow(label: lexicon.t("pro.wind"), value: windLine(weather, lexicon: lexicon)),
                sourceRow,
            ]))
        } else {
            groups.append(ProGroup(iconName: "cloud", title: lexicon.t("pro.weather"), rows: [sourceRow]))
        }

        // Прогноз рассвета и заката по ярусам — только когда есть настоящие данные (31.5: оба, первым — тот, что сейчас наверху;
        // Алексей 18.11 «Тот, что наверху»). У каждого своё окно неба (`SkyPalette` на ярусах своего часа).
        if let weather {
            let order: [SkyEvent] = event == .dawn ? [.dawn, .sunset] : [.sunset, .dawn]
            for e in order {
                guard let score = weather.score(e), let layers = weather.layers(e) else { continue }
                let word = eventWord(score, e, lexicon: lexicon)
                let swatch = SkyPalette(weather: weather, event: e).map { Swatch(palette: $0, word: word) }
                groups.append(ProGroup(iconName: e == .dawn ? "sunrise" : "sunset",
                                       title: lexicon.t(e == .dawn ? "pro.dawnForecast" : "pro.sunsetForecast"), swatch: swatch, rows: [
                    ProRow(label: lexicon.t("pro.score"), value: lexicon.t("pro.scoreOf", ["n": "\(score)", "word": word])),
                    ProRow(label: lexicon.t("pro.layerLow"), value: lexicon.t("pro.pctNote", ["n": "\(Int(layers.low.rounded()))", "note": lexicon.t("pro.layerLowNote")])),
                    ProRow(label: lexicon.t("pro.layerMid"), value: lexicon.t("pro.pctNote", ["n": "\(Int(layers.mid.rounded()))", "note": lexicon.t("pro.layerMidNote")])),
                    ProRow(label: lexicon.t("pro.layerHigh"), value: lexicon.t("pro.pctNote", ["n": "\(Int(layers.high.rounded()))", "note": lexicon.t(e == .dawn ? "pro.layerHighDawnNote" : "pro.layerHighNote")])),
                    ProRow(label: lexicon.t("pro.humidity"), value: "\(Int(layers.humidity.rounded()))%"),
                ]))
            }
        }

        return groups
    }

    // MARK: - Мелкие помощники (порт мелких функций веба)

    /// Ключ слова строки «Источник» (28ж): есть прогноз — по пути, нет — «нет прогноза».
    static func sourceKey(_ status: WeatherStatus) -> String {
        switch status {
        case .live(.direct): "pro.srcLive"
        case .live(.proxy): "pro.srcProxy"
        case .loading, .unavailable: "pro.srcNone"
        }
    }

    /// Целые градусы из °C прогноза. Фаренгейт считается из неокруглённого значения, как `tempShow` веба; округление — от нуля
    /// (−0,5 → −1). До 31.2 здесь был `tempAt` веба — средняя за сутки ± 5° синусом с пиком в 16:00, не прогноз (Томск 17.11: «+3» при −0,8).
    static func degrees(_ celsius: Double, _ fahrenheit: Bool = false) -> Int {
        Int((fahrenheit ? celsius * 9 / 5 + 32 : celsius).rounded())
    }

    /// «−1» или «—», если часов прогноза нет: число не выдумывается.
    static func degreesText(_ celsius: Double?, _ fahrenheit: Bool) -> String {
        celsius.map { "\(degrees($0, fahrenheit))" } ?? "—"
    }

    static func windLine(_ w: WeatherDay, lexicon: Lexicon) -> String {
        var out = lexicon.t("tele.windVal", ["n": "\(w.wind)"]) + " · " + windWord(w.wind, lexicon: lexicon)
        if let dir = w.windDirection, w.wind > 1 {
            out += " · " + lexicon.t("wind.from", ["dir": dirOf(dir, lexicon: lexicon)])
        }
        if w.gust >= w.wind + 3 {
            out += " · " + lexicon.t("wind.gust", ["n": "\(w.gust)"])
        }
        return out
    }

    private static func windWord(_ w: Int, lexicon: Lexicon) -> String {
        w <= 1 ? lexicon.t("wind.calm") : w <= 3 ? lexicon.t("wind.light")
            : w <= 6 ? lexicon.t("wind.moderate") : lexicon.t("wind.strong")
    }

    static func durShort(_ m: Minutes, lexicon: Lexicon) -> String {
        let whole = max(0, Int(m.rounded()))
        if whole < 60 { return lexicon.t("durS.minutes", ["m": "\(whole)"]) }
        let h = whole / 60, mm = whole % 60
        return mm != 0 ? lexicon.t("durS.hoursMins", ["h": "\(h)", "m": "\(mm)"]) : lexicon.t("durS.hours", ["h": "\(h)"])
    }

    /// Подпись строки события: «Рассвет · ср 18 нояб»; даты нет — одно имя события.
    private static func eventLabel(_ dated: String, _ plain: String, _ date: String?, _ lexicon: Lexicon) -> String {
        date.map { lexicon.t(dated, ["d": $0]) } ?? lexicon.t(plain)
    }

    /// Промежуток без пробелов у тире («08:13–09:21»): строке события тесно рядом с датой (на 390 pt — 342 pt на подпись и значение).
    /// 12-часовой вид — как у `ClockText.range` (свой формат платформы).
    static func tightRange(_ a: Minutes?, _ b: Minutes?, _ clock: ClockText) -> String {
        clock.range(a, b).replacingOccurrences(of: "\u{00A0}–\u{00A0}", with: "–")
    }

    /// Длинное слово балла события: у заката — веба (`sunsetWord`), у рассвета — свои (`dawnW.*`, 31.5) с теми же порогами.
    static func eventWord(_ s: Int, _ e: SkyEvent, lexicon: Lexicon) -> String {
        guard e == .dawn else { return sunsetWord(s, short: false, lexicon: lexicon) }
        return s >= 75 ? lexicon.t("dawnW.beautiful") : s >= 50 ? lexicon.t("dawnW.color")
            : s >= 28 ? lexicon.t("dawnW.calm") : lexicon.t("dawnW.none")
    }

    /// Короткое и длинное слово закатного балла (веб `sunsetShort`/`sunsetWord`). Короткие («красивый», «спокойный») подходят
    /// и рассвету — им и подписан рассвет на дуге.
    static func sunsetWord(_ s: Int, short: Bool, lexicon: Lexicon) -> String {
        let prefix = short ? "sunsetS" : "sunsetW"
        return s >= 75 ? lexicon.t("\(prefix).beautiful") : s >= 50 ? lexicon.t("\(prefix).color")
            : s >= 28 ? lexicon.t("\(prefix).calm") : lexicon.t("\(prefix).none")
    }

    /// Румб по азимуту — ключ `dirs` несёт все 16 через запятую, как в вебе.
    static func dirOf(_ az: Degrees, lexicon: Lexicon) -> String {
        let dirs = lexicon.t("dirs").split(separator: ",")
        guard !dirs.isEmpty else { return "" }
        let idx = Int((az / 22.5).rounded()) % dirs.count
        return String(dirs[idx >= 0 ? idx : idx + dirs.count])
    }

    private static func deg0(_ d: Degrees) -> String { String(format: "%.0f", d) }
    private static func deg1(_ d: Degrees) -> String { String(format: "%.1f", d) }
    private static func signedDeg1(_ d: Degrees) -> String { (d >= 0 ? "+" : "−") + String(format: "%.1f", abs(d)) + "°" }

    private static func groupedNumber(_ v: Double) -> String {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.maximumFractionDigits = 0
        return f.string(from: NSNumber(value: v.rounded())) ?? "\(Int(v.rounded()))"
    }
}

/// Снимок луны на минуту `t` для купола-в-режиме-луны и первой группы
/// спойлера — собирается вызывающим (`LightScreenModel`), потому что нужен
/// `Place`, а `LightTelemetry.build` его не берёт: остальные 90% строк экрана
/// про луну не знают вовсе.
public struct MoonSnapshot: Sendable {
    public let phase: MoonPhase
    public let azimuth: Degrees
    public let altitude: Degrees
    public let distance: Double
    public let arc: MoonArc?
    public let riseAzimuth: Degrees?
    public let setAzimuth: Degrees?

    public init(phase: MoonPhase, azimuth: Degrees, altitude: Degrees, distance: Double,
                arc: MoonArc?, riseAzimuth: Degrees?, setAzimuth: Degrees?) {
        self.phase = phase
        self.azimuth = azimuth
        self.altitude = altitude
        self.distance = distance
        self.arc = arc
        self.riseAzimuth = riseAzimuth
        self.setAzimuth = setAzimuth
    }
}
