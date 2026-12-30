import Foundation
import SwiftUI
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

/// Решения про ID (27.08): чужому номеру свой код не приписываем, ключ номера — тот же, что у набранного целиком.
@Suite struct TelTypingTests {
    private func type(_ keys: String, _ sp: TelCountry) -> String {
        var t = TelTyping(), text = ""
        for k in keys {
            text = t.edit(text, NSRange(location: (text as NSString).length, length: 0), String(k)) { TelFormat.card($0, country: sp) }.text
        }
        return text
    }

    @Test func foreignNumberWithoutPlusNeverGetsOurCode() {
        var bad: [String] = [], unread = 0, seen = 0
        for home in ["RU", "BY", "UZ", "GB", "DE", "IT", "ES", "US", "JP", "CN"].compactMap(TelCountry.of) {
            for c in TelCountry.all {
                for v in [c.cc + c.example, c.trunk + c.example, c.example] {
                    let got = type(v, home), complete = TelFormat.isComplete(v, country: home)
                    seen += 1
                    if !complete { unread += 1 }
                    let key = TelFormat.full(got, country: home) == TelFormat.full(v, country: home)
                    // Недописанный свой мобильный («8 901 234-56-7») — единственное, где код встаёт раньше полного номера.
                    let early = !home.trunk.isEmpty && v.hasPrefix(home.trunk + home.example.prefix(1))
                        && v.count < (home.trunk + home.example).count
                    let ours = !key || (!complete && got.hasPrefix("+") && !v.hasPrefix("00"))
                    if ours && !early || TelFormat.appId(got, country: home) != TelFormat.appId(v, country: home) {
                        bad.append("\(home.iso): \(v) → \(got)")
                    }
                }
            }
        }
        #expect(bad.isEmpty, "\(bad.count) из \(seen): \(bad.prefix(12))")
        #expect(unread > 1000)
    }

    @Test func spanishNumberInARussianBook() {
        let ru = TelCountry.of("RU")!
        #expect(type("3461234567", ru) == "+7 346 123-45-67")
        #expect(type("34612345678", ru) == "346 123-45-678")
        // Опечатка на последней цифре и набор заново — чужой остаётся чужим.
        var t = TelTyping(), text = ""
        let tidy = { (s: String) in TelFormat.card(s, country: ru) }
        for k in "3461234569" { text = t.edit(text, NSRange(location: (text as NSString).length, length: 0), String(k), tidy: tidy).text }
        text = t.edit(text, NSRange(location: (text as NSString).length - 1, length: 1), "", tidy: tidy).text
        for k in "78" { text = t.edit(text, NSRange(location: (text as NSString).length, length: 0), String(k), tidy: tidy).text }
        #expect(text == "346 123-45-678" && TelFormat.full(text, country: ru) == "34612345678")
        // То же, когда система вписывает мимо вопроса.
        var s = TelTyping(), out = ""
        for k in "34612345678" { out = s.replaced(by: out + String(k), tidy: tidy) }
        #expect(out == "346 123-45-678")
    }

    @Test func erasingAnAutoCodedNumberEndsEmpty() {
        let ru = TelCountry.of("RU")!
        for keys in ["89005550123", "79005550123", "9005550123"] {
            var t = TelTyping(), text = "", steps = 0
            let tidy = { (s: String) in TelFormat.card(s, country: ru) }
            for k in keys { text = t.edit(text, NSRange(location: (text as NSString).length, length: 0), String(k), tidy: tidy).text }
            #expect(text == "+7 900 555-01-23")
            while !text.isEmpty, steps < 30 { text = t.edit(text, NSRange(location: (text as NSString).length - 1, length: 1), "", tidy: tidy).text; steps += 1 }
            #expect(text.isEmpty && steps <= 12, "\(keys): \(steps)")
        }
    }
}

#if os(iOS)
/// Настоящее поле в окне. Клавиши идут подряд, без хода экрана между ними: на этом системное поле теряло цифры (30.12).
@MainActor @Suite struct TelFieldLiveTests {
    @Observable final class Box { var phone = "" }

    private struct Host: View {
        @Bindable var box: Box
        var body: some View {
            FormTextField(placeholder: "Телефон", text: Binding(
                get: { TelFormat.card(box.phone, country: .fallback) },
                set: { box.phone = TelFormat.card($0, country: .fallback) }), kind: .phone)
        }
    }

    private func field(in v: UIView) -> UITextField? {
        (v as? UITextField) ?? v.subviews.lazy.compactMap { self.field(in: $0) }.first
    }

    @Test func fastTypingKeepsEveryDigit() async throws {
        let box = Box()
        let w = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 200))
        w.rootViewController = UIHostingController(rootView: Host(box: box))
        w.isHidden = false
        w.layoutIfNeeded()
        defer { w.isHidden = true }
        let f = try #require(field(in: w))
        for (keys, want) in [("89005550123", "+7 900 555-01-23"), ("79005550123", "+7 900 555-01-23"), ("9005550123", "+7 900 555-01-23"),
                             ("34612345678", "346 123-45-678")] {
            f.text = ""; box.phone = ""
            for k in keys {
                let end = NSRange(location: ((f.text ?? "") as NSString).length, length: 0)
                if f.delegate?.textField?(f, shouldChangeCharactersIn: end, replacementString: String(k)) ?? true {
                    f.insertText(String(k))
                }
            }
            #expect(f.text == want && box.phone == f.text, "\(keys) → \(f.text ?? "")")
            // Экран догнал — номер тот же.
            try await Task.sleep(for: .milliseconds(100))
            #expect(f.text == want && box.phone == f.text, "после перерисовки: \(f.text ?? "")")
        }
    }
}
#endif
