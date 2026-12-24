import Foundation

/// Балл заката и рассвета — сердце продукта. `score` — формула 31.3 (слово Алексея 23.12: «Ставим новую»; проверка —
/// `docs/sunset_formula_2026-12-23.md` в репозитории Light_Plan); `webScore` — прежняя, порт `sunsetScore` беты, только для сверки
/// с вебом (`webQuality`, `SunsetScoreParityTests`).
public enum SunsetScore {
    /// Колокол Гаусса, пик в `c`, ширина `w` (веб `bell`).
    static func bell(_ x: Double, _ c: Double, _ w: Double) -> Double {
        let z = (x - c) / w
        return exp(-z * z)
    }

    /// Формула 31.3, одна для заката и рассвета:
    /// - верхний ярус: до 50 % экран растёт (45 баллов), дальше плавно слабеет до 25 при сплошном (Алексей 24.12: «Смягчай» — сплошные
    ///   перистые на снимках красивы примерно в одном случае из четырёх; у веба 100 % гасили небо, как пустота);
    /// - низкие облака судятся по окну у горизонта (`effectiveLow`), а не только над головой;
    /// - влажность в балл не входит (на 354 снимках не помогла).
    /// Аэрозоль — прежняя поправка поверх (в проверке 31.3 не участвовал).
    /// `horizon` — средние низкие облака на 50, 100 и 150 км к солнцу; `nil` — их нет, судим по низким над местом.
    public static func score(low: Double, horizon: Double? = nil, mid: Double, high: Double, air: AirSample? = nil) -> Int {
        let screen = high <= 50 ? high / 50 * 45 : 45 - (high - 50) / 50 * 20
        let canvas = 30 + screen + bell(mid, 45, 30) * 25
        return finish(canvas * gap(effectiveLow(low, horizon: horizon)), air: air)
    }

    /// Низкие облака, которые мешают свету: меньшее из «над местом» и «к солнцу» (с третью низких над местом — они закрывают вид).
    public static func effectiveLow(_ low: Double, horizon: Double?) -> Double {
        guard let horizon else { return low }
        return min(low, horizon + 0.3 * low)
    }

    private static func gap(_ low: Double) -> Double {
        low <= 20 ? 1.0 : low >= 70 ? 0.05 : 1 - (low - 20) / 50 * 0.95
    }

    /// Прежняя формула (веб `sunsetScore`). Низкий ярус (0–2 км) — блокиратор: закрывает горизонт, свет не
    /// пробьётся выше. Средний (2–7 км) — текстура: объём, лиловый и
    /// оранжевый. Верхний (>7 км) — экран: перистые держат afterglow. Влажность
    /// — дымка (рассеяние Ми), гасит чистый цвет. Аэрозоль красит уже имеющийся
    /// свет: до 0.35 взвесь работает светофильтром, выше — гасит.
    ///
    /// Порядок операций как в JS: `Math.round`, затем зажим в 0…100 — не
    /// наоборот, число выходит за оба края по дороге.
    public static func webScore(low: Double, mid: Double, high: Double, humidity: Double, air: AirSample? = nil) -> Int {
        let hi = bell(high, 50, 30)
        let mdBell = bell(mid, 45, 30)
        let canvas = 30 + hi * 45 + mdBell * 25
        var s = canvas * gap(low)
        if humidity > 70 { s -= (humidity - 70) * 0.6 }
        return finish(s, air: air)
    }

    private static func finish(_ value: Double, air: AirSample?) -> Int {
        var s = value
        if let aod = air?.aod, aod.isFinite {
            if aod <= 0.35 {
                s += 10 * bell(aod * 100, 15, 14)
            } else {
                s *= max(0.5, 1 - (aod - 0.35) * 0.8)
            }
        }
        let rounded = Sky.jsRound(s)
        return Int(min(100, max(0, rounded)))
    }

    /// Категория из балла (веб `scoreCat`); тумана среди них нет — он
    /// перебивает категорию раньше, чем считается балл.
    public static func category(_ score: Int) -> DayQuality {
        score >= 75 ? .excellent : score >= 50 ? .good : score >= 28 ? .plain : .poor
    }

    /// Качество дня без ярусов — полярный день/ночь, откат без прогноза
    /// (веб `deriveQ`).
    public static func deriveQuality(cloud: Double, code: Int, precipitation: Double, fogMorning: Bool) -> DayQuality {
        if fogMorning { return .fog }
        if precipitation > 0.5 || code >= 51 { return .poor }
        if cloud < 25 { return .excellent }
        if cloud < 55 { return .good }
        return .plain
    }
}
