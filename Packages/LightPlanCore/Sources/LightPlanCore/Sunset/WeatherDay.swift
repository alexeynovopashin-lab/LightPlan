import Foundation

/// Один час прогноза (веб — запись `byHour[hh]` внутри `buildWx`).
///
/// `low`/`mid`/`high`/`humidity` уже несут запасное значение, если Open-Meteo
/// не прислал соответствующий ряд вовсе (веб `has(k)`, проверка на весь ряд,
/// не на час): `low` — общая облачность, `mid`/`high` — ноль, влажность — 50.
/// Отдельные часы с `null` внутри присутствующего ряда — редкий случай API,
/// не измеренный в проде (замер 22 сентября 2026: 504 часа основного прогноза
/// и 120 часов воздуха, ни одного `null`); не переносится, см. DECISIONS
/// «Погода — null внутри присутствующего ряда» (итерация 10).
public struct HourRecord: Sendable, Equatable {
    public let cloud: Double
    public let code: Int
    public let temperature: Double
    public let low: Double
    public let mid: Double
    public let high: Double
    public let humidity: Double
    public let windSpeed: Double
    public let windDirection: Double?
    public let windGusts: Double?
    /// Осадки за час, мм (31.2: окно осадков вокруг заката и выбранного момента, `WeatherDay.wet`). Веб их по часам не хранит.
    public let precipitation: Double
    /// Средние низкие облака на 50, 100 и 150 км к закату и к рассвету в этот час, % (31.3). `nil` — ответа нет.
    public let lowToSunset: Double?
    public let lowToSunrise: Double?

    /// Низкие облака, которые мешают свету события, — то же число, что в балле.
    public func effectiveLow(_ event: SkyEvent) -> Double {
        SunsetScore.effectiveLow(low, horizon: event == .dawn ? lowToSunrise : lowToSunset)
    }

    /// Балл неба этого часа как заката или рассвета.
    func score(_ event: SkyEvent, air: AirSample? = nil) -> Int {
        SunsetScore.score(low: low, horizon: event == .dawn ? lowToSunrise : lowToSunset, mid: mid, high: high, air: air)
    }

    public init(cloud: Double, code: Int, temperature: Double, low: Double, mid: Double, high: Double,
                humidity: Double, windSpeed: Double, windDirection: Double?, windGusts: Double?, precipitation: Double = 0,
                lowToSunset: Double? = nil, lowToSunrise: Double? = nil) {
        self.lowToSunset = lowToSunset
        self.lowToSunrise = lowToSunrise
        self.precipitation = precipitation
        self.cloud = cloud
        self.code = code
        self.temperature = temperature
        self.low = low
        self.mid = mid
        self.high = high
        self.humidity = humidity
        self.windSpeed = windSpeed
        self.windDirection = windDirection
        self.windGusts = windGusts
    }
}

/// Почасовой ответ Open-Meteo `/v1/forecast`, как есть — сырые ряды одной
/// длины на `time`. Поля, которые веб читает через `has(k)` (весь ряд есть
/// или его нет вовсе), — необязательные массивы; `cloud`, `temperature`,
/// `windSpeed`, `precipitation`, `weatherCode` веб читает без проверки, и
/// здесь они обязательны той же логикой (§ 4.6 плана).
public struct HourlyWeather: Sendable, Equatable {
    /// Местное время часа, как отдаёт `timezone=auto`: `"yyyy-MM-ddTHH:mm"`.
    /// Не парсится в `Date` — календарная дата и час читаются из строки, как
    /// в вебе (`dt.slice(0,10)`, `+dt.slice(11,13)`).
    public let time: [String]
    public let cloud: [Double]
    public let cloudLow: [Double]?
    public let cloudMid: [Double]?
    public let cloudHigh: [Double]?
    public let humidity: [Double]?
    public let temperature: [Double]
    public let windSpeed: [Double]
    public let windDirection: [Double]?
    public let windGusts: [Double]?
    public let precipitation: [Double]
    public let weatherCode: [Int]
    /// Низкие облака к закату и к рассвету (31.3), той же длины, что `time`; `nil` — ответа нет (весь ряд или час).
    public var lowToSunset: [Double?]?
    public var lowToSunrise: [Double?]?

