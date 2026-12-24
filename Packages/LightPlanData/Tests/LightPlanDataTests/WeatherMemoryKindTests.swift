import Testing
import LightPlanCore
import LightPlanDomain
@testable import LightPlanData

struct WeatherMemoryKindTests {
    @Test("Погода по облакам переживает запись; старая отметка читается без неё (31.3б)")
    func roundTrip() {
        for k in WeatherKind.allCases {
            let s = SkySnap(quality: .good, sunset: 61, kind: k)
            #expect(WeatherMemory.decode(WeatherMemory.encode(s)) == s)
        }
        let old: JSONValue = .object(["q": .string("good"), "sc": .number(61)])
        #expect(WeatherMemory.decode(old) == SkySnap(quality: .good, sunset: 61))
        #expect(WeatherMemory.encode(SkySnap(quality: .good, sunset: 61)) == old)
    }
}
