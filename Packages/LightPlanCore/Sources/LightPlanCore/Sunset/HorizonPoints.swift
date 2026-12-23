import Foundation

/// Точки к закату и к рассвету, где смотрим низкие облака (31.3): 50, 100 и 150 км от места по азимуту солнца на горизонте.
/// Свет заката идёт оттуда: над городом может быть сплошной низкий ярус, а у горизонта — окно (Томск 17.11.2026).
public struct HorizonPoints: Sendable, Equatable {
    public struct Point: Sendable, Equatable {
        public let latitude: Double
        public let longitude: Double
    }

    public static let kilometres: [Double] = [50, 100, 150]

    /// Пустой список — солнце в эти сутки не заходит (не восходит).
    public let sunset: [Point]
    public let sunrise: [Point]
    public var all: [Point] { sunset + sunrise }

    /// `date` — середина окна прогноза: азимут за его 21 сутки меняется на несколько градусов, это в пределах шага погодной сетки.
    public init(place: Place, date: CivilDate) {
        let day = SolarDay(date: date, place: place, time: .iau)
        func along(_ t: Minutes?) -> [Point] {
            guard let t else { return [] }
            let azimuth = day.azimuth(at: t)
            return Self.kilometres.map { Self.destination(from: place, azimuth: azimuth, kilometres: $0) }
        }
        sunset = along(day.set)
        sunrise = along(day.rise)
    }

    /// Точка на большом круге, округлена до 0,1° (сетка прогноза крупнее; соседи делят один ответ сервера).
    static func destination(from place: Place, azimuth: Double, kilometres: Double) -> Point {
        let d = kilometres / 6371, a = Sky.rad(azimuth), la = Sky.rad(place.latitude), lo = Sky.rad(place.longitude)
        let la2 = asin(min(1, max(-1, sin(la) * cos(d) + cos(la) * sin(d) * cos(a))))
        let lo2 = lo + atan2(sin(a) * sin(d) * cos(la), cos(d) - sin(la) * sin(la2))
        func tenth(_ x: Double) -> Double { (x * 10).rounded() / 10 }
        let lon = (Sky.deg(lo2) + 540).truncatingRemainder(dividingBy: 360) - 180
        return Point(latitude: tenth(Sky.deg(la2)), longitude: tenth(lon))
    }
}