    public init(time: [String], cloud: [Double], cloudLow: [Double]? = nil, cloudMid: [Double]? = nil,
                cloudHigh: [Double]? = nil, humidity: [Double]? = nil, temperature: [Double],
                windSpeed: [Double], windDirection: [Double]? = nil, windGusts: [Double]? = nil,
                precipitation: [Double], weatherCode: [Int]) {
        self.time = time
        self.cloud = cloud
        self.cloudLow = cloudLow
        self.cloudMid = cloudMid
        self.cloudHigh = cloudHigh
        self.humidity = humidity
        self.temperature = temperature
        self.windSpeed = windSpeed
        self.windDirection = windDirection
        self.windGusts = windGusts
        self.precipitation = precipitation
        self.weatherCode = weatherCode
    }
}

/// Осадки по коду WMO часа (31.2, Томск 17.11: ночной снег назывался «Дождь»).
public enum Precip: String, Sendable, Equatable {
    case rain, snow

    /// 71–77 — снег и снежные зёрна, 85–86 — снегопад-ливень; прочее от 51 (морось, дождь, ледяной дождь, ливень, гроза) — дождь;
    /// до 51 (ясно, облачно, туман) — осадков нет.
    public static func of(code: Int) -> Precip? {
        guard code >= 51 else { return nil }
        return (71...77).contains(code) || (85...86).contains(code) ? .snow : .rain
    }
}

/// Прогноз одних суток, собранный из почасового ответа (порт `buildWx`).
public struct WeatherDay: Sendable, Equatable {
    /// Категория дня: туман в окне заката (`fog`, 31.4) → `.fog`, осадки в окне заката (`precip`, 31.2) → `.poor`, иначе — категория
    /// закатного балла (`sky`). Осадки и туман, кончившиеся за много часов до заката, её не портят — у веба (`webQuality`) их хватало
    /// на весь день (туман 5–9 ч делал «Туманом» и закат).
    public let quality: DayQuality
    /// Небо без осадков и тумана: категория закатного балла (без ярусов — по облачности дня). Из него `quality(at:)` берёт категорию
    /// момента, когда вокруг него сухо и нет тумана.
    public let sky: DayQuality
    /// Осадки в окне заката (±`wetWindowHours` от его часа); без заката (полярные сутки) — по суткам, как у веба. `nil` — сухо.
    public let precip: Precip?
    /// Туман (коды 45, 48) в окне заката — то же окно, что у осадков (31.4); без заката — туман 5–9 ч, как у веба.
    public let fog: Bool
    /// Туман в окне рассвета (±`wetWindowHours` от часа восхода; без восхода — туман 5–9 ч, как у веба). Это прежний «утренний туман»
    /// веба для того, что смотрит на утро: оценка рассвета в виджетах, пожелание «Туман» (31.4: категория дня его больше не несёт).
    public let dawnFog: Bool
    /// Категория по правилу веба (`buildWx`: туман 5–9 ч → «туман», осадки за сутки > 0,5 мм или код в 15 ч ≥ 51 → «плохо» на весь
    /// день) — только для сверки с вебом (`WeatherDayParityTests`); экраны читают `quality`.
    public let webQuality: DayQuality
    /// Часы суток 0…23 (местные), из которых собран день: температура и осадки на выбранный момент.
    public let hours: [Int: HourRecord]
    /// Температура в 00:00 следующих суток — чтобы между 23:00 и полуночью тоже была прямая, а не ступенька. `nil` — следующих суток нет.
    public let nextMidnight: Double?
    public let cloud: Int
    /// Закатный балл с поправкой на аэрозоль; `nil` — часа заката в прогнозе нет.
    public let sunset: Int?
    /// Час заката целиком — сунсет-панель читает температуру и ветер отсюда,
    /// а не синусоиду от суточного среднего (веб: замер мазал на 4.7–6.3°).
    public let layers: HourRecord?
    public let temperatureBase: Int
    public let wind: Int
    /// Градусы, откуда дует; `nil` — направления нет (ветер переменился со
    /// всех сторон за сутки), не округляется — как в вебе.
    public let windDirection: Double?
    public let gust: Int
    /// Облачность часов 16…21 — тренд к окну съёмки, не округляется.
    public let trend: [Double]
    /// Тренд к окну рассвета (31.6, пара `trend`): облачность часов `h − 3 … h + 2` вокруг часа восхода `h` — тоже шесть часов,
    /// больше до события, чем после, как 16…21 у заката. Восхода нет (полярные сутки) — `trend`.
    public let dawnTrend: [Double]
    /// `false` — это выдумка (`MockWeather`), не настоящий прогноз.
    public let real: Bool
    /// Рассветный балл (30б.2в-6, слова Алексея 27.10: «та же формула в час рассвета»): ярусы облаков и влажность в час восхода и аэрозоль
    /// того часа, та же `SunsetScore.score`, что у заката. `nil` — рассвета нет (полярные сутки, ночь) или часа восхода в прогнозе нет:
    /// число не выдумывается. Читают виджеты, «Свет» (31.5: верх экрана до конца утреннего золотого часа и группа «Прогноз рассвета»),
    /// пожелание «Рассвет» в форме.
    public let sunrise: Int?
    /// Час восхода целиком (31.5, пара `layers`): ярусы и влажность «Прогноза рассвета» и окно неба рассвета (`SkyPalette`).
    /// `nil` — восхода нет или часа восхода в прогнозе нет.
    public let dawnLayers: HourRecord?
    /// Осадки в окне рассвета (31.5, пара `precip`): то же окно ±`wetWindowHours`, что у заката, вокруг часа восхода. `nil` — сухо.
    /// Восхода нет — осадки дня, как `dawnQuality` = категория дня (31.5б: знак дня утром не теряет капли полярной ночью).
    public let dawnPrecip: Precip?
    /// Небо рассвета (31.5, пара `quality`): туман в окне рассвета → `.fog`, осадки в нём → `.poor`, иначе — категория рассветного
    /// балла. Восхода нет (полярные сутки) — категория дня, как было.
    public let dawnQuality: DayQuality

