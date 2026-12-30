import Foundation
import Testing
import LightPlanDomain
@testable import LightPlanUI

/// Правка номера по клавише: цифры не теряются, стереть можно всё, курсор стоит у своей цифры.
@Suite struct TelEditTests {
    private let tidy = { (s: String) in TelFormat.card(s, country: TelCountry.of("RU")!) }

    private func type(_ keys: String, into start: (text: String, caret: Int) = ("", 0)) -> (text: String, caret: Int) {
        keys.reduce(start) { TelEdit.apply($0.text, NSRange(location: $0.caret, length: 0), String($1), tidy: tidy) }
    }

    @Test func everyKeyLandsAndTheCaretStaysAtTheEnd() {
        for keys in ["89005550123", "79005550123", "9005550123", "+79005550123"] {
            let r = type(keys)
            #expect(r.text == "+7 900 555-01-23" && r.caret == 16, "\(keys) → \(r)")
        }
    }

    @Test func backspaceErasesOneDigitAtATimeToEmpty() {
        var t = "+7 900 555-01-23", steps = 0
        while !t.isEmpty, steps < 30 {
            let n = t.filter(\.isNumber).count
            t = TelEdit.apply(t, NSRange(location: (t as NSString).length - 1, length: 1), "", tidy: tidy).text
            steps += 1
            #expect(t.isEmpty || t == "+" || t.filter(\.isNumber).count == n - 1, "\(t)")
        }
        #expect(t.isEmpty && steps == 12)
    }

    @Test func editingInTheMiddleKeepsTheCaretByItsDigit() {
        // «+7 900 |555-01-23»: стираем пробел — уходит ноль перед ним.
        let cut = TelEdit.apply("+7 900 555-01-23", NSRange(location: 6, length: 1), "", tidy: tidy)
        #expect(cut.text == "+7 905 550-12-3" && cut.caret == 5)
        let back = TelEdit.apply(cut.text, NSRange(location: cut.caret, length: 0), "0", tidy: tidy)
        #expect(back.text == "+7 900 555-01-23")
        // Вставка целого номера поверх выделенного.
        #expect(TelEdit.apply("+7 900 555-01-23", NSRange(location: 0, length: 16), "8 (901) 000-00-00", tidy: tidy).text == "+7 901 000-00-00")
    }
}
