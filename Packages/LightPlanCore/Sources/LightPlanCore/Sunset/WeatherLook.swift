import Foundation

/// Погода словом и знаком — по самим облакам, а не по баллу заката (31.3, Томск 24.12: высоких облаков 91 %, балл 86, а знак — солнце).
/// Ответ — прежние категории, их слова и знаки уже есть: `excellent` «Ясно», `plain` «Переменно», `good` «Облачно», `poor` — осадки или
/// «Пасмурно», `fog`. Балл и категория красоты (`quality`) не меняются.
extension HourRecord {
    /// Пороги 25 и 55 % — те же, что у дня без ярусов (`SunsetScore.deriveQuality`). «Пасмурно» — сплошные низкие или средние;
    /// сплошные перистые солнце не прячут, это «Облачно».
    public var look: DayQuality {
        if cloud < 25 { return .excellent }
        if cloud < 55 { return .plain }
        return max(low, mid) >= 90 ? .poor : .good
    }
}

extension WeatherDay {
    /// Погода у события: туман и осадки его окна, иначе облака его часа. Часа нет (выдумка, полярные сутки) — категория дня.
    public func look(_ e: SkyEvent) -> DayQuality {
        if quality(e) == .fog { return .fog }
        if precip(e) != nil { return .poor }
        return layers(e)?.look ?? quality(e)
    }

    /// Погода на выбранную минуту: туман и осадки рядом, иначе облака ближайшего часа. Часов нет — категория дня.
    public func look(at minute: Double) -> DayQuality {
        if fog(at: minute) { return .fog }
        if precip(at: minute) != nil { return .poor }
        return Weather.nearHour(hours, Self.hour(of: minute))?.look ?? quality(at: minute)
    }

    /// Облачность ближайшего часа, % — рядом со словом того же часа; часов нет — средняя за день.
    public func cloud(at minute: Double) -> Int {
        Weather.nearHour(hours, Self.hour(of: minute)).map { Int($0.cloud.rounded()) } ?? cloud
    }
}

/// Погода одним словом (31.3б): то же, что `look`, но «пасмурно», дождь и снег — порознь (у `DayQuality` все три — `poor`).
/// По нему судят пожелания и тревоги о погоде. Значение — окончание ключа слова `qualCond.*` / `qualSky.*`; оно же лежит в памяти
/// тревог (`WeatherMemory`), поэтому не переименовывается.
public enum WeatherKind: String, Sendable, Equatable, CaseIterable {
    case clear = "excellent", part = "plain", cloudy = "good", overcast, rain = "poor", snow, fog

    public var isWet: Bool { self == .rain || self == .snow }

    /// Сколько облаков: 0 ясно … 3 пасмурно; у осадков и тумана — `nil`.
    public var cloudStep: Int? {
        switch self {
        case .clear: 0
        case .part: 1
        case .cloudy: 2
        case .overcast: 3
        case .rain, .snow, .fog: nil
        }
    }
}

extension WeatherDay {
    /// Погода у события одним словом — тем же, что пишут «Свет» и карточка.
    public func kind(_ e: SkyEvent) -> WeatherKind {
        switch look(e) {
        case .excellent: .clear
        case .plain: .part
        case .good: .cloudy
        case .fog: .fog
        case .poor:
            switch precip(e) {
            case .rain?: .rain
            case .snow?: .snow
            case nil: .overcast
            }
        }
    }
}