    public init(quality: DayQuality, cloud: Int, sunset: Int?, layers: HourRecord?, temperatureBase: Int,
                wind: Int, windDirection: Double?, gust: Int, trend: [Double], real: Bool, sunrise: Int? = nil,
                sky: DayQuality? = nil, precip: Precip? = nil, webQuality: DayQuality? = nil,
                hours: [Int: HourRecord] = [:], nextMidnight: Double? = nil, fog: Bool? = nil, dawnFog: Bool? = nil,
                dawnLayers: HourRecord? = nil, dawnPrecip: Precip? = nil, dawnQuality: DayQuality? = nil,
                dawnTrend: [Double]? = nil) {
        self.dawnTrend = dawnTrend ?? trend
        self.sunrise = sunrise
        self.dawnLayers = dawnLayers
        // Неба рассвета не дали (выдумка, старые тесты) — рассвет повторяет закат целиком: и категорию, и осадки.
        self.dawnPrecip = dawnQuality == nil ? (dawnPrecip ?? precip) : dawnPrecip
        self.quality = quality
        self.sky = sky ?? quality
        self.precip = precip
        // Без часов (выдумка `MockWeather`) туман — как у категории: день тумана туманен и утром, как у веба.
        self.fog = fog ?? (quality == .fog)
        self.dawnFog = dawnFog ?? (quality == .fog)
        self.dawnQuality = dawnQuality ?? quality
        self.webQuality = webQuality ?? quality
        self.hours = hours
        self.nextMidnight = nextMidnight
        self.cloud = cloud
        self.sunset = sunset
        self.layers = layers
        self.temperatureBase = temperatureBase
        self.wind = wind
        self.windDirection = windDirection
        self.gust = gust
        self.trend = trend
        self.real = real
    }
}

extension WeatherDay {
    /// Полуширина окна осадков и тумана, часы (31.2, туман — 31.4): закат, рассвет и выбранный момент судятся по часам `h − 2 … h + 2`.
    /// Почасовые осадки Open-Meteo — сумма за предыдущий час, так что окно видит примерно 3 часа до и 2 после. Два часа — это и сырой
    /// воздух с низкими облаками сразу после осадков, и ошибка прогноза по времени (час-два); дальше небо уже решают ярусы облаков часа
    /// заката, а их балл читает сам.
    public static let wetWindowHours = 2

    /// Часы окна вокруг часа (`wetWindowHours` в обе стороны); часов за краем суток нет.
    static func window(_ hours: [Int: HourRecord], around hour: Int) -> [HourRecord] {
        ((hour - wetWindowHours)...(hour + wetWindowHours)).compactMap { hours[$0] }
    }

