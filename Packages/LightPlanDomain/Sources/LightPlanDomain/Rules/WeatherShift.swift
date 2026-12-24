import Foundation
import LightPlanCore

/// Прогноз якоря съёмки на её день, каким его запомнили (веб `wxSnap`): категория
/// неба и закатный балл. Лежит в `wxSeen` снимка настроек.
public struct SkySnap: Hashable, Sendable {
    public let quality: DayQuality
    /// 0–100; `nil` — часа заката в прогнозе нет.
    public let sunset: Int?

    /// Погода по облакам (31.3б); `nil` — отметка записана до 31.3б, такая сравнивается по-старому, категорией балла.
    public let kind: WeatherKind?

    public init(quality: DayQuality, sunset: Int?, kind: WeatherKind? = nil) {
        self.quality = quality
        self.sunset = sunset
        self.kind = kind
    }
}

/// Тревога «прогноз переменился» (веб `wxGap`, `wxUp`, `wxShiftSay`). Число было
/// честным в час, когда его показали; молчать, когда оно сменилось, нечестно.
public enum WeatherShift {

    /// Баллу заката положено двадцать пунктов: ниже — дрожь самой модели.
    public static let shift = 20
    /// Тридцать пять — уже не «переменился», а «съёмку впору переносить».
    public static let hard = 35

    /// Насколько разошлись два прогноза: 0 — тот же самый, 2 — переменился,
    /// 3 — впору переносить. Нет одного из двух — разницы нет.
    public static func gap(_ a: SkySnap?, _ b: SkySnap?) -> Int {
        guard let a, let b else { return 0 }
        var w = 0
        if let x = a.kind, let y = b.kind { w = kindGap(x, y) } else if a.quality != b.quality { w = (isDead(a.quality) || isDead(b.quality)) ? 3 : 2 }
        if let x = a.sunset, let y = b.sunset {
            let d = abs(x - y)
            if d >= hard { w = 3 } else if d >= shift && w < 2 { w = 2 }
        }
        return w
    }

    /// Стало лучше: по баллу, если он разошёлся, иначе по ряду категорий.
    /// 31.3б: пришли или ушли осадки, туман — решают они: балл про них не знает.
    public static func isUp(_ a: SkySnap, _ b: SkySnap) -> Bool {
        if let x = a.kind, let y = b.kind {
            if isDead(x) != isDead(y) { return isDead(x) }
            if let s = a.sunset, let e = b.sunset, s != e { return e > s }
            return (x.cloudStep ?? 0) > (y.cloudStep ?? 0)
        }
        if let x = a.sunset, let y = b.sunset, x != y { return y > x }
        return rank(b.quality) > rank(a.quality)
    }

    /// Слова про балл заката, а не про категорию неба: балл есть у обоих и
    /// разошёлся не меньше чем на 20.
    public static func saysScore(_ a: SkySnap, _ b: SkySnap) -> Bool {
        guard let x = a.sunset, let y = b.sunset else { return false }
        if let k = a.kind, let n = b.kind, isDead(k) != isDead(n) { return false }
        return abs(x - y) >= shift
    }

    /// Разница погоды по облакам (31.3б): осадки или туман появились либо ушли — 3; соседние слова («ясно» и «переменно») — дрожь
    /// самой модели, 0; через слово — 2; от ясного до пасмурного — 3. Дождь вместо снега — не новость, как и раньше.
    private static func kindGap(_ a: WeatherKind, _ b: WeatherKind) -> Int {
        guard let x = a.cloudStep, let y = b.cloudStep else {
            return a == b || (a.isWet && b.isWet) ? 0 : 3
        }
        let d = abs(x - y)
        return d < 2 ? 0 : d
    }

    private static func isDead(_ k: WeatherKind) -> Bool { k.cloudStep == nil }

    /// Туман и дождь — небо, с которым съёмка меняется целиком.
    private static func isDead(_ q: DayQuality) -> Bool { q == .poor || q == .fog }

    /// Куда считать лучше: туман стоит над дождём, но ниже ровного неба.
    private static func rank(_ q: DayQuality) -> Int {
        switch q {
        case .poor: 0
        case .fog: 1
        case .plain: 2
        case .good: 3
        case .excellent: 4
        }
    }
}