    /// Осадки в окне вокруг часа: есть час с кодом ≥ 51 или сумма за окно > 0,5 мм (порог веба на сутки, здесь — на окно).
    /// Вид — по большинству часов с осадками (поровну — снег); сумма без кодов — дождь.
    public static func wet(_ hours: [Int: HourRecord], around hour: Int) -> Precip? {
        wet(window(hours, around: hour))
    }

    /// Туман в окне вокруг часа (31.4): есть час с кодом 45 или 48 — тем же окном, что осадки.
    public static func foggy(_ hours: [Int: HourRecord], around hour: Int) -> Bool {
        window(hours, around: hour).contains { isFog(code: $0.code) }
    }

    /// Коды тумана WMO: 45 — туман, 48 — туман с изморозью (веб `buildWx`).
    static func isFog(code: Int) -> Bool { code == 45 || code == 48 }

    static func wet(_ records: [HourRecord]) -> Precip? {
        let kinds = records.compactMap { Precip.of(code: $0.code) }
        let sum = records.reduce(0) { $0 + $1.precipitation }
        guard !kinds.isEmpty || sum > 0.5 else { return nil }
        let snow = kinds.filter { $0 == .snow }.count
        return !kinds.isEmpty && snow * 2 >= kinds.count ? .snow : .rain
    }

    /// Час суток для минуты, `0…23` (минуты за краем суток держат крайний час).
    static func hour(of minute: Double) -> Int { Int(min(23, max(0, (minute / 60).rounded()))) }

    /// Осадки около выбранной минуты (окно `wetWindowHours`); часов нет — осадки дня.
    public func precip(at minute: Double) -> Precip? {
        hours.isEmpty ? precip : Self.wet(hours, around: Self.hour(of: minute))
    }

    /// Туман около выбранной минуты (окно `wetWindowHours`, 31.4); часов нет — туман дня.
    public func fog(at minute: Double) -> Bool {
        hours.isEmpty ? fog : Self.foggy(hours, around: Self.hour(of: minute))
    }

    /// Категория неба на выбранную минуту — по окну вокруг неё: туман рядом — `.fog`, осадки рядом — `.poor`, иначе — небо дня без
    /// осадков и тумана (`sky`). Часов нет — категория дня.
    public func quality(at minute: Double) -> DayQuality {
        if hours.isEmpty { return quality }
        if fog(at: minute) { return .fog }
        return precip(at: minute) != nil ? .poor : sky
    }

    /// Температура на минуту суток, °C, из часов прогноза: между часами — по прямой, за краем — ближайший час.
    /// `nil` — часов нет вовсе: число не выдумывается (Алексей 02.10, «без имитации»).
    public func temperature(at minute: Double) -> Double? {
        guard !hours.isEmpty else { return nil }
        let m = max(0, minute)
        let h0 = Int((m / 60).rounded(.down))
        let a = hours[h0]?.temperature
        let b = h0 + 1 == 24 ? nextMidnight : hours[h0 + 1]?.temperature
        switch (a, b) {
        case let (a?, b?): return a + (b - a) * (m / 60 - Double(h0))
        case let (a?, nil): return a
        default: return Weather.nearHour(hours, min(23, h0))?.temperature
        }
    }

    /// Минимум и максимум часов суток, °C; `nil` — часов нет.
    public var temperatureRange: (low: Double, high: Double)? {
        let t = hours.values.map(\.temperature)
        guard let low = t.min(), let high = t.max() else { return nil }
        return (low, high)
    }

    /// Разбирает `"yyyy-MM-ddTHH:mm"` без `DateFormatter`: строка всегда
    /// местная и в этом виде, как её отдаёт Open-Meteo при `timezone=auto`.
    /// `public` — тем же приёмом пользуется слой Data, раскладывая ответ
    /// воздуха по суткам и часам (`OpenMeteoSource`).
    public static func parse(_ time: String) -> (date: CivilDate, hour: Int)? {
        guard time.utf8.count >= 13,
              let y = Int(time.prefix(4)), let m = Int(time.dropFirst(5).prefix(2)),
              let d = Int(time.dropFirst(8).prefix(2)), let hh = Int(time.dropFirst(11).prefix(2))
        else { return nil }
        return (CivilDate(year: y, month: m, day: d), hh)
    }

    /// Сборка дней из почасового ответа: категория, закатный балл, температура,
    /// ветер, тренд (порт `buildWx`). `air` — аэрозоль и пыль по суткам и часам
    /// (второй запрос Open-Meteo, itr 10), сводит их в поправку заката.
    ///
    /// Возвращает и сами дни, и почасовые записи — вторые нужны погоде над
    /// окном Млечного Пути (`MilkyWaySky`), как `wxByHour` веба.
    public static func buildDays(
        from hourly: HourlyWeather, place: Place, air: [CivilDate: [Int: AirSample]] = [:], time: SkyTime = .web
    ) -> (days: [CivilDate: WeatherDay], hourly: [CivilDate: [Int: HourRecord]]) {
        struct Bucket {
            var cloudSum = 0.0, cloudCount = 0
            var precipitation = 0.0
            var winds: [Double] = []
            var temperatures: [Double] = []
            var byHour: [Int: HourRecord] = [:]
            var fogMorning = false
            var dirX = 0.0, dirY = 0.0
            var gust = 0.0
        }

        var buckets: [CivilDate: Bucket] = [:]
        for i in 0..<hourly.time.count {
            guard let (date, hour) = parse(hourly.time[i]) else { continue }
            var bucket = buckets[date] ?? Bucket()
            let cloud = hourly.cloud[i]
            let code = hourly.weatherCode[i]
            if hour >= 8 && hour <= 20 {
                bucket.cloudSum += cloud
                bucket.cloudCount += 1
                bucket.winds.append(hourly.windSpeed[i])
                // Направление усредняется по составляющим — среднее между 350°
                // и 10° арифметически даёт юг, единичные векторы держат север.
                if let wdir = hourly.windDirection?[i] {
                    let a = Sky.rad(wdir)
                    bucket.dirX += cos(a)
                    bucket.dirY += sin(a)
                }
                if let gust = hourly.windGusts?[i] { bucket.gust = max(bucket.gust, gust) }
            }
            bucket.precipitation += hourly.precipitation[i]
            bucket.temperatures.append(hourly.temperature[i])
            bucket.byHour[hour] = HourRecord(
                cloud: cloud, code: code, temperature: hourly.temperature[i],
                low: hourly.cloudLow?[i] ?? cloud, mid: hourly.cloudMid?[i] ?? 0, high: hourly.cloudHigh?[i] ?? 0,
                humidity: hourly.humidity?[i] ?? 50, windSpeed: hourly.windSpeed[i],
                windDirection: hourly.windDirection?[i], windGusts: hourly.windGusts?[i],
                precipitation: hourly.precipitation[i],
                lowToSunset: hourly.lowToSunset?[i], lowToSunrise: hourly.lowToSunrise?[i])
            if hour >= 5 && hour <= 9 && isFog(code: code) { bucket.fogMorning = true }
            buckets[date] = bucket
        }

        var days: [CivilDate: WeatherDay] = [:]
        var hourlyOut: [CivilDate: [Int: HourRecord]] = [:]
        for (date, bucket) in buckets {
            hourlyOut[date] = bucket.byHour
            // The daily means require samples between 08 and 20. Night-only
            // records still belong to the star window and next midnight.
            guard bucket.cloudCount > 0 else { continue }
            let cloud = Sky.jsRound(bucket.cloudSum / Double(bucket.cloudCount))
            let code = bucket.byHour[15]?.code ?? bucket.byHour[12]?.code ?? 0

            // Ярусы облаков в час заката — там и решается, каким будет закат.
            let sun = SolarDay(date: date, place: place, time: time)
            var sunset: Int?
            var layers: HourRecord?
            var bareForQuality: Int?
            var webBare: Int?
            var setHourForWet: Int?
            if let setMinutes = sun.set {
                let setHour = Int(min(23, max(0, Sky.jsRound(setMinutes / 60))))
                setHourForWet = setHour
                if let lay = Weather.nearHour(bucket.byHour, setHour) {
                    let bare = lay.score(.sunset)
                    webBare = SunsetScore.webScore(low: lay.low, mid: lay.mid, high: lay.high, humidity: lay.humidity)
                    let atSunset = Weather.nearHour(air[date] ?? [:], setHour)
                    sunset = lay.score(.sunset, air: atSunset)
                    layers = lay
                    bareForQuality = bare
                }
            }

            // Рассвет — та же формула в час восхода (`Weather.nearHour` на округлённом часе, как у заката), воздух того же часа.
            var sunrise: Int?
            var dawnLayers: HourRecord?
            var bareDawn: Int?
            var riseHourForFog: Int?
            if let riseMinutes = sun.rise {
                let riseHour = Int(min(23, max(0, Sky.jsRound(riseMinutes / 60))))
                riseHourForFog = riseHour
                if let lay = Weather.nearHour(bucket.byHour, riseHour) {
                    sunrise = lay.score(.dawn, air: Weather.nearHour(air[date] ?? [:], riseHour))
                    bareDawn = lay.score(.dawn)
                    dawnLayers = lay
                }
            }

            // Веб: дождь за сутки и туман перебивают категорию дня; иначе категория из балла. Хранится только для сверки с вебом.
            let wetDay = bucket.precipitation > 0.5 || code >= 51
            let webQuality: DayQuality
            if bucket.fogMorning {
                webQuality = .fog
            } else if wetDay {
                webQuality = .poor
            } else if let bare = webBare {
                webQuality = SunsetScore.category(bare)
            } else {
                webQuality = SunsetScore.deriveQuality(cloud: cloud, code: code,
                                                        precipitation: bucket.precipitation, fogMorning: bucket.fogMorning)
            }
            // 31.2: небо без осадков — балл; осадки — только в окне заката (без заката — за сутки, как у веба).
            // 31.4: туман — тоже только в окне заката (без заката — 5–9 ч, как у веба); утро — своим окном рассвета.
            let sky: DayQuality = bareForQuality.map(SunsetScore.category)
                ?? SunsetScore.deriveQuality(cloud: cloud, code: 0, precipitation: 0, fogMorning: false)
            let fog = setHourForWet.map { foggy(bucket.byHour, around: $0) } ?? bucket.fogMorning
            let dawnFog = riseHourForFog.map { foggy(bucket.byHour, around: $0) } ?? bucket.fogMorning
            let precip: Precip?
            if let setHour = setHourForWet {
                precip = wet(bucket.byHour, around: setHour)
            } else {
                precip = wetDay ? (wet(Array(bucket.byHour.values)) ?? .rain) : nil
            }
            let quality: DayQuality = fog ? .fog : precip != nil ? .poor : sky
            // 31.5: небо рассвета — теми же окнами вокруг часа восхода; без восхода — категория дня.
            let dawnPrecip = riseHourForFog.map { wet(bucket.byHour, around: $0) } ?? precip
            let dawnQuality: DayQuality = riseHourForFog == nil ? quality
                : dawnFog ? .fog : dawnPrecip != nil ? .poor : bareDawn.map(SunsetScore.category) ?? sky

            let meanWind = bucket.winds.reduce(0, +) / Double(bucket.winds.count)
            let meanTemp = bucket.temperatures.reduce(0, +) / Double(bucket.temperatures.count)
            // Ноль длины вектора — не север, а «направления нет»: ветер за
            // день переменился со всех сторон.
            let windDirection: Double? = (bucket.dirX != 0 || bucket.dirY != 0)
                ? (Sky.deg(atan2(bucket.dirY, bucket.dirX)) + 360).truncatingRemainder(dividingBy: 360)
                : nil
            func cloudTrend(_ range: ClosedRange<Int>) -> [Double] {
                let values = range.compactMap { bucket.byHour[$0]?.cloud }
                return values.count == range.count ? values : []
            }
            let trend = cloudTrend(16...21)
            let dawnTrend = riseHourForFog.map { h in cloudTrend((h - 3)...(h + 2)) }

            days[date] = WeatherDay(
                quality: quality, cloud: Int(cloud), sunset: sunset, layers: layers,
                temperatureBase: Int(Sky.jsRound(meanTemp)), wind: Int(Sky.jsRound(meanWind)),
                windDirection: windDirection, gust: Int(Sky.jsRound(bucket.gust)), trend: trend, real: true, sunrise: sunrise,
                sky: sky, precip: precip, webQuality: webQuality,
                hours: bucket.byHour, nextMidnight: buckets[date.adding(days: 1)]?.byHour[0]?.temperature,
                fog: fog, dawnFog: dawnFog, dawnLayers: dawnLayers, dawnPrecip: dawnPrecip, dawnQuality: dawnQuality,
                dawnTrend: dawnTrend)
        }
        return (days, hourlyOut)
    }
}
